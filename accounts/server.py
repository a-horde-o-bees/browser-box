#!/usr/bin/env python3
"""The browser box's accounts container: a pass-through to each signed-in
account's own MCP servers.

    serve                          forward /accounts/<provider>/<account>/<service>
                                   to that service's MCP server with the account's
                                   token, and finish sign-ins at /oauth/callback
    status                         one line per account in BOX_ACCOUNTS (also
                                   served as JSON at GET /status, to the box)
    client-set PROVIDER ACCOUNT    install an OAuth client for the account; reads
                                   the client ID and the secret, one line each
    sign-out PROVIDER ACCOUNT      revoke the sign-in at the provider and forget it,
                                   keeping the client
    auth-url PROVIDER ACCOUNT      print the provider's approval link
    remove PROVIDER ACCOUNT        revoke the sign-in at the provider and delete it

A request's body is never read for its content, changed, or kept: the box's
login is dropped, the account's token is added, and the provider's reply goes
back as it came. One exception: when the provider refuses the token, the
caller gets a plain message for the box's owner in place of the provider's
sign-in challenge.

/data is the <name>-accounts volume: the OAuth clients, and one refresh token
per account. Access tokens are kept in memory only. Standard library only.
"""
import base64
import hashlib
import http.client
import http.server
import json
import os
import re
import secrets
import select
import socket
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

DATA = os.environ.get("BOX_ACCOUNTS_DATA", "/data")
PORT = 8701
REDIRECT = "http://127.0.0.1:%d/oauth/callback" % PORT
# For the tests only: every provider address is replaced by this stand-in.
TEST_UPSTREAM = os.environ.get("BOX_ACCOUNTS_TEST_UPSTREAM", "").rstrip("/")
MAX_BODY = 64 * 1024 * 1024
PENDING_SECONDS = 600

# Per provider: how to sign in, and where each service's MCP server is.
# Which access each server needs is read from the server itself, when the
# owner approves (see scopes_for). Another provider is another entry here
# plus, if it does not sign in the way Google does, its own sign-in code.
PROVIDERS = {
    "google": {
        "auth": "https://accounts.google.com/o/oauth2/v2/auth",
        "token": "https://oauth2.googleapis.com/token",
        "revoke": "https://oauth2.googleapis.com/revoke",
        "identity": ["openid", "email"],
        "client_id": r"^[0-9]+-[a-z0-9]+\.apps\.googleusercontent\.com$",
        # Google's generally available Workspace MCP servers, from "Google
        # Workspace MCP server tools".
        "services": {
            "drive": "https://drivemcp.googleapis.com/mcp/v1",
            "docs": "https://docsmcp.googleapis.com/mcp/v1",
            "sheets": "https://sheetsmcp.googleapis.com/mcp/v1",
            "slides": "https://slidesmcp.googleapis.com/mcp/v1",
            "gmail": "https://gmailmcp.googleapis.com/mcp/v1",
            "calendar": "https://calendarmcp.googleapis.com/mcp/v1",
            "tasks": "https://tasksmcp.googleapis.com/mcp/v1",
            "chat": "https://chatmcp.googleapis.com/mcp/v1",
            "people": "https://people.googleapis.com/mcp/v1",
        },
    },
}

# What goes on to the provider, and what comes back. Everything else, the
# box's login and Cloudflare's headers included, stays here.
REQUEST_HEADERS = ("content-type", "accept", "accept-language", "user-agent", "mcp-protocol-version",
                   "mcp-method", "mcp-name", "mcp-session-id", "last-event-id")
REQUEST_HEADER_PREFIX = "mcp-param-"  # the standard: a proxy forwards every one of these
REPLY_HEADERS = ("content-type", "content-length", "cache-control", "retry-after", "mcp-session-id")


class Refused(Exception):
    """The account cannot be used until the owner does something."""


def log(text):
    print("[accounts] " + text, file=sys.stderr, flush=True)


# --- the accounts and what is stored for them --------------------------------

