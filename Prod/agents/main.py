import json
import traceback
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import agent

class Handler(BaseHTTPRequestHandler):
    def send_json(self, status, body):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        self.send_json(200, {"status": "Healthy"})
    
    def do_POST(self):
        if self.path != "/invocations":
            return self.send_json(404, {"error": "not found"})
        try:
            payload = json.loads(self.rfile.read(int(self.headers.get("Content-Length") or 0)) or b"{}")
            self.send_json(200, agent.invoke(payload))
        except Exception as e:
            traceback.print_exc()
            self.send_json(200, {"error": str(e)})

    def log_message(self, *args):
        pass

if __name__ == "__main__":
    ThreadingHTTPServer(("0.0.0.0", 8080), Handler).serve_forever()