import base64
import binascii

from common import BUCKET, CONTENT_TYPES, KMS_KEY_ID, delete_doc, get_case, handle, new_id, now, s3, table


def routes(method, parts, body, user, event):
    if len(parts) < 3 or parts[2] != "documents" or not get_case(parts[1]):
        return 404, {"error": "not found"}
    case_id = parts[1]
    if method == "POST" and len(parts) == 3:
        name, ctype = body.get("name", ""), body.get("content_type", "")
        if not name or ctype not in CONTENT_TYPES:
            return 400, {"error": f"name and a content_type in {sorted(CONTENT_TYPES)} are required"}
        try:
            data = base64.b64decode(body.get("data", ""), validate=True)
        except binascii.Error:
            return 400, {"error": "data must be base64"}
        if not data:
            return 400, {"error": "file is empty"}
        doc_id = new_id()
        key = f"cases/{case_id}/{doc_id}"
        put_args = {
            "Bucket": BUCKET,
            "Key": key,
            "Body": data,
            "ContentType": ctype,
            "ServerSideEncryption": "aws:kms",
        }
        if KMS_KEY_ID:
            put_args["SSEKMSKeyId"] = KMS_KEY_ID
        s3.put_object(**put_args)
        doc = {
            "pk": f"CASE#{case_id}",
            "sk": doc_id,
            "id": doc_id,
            "name": name,
            "content_type": ctype,
            "key": key,
            "status": "uploaded",
            "created_at": now(),
        }
        table.put_item(Item=doc)
        return 201, {"id": doc_id, "name": name, "status": "uploaded"}
    if method == "DELETE" and len(parts) == 4:
        doc = table.get_item(Key={"pk": f"CASE#{case_id}", "sk": parts[3]}).get("Item")
        if not doc:
            return 404, {"error": "document not found"}
        delete_doc(doc)
        return 200, {}
    return 404, {"error": "not found"}


def handler(event, context):
    return handle(event, routes)