def configured():
    """BOX_ACCOUNTS as {(provider, account): [service, ...]}.

    Entries are provider/account/service+service, separated by commas; an
    account whose services are not chosen yet has "-" for them.
    """
    found = {}
    for entry in os.environ.get("BOX_ACCOUNTS", "").split(","):
        parts = entry.strip().split("/")
        if len(parts) != 3 or parts[0] not in PROVIDERS:
            if entry.strip():
                log('Skipping "%s" in BOX_ACCOUNTS: not provider/account/services.' % entry.strip())
            continue
        services = [s for s in parts[2].split("+") if s in PROVIDERS[parts[0]]["services"]]
        if services or parts[2] in ("", "-"):
            found[(parts[0], parts[1].lower())] = services
    return found


def safe(name):
    if not re.match(r"^[A-Za-z0-9@._+-]+$", name) or name.startswith("."):
        raise SystemExit('"%s" has characters an account or client name cannot have.' % name)
    return name


def account_file(provider, account):
    return os.path.join(DATA, safe(provider), safe(account) + ".json")


def client_file(client_id):
    return os.path.join(DATA, "clients", safe(client_id) + ".json")


def read_json(path):
    try:
        with open(path) as handle:
            return json.load(handle)
    except (OSError, ValueError):
        return {}


