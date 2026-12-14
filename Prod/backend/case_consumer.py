import json
import os
import uuid

import boto3

from common import get_case, now, table

agentcore = boto3.client("bedrock-agentcore")
ORCHESTRATOR_ARN = os.environ["ORCHESTRATOR_ARN"]

def process(case_id):
    try:
        res = agentcore.invoke_agent_runtime(
            agentRuntimeArn=ORCHESTRATOR_ARN,
            runtimeSessionId=f"{case_id}-{uuid.uuid4().hex}",
            payload=json.dumps({"case_id": case_id}).encode()
        )
        result = json.loads(res["response"].read())
        if result.get("error"):
            raise RuntimeError(result["error"])
    except Exception as e:
        case = get_case(case_id)
        if case:
            report = {"summary": f"Analysis failed: {e}", "findings": []}
            case.update(status="failed", report=json.dumps(report), updated_at=now())
            table.put_item(Item=case)
        raise

def handler(event, context):
    for record in event["Records"]:
        process(json.loads(record["body"])["case_id"])