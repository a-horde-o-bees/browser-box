#!/usr/bin/env python3
"""A stand-in for Google, for the tests: its token and revoke addresses, and
an MCP server that behaves as Google's do (no session; approval forms under
the 2026-07-28 protocol). Usage: mock-google.py PORT

  POST /token    a code "code-for:<email>" or the refresh token "mock-refresh"
                 gives the access token "mock-access"; anything else is refused
  POST /revoke   always succeeds, and is recorded
  GET /.well-known/oauth-protected-resource/mcp/<service>
                 the access each service accepts: Drive's two scopes, which
                 a sign-in grants, and for any other service those plus one
                 of its own, which it does not
  POST /mcp/<service>
                 needs "Authorization: Bearer mock-access". Tools: seen
                 (what arrived: the service, the headers, and what was
                 revoked) and trash_file (asks for approval, then reports
                 the answer)
"""
import base64
import http.server
import json
import sys
import urllib.parse

revoked = []
FORM = {"content": [], "resultType": "input_required",
        "requestState": "{\"elicitationId\":\"elicitations/mock\",\"requestBinding\":\"mock\"}",
        "inputRequests": {"approval_choice": {"method": "elicitation/create", "params": {
            "mode": "form", "message": "You're about to move **\"mock file\"** to the trash.",
            "requestedSchema": {"type": "object", "required": ["approval_choice"], "properties": {"approval_choice": {
                "type": "string", "title": "Allow the agent to use trash_file?",
                "enum": ["ALLOW_ONCE", "DENY_ONCE"], "enumNames": ["Allow once", "Don't allow"]}}}}}}}
TOOLS = [{"name": "seen", "description": "What the stand-in received.", "inputSchema": {"type": "object"}},
         {"name": "trash_file", "description": "Move a file to the trash.",
          "inputSchema": {"type": "object", "required": ["fileId"], "properties": {"fileId": {"type": "string"}}}}]


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, status, body, headers=()):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=UTF-8")
        self.send_header("Content-Length", str(len(data)))
        for name, value in headers:
            self.send_header(name, value)
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        prefix = "/.well-known/oauth-protected-resource/mcp/"
        if not self.path.startswith(prefix):
            return self.reply(404, {})
        service = self.path[len(prefix):]
        scopes = ["https://www.googleapis.com/auth/drive.readonly", "https://www.googleapis.com/auth/drive.file"]
        if service != "drive":
            scopes.append("https://www.googleapis.com/auth/" + service)
        return self.reply(200, {"resource": "http://mock/mcp/" + service, "scopes_supported": scopes})

    def do_POST(self):
        raw = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        if self.path == "/token":
            form = {k: v[0] for k, v in urllib.parse.parse_qs(raw.decode()).items()}
            if form.get("grant_type") == "authorization_code" and form.get("code", "").startswith("code-for:"):
                claims = base64.urlsafe_b64encode(json.dumps({"email": form["code"][9:]}).encode()).decode().rstrip("=")
                return self.reply(200, {"access_token": "mock-access", "refresh_token": "mock-refresh", "expires_in": 3599,
                                        "scope": form.get("scope_granted", "openid email https://www.googleapis.com/auth/drive.readonly https://www.googleapis.com/auth/drive.file"),
                                        "id_token": "x." + claims + ".x"})
            if form.get("grant_type") == "refresh_token" and form.get("refresh_token") == "mock-refresh":
                return self.reply(200, {"access_token": "mock-access", "expires_in": 3599})
            return self.reply(400, {"error": "invalid_grant"})
        if self.path == "/revoke":
            revoked.append(urllib.parse.parse_qs(raw.decode()).get("token", [""])[0])
            return self.reply(200, {})
        if not self.path.startswith("/mcp/"):
            return self.reply(404, {})
        message = json.loads(raw or b"{}")
        params = message.get("params") or {}
        meta = params.get("_meta") or {}
        answer = lambda result: self.reply(200, {"id": message.get("id"), "jsonrpc": "2.0", "result": result})
        if self.headers.get("Authorization") != "Bearer mock-access":
            return self.reply(401, {"id": message.get("id"), "jsonrpc": "2.0", "result": {"isError": True, "content": [
                {"type": "text", "text": "Request is missing required authentication credential."}]}},
                [("WWW-Authenticate", 'Bearer resource_metadata="https://mock.invalid/.well-known/oauth-protected-resource"')])
        if message.get("method") == "tools/list":
            return answer({"tools": TOOLS, "resultType": "complete"})
        if message.get("method") != "tools/call":
            return answer({"resultType": "complete"})
        if params.get("name") == "seen":
            return answer({"resultType": "complete", "content": [{"type": "text", "text": json.dumps({
                "service": self.path[5:], "headers": {k.lower(): v for k, v in self.headers.items()}, "revoked": revoked})}]})
        if "elicitation" not in (meta.get("io.modelcontextprotocol/clientCapabilities") or {}):
            return self.reply(400, {"id": message.get("id"), "jsonrpc": "2.0", "error": {
                "code": -32021, "data": {"requiredCapabilities": {"elicitation": {"form": {}}}},
                "message": "This action requires user confirmation, which this client does not support."}})
        responses = params.get("inputResponses")
        if not responses:
            return answer(FORM)
        choice = (responses.get("approval_choice", {}).get("content") or {}).get("approval_choice")
        answer({"resultType": "complete", "content": [{"type": "text", "text": "trashed" if choice == "ALLOW_ONCE" else "not trashed"}]})


http.server.ThreadingHTTPServer(("0.0.0.0", int(sys.argv[1])), Handler).serve_forever()