def write_json(path, value):
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    temporary = path + ".new"
    with open(os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as handle:
        json.dump(value, handle)
    os.replace(temporary, path)


def address(provider, kind):
    if TEST_UPSTREAM:
        return TEST_UPSTREAM + "/" + kind
    return PROVIDERS[provider][kind]


def service_address(provider, service):
    if TEST_UPSTREAM:
        return TEST_UPSTREAM + "/mcp/" + service
    return PROVIDERS[provider]["services"][service]


def scopes_for(provider, services):
    """{service: [scope, ...]}: every access each service's MCP server
    accepts, as it says itself in its protected resource metadata (the MCP
    standard's way for a server to say how to sign in to it). The box asks
    for all of it and limits nothing."""
    wanted = {}
    for service in services:
        target = urllib.parse.urlparse(service_address(provider, service))
        url = "%s://%s/.well-known/oauth-protected-resource%s" % (target.scheme, target.netloc, target.path)
        try:
            with urllib.request.urlopen(url, timeout=30) as reply:
                wanted[service] = list(json.loads(reply.read())["scopes_supported"])
        except (OSError, ValueError, KeyError, TypeError) as e:
            raise SystemExit("Could not read which access the %s server needs, at %s: %s" % (service, url, e))
    return wanted


def unapproved(provider, account, services):
    """The services whose access the account's approval does not cover."""
    stored = read_json(account_file(provider, account))
    if not stored.get("refresh_token"):
        return list(services)
    requested = stored.get("requested")
    if requested is None:
        # Approved before the box read access from the servers: kept as is.
        return []
    granted = set(stored.get("scopes", []))
    return [s for s in services if s not in requested or not set(requested[s]) <= granted]


def post_form(url, fields):
    request = urllib.request.Request(url, data=urllib.parse.urlencode(fields).encode())
    try:
        with urllib.request.urlopen(request, timeout=30) as reply:
            return reply.status, json.loads(reply.read() or b"{}")
    except urllib.error.HTTPError as error:
        try:
            return error.code, json.loads(error.read() or b"{}")
        except ValueError:
            return error.code, {}


# --- tokens -------------------------------------------------------------------

tokens = {}  # (provider, account) -> (access token, good until)
token_locks = {}  # one per account, so a slow renewal holds up only its own account
token_locks_lock = threading.Lock()


class Busy(Exception):
    """The provider's token service is down or busy: nothing for the owner to do."""


def access_token(provider, account, fresh=False):
    key = (provider, account)
    with token_locks_lock:
        lock = token_locks.setdefault(key, threading.Lock())
    with lock:
        held = tokens.get(key)
        if held and not fresh and held[1] - time.time() > 120:
            return held[0]
        stored = read_json(account_file(provider, account))
        client = read_json(client_file(stored.get("client_id", "-")))
        if not stored.get("refresh_token") or not client:
            raise Refused("not approved yet")
        try:
            status, reply = post_form(address(provider, "token"), {
                "grant_type": "refresh_token", "refresh_token": stored["refresh_token"],
                "client_id": client["client_id"], "client_secret": client["client_secret"]})
        except (OSError, ValueError) as error:
            raise Busy("unreachable: %s" % error)
        if status == 429 or status >= 500:
            raise Busy("answered %s" % status)
        if status != 200 or "access_token" not in reply:
            tokens.pop(key, None)
            if reply.get("error") == "invalid_grant":
                raise Refused("its approval has ended or was withdrawn")
            raise Refused("the provider would not renew its sign-in (%s %s)" % (status, reply.get("error", "")))
        tokens[key] = (reply["access_token"], time.time() + int(reply.get("expires_in", 3600)))
        return reply["access_token"]


# --- the server ---------------------------------------------------------------

class Handler(http.server.BaseHTTPRequestHandler):
    server_version = "browser-box-accounts"
    accounts = {}

    def log_message(self, *args):
        pass

    def plain(self, status, text, content_type="text/plain; charset=utf-8"):
        body = text.encode()
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = urllib.parse.urlparse(self.path).path
        if path == "/oauth/callback":
            return self.finish_sign_in()
        if path == "/status":
            return self.send_states()
        self.forward()

    def send_states(self):
        """The accounts and whether each is approved, for the box's box_status
        tool. Like forwarding, only for requests the box itself marked."""
        if self.headers.get("X-Box-Front") != "1":
            return self.plain(403, "Only the box's front door is served here.\n")
        self.plain(200, json.dumps([{"provider": p, "account": a, "services": s, "state": st}
                                    for p, a, s, st, _ in states()]), "application/json")

    def do_POST(self):
        self.forward()

    def do_DELETE(self):
        self.forward()

    def refuse(self, body, provider, account, why):
        """Tells the caller the owner must act, as an MCP error when the request was one."""
        message = ("The browser box cannot use the %s account %s: %s. Its owner approves it on the box's computer "
                   "with: ./box account auth %s %s" % (provider, account, why, provider, account))
        try:
            request_id = json.loads(body).get("id")
        except (ValueError, AttributeError):
            request_id = None
        if request_id is None:
            return self.plain(503, message + "\n")
        self.plain(200, json.dumps({"jsonrpc": "2.0", "id": request_id, "error": {"code": -32001, "message": message}}),
                   "application/json")

    def busy(self, body, provider, account):
        """Tells the caller to try again: the provider could not renew the sign-in just now."""
        message = ("The browser box could not renew the sign-in of the %s account %s just now: the provider's sign-in "
                   "service is unavailable. Nothing is wrong with the account's approval. Try again in a minute."
                   % (provider, account))
        try:
            request_id = json.loads(body).get("id")
        except (ValueError, AttributeError):
            request_id = None
        if request_id is None:
            body = (message + "\n").encode()
            self.send_response(503)
            self.send_header("Content-Type", "text/plain; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Retry-After", "60")
            self.end_headers()
            return self.wfile.write(body)
        self.plain(200, json.dumps({"jsonrpc": "2.0", "id": request_id, "error": {"code": -32002, "message": message}}),
                   "application/json")

    def watch_caller(self, upstream, done):
        """Closes the provider's connection as soon as the caller hangs up. On the
        2026-07-28 protocol, closing the stream is how a call is cancelled."""
        while not done.is_set():
            try:
                if not select.select([self.connection], [], [], 1)[0]:
                    continue
                if self.connection.recv(1, socket.MSG_PEEK):
                    return  # more from the caller, not a hang-up
                upstream.shutdown(socket.SHUT_RDWR)
            except (OSError, ValueError, AttributeError):
                pass
            return

    def forward(self):
        started = time.time()
        # Only the front door sets this header, and a web page in the box's
        # browser cannot: without it nothing is forwarded.
        if self.headers.get("X-Box-Front") != "1":
            return self.plain(403, "Only the box's front door is served here.\n")
        parts = urllib.parse.urlparse(self.path).path.strip("/").split("/")
        if len(parts) != 4 or parts[0] != "accounts":
            return self.plain(404, "No such address. Account servers are at /accounts/<provider>/<account>/<service>.\n")
        provider, account, service = parts[1], urllib.parse.unquote(parts[2]).lower(), parts[3]
        if service not in self.accounts.get((provider, account), []):
            return self.plain(404, "This box has no %s server for the %s account %s. If .mcp.json lists this address, "
                                   "remove that entry; the box_status tool lists the servers the box has.\n" % (service, provider, account))
        label = "%s/%s/%s" % (provider, account, service)
        length = int(self.headers.get("Content-Length") or 0)
        if length > MAX_BODY:
            return self.plain(413, "Request too large.\n")
        body = self.rfile.read(length) if length else b""
        if unapproved(provider, account, [service]):
            return self.refuse(body, provider, account, "not approved yet for " + service)

        upstream = service_address(provider, service)
        target = urllib.parse.urlparse(upstream)
        headers = {k: v for k, v in self.headers.items() if k.lower() in REQUEST_HEADERS or k.lower().startswith(REQUEST_HEADER_PREFIX)}
        reply = None
        try:
            for attempt in (1, 2):
                headers["Authorization"] = "Bearer " + access_token(provider, account, fresh=attempt == 2)
                connection = (http.client.HTTPSConnection if target.scheme == "https" else http.client.HTTPConnection)(
                    target.netloc, timeout=300)
                connection.request(self.command, target.path, body=body or None, headers=headers)
                upstream = connection.sock  # kept: the connection lets go of it when the reply will end by closing
                reply = connection.getresponse()
                if reply.status != 401:
                    break
                reply.read()
                connection.close()
            if reply.status == 401:
                tokens.pop((provider, account), None)
                raise Refused("the provider refused its sign-in")
        except Busy as busy:
            log("%s %s token service %s" % (label, self.headers.get("Mcp-Method", self.command), busy))
            return self.busy(body, provider, account)
        except Refused as refused:
            log("%s %s refused: %s" % (label, self.headers.get("Mcp-Method", self.command), refused))
            return self.refuse(body, provider, account, str(refused))
        except (OSError, http.client.HTTPException) as error:
            log("%s unreachable: %s" % (label, error))
            return self.plain(502, "The box could not reach the %s server: %s\n" % (service, error))

        self.send_response(reply.status)
        for name, value in reply.getheaders():
            if name.lower() in REPLY_HEADERS:
                self.send_header(name, value)
        self.end_headers()
        done = threading.Event()
        threading.Thread(target=self.watch_caller, args=(upstream, done), daemon=True).start()
        try:
            while True:
                chunk = reply.read1(65536)
                if not chunk:
                    break
                self.wfile.write(chunk)
                self.wfile.flush()
        except (OSError, http.client.HTTPException):
            pass
        finally:
            done.set()
            connection.close()
        # One line per request: who, which call, the outcome, how long. No content.
        log("%s %s %s -> %s in %d ms" % (label, self.headers.get("Mcp-Method", self.command),
                                         self.headers.get("Mcp-Name", ""), reply.status, (time.time() - started) * 1000))

    def finish_sign_in(self):
        query = {k: v[0] for k, v in urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query).items()}
        state = query.get("state", "")
        path = os.path.join(DATA, "pending", state + ".json") if re.match(r"^[A-Za-z0-9_-]{20,}$", state) else ""
        pending = read_json(path) if path else {}
        if path:
            try:
                os.remove(path)
            except OSError:
                pass
        if not pending or time.time() - pending.get("made", 0) > PENDING_SECONDS:
            return self.plain(400, "This approval link is not one the box is waiting for, or it is over ten minutes old. "
                                   "Run ./box account auth again.\n")
        provider, account = pending["provider"], pending["account"]
        if "code" not in query:
            return self.plain(400, "Nothing was approved for %s (%s). To try again, run ./box account auth %s %s\n"
                              % (account, query.get("error", "no code"), provider, account))
        client = read_json(client_file(pending["client_id"]))
        status, reply = post_form(address(provider, "token"), {
            "grant_type": "authorization_code", "code": query["code"], "redirect_uri": REDIRECT,
            "client_id": client.get("client_id", ""), "client_secret": client.get("client_secret", ""),
            "code_verifier": pending["verifier"]})
        if status != 200 or not reply.get("refresh_token"):
            log("%s/%s sign-in failed: %s %s" % (provider, account, status, reply.get("error", "no refresh token")))
            return self.plain(502, "The provider did not complete the approval (%s). Run ./box account auth %s %s again.\n"
                              % (reply.get("error", status), provider, account))
        # The approval must be for the account it was asked for. The id token
        # came straight from the provider, so its claims are read as they are.
        try:
            claims = json.loads(base64.urlsafe_b64decode(reply["id_token"].split(".")[1] + "=="))
            approved_as = claims.get("email", "").lower()
        except (KeyError, IndexError, ValueError):
            approved_as = ""
        if approved_as != account:
            post_form(address(provider, "revoke"), {"token": reply["refresh_token"]})
            return self.plain(400, "That approval was given as %s, not %s, so it was not kept. Run ./box account auth %s %s "
                                   "again and choose %s.\n" % (approved_as or "another account", account, provider, account, account))
        write_json(account_file(provider, account), {
            "client_id": pending["client_id"], "refresh_token": reply["refresh_token"],
            "requested": pending.get("requested", {}), "scopes": reply.get("scope", "").split(),
            "approved": int(time.time())})
        tokens.pop((provider, account), None)
        log("%s/%s approved" % (provider, account))
        self.plain(200, "Approved: the box can now act as %s. You can close this tab.\n" % account)


