import json
import os
import uuid

import boto3

from common import get_case, get_job, gsi1_keys, now, put_job, table

agentcore = boto3.client("bedrock-agentcore")
ORCHESTRATOR_ARN = os.environ["ORCHESTRATOR_ARN"]


def process(case_id, job_id):
    job = get_job(case_id, job_id) if job_id else None
    if job:
        put_job(case_id, job_id, "running", created_at=job.get("created_at"))
    try:
        res = agentcore.invoke_agent_runtime(
            agentRuntimeArn=ORCHESTRATOR_ARN,
            runtimeSessionId=f"{case_id}-{uuid.uuid4().hex}",
            payload=json.dumps({"case_id": case_id, "job_id": job_id}).encode(),
        )
        result = json.loads(res["response"].read())
        if result.get("error"):
            raise RuntimeError(result["error"])
        if job_id:
            put_job(case_id, job_id, "succeeded", created_at=(job or {}).get("created_at"))
    except Exception as e:
        case = get_case(case_id)
        if case:
            ts = now()
            report = {"summary": f"Analysis failed: {e}", "findings": []}
            case.update(
                status="failed",
                report=json.dumps(report),
                updated_at=ts,
                **gsi1_keys(case.get("analyst", "unknown"), ts, case_id),
            )
            table.put_item(Item=case)
        if job_id:
            put_job(
                case_id,
                job_id,
                "failed",
                created_at=(job or {}).get("created_at"),
                error=str(e),
            )
        raise


def handler(event, context):
    for record in event["Records"]:
        body = json.loads(record["body"])
        process(body["case_id"], body.get("job_id"))
