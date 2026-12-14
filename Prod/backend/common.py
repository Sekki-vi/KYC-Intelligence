import base64
import json
import os
import uuid
from datetime import datetime, timezone

import boto3
from boto3.dynamodb.conditions import Key

BUCKET = os.environ.get("DOC_BUCKET", "")
table = boto3.resource("dynamodb").Table(os.environ["TABLE_NAME"])
s3 = boto3.client("s3", config=boto3.session.Config(signature_version="s3v4"))

CONTENT_TYPES = {
    "application/pdf",
    "text/plain",
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    "image/png",
    "image/jpeg"
}

def now():
    return datetime.now(timezone.utc).isoformat(timespec="seconds")

def new_id():
    return uuid.uuid4().hex

def case_pk(case_id):
    return f"CASE#{case_id}"

def get_case(case_id):
    return table.get_item(Key={"pk": "CASE", "sk": case_id}).get("Item")

def case_docs(case_id):
    return table.query(KeyConditionExpression=Key("pk").eq(case_pk(case_id)))["Items"]

def query_all(pk):
    return table.query(KeyConditionExpression=Key("pk").eq(pk))["Items"]

def public_case(item):
    item = dict(item)
    item["report"] = json.loads(item["report"]) if item.get("report") else None
    return item

def public_doc(item):
    item = {k: v for k, v in item.items() if k not in ("pk", "key")}
    item["extraction"] = json.loads(item["extraction"]) if item.get("extraction") else None
    return item

def delete_doc(doc):
    s3.delete_object(Bucket=BUCKET, Key=doc["key"])
    table.delete_item(Key={"pk": doc["pk"], "sk": doc["sk"]})

def handle(event, routes):
    parts = [p for p in event["path"].spliot("/") if p][1:]
    user = (event["requestContext"].get("authorizer") or {}).get("email", "unknown")
    raw = event.get("body") or "{}"
    if event.get("isBase64Encoded"):
        raw = base64.b64decode(raw).decode()
    try:
        status, payload = routes(event["httpMethod"], parts, json.loads(raw), user)
    except ValueError:
        status, payload = 400, {"error": "invalid JSON"}
    return {"statusCode": status, "headers": {"Content-Type": "application/json"}, "body": json.dumps(payload)}
