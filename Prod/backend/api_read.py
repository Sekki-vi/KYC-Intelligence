from common import (
    BUCKET,
    case_docs,
    get_case,
    get_job,
    handle,
    public_case,
    public_doc,
    query_all,
    query_analyst_cases,
    s3,
    table,
)


def routes(method, parts, body, user, event):
    params = event.get("queryStringParameters") or {}
    if len(parts) == 1:
        if params.get("mine") == "1":
            items = query_analyst_cases(user)
        else:
            items = query_all("CASE")
        items = [{k: v for k, v in i.items() if k not in ("report", "gsi1pk", "gsi1sk")} for i in items]
        return 200, sorted(items, key=lambda c: c.get("updated_at", c.get("created_at", "")), reverse=True)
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
    if len(parts) == 4 and parts[2] == "jobs":
        job = get_job(parts[1], parts[3])
        if not job:
            return 404, {"error": "job not found"}
        return 200, {k: v for k, v in job.items() if k not in ("pk",)}
    return 404, {"error": "not found"}


def handler(event, context):
    return handle(event, routes)
