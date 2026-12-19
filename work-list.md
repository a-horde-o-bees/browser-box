# Work list

Open work on Browser Box, ordered by how much each item could change the project's structure and dependencies. Items leave this file when they are done or dropped.

Last reorganized: 2026-12-19.

## 0. Goal

Finish this first, then check whether it can be built as intended (1a).

**Agreed 2026-12-19:**

> A box is the one place an agent goes to act as a chosen set of signed-in accounts. It holds those accounts' sign-ins at home, and gives the agent a browser signed in to them and, where a service has one, that service's own MCP server for each account. The agent names the box, and for an API the account; nothing is left to guess, and the agent never holds a sign-in.

**What it fixes, against Claude in Chrome:**

- With several Chrome profiles open, the extension cannot tell which one holds the accounts that matter. A box is exactly one set of accounts, reached at its own address.
- An agent cannot hold two connections to the same service for two accounts. The box routes to each account's MCP server by name.

**Decided:**

- The box is a gateway to accounts, not only a browser.
- It is a router for account MCP servers: calls pass through to the service's own server with that account's sign-in. The box adds no tools of its own to them.
- workspace-mcp is dropped.
- The repository is public, so it is for the owner and for anyone who finds it. Its documentation must be sound and clear enough for a stranger to install, run, and remove a box.
- Setup and teardown both count; anything the README describes must work.
- A box is one set of accounts, any number of them, that an agent may use together. A set to keep apart gets its own box.
- Approvals pass through untouched. When a service asks for approval, the request reaches the agent exactly as if it were talking to the service directly, and the agent handles it as it normally would. The box never answers one.
- Claude Code first, cloud and local. Other MCP clients may work but are not promised.
- One agent session at a time on the browser only. Account MCP calls and the files folder stay open to several sessions.

**Out of scope for good:**

- Tools of the box's own for a service's API. Account MCP servers are passed through or not offered.
- Answering, filtering, or rewriting approvals and tool calls on the way through.
- Preventing conflicting API calls between sessions. The request log shows them.
- Separate permissions inside a box. Any agent with the box's login reaches every account in it; a set to keep apart gets its own box.
- Getting past CAPTCHAs, sign-in checks, or bot detection. Those go to a person with `hand_to_person`.
- Managing the accounts themselves: adding or removing sign-ins in the browser is done in the web desktop.
- Running anywhere but a computer at home, such as a cloud server.
- A promise that MCP clients other than Claude Code work.

**Still open:**

- [ ] Reword the README's opening and `CLAUDE.md`'s first line to the goal, once the tests below say it can be built.

**Can it be built as intended? Yes, as far as tested (2026-12-19):**

- [x] Google's MCP servers accept a call made with an account's token: Workspace and personal Gmail both, reads and writes.
- [x] Approvals work over plain requests: the probe got Google's form for trashing a file, answered "allow once", and the file was trashed.
- [x] Claude Code (2.1.353) speaks the protocol Google's servers need. Against a stand-in for Google's server it said it can show forms, received the form, and sent the call again with an answer. Run without a screen, its answer was "cancel".
- [x] Playwright MCP (0.0.87) gives each connection to `/mcp` its own session id, and refuses a request with no id or an unknown one. The browser lock can be built on it.
- [ ] See the approval form in a real Claude Code session, cloud and local, and answer it. Needs a person at the session and the pass-through on the test box.
- [ ] What happens to a browser hold when Claude Code reconnects with a new id? Decide the idle time from that.
- [ ] Is the free tier (5,000 requests a day per project per product, shared by every account on one OAuth client) enough, and what does an agent see when it runs out?

## 1. Could change the structure or the dependencies

### 1a. Account MCP servers: the pass-through

Replaces workspace-mcp, which is dropped and was never working. Draft design for review; nothing is built.

**What an agent sees**

- One address per account and service: `https://<address>/accounts/<provider>/<account>/<service>`, for example `/accounts/google/me@example.com/drive`. It needs the MCP login like every other agent path, and answers 503 while agent access is off.
- The provider comes first so that other providers fit later without renaming anything, for example `/accounts/github/<user>/mcp`. The account is whatever names it at that provider; the service is `mcp` where a provider has only one server.
- Behind it is the service's own MCP server, unchanged: Google's tools, Google's replies, Google's approval forms.
- `agent-handoff.md` lists one `.mcp.json` entry per address, named for the service and account.

