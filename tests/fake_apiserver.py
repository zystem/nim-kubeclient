"""A fake API server for t_http. Writes its port to the file in argv[1]
(it binds port 0, so no port is chosen here) and the tokens it saw to argv[2].
With "close" as argv[3] it speaks HTTP/1.0 and closes the connection after
every answer, like a server whose keep-alive time or request limit ran out.

Pods: 5 objects, served in pages with a continue token.
POST /api/v1/namespaces/dup/secrets answers 409, anything else 201.
DELETE answers 404 for a name that starts with "gone", else 200.
A request without "Bearer good*" gets 401.
"""
import json
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

PODS = ["p1", "p2", "p3", "p4", "p5"]
tokens_file = sys.argv[2]
closing = len(sys.argv) > 3 and sys.argv[3] == "close"


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.0" if closing else "HTTP/1.1"

    def log_message(self, *args):
        pass

    def reply(self, code, obj):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def authorized(self):
        auth = self.headers.get("Authorization", "")
        with open(tokens_file, "a") as f:
            f.write(auth + "\n")
        if not auth.startswith("Bearer good"):
            self.reply(401, {"kind": "Status", "message": "Unauthorized"})
            return False
        return True

    def do_GET(self):
        if not self.authorized():
            return
        u = urlsplit(self.path)
        q = parse_qs(u.query)
        if u.path == "/api/v1/pods":
            limit = int(q["limit"][0])
            start = int(q.get("continue", ["0"])[0])
            chunk = PODS[start:start + limit]
            nxt = str(start + limit) if start + limit < len(PODS) else ""
            self.reply(200, {"metadata": {"continue": nxt},
                             "items": [{"metadata": {"name": n}} for n in chunk]})
        elif u.path.startswith("/api/v1/namespaces/ns/pods/"):
            name = u.path.rsplit("/", 1)[1]
            if name in PODS:
                self.reply(200, {"metadata": {"name": name}})
            else:
                self.reply(404, {"kind": "Status", "message": "not found"})
        else:
            self.reply(404, {"kind": "Status", "message": "no such path " + u.path})

    def do_POST(self):
        if not self.authorized():
            return
        n = int(self.headers.get("Content-Length", "0"))
        self.rfile.read(n)
        if "/namespaces/dup/" in self.path:
            self.reply(409, {"kind": "Status", "message": "already exists"})
        else:
            self.reply(201, {})

    def do_DELETE(self):
        if not self.authorized():
            return
        if self.path.rsplit("/", 1)[1].startswith("gone"):
            self.reply(404, {"kind": "Status", "message": "not found"})
        else:
            self.reply(200, {})


srv = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
with open(sys.argv[1] + ".tmp", "w") as f:
    f.write(str(srv.server_address[1]))
import os
os.rename(sys.argv[1] + ".tmp", sys.argv[1])
srv.serve_forever()
