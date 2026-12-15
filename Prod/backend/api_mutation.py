import json
import os

import boto3

from boto3.dynamodb.conditions import Key

from common import case_docs, delete_doc, get_case, gsi1_keys, handle, job_pk, new_id, now, put_job, table

sqs = boto3.client("sqs")
QUEUE_URL = os.environ["QUEUE_URL"]


def routes(method, parts, body, user, event):
    if method == "POST" and len(parts) == 1:
        client = table.get_item(Key={"pk": "CLIENT", "sk": body.get("client_id", "")}).get("Item")
        if not client or not body.get("name", "").strip():
            return 400, {"error": "valid client_id and name are required"}
        case_id = new_id()
        ts = now()
        item = {
            "pk": "CASE",
            "sk": case_id,
            "name": body["name"].strip(),
            "client_id": client["sk"],
            "client_name": client["name"],
            "analyst": user,
            "status": "intake_open",
            "created_at": ts,
            "updated_at": ts,
            **gsi1_keys(user, ts, case_id),
        }
        table.put_item(Item=item)
        return 201, item

    case = get_case(parts[1]) if len(parts) > 1 else None
    if not case:
        return 404, {"error": "case not found"}
    case_id = parts[1]
    if method == "DELETE" and len(parts) == 2:
        for doc in case_docs(case_id):
            delete_doc(doc)
        for job in table.query(KeyConditionExpression=Key("pk").eq(job_pk(case_id)))["Items"]:
            table.delete_item(Key={"pk": job["pk"], "sk": job["sk"]})
        table.delete_item(Key={"pk": "CASE", "sk": case_id})
        return 200, {}
    if method == "POST" and parts[2:] == ["analyze"]:
        if case["status"] == "processing":
            return 409, {"error": "analysis already running"}
        if not case_docs(case_id):
            return 400, {"error": "upload at least one document first"}
        job_id = new_id()
        ts = now()
        case.update(status="processing", updated_at=ts, job_id=job_id, **gsi1_keys(case["analyst"], ts, case_id))
        table.put_item(Item=case)
        put_job(case_id, job_id, "queued", created_at=ts)
        sqs.send_message(
            QueueUrl=QUEUE_URL,
            MessageBody=json.dumps({"case_id": case_id, "job_id": job_id}),
            MessageGroupId=case_id,
            MessageDeduplicationId=job_id,
        )
        return 202, {"status": "processing", "job_id": job_id}
    return 404, {"error": "not found"}


def handler(event, context):
    return handle(event, routes)