**How a request travels**

1. The front door (Caddy) checks the MCP login and hands the request to a new `accounts` container.
2. The `accounts` container drops the box's login and any Cloudflare headers, adds that account's Google token, and sends the request on to Google, for example `drivemcp.googleapis.com/mcp/v1`. The body is not read or changed.
3. Google's reply goes back unchanged. One exception: if Google refuses the token, the agent gets a plain "the owner must approve this account again" in place of Google's sign-in challenge, which Claude Code would try to answer itself.

**The `accounts` container**

- Replaces the `gws` container and its volume. One small program using only the language's standard library: no packages to pin, against about 100 today.
- Keeps each account's refresh token and OAuth client in its volume. Tokens never enter the browser's container, as today.
- Gets a fresh Google token shortly before the old one runs out, and keeps it in memory only.
- Stores no request or reply. That is also what Google's terms ask of a proxy.
- A short table says, per provider and service, where to forward and which access to ask for.

**What is general and what is Google's**

- General, built once: the addresses, the MCP login check, the agent access switch, dropping the box's headers, adding the account's token, forwarding, the refused-token reply, the request log, the volume, and the `./box accounts` commands.
- Per provider: how an account signs in and how its token is renewed and revoked, and the table of its servers. Only Google's is built now, and only Google's is tested.
- Google is the unusual case: it needs an OAuth client the owner makes. Most other MCP servers follow the MCP standard's own sign-in, where the client registers itself. One provider kind built for that standard should later cover many servers by address alone, and a third kind could cover servers that take a fixed key. Neither is designed in detail or tested.

**Signing a Google account in**

- As today, in the box's own browser, so Google sees the box's device: `./box accounts auth google EMAIL` opens Google's approval page there, and Google's redirect comes back to the container on the box's localhost.
- The OAuth client is a Desktop client with "Use this client for an AI-powered agent" ticked.
- A client per account is supported, because a client made in Google's personal mode serves only the account that made it. A Workspace organization's Internal client can be reused for its accounts.
- Access asked for is Google's list for each service. For Drive that is read everything, and write only files made or opened through the server.

**Commands** (replace `./box gws`)

| Command | What it does |
|---|---|
| `./box accounts` | The accounts, their services, and whether each is approved |
| `./box accounts add google EMAIL [SERVICE...]` | Add an account; asks for its OAuth client or offers one already installed. Default services: drive, docs, sheets |
| `./box accounts auth google EMAIL` | Open Google's approval page in the box's browser |
| `./box accounts remove google EMAIL` | Revoke the sign-in at Google, then delete it and, if unused, its client |

This takes in the old "teardown for Google Workspace" item.

**What goes**

- `gws/` with its Python packages, the `BOX_GWS_*` settings, the `/gws/mcp` route, `./box gws`, and the README's Google Workspace section, rewritten for accounts.

**Tests**

- `spike/google-mcp-mock.py` becomes a test stand-in, so CI checks forwarding, the token swap, an approval round trip, and the refused-token reply without touching Google.

**Open points**

- [ ] Owner: review this design.
- [ ] Do refresh tokens from a personal-mode client last? Google ends them after 7 days for some unverified apps. If so, each account needs approving weekly, which would be a serious flaw. Test: keep one sign-in for 8 days.
- [ ] See the approval form in a real Claude Code session, cloud and local.
- [ ] What an agent sees when the daily limit runs out (5,000 requests a day per project per product; a client per account gives each account its own).
- [ ] Later, when wanted: the provider kind for servers that follow the MCP standard's sign-in, and the kind for a fixed key.
- [ ] Offer `/mcp/v1self` (fewer tools, fewer approvals) as a per-account choice, or only the full address?

**Evidence**

**Found by probing Google's Drive server without a sign-in (2026-12-19):**

- It answers from a cloud session, and its tool list needs no sign-in.
- It keeps no session: each request stands alone and gets a plain JSON reply, so forwarding needs no MCP code of ours.
- `/mcp/v1` offers 18 tools; `/mcp/v1self`, for clients that cannot show approval forms, offers 12 (no sharing, comments, or access requests).
- A call with no token gets 401.