def serve():
    Handler.accounts = configured()
    if not Handler.accounts:
        log("BOX_ACCOUNTS names no accounts; nothing to forward. Add one with ./box account add.")
    for (provider, account), services in sorted(Handler.accounts.items()):
        log("%s account %s: %s" % (provider, account, ", ".join(services)))
    http.server.ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()


# --- commands, run by ./box ---------------------------------------------------

def known(provider, account):
    if provider not in PROVIDERS:
        raise SystemExit('No provider "%s". Providers: %s' % (provider, ", ".join(PROVIDERS)))
    return provider, safe(account.lower())


def client_set(provider, account):
    provider, account = known(provider, account)
    client_id = sys.stdin.readline().strip()
    secret = sys.stdin.readline().strip()
    if not re.match(PROVIDERS[provider]["client_id"], client_id):
        raise SystemExit("That client ID does not look like one of %s's. Nothing was changed." % provider.capitalize())
    if not re.match(r"^[A-Za-z0-9_-]{10,}$", secret):
        raise SystemExit("That client secret does not look right. Nothing was changed.")
    write_json(client_file(client_id), {"client_id": client_id, "client_secret": secret})
    client_use(provider, account, client_id)


def client_use(provider, account, client_id):
    provider, account = known(provider, account)
    if not read_json(client_file(client_id)):
        raise SystemExit("No installed client %s." % client_id)
    stored = read_json(account_file(provider, account))
    if stored.get("client_id") != client_id:
        # A sign-in belongs to the client that made it.
        stored = {"client_id": client_id}
    write_json(account_file(provider, account), stored)
    print(client_id)


