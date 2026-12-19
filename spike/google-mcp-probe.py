#!/usr/bin/env python3
"""Throwaway test: can a box pass calls through to Google's Drive MCP server?

Signs one Google account in with your own OAuth client, then calls
https://drivemcp.googleapis.com the way the box would. It answers:

  1. Does the server accept a call made with the account's token?
  2. Does it serve this kind of account (personal Gmail or Workspace)?
  3. What does an approval request look like, and does answering it work
     (trashing the probe file)?
  4. Which limit headers come back?

The token and client secret stay in this process's memory. Nothing is
written but the report, which holds no token, secret, email address, or
file name from your Drive. The test creates one file named
"browser-box probe (safe to delete)" and trashes it, answering Google's
approval form with "allow once".

Usage:  python3 google-mcp-probe.py /path/to/client_secret.json
Needs only Python 3.8 or later. Delete the report and this file afterwards.
"""
import base64
import hashlib
import http.server
import json
import re
import secrets
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

SCOPES = "https://www.googleapis.com/auth/drive.readonly https://www.googleapis.com/auth/drive.file"
BASE = "https://drivemcp.googleapis.com/mcp/"
REPORT = "google-mcp-probe-report.txt"
VERSION = "2026-07-28"
# Google's servers keep no session, so every request says what the client can do.
META = {"io.modelcontextprotocol/protocolVersion": VERSION,
        "io.modelcontextprotocol/clientInfo": {"name": "browser-box-probe", "version": "0"},
        "io.modelcontextprotocol/clientCapabilities": {"elicitation": {"form": {}}}}
PROBE_TITLE = "browser-box probe (safe to delete)"
lines = []


def say(text=""):
    print(text)
    lines.append(text)


def shape(value, depth=0):
    """The structure of a value with its text removed, so nothing private is reported."""
    if isinstance(value, dict):
        if depth > 5:
            return "{...}"
        return {k: shape(v, depth + 1) for k, v in value.items()}
    if isinstance(value, list):
        return ["%d items" % len(value)] + ([shape(value[0], depth + 1)] if value else [])
    if isinstance(value, str):
        return "<text, %d chars>" % len(value)
    return value


def sign_in(client):
    verifier = secrets.token_urlsafe(64)
    challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()
    state = secrets.token_urlsafe(16)
    got = {}

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            query = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)
            if query.get("state", [""])[0] == state:
                got.update({k: v[0] for k, v in query.items()})
            self.send_response(200)
            self.send_header("Content-Type", "text/plain; charset=utf-8")
            self.end_headers()
            self.wfile.write(b"Done. Close this tab and go back to the terminal.")

        def log_message(self, *args):
            pass

    server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
    redirect = "http://127.0.0.1:%d/" % server.server_port
    url = client["auth_uri"] + "?" + urllib.parse.urlencode({
        "client_id": client["client_id"], "redirect_uri": redirect, "response_type": "code",
        "scope": SCOPES, "state": state, "code_challenge": challenge,
        "code_challenge_method": "S256", "access_type": "offline", "prompt": "consent",
    })
    print("\nOpen this link in a browser on this computer, choose the test account, and allow:\n\n" + url + "\n")
    print("Waiting up to 5 minutes...")
    server.timeout = 5
    deadline = time.time() + 300
    while not got and time.time() < deadline:
        server.handle_request()
    server.server_close()
    if "code" not in got:
        sys.exit("No approval came back: " + got.get("error", "timed out"))
    body = urllib.parse.urlencode({
        "code": got["code"], "client_id": client["client_id"], "client_secret": client.get("client_secret", ""),
        "redirect_uri": redirect, "grant_type": "authorization_code", "code_verifier": verifier,
    }).encode()
    with urllib.request.urlopen(urllib.request.Request(client["token_uri"], data=body), timeout=30) as response:
        token = json.load(response)
    say("Sign-in: ok. Refresh token issued: %s. Token lifetime: %s s. Scopes granted: %s" % (
        "yes" if token.get("refresh_token") else "no", token.get("expires_in"),
        " ".join(s.rsplit("/", 1)[-1] for s in token.get("scope", "").split())))
    return token["access_token"]