**Found with a sign-in (owner's probe runs, Workspace and personal Gmail, 2026-12-19):**

- Calls made with the account's token are accepted for both kinds of account: listing and creating files worked, and each sign-in issued a refresh token.
- Trashing returned Google's approval form ("Allow once" or "Don't allow"); the same call sent again with "allow once" trashed the file.
- Under the older protocol the same call is refused with error -32021, with no form.

**How approvals work (Google's guide, confirmed by the probe):**

- Google's servers use the 2026-07-28 MCP protocol for approvals. The client says on every request that it can show forms. The server answers a call that needs approval with a form instead of a result, and the client sends the same call again with the answer.
- No connection is held open, so a pass-through that forwards requests unchanged carries approvals with nothing of ours in between.
- Claude Code 2.1.353 does its side of this, tested against `spike/google-mcp-mock.py`. With no screen to ask on, it answers "cancel".
- Personal Gmail accounts: reads never ask, private writes mostly do not, sharing and sending ask, trashing always asks.

**Spike files:** `spike/google-mcp-probe.py` (signs one account in and calls Google's Drive server) and `spike/google-mcp-mock.py` (stands in for Google's server to see what a client sends). Delete `spike/` once the pass-through is built.

**Google's terms, from 2027-02-01** (Workspace AI Tools Addendum, `workspace.google.com/terms/ai-tools`, and the quota guide):

- The Addendum: a tool that reaches Workspace data and "is or is driven by an AI Agent" must use a Google MCP server or gwscli. No exemption for personal use or for a person's own data.
- The only carve-out is for apps used inside one Google Workspace organization, attested by its super admin. A personal Gmail account cannot use it.
- So workspace-mcp, which calls the plain APIs, stops meeting the terms on that date. The stated consequence for plain-API agents is being held to the free tier's limits; the Addendum also lets Google restrict access.
- A proxy counts as an access point, so the pass-through must forward openly to Google's servers and keep no user data.
- Free tier: 5,000 requests a day per project per product, never billed.

**Fallback, if the pass-through fails:** wrap gwscli, Google's official CLI, behind an MCP wrapper of our own. Allowed after 2027-02-01. Its limits: one account per operating-system user, sign-in on a changing local port, approvals on a terminal, no MCP mode, no pinned versions.

### 1b. One agent session at a time on the browser

Decided: the browser only. Hold `/mcp` per MCP session, with "in use since…" for others, a Release button on `/box/agent`, and release after a few idle minutes. Needs a small proxy in front of Playwright MCP; Caddy cannot do it alone.

### 1c. Named MCP logins

`./box mcp add|list|remove NAME`, one login per agent environment. Changes the login model and `.env`; no new dependency. Makes the request log more useful.

## 2. New commands or settings, same structure

- [ ] **Request log with timings.** Caddy's JSON access log plus a `./box` command to read it. Tells agent activity from person activity.
- [ ] **Tunnel over TCP.** `--protocol http2` on `cloudflared` in `compose.yaml`. One line; decide after the lag tests.
- [ ] **`./box remove`.** Stop the box, delete its volumes and tunnel, list what must be removed by hand.
- [ ] **Setup picks a free local port.** Today a second box fails unless `BOX_LOCAL_PORT` is set by hand.

## 3. Small

- [ ] `./box logs` with timestamps.
- [ ] A list of the boxes on a computer.
- [ ] Moving a box to another address.
- [ ] Split the Google Workspace setup and troubleshooting out of the README. Waits on 1a.

## Investigations

- [ ] **Web desktop freezes through the address.** Leading explanation, unproven: the home upload stalls, and the tunnel's QUIC connections all drop and re-register. Test plan: four two-minute runs on the test box (desktop at the address or localhost or closed, agent idle or working) while watching ping, round-trip time, `docker stats`, and the tunnel log. Needs the test box up.

## Owner's to-do (home computer)

- [ ] Update the main box: `./box update` in `~/browser-box`.
- [ ] Finish the test box in `~/browserbox-test`: `git fetch origin && git checkout main && git pull`, then `./box setup`. On 2026-12-19 its address still answered 502. Done when `./box status` shows the public address as `401 (up)`.

## Decided

- Caddy stays the front door.
- The web desktop starts at 30 fps.
- Google accounts in the browser are managed in the web desktop, not by `./box`.
- Cloudflare Access emails are managed in the Cloudflare dashboard.
- No hardware encoding on this host (Docker on WSL2).