def auth_url(provider, account):
    provider, account = known(provider, account)
    services = configured().get((provider, account))
    if services is None:
        raise SystemExit("%s is not one of this box's %s accounts." % (account, provider))
    if not services:
        raise SystemExit("No services chosen for %s yet." % account)
    stored = read_json(account_file(provider, account))
    if not read_json(client_file(stored.get("client_id", "-"))):
        raise SystemExit("No OAuth client for %s yet." % account)
    requested = scopes_for(provider, services)
    scopes = list(PROVIDERS[provider]["identity"])
    for service in services:
        scopes += [scope for scope in requested[service] if scope not in scopes]
    verifier = secrets.token_urlsafe(64)
    state = secrets.token_urlsafe(32)
    folder = os.path.join(DATA, "pending")
    os.makedirs(folder, mode=0o700, exist_ok=True)
    for name in os.listdir(folder):
        if time.time() - os.path.getmtime(os.path.join(folder, name)) > PENDING_SECONDS:
            os.remove(os.path.join(folder, name))
    write_json(os.path.join(folder, state + ".json"), {
        "provider": provider, "account": account, "client_id": stored["client_id"],
        "requested": requested, "verifier": verifier, "made": int(time.time())})
    challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()
    print(PROVIDERS[provider]["auth"] + "?" + urllib.parse.urlencode({
        "client_id": stored["client_id"], "redirect_uri": REDIRECT, "response_type": "code",
        "scope": " ".join(scopes), "state": state, "code_challenge": challenge,
        "code_challenge_method": "S256", "access_type": "offline", "prompt": "consent", "login_hint": account}))


