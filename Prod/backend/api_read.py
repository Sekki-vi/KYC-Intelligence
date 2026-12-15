from common import BUCKET, case_docs, get_case, handle, public_case, public_doc, query_all, s3, table

def routes(method,parts,body,user):
    if len(parts) == 1:
        items = [{k: v for k, v in i.items() if k != "report"} for i in query_all("CASE")]
        return 200, sorted(items, key=lambda c: c["created_at"], reverse=True)
    case = get_case(parts[1])
    if not case:
        return 404, {"error": "case not found"}
    if len(parts) == 2:
        return 200, {**public_case(case), "documents": [public_doc(d) for d in case_docs(parts[1])]}
    if len(parts) == 4 and parts[2] == "documents":
        doc = table.get_item(Key={"pk": f"CASE#{parts[1]}", "sk": parts[3]}).get("Item")
        if not doc:
            return 404, {"error": "document not found"}
        url = s3.generate_presigned_url("get_object", Params={"Bucket": BUCKET, "Key": doc["key"]}, ExpiresIn=300)
        return 200, {"url": url}
    return 404, {"error": "not found"}

def handler(event, context):
    return handle(event, routes)