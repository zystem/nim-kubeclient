"""A fake API server for t_http. Writes its port to the file in argv[1]
(it binds port 0, so no port is chosen here) and the tokens it saw to argv[2].
With "close" as argv[3] it speaks HTTP/1.0 and closes the connection after
every answer, like a server whose keep-alive time or request limit ran out.

Pods: 5 objects, served in pages with a continue token.
POST /api/v1/namespaces/dup/secrets answers 409, anything else 201.
DELETE answers 404 for a name that starts with "gone", else 200.
PUT answers 200; 409 (Conflict) when the body holds "resourceVersion":"old"; 404 for "gone*".
GET .../pods/<name>/log answers text/plain (10 lines, honours tailLines and limitBytes);
the pod "multi" wants ?container=, and a request that does not accept text/plain gets 406
(a stricter server than k3s, which answers 200; this keeps the Accept header of the client honest).
PATCH: Content-Type application/merge-patch+json answers 200; 404 for "gone*"; 409 (Conflict) when the body holds
"resourceVersion":"old"; 422 (Invalid) for "bad*". application/apply-patch+yaml needs ?fieldManager= (else 400),
answers 201 for "new*", 409 (Conflict, a field owned by another manager) for "owned*" unless force=true, else 200.
Any other Content-Type gets 415. The Content-Type is kept in <argv[2]>.ct, the body in <argv[2]>.body.
A request without "Bearer good*" gets 401.
With "cutshort" as argv[3] every GET is answered with a status line that is cut short ("HTTP/1.1" and nothing after it), which
std/httpclient reads with an index that does not exist.
The last request line ("METHOD path?query") is kept in the file <argv[2]>.req.

Words after argv[2], any number of them:
  close        as above
  cutshort     as above
  shortbody    every GET is answered with Content-Length 100 and 10 bytes, then the connection is closed
               (over TLS without a TLS close): the answer is cut short in the body
  tls=CERT,KEY speak TLS with this certificate (chain) and key
  tls13        with tls=: TLS 1.3 only
  tls12        with tls=: TLS 1.2 only
               With tls=, each request appends "<version> <reused>" to <argv[2]>.tls: the TLS version
               of the connection and whether its session was resumed ("TLSv1.3 False").
  chunked      every JSON answer is sent with Transfer-Encoding: chunked, in pieces of 7 bytes
  bindv6       listen on ::1 instead of 127.0.0.1
  clientca=PATH  with tls=: clients must show a certificate that this CA signed (mutual TLS). A request that
               has one is authorized by it, with or without a token; its CN is appended to <argv[2]>.cn.
"""
import json
import socket
import ssl
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

