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

**Then, can it be built as intended?** Each needs a test, not an argument:

- [ ] Do Google's MCP servers accept calls forwarded by the box with an account's token?
- [ ] Does an approval request from Google's server survive the trip through the box and show up in Claude Code?
- [ ] Do Google's MCP servers serve personal Gmail accounts?
- [x] Does Playwright MCP give each connection to `/mcp` its own session id? Yes, tested on the box's version (0.0.87): each new connection gets its own id, and a request with no id or an unknown one is refused. The browser lock can be built on it.
- [ ] What happens to a hold when Claude Code reconnects with a new id? Decide the idle time from that.
- [ ] Is the free tier (5,000 requests a day per project per product, shared by every account on one OAuth client) enough, and what does an agent see when it runs out?

## 1. Could change the structure or the dependencies

### 1a. Google Workspace: which way in

Not working yet on any box. With the goal decided, the sign-ins stay in the box, which leaves three ways in:

| Option | What it is | Effect on the project | Unknowns |
|---|---|---|---|
| Keep workspace-mcp | Community MCP server (taylorwilsdon) calling Google's APIs directly. Built, not yet working | None. Stays a hash-pinned Python dependency of about 100 packages | None: it stops meeting Google's terms on 2027-02-01 (below) |
| Wrap gwscli | Google's official CLI in the `gws` container, behind an MCP wrapper we write | Swap the Python packages for one Google binary plus our own wrapper | See the gwscli facts below; each is work |
| Pass through to Google's remote MCP servers | The box keeps each account's refresh token, and the front door forwards `/gws/...` to `drivemcp.googleapis.com/mcp/v1` and the like with a fresh token | Swap the Python packages for a small token refresher; Google maintains the tools | Whether the servers work without the client answering Google's approval forms; one path per account and product |

**gwscli facts, from Google's guide:**

- One account per operating-system user: no account flag, no profiles. Several accounts means one user or home folder each.
- Sign-in prints a link and waits five minutes on a local port that changes each time. Google's guide says this does not complete in a container without extra port forwarding.
- Writes ask for approval on the terminal (allow once, always allow, deny). No documented way to answer ahead of time.
- No MCP server mode. Output is JSON.
- Needs a Desktop OAuth client with "Use this client for an AI-powered agent" ticked.
- No checksums or version pinning documented for the binary; telemetry is on by default.

**Google's terms, from 2027-02-01** (Workspace AI Tools Addendum, `workspace.google.com/terms/ai-tools`, and the quota guide):

- The Addendum: a tool that reaches Workspace data and "is or is driven by an AI Agent" must use a Google MCP server or gwscli. No exemption for personal use or for a person's own data.
- The only carve-out is for apps used inside one Google Workspace organization, attested by its super admin. A personal Gmail account cannot use it.
- So workspace-mcp, which calls the plain APIs, stops meeting the terms on that date. The stated consequence for plain-API agents is being held to the free tier's limits; the Addendum also lets Google restrict access.
- A proxy counts as an access point, so the pass-through must forward openly to Google's servers and keep no user data.
- Free tier: 5,000 requests a day per project per product, never billed.
- Not stated by Google: whether the remote MCP servers serve personal Gmail accounts.

**Leaning:** leave workspace-mcp. Try the pass-through first; wrap gwscli if the pass-through fails.

- [x] Read the Addendum.
- [ ] Try the pass-through: one Drive call to `drivemcp.googleapis.com/mcp/v1` with a token from an agentic OAuth client, from a plain MCP client, for a Workspace account and for a personal Gmail account.
- [ ] Choose. Until then the README marks Google Workspace as not working yet.
- [ ] Only if workspace-mcp stays: find out what fails today, the step and the message.

### 1b. One agent session at a time on the browser

Decided: the browser only. Hold `/mcp` per MCP session, with "in use since…" for others, a Release button on `/box/agent`, and release after a few idle minutes. Needs a small proxy in front of Playwright MCP; Caddy cannot do it alone.

### 1c. Named MCP logins

`./box mcp add|list|remove NAME`, one login per agent environment. Changes the login model and `.env`; no new dependency. Makes the request log more useful.

## 2. New commands or settings, same structure

- [ ] **Request log with timings.** Caddy's JSON access log plus a `./box` command to read it. Tells agent activity from person activity.
- [ ] **Tunnel over TCP.** `--protocol http2` on `cloudflared` in `compose.yaml`. One line; decide after the lag tests.
- [ ] **`./box remove`.** Stop the box, delete its volumes and tunnel, list what must be removed by hand.
- [ ] **Teardown for Google Workspace.** Revoke at Google on `./box gws remove`; add `./box gws client remove`. Waits on 1a.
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
