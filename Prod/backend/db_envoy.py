from common import handle, new_id, now, query_all, table


def routes(method, parts, body, user, event):
    if method == "GET" and len(parts) == 1:
        return 200, sorted(query_all("CLIENT"), key=lambda c: c["name"].lower())
    if method == "POST" and len(parts) == 1:
        if not body.get("name", "").strip():
            return 400, {"error": "name is required"}
        item = {
            "pk": "CLIENT",
            "sk": new_id(),
            "name": body["name"].strip(),
            "email": body.get("email", ""),
            "created_at": now(),
        }
        table.put_item(Item=item)
        return 201, item
    if method == "DELETE" and len(parts) == 2:
        table.delete_item(Key={"pk": "CLIENT", "sk": parts[1]})
        return 200, {}
    return 404, {"error": "not found"}


def handler(event, context):
    return handle(event, routes)