PODS = ["p1", "p2", "p3", "p4", "p5"]
tokens_file = sys.argv[2]
words = sys.argv[3:]
closing = "close" in words
cutshort = "cutshort" in words
shortbody = "shortbody" in words
chunked = "chunked" in words
tls = next((w[4:].split(",") for w in words if w.startswith("tls=")), None)
clientca = next((w[9:] for w in words if w.startswith("clientca=")), None)


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.0" if closing else "HTTP/1.1"

    def log_message(self, *args):
        pass

    def reply(self, code, obj):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        if chunked:
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            for i in range(0, len(body), 7):
                piece = body[i:i + 7]
                self.wfile.write(b"%x;ext=1\r\n%s\r\n" % (len(piece), piece))
            self.wfile.write(b"0\r\nX-Trailer: t\r\n\r\n")
            return
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def authorized(self):
        with open(tokens_file + ".req", "w") as f:
            f.write(self.command + " " + self.path + "\n")
        if tls:
            with open(tokens_file + ".tls", "a") as f:
                f.write("%s %s\n" % (self.connection.version(), self.connection.session_reused))
        auth = self.headers.get("Authorization", "")
        with open(tokens_file, "a") as f:
            f.write(auth + "\n")
        if clientca:
            cn = ""
            for rdn in self.connection.getpeercert().get("subject", ()):
                for k, v in rdn:
                    if k == "commonName":
                        cn = v
            with open(tokens_file + ".cn", "a") as f:
                f.write(cn + "\n")
            if cn:
                return True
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
        elif u.path.startswith("/api/v1/namespaces/ns/pods/") and u.path.endswith("/log"):
            accept = self.headers.get("Accept", "")
            if "text/plain" not in accept and "*/*" not in accept:
                return self.reply(406, {"kind": "Status", "reason": "NotAcceptable", "message": "only JSON accepted"})
            name = u.path.split("/")[-2]
            if name not in PODS + ["multi"]:
                return self.reply(404, {"kind": "Status", "reason": "NotFound", "message": "pod not found"})
            if name == "multi" and "container" not in q:
                return self.reply(400, {"kind": "Status", "reason": "BadRequest",
                                        "message": "a container name must be specified for pod multi, choose one of: [a b]"})
            lines = ["line %d" % i for i in range(1, 11)]
            if "tailLines" in q:
                n = int(q["tailLines"][0])
                lines = lines[len(lines) - n:] if n < len(lines) else lines
                if n == 0:
                    lines = []
            body = ("\n".join(lines) + ("\n" if lines else "")).encode()
            if "limitBytes" in q:
                body = body[: int(q["limitBytes"][0])]
            self.send_response(200)
            self.send_header("Content-Type", "text/plain")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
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
            self.reply(409, {"kind": "Status", "reason": "AlreadyExists", "message": "already exists"})
        else:
            self.reply(201, {})

    def do_PUT(self):
        if not self.authorized():
            return
        n = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(n).decode()
        name = self.path.split("?")[0].rsplit("/", 1)[1]
        if name.startswith("gone"):
            self.reply(404, {"kind": "Status", "reason": "NotFound", "message": "not found"})
        elif '"resourceVersion":"old"' in body:
            self.reply(409, {"kind": "Status", "reason": "Conflict",
                             "message": "the object has been modified; please apply your changes to the latest version"})
        else:
            self.reply(200, {})

    def do_PATCH(self):
        if not self.authorized():
            return
        n = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(n).decode()
        ctype = self.headers.get("Content-Type", "")
        with open(tokens_file + ".ct", "w") as f:
            f.write(ctype + "\n")
        with open(tokens_file + ".body", "w") as f:
            f.write(body)
        u = urlsplit(self.path)
        q = parse_qs(u.query)
        name = u.path.rsplit("/", 1)[1]
        if ctype == "application/merge-patch+json":
            if name.startswith("gone"):
                self.reply(404, {"kind": "Status", "reason": "NotFound", "message": "not found"})
            elif '"resourceVersion":"old"' in body:
                self.reply(409, {"kind": "Status", "reason": "Conflict",
                                 "message": "the object has been modified; please apply your changes to the latest version"})
            elif name.startswith("bad"):
                self.reply(422, {"kind": "Status", "reason": "Invalid", "message": "the patch is invalid"})
            else:
                self.reply(200, {})
        elif ctype == "application/apply-patch+yaml":
            if "fieldManager" not in q:
                self.reply(400, {"kind": "Status", "reason": "BadRequest",
                                 "message": "PatchOptions.meta.k8s.io \"\" is invalid: fieldManager: Required value: is required for apply patch"})
            elif name.startswith("owned") and q.get("force") != ["true"]:
                self.reply(409, {"kind": "Status", "reason": "Conflict",
                                 "message": "Apply failed with 1 conflict: conflict with \"kubectl\": .data.a"})
            elif name.startswith("new"):
                self.reply(201, {})
            else:
                self.reply(200, {})
        else:
            self.reply(415, {"kind": "Status", "reason": "UnsupportedMediaType", "message": "unsupported media type " + ctype})

    def do_DELETE(self):
        if not self.authorized():
            return
        if self.path.split("?")[0].rsplit("/", 1)[1].startswith("gone"):
            self.reply(404, {"kind": "Status", "reason": "NotFound", "message": "not found"})
        else:
            self.reply(200, {})


if cutshort:
    def cut(self):
        self.wfile.write(b"HTTP/1.1\r\n\r\n")
        self.close_connection = True
    Handler.do_GET = cut

if shortbody:
    def short(self):
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", "100")
        self.end_headers()
        self.wfile.write(b'{"items":[')
        self.wfile.flush()
        # SSLSocket.shutdown closes the socket without a TLS close_notify (unwrap would send one)
        self.connection.shutdown(socket.SHUT_RDWR)
        self.close_connection = True
    Handler.do_GET = short


class Server(ThreadingHTTPServer):
    address_family = socket.AF_INET6 if "bindv6" in words else socket.AF_INET


srv = Server(("::1" if "bindv6" in words else "127.0.0.1", 0), Handler)
if tls:
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(tls[0], tls[1])
    if clientca:
        ctx.verify_mode = ssl.CERT_REQUIRED
        ctx.load_verify_locations(clientca)
    if "tls13" in words:
        ctx.minimum_version = ssl.TLSVersion.TLSv1_3
    if "tls12" in words:
        ctx.maximum_version = ssl.TLSVersion.TLSv1_2
    srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
with open(sys.argv[1] + ".tmp", "w") as f:
    f.write(str(srv.server_address[1]))
import os
os.rename(sys.argv[1] + ".tmp", sys.argv[1])
srv.serve_forever()
