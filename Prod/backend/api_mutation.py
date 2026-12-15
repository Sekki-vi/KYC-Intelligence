import json
import os

import boto3

from common import case_docs, delete_doc, get_case, handle, new_id, now, table

sqs = boto3.client("sqs")
QUEUE_URL = os.environ["QUEUE_URL"]

def routes(method, parts, body, user):
    if method == "POST" and len(parts) == 1:
        client = table.get_item(Key={"pk": "CLIENT", "sk": body.get("client_id", "")}).get("Item")
        if not client or not body.get("name", "").strip():
            return 400, {"error": "valid client_id and name are required"}
        item = {
            "pk": "CASE", "sk": new_id(), "name": body["name"].strip(), "client_id": client["sk"],
            "client_name": client["name"], "analyst": user, "status": "intake_open",
            "created_at": now(), "updated_at": now()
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
        table.delete_item(Key={"pk": "CASE", "sk": case_id})
        return 200, {}
    if method == "POST" and parts[2:] == ["analyze"]:
        if case["status"] == "processing":
            return 409, {"error": "analysis already running"}
        if not case_docs(case_id):
            return 400, {"error": "upload at least one document first"}
        case.update(status="processing", updated_at=now())
        table.put_item(Item=case)
        sqs.send_message(
            QueueUrl=QUEUE_URL, MessageBody=json.dumps({"case_id": case_id}),
            MessageGroupId=case_id, MessageDeduplicationId=new_id()
        )
        return 202, {"status": "processing"}
    return 404, {"error": "not found"}

def handler(event, context):
    return handle(event, routes)