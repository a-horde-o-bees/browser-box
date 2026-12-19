# Work list

Open work on Browser Box, ordered by how much each item could change the project's structure and dependencies. Items leave this file when they are done or dropped.

Last reorganized: 2026-12-19.

## 0. Goal (settle first)

Everything below is judged against this, so it comes before any build work.

**What the README says today:** a persistent Chromium for one set of web accounts, run in Docker at home, used by people through a web desktop and by AI agents through MCP.

**What the box has grown into:** the browser, a hand-over tool, a files folder, and a Google Workspace API server, all behind one MCP login.

**Questions that decide the goal:**

- [ ] Is the box *a browser for agents*, or *an agent's gateway to one set of accounts* (browser, files, and APIs)? Google Workspace only belongs in the box under the second.
- [ ] Who is it for: the owner's own boxes only, or something other people install? This sets how much setup, teardown, and README polish is worth.
- [ ] Which agents: Claude Code cloud sessions only, or any MCP client? Cloud sessions can only hold a fixed login per address, which is the main reason to keep API sign-ins in the box.
- [ ] One agent at a time per box, or several? This decides the session lock and named logins.
- [ ] What is out of scope for good?

## 1. Could change the structure or the dependencies

### 1a. Google Workspace: which way in

Not working yet on any box. Decide the direction before fixing the current one.

| Option | What it is | Effect on the project |
|---|---|---|
| Keep workspace-mcp | Community MCP server (taylorwilsdon), in the `gws` container. Built, not yet working | None. Stays a hash-pinned Python dependency of about 100 packages |
| gwscli in the box | Google's official CLI (`@googleworkspace/gwscli`), supported by Google, built for agents. It is a command-line tool, not a server | Replace the `gws` container's contents and write our own MCP wrapper around the CLI, since agents reach the box over HTTP. Needs an OAuth client marked "agentic". Several accounts: not confirmed |
| gwscli beside the agent | The agent installs and runs gwscli in its own environment | Google Workspace leaves the box. The sign-in lives wherever the agent runs; a cloud session has nowhere lasting to keep it |
| Google's remote MCP servers | Official hosted servers (`drivemcp.googleapis.com/mcp/v1`, Docs, Sheets, Gmail, Calendar and others), OAuth 2.0 | Google Workspace leaves the box: no container, no volume, no `./box gws`. Google's guide has not verified Claude Code, and a cloud session cannot refresh an hourly token |
| Drop it | Agents use Drive, Docs, and Sheets through the browser | Remove `gws/`, the Caddy route, and `./box gws` |

Not an option: the older `gws` CLI (`googleworkspace/cli`). Its README calls it a community project, not supported by Google, and points to gwscli.

- [ ] Answer the goal question above (does Google Workspace belong in the box?).
- [ ] Find out what fails today with workspace-mcp: the step and the message.
- [ ] Read Google's gwscli guide (`developers.google.com/workspace/guides/workspace-cli`) for several accounts, where it stores sign-ins, and running without a terminal.
- [ ] If the remote servers are a candidate: try one from a Claude Code session.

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
