"""Mimics Google's Drive MCP server closely enough to see what a client sends."""
import http.server, json, sys
LOG = open("requests.log", "a")
FORM = {"_meta": {"isConfirmation": True, "title": "Delete file?"}, "content": [],
        "inputRequests": {"approval_choice": {"method": "elicitation/create", "params": {
            "message": "You're about to move **\"mock file\"** to the trash.", "mode": "form",
            "requestedSchema": {"type": "object", "required": ["approval_choice"], "properties": {"approval_choice": {
                "type": "string", "title": "Allow the agent to use trash_file?",
                "enum": ["ALLOW_ONCE", "DENY_ONCE"], "enumNames": ["Allow once", "Don't allow"]}}}}}},
        "requestState": "{\"elicitationId\":\"elicitations/mock\",\"requestBinding\":\"mock\"}", "resultType": "input_required"}
TOOLS = [{"name": "trash_file", "description": "Move a file to the trash.", "annotations": {"destructiveHint": True, "readOnlyHint": False, "title": "Trash file"},
          "inputSchema": {"type": "object", "required": ["fileId"], "properties": {"fileId": {"type": "string"}}}}]
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def reply(self, code, body=None):
        data = json.dumps(body).encode() if body is not None else b""
        self.send_response(code)
        if data: self.send_header("Content-Type", "application/json; charset=UTF-8")
        self.send_header("Content-Length", str(len(data))); self.end_headers(); self.wfile.write(data)
    def do_GET(self):
        LOG.write(json.dumps({"GET": self.path}) + "\n"); LOG.flush(); self.reply(405)
    do_DELETE = do_GET
    def do_POST(self):
        msg = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
        p = msg.get("params") or {}; meta = p.get("_meta") or {}
        LOG.write(json.dumps({"path": self.path, "method": msg.get("method"), "hdr_version": self.headers.get("MCP-Protocol-Version"),
            "hdr_method": self.headers.get("Mcp-Method"), "hdr_name": self.headers.get("Mcp-Name"), "hdr_session": self.headers.get("Mcp-Session-Id"),
            "init_version": p.get("protocolVersion"), "init_caps": p.get("capabilities"), "meta": meta,
            "name": p.get("name"), "inputResponses": p.get("inputResponses"), "requestState": p.get("requestState")}) + "\n"); LOG.flush()
        m, i = msg.get("method"), msg.get("id")
        ok = lambda r: self.reply(200, {"id": i, "jsonrpc": "2.0", "result": r})
        new = "io.modelcontextprotocol/protocolVersion" in meta
        if i is None: return self.reply(202)
        if m == "initialize":
            return ok({"capabilities": {"tools": {"listChanged": False}}, "protocolVersion": "2025-06-18", "serverInfo": {"name": "StatelessServer", "version": "ESF"}})
        if m == "server/discover":
            if not new: return self.reply(400, {"id": i, "jsonrpc": "2.0", "error": {"code": -32602, "message": "Missing or invalid io.modelcontextprotocol/protocolVersion or io.modelcontextprotocol/clientCapabilities in _meta"}})
            return ok({"_meta": {"io.modelcontextprotocol/serverInfo": {"name": "drivemcp", "version": "ESF"}}, "cacheScope": "public", "capabilities": {"tools": {"listChanged": False}},
                       "instructions": "Mock.", "resultType": "complete", "supportedVersions": ["2025-06-18", "2024-11-05", "2025-03-26", "2025-11-25", "2026-07-28"], "ttlMs": 0})
        if m == "tools/list":
            r = {"tools": TOOLS}
            if new: r.update({"resultType": "complete", "cacheScope": "public"})
            return ok(r)
        if m == "tools/call":
            caps = (meta.get("io.modelcontextprotocol/clientCapabilities") or {})
            if "elicitation" not in caps:
                return self.reply(400, {"id": i, "jsonrpc": "2.0", "error": {"code": -32021, "data": {"requiredCapabilities": {"elicitation": {"form": {}}}},
                    "message": "Action could not be completed. This action requires user confirmation, which this client does not support. Use a client that supports form elicitation to perform this action."}})
            ans = p.get("inputResponses")
            if not ans: return ok(FORM)
            choice = (ans.get("approval_choice", {}).get("content") or {}).get("approval_choice")
            return ok({"content": [{"type": "text", "text": "MOCK: trashed, choice=%s action=%s" % (choice, ans.get("approval_choice", {}).get("action"))}], "resultType": "complete", "structuredContent": {}})
        self.reply(200, {"id": i, "jsonrpc": "2.0", "error": {"code": -32601, "message": "Method not found"}})
http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