def states():
    """Each configured account: provider, account, services, state, client ID."""
    rows = []
    for (provider, account), services in sorted(configured().items()):
        stored = read_json(account_file(provider, account))
        if not read_json(client_file(stored.get("client_id", "-"))):
            state = "no-client"
        elif not services:
            state = "no-services"
        elif not stored.get("refresh_token"):
            state = "not-approved"
        elif unapproved(provider, account, services):
            state = "approve-again"
        else:
            state = "approved"
        rows.append((provider, account, services, state, stored.get("client_id", "-")))
    return rows


def status():
    for provider, account, services, state, client_id in states():
        print(provider, account, "+".join(services) or "-", state, client_id)


def end_sign_in(provider, account, stored):
    """Revokes the account's sign-in at the provider, if it has one, and says so."""
    if stored.get("refresh_token"):
        code, _ = post_form(address(provider, "revoke"), {"token": stored["refresh_token"]})
        print("revoked" if code == 200 else "not-revoked")
    else:
        print("no-sign-in")


def sign_out(provider, account):
    """Ends the account's sign-in, at the provider and here, and keeps its client:
    done before each new approval, so access to services no longer chosen ends."""
    provider, account = known(provider, account)
    stored = read_json(account_file(provider, account))
    end_sign_in(provider, account, stored)
    if stored.get("client_id"):
        write_json(account_file(provider, account), {"client_id": stored["client_id"]})


def remove(provider, account):
    provider, account = known(provider, account)
    stored = read_json(account_file(provider, account))
    end_sign_in(provider, account, stored)
    try:
        os.remove(account_file(provider, account))
    except OSError:
        pass
    # A client no account uses any more goes too.
    client_id = stored.get("client_id")
    in_use = False
    for folder in PROVIDERS:
        try:
            names = os.listdir(os.path.join(DATA, folder))
        except OSError:
            names = []
        in_use = in_use or any(read_json(os.path.join(DATA, folder, n)).get("client_id") == client_id for n in names)
    if client_id and not in_use:
        try:
            os.remove(client_file(client_id))
            print("client-removed " + client_id)
        except OSError:
            pass


COMMANDS = {"serve": serve, "status": status, "client-set": client_set,
            "sign-out": sign_out, "auth-url": auth_url, "remove": remove}

if __name__ == "__main__":
    command = COMMANDS.get(sys.argv[1] if len(sys.argv) > 1 else "serve")
    if not command:
        raise SystemExit(__doc__)
    wanted = command.__code__.co_argcount
    if len(sys.argv) - 2 != wanted:
        raise SystemExit(__doc__)
    command(*sys.argv[2:])
