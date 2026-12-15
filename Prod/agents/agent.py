import json
import os
import uuid
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone

import boto3
from boto3.dynamodb.conditions import Key

ROLE = os.environ["AGENT_ROLE"]
MODEL_ID = os.environ["MODEL_ID"]
MODEL_TEMPERATURE = float(os.environ.get("MODEL_TEMPERATURE", "0"))
BUCKET = os.environ["DOC_BUCKET"]
GUARDRAIL = {"guardrailIdentifier": os.environ["GUARDRAIL_ID"], "guardrailVersion": os.environ["GUARDRAIL_VERSION"]}

table = boto3.resource("dynamodb").Table(os.environ["TABLE_NAME"])
s3 = boto3.client("s3")
bedrock = boto3.client("bedrock-runtime")
agentcore = boto3.client("bedrock-agentcore")

FORMATS = {
    "application/pdf": ("document", "pdf"),
    "text/plain": ("document", "txt"),
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document": ("document", "docx"),
    "image/png": ("image", "png"),
    "image/jpeg": ("image", "jpeg"),
}
DOC_TYPES = ["W9", "W8BEN_E", "OWNERSHIP_CERTIFICATION", "FORMATION_DOCUMENT", "KYC_QUESTIONNAIRE", "OTHER"]

EXTRACT_PROMPT = f"""
You are a KYC analyst. Classify the attached document and extract its key fields.
Return only JSON: {{"doc_type": one of {DOC_TYPES}, "fields": {{"<field_name>": "<value>"}}, "issues": ["<problem>"]}}.
Use snake_case field names (legal_name, tin, address, entity_type, signature_present, signature_date, form_version,
beneficial_owners as a list of objects with name, ownership_pct, address, dob). Use null for blank fields.
List in "issues" any missing signatures, blank required fields, outdated form versions or illegible content.
"""

OUTPUT_FORMAT = """
Return only JSON: {"summary": "<1-2 sentences>", "findings": [{"area": "<area>",
"severity": "high|medium|low", "message": "<finding>", "document": "<file name or null>"}],
"missing_documents": ["<document>"]}
"""

SPECIALISTS = {
    "kycq": ("A", "kycq", "Review the KYC questionnaire: every question answered, answers internally consistent and consistent with the other documents. Flag blank or contradictory answers. If no questionnaire was uploaded list KYC_QUESTIONNAIRE as missing."),
    "classification": ("A", "classification", "Propose the most likely NAICS code and the three best-fit GICS sectors for the entity from its documents, and flag when the business activity is unclear or inconsistent between documents. Put the proposed codes in summary."),
    "ownership": ("B", "ownership", "Check ownership: every beneficial owner with 25% or more ownership or control is identified with name, date of birth and address; percentages add up and are plausible; flag owners that are themselves entities. If no ownership or formation document was uploaded list it as missing."),
    "tax": ("B", "tax", "Validate tax documentation: W-9 must be Rev. March 2024, W-8BEN-E Rev. October 2021; name and TIN present; signature and date present; exempt payee and FATCA codes valid for the entity type. If no tax form was uploaded list W9 or W8BEN_E as missing."),
    "fincen": ("B", "fincen", "Check FinCEN customer due diligence readiness: legal name, entity type, address, TIN and the beneficial owner and control person details required for a CDD certification. Flag gaps.")
}

def now():
    return datetime.now(timezone.utc).isoformat(timespec="seconds")

def gsi1_keys(email, updated_at, case_id):
    return {"gsi1pk": f"ANALYST#{email}", "gsi1sk": f"UPDATED#{updated_at}#{case_id}"}

def parse_json(text):
    start, end = text.find("{"), text.rfind("}")
    if start < 0 or end < start:
        raise ValueError("model returned no JSON")
    return json.loads(text[start : end + 1])

def converse(content):
    res = bedrock.converse(
        modelId=MODEL_ID,
        messages=[{"role": "user", "content": content}],
        inferenceConfig={"maxTokens": 4096, "temperature": MODEL_TEMPERATURE},
        guardrailConfig=GUARDRAIL,
    )
    return parse_json(res["output"]["message"]["content"][0]["text"])

def specialist(payload):
    _, area, instructions = SPECIALISTS[ROLE]
    prompt = (
        f"You are the {ROLE} specialist for a KYC onboarding case. {instructions}\n"
        f"Use case \"{area}\" for every finding. {OUTPUT_FORMAT}\n\n"
        f"Client: {payload['client_name']}\nDocuments:\n{json.dumps(payload['documents'])}"
    )
    return converse([{"text": prompt}])

def extract(doc):
    kind, fmt = FORMATS[doc["content_type"]]
    body = s3.get_object(Bucket=BUCKET, Key=doc["key"])["Body"].read()
    block = (
        {"document": {"format": fmt, "name": f"doc-{doc['id'][:8]}", "source": {"bytes": body}}}
        if kind == "document"
        else {"image": {"format": fmt, "source": {"bytes": body}}}
    )
    try:
        extraction, status = converse([block, {"text": EXTRACT_PROMPT}]), "extracted"
    except Exception as e:
        extraction, status = {"error": str(e)}, "failed"
    doc["extraction"], doc["status"] = json.dumps(extraction), status
    table.put_item(Item=doc)
    return {"file": doc["name"], "status": status, **extraction}

def call_specialist(name, payload):
    res = agentcore.invoke_agent_runtime(
        agentRuntimeArn=json.loads(os.environ["SPECIALIST_ARNS"])[name],
        runtimeSessionId=f"{payload['case_id']}-{name}-{uuid.uuid4().hex}",
        payload=json.dumps(payload).encode()
    )
    try:
        return name, json.loads(res["response"].read())
    except Exception as e:
        return name, {"summary": f"{name} agent failed: {e}", "findings": [], "missing_documents": []}

def orchestrate(case_id):
    case = table.get_item(Key={"pk": "CASE", "sk": case_id})["Item"]
    try:
        docs = table.query(KeyConditionExpression=Key("pk").eq(f"CASE#{case_id}"))["Items"]
        with ThreadPoolExecutor(max_workers=4) as pool:
            extracted = list(pool.map(extract, docs))
            payload = {"case_id": case_id, "client_name": case["client_name"], "documents": extracted}
            results = {}
            for stage in ("A", "B"):
                names = [n for n, spec in SPECIALISTS.items() if spec[0] == stage]
                results.update(dict(pool.map(lambda n: call_specialist(n, payload), names)))
        findings = [f for r in results.values() for f in r.get("findings", [])]
        missing = sorted({m for r in results.values() for m in r.get("missing_documents", [])})
        high = sum(f.get("severity") == "high" for f in findings)
        report = {
            "summary": f"{len(findings)} findings ({high} high severity), {len(missing)} missing documents.",
            "ready": high == 0,
            "findings": findings,
            "missing_documents": missing,
            "specialists": {n: r.get("summary", "") for n, r in results.items()}
        }
        ts = now()
        case.update(
            status="review_ready",
            report=json.dumps(report),
            updated_at=ts,
            **gsi1_keys(case.get("analyst", "unknown"), ts, case_id),
        )
    except Exception as e:
        ts = now()
        case.update(
            status="failed",
            report=json.dumps({"summary": f"Analysis failed: {e}", "findings": []}),
            updated_at=ts,
            **gsi1_keys(case.get("analyst", "unknown"), ts, case_id),
        )
        table.put_item(Item=case)
        raise
    table.put_item(Item=case)

def invoke(payload):
    if ROLE == "orchestrator":
        orchestrate(payload["case_id"])
        return {"status": "done"}
    return specialist(payload)