def call(endpoint, token, message, note):
    headers = {"Content-Type": "application/json", "Accept": "application/json, text/event-stream",
               "MCP-Protocol-Version": VERSION}
    # The 2026-07-28 protocol repeats the method and tool name as headers.
    headers["Mcp-Method"] = message["method"]
    if message.get("params", {}).get("name"):
        headers["Mcp-Name"] = message["params"]["name"]
    if token:
        headers["Authorization"] = "Bearer " + token
    request = urllib.request.Request(BASE + endpoint, data=json.dumps(message).encode(), headers=headers)
    try:
        response = urllib.request.urlopen(request, timeout=60)
    except urllib.error.HTTPError as error:
        response = error
    raw = response.read().decode("utf-8", "replace")
    kept = {k.lower(): v for k, v in response.headers.items()
            if re.search(r"content-type|mcp|retry|rate|quota|www-authenticate", k, re.I)}
    say("\n--- %s  [%s on %s]" % (note, message.get("method"), endpoint))
    say("HTTP %s  headers: %s" % (response.status, json.dumps(kept)))
    parsed = []
    for chunk in re.findall(r"^\s*(?:data:\s*)?(\{.*\})\s*$", raw, re.M) or [raw]:
        try:
            parsed.append(json.loads(chunk))
        except ValueError:
            say("unparsed body, %d chars" % len(chunk))
    return parsed


def tool(endpoint, token, name, arguments, note, show_text=False, extra=None):
    params = {"name": name, "arguments": arguments, "_meta": META}
    params.update(extra or {})
    replies = call(endpoint, token, {"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": params}, note)
    for reply in replies:
        # Approval requests and errors are reported whole: they carry Google's
        # wording and no Drive content. Everything else is reported as a shape.
        result = reply.get("result", {})
        whole = show_text or "error" in reply or result.get("isError") or result.get("resultType") == "input_required"
        text = json.dumps(reply if whole else shape(reply), indent=1)[:6000]
        say(re.sub(r"[\w.+-]+@[\w-]+\.[\w.-]+", "<email>", text))
    return replies


def trash(endpoint, token, file_id):
    """Ask to trash the probe file, and answer Google's approval form with "allow once"."""
    replies = tool(endpoint, token, "trash_file", {"fileId": file_id},
                   "3. A write that should ask for approval: trash the probe file", show_text=True)
    result = replies[0].get("result", {}) if replies else {}
    if result.get("resultType") != "input_required":
        return
    answers = {key: {"action": "accept", "content": {key: "ALLOW_ONCE"}} for key in result.get("inputRequests", {})}
    tool(endpoint, token, "trash_file", {"fileId": file_id}, "The same call again, with the approval answered: allow once",
         show_text=True, extra={"requestState": result.get("requestState"), "inputResponses": answers})


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    with open(sys.argv[1]) as handle:
        loaded = json.load(handle)
    client = loaded.get("installed") or loaded.get("web") or loaded
    say("Client type: %s" % ("desktop" if "installed" in loaded else "web" if "web" in loaded else "unknown"))
    kind = input("Is the test account a personal Gmail account or a Workspace account? [gmail/workspace] ").strip()
    say("Account kind (as typed): " + kind)
    token = sign_in(client)

    for reply in call("v1", token, {"jsonrpc": "2.0", "id": 1, "method": "server/discover", "params": {"_meta": META}}, "discovery"):
        say(json.dumps(reply)[:1500])

    tool("v1", token, "list_recent_files", {"pageSize": 3}, "1+2. A read with the account's token")
    tool("v1self", token, "list_recent_files", {"pageSize": 3}, "The same read on the no-approval address")

    created = tool("v1", token, "create_file", {"title": PROBE_TITLE, "textContent": "probe",
                                                "contentMimeType": "text/plain"}, "A write: create the probe file", show_text=True)
    # The replies name only the probe file; email addresses in them are removed.
    found = re.search(r'"id"\s*:\s*"([^"]+)"', json.dumps([r.get("result", {}).get("structuredContent", {}) for r in created]))
    if not found:
        say("\nNo file id found in the reply, so the trash test is skipped.")
    else:
        trash("v1", token, found.group(1))

    with open(REPORT, "w") as handle:
        handle.write("\n".join(lines) + "\n")
    print("\nWrote %s. Read it over, then share it. It holds no token or secret." % REPORT)
    print('If "%s" is still in the test account\'s Drive, delete it there.' % PROBE_TITLE)


if __name__ == "__main__":
    main()
