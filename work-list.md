# Work list

Open work on Browser Box, ordered by how much each item could change the project's structure and dependencies. Items leave this file when they are done or dropped.

Last reorganized: 2026-12-19.

## 0. Goal

**Decided 2026-12-19:** a box is an agent's gateway to one set of accounts: the browser, the files folder, and the accounts' APIs, behind one login, with every sign-in kept in the box at home.

What follows from it:

- Google Workspace belongs in the box. An agent never holds a Google sign-in itself.
- Other account APIs could join later the same way, as one more path behind the front door.
- The README's opening line ("a persistent Chromium…") needs rewording.

**Still open:**

- [ ] Who is it for: the owner's own boxes only, or something other people install? This sets how much setup, teardown, and README polish is worth.
- [ ] Which agents: Claude Code cloud sessions only, or any MCP client?
- [ ] One agent at a time per box, or several? This decides the session lock (1b) and named logins (1c).
- [ ] What is out of scope for good?
- [ ] Reword the README's opening and `CLAUDE.md`'s first line to the decided goal.

## 1. Could change the structure or the dependencies

### 1a. Google Workspace: which way in

Not working yet on any box. With the goal decided, the sign-ins stay in the box, which leaves three ways in:

| Option | What it is | Effect on the project | Unknowns |
|---|---|---|---|
| Keep workspace-mcp | Community MCP server (taylorwilsdon) calling Google's APIs directly. Built, not yet working | None. Stays a hash-pinned Python dependency of about 100 packages | Whether Google's February 2027 terms allow it (below) |
| Wrap gwscli | Google's official CLI in the `gws` container, behind an MCP wrapper we write | Swap the Python packages for one Google binary plus our own wrapper | See the gwscli facts below; each is work |
| Pass through to Google's remote MCP servers | The box keeps each account's refresh token, and the front door forwards `/gws/...` to `drivemcp.googleapis.com/mcp/v1` and the like with a fresh token | Swap the Python packages for a small token refresher; Google maintains the tools | Whether the servers work without the client answering Google's approval forms; one path per account and product |

**gwscli facts, from Google's guide:**

- One account per operating-system user: no account flag, no profiles. Several accounts means one user or home folder each.
- Sign-in prints a link and waits five minutes on a local port that changes each time. Google's guide says this does not complete in a container without extra port forwarding.
- Writes ask for approval on the terminal (allow once, always allow, deny). No documented way to answer ahead of time.
- No MCP server mode. Output is JSON.
- Needs a Desktop OAuth client with "Use this client for an AI-powered agent" ticked.
- No checksums or version pinning documented for the binary; telemetry is on by default.

**Google's terms, effective 2027-02-01 (read second-hand, to verify):** the Workspace AI Tools Addendum requires external AI agents that read Workspace data to go through Google's MCP servers or gwscli, not the plain APIs. If that covers a personal box, workspace-mcp has about six weeks. Free tier: 5,000 requests a day per project per product.

- [ ] Read the Addendum itself: does it apply to one person's own OAuth client and own accounts?
- [ ] Find out what fails today with workspace-mcp: the step and the message.
- [ ] Try the pass-through: one Drive call to `drivemcp.googleapis.com/mcp/v1` with a token from an agentic client, from a plain MCP client.
- [ ] Choose.

### 1b. One agent at a time on the browser

Hold `/mcp` per MCP session, with "in use since…" for others and a Release button on `/box/agent`. Needs a new proxy in front of Playwright MCP; Caddy cannot do it alone. Depends on the goal (one agent or several).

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
