# Work list

Open work on Browser Box, ordered by how much each item could change the project's structure and dependencies. Items leave this file when they are done or dropped.

Last reorganized: 2026-12-21.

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

**Can it be built as intended? Yes, as far as tested (2026-12-19):**

- [x] Google's MCP servers accept a call made with an account's token: Workspace and personal Gmail both, reads and writes.
- [x] Approvals work over plain requests: the probe got Google's form for trashing a file, answered "allow once", and the file was trashed.
- [x] Claude Code (2.1.353) speaks the protocol Google's servers need. Against a stand-in for Google's server it said it can show forms, received the form, and sent the call again with an answer. Run without a screen, its answer was "cancel".
- [x] Playwright MCP (0.0.87) gives each connection to `/mcp` its own session id, and refuses a request with no id or an unknown one. The browser lock can be built on it.
- [ ] What happens to a browser hold when Claude Code reconnects with a new id? Decide the idle time from that.

## 1. Could change the structure or the dependencies

### 1a. Account MCP servers: the pass-through

Merged 2026-12-19, replacing workspace-mcp. In use since 2026-12-20 on the owner's nkcc box, with one Workspace account approved for Drive, Docs and Sheets. The README's "Account MCP servers" section describes it.

**As built**

- Addresses: `/accounts/<provider>/<account>/<service>`, for example `/accounts/google/me@example.com/drive`, behind the MCP login, 503 while agent access is off. The provider comes first so that others fit later without renaming.
- The front door checks the login and hands the request to the `accounts` container (`accounts/server.py`, standard library only). It drops the box's login and headers, adds the account's token, and sends the request to the provider. Body and reply pass unchanged.
- One exception: when the account is not approved or its token is refused, the caller gets a plain message naming the `./box account auth` command, not the provider's sign-in challenge.
- The container forwards only requests the front door marked, so a web page in the box's browser cannot use it directly.
- Sign-in happens in the box's browser, finishes at the box's localhost, and is kept only if it was given as the account asked for.
- One Google Cloud project and client per account, named `browserbox-<box>-<account>` and `browserbox-<box>`; the command gives the names. Every client is pasted with its secret.
- Commands: `./box account list`, `add`, `auth`, `remove` (which revokes at Google). `./box update` retires the old Google Workspace settings.
- General, built once: addresses, login check, access switch, header handling, token swap, forwarding, the refusal message, the log line per request, the volume, the commands. Per provider: sign-in, renewal, revoking, and the table of servers. Only Google's is built.

**To do**

- [ ] Owner, optional: can local Claude Code do without the pass-through? Its docs support a fixed OAuth client (`claude mcp add --transport http --client-id … --client-secret --callback-port …`) and tell same-address entries apart by name, so two Google accounts probably work. Not confirmed: how sign-ins are keyed, and whether Google's addresses are refused as "Anthropic-hosted". Cloud and `claude -p` sessions cannot sign in at all, so the pass-through stays needed there.
- [ ] See the approval form in a real Claude Code session, cloud and local, and answer it. The nkcc entries are in that repository's `.mcp.json`; a new session there makes one small edit to its work list.
- [ ] `./box account client google EMAIL`: change an account's OAuth client in place. Today that takes `remove`, which ends the sign-in at Google, then `add`.
- [ ] Check that Google's approval page shows the name of a project chosen before making the client (the new client steps rely on it), and whether a project made on the client page can be renamed under *Branding*.
- [ ] Drive's server asks for `drive.readonly` and `drive.file`, so it changes only files it created; Docs and Sheets edit anything the account can. Does Google's Drive server accept the full `drive` scope, and should a box offer it?
- [ ] Show each service's tool count and size, measured live: once an account is approved, the accounts container can ask each of its servers for `tools/list` and `./box account list` can show the count and an estimate of the tokens. Google changes the lists (Drive had 15 tools in one copy of its reference and 18 in another), so a table in the box would go stale.
- [ ] Google also has Chat and People MCP servers (`chatmcp.googleapis.com`, `people.googleapis.com`); offer them?
- [ ] Measure what repeating Google's tool lists per account costs: `/context` in a session with two accounts' entries. Claude Code defers MCP tools past a threshold, so expect mostly tool names.
- [ ] Do refresh tokens from a personal-mode client last? Google ends them after 7 days for some unverified apps. If so, each account needs approving weekly, which would be a serious flaw. Test: leave one account approved for 8 days.
- [ ] What an agent sees when the daily limit runs out (5,000 requests a day per project per product; the limit is per project, and each account has its own project).
- [ ] Offer Google's reduced address `/mcp/v1self` (fewer tools, fewer approvals) as a per-account choice, or only the full one?
- [ ] Later, when wanted: the provider kind for servers that follow the MCP standard's sign-in, and the kind for a fixed key.

**Evidence (2026-12-19)**

- Google's Drive server keeps no session: each request stands alone and gets a plain JSON reply, so forwarding needs no MCP code of ours.
- Calls made with an account's token were accepted for a Workspace account and a personal Gmail account: listing and creating files worked, and each sign-in issued a refresh token.
- Trashing returned Google's approval form; the same call sent again with "allow once" trashed the file. Under the older MCP protocol the call is refused with error -32021 and no form.
- Approvals use the 2026-07-28 MCP protocol: the client says on every request that it can show forms, gets a form in place of a result, and sends the call again with the answer.
- Claude Code 2.1.353 does its side of this, tested against a stand-in for Google's server. With no screen to ask on, it answers "cancel".
- Personal Gmail accounts: reads never ask, private writes mostly do not, sharing and sending ask, trashing always asks.

**Evidence from the nkcc box (2026-12-20)**

- Through the box, over plain HTTP: Drive listed both shared drives and read a file's details; Docs read a whole document; Sheets started and listed its tools.
- A Docs replace-text call that matched nothing came back asking for approval, which only an MCP client can show. So edits need the entries in `.mcp.json`, not direct calls.
- A session loads `.mcp.json` only when it starts, so the first session could not use the servers it had just added. The README and `./box account add` now say so, and the box's `box_status` tool now tells each session what `.mcp.json` should hold.
- Google's client page, with *Create a new project*, names the project `personal-mode-app` and gives no choice; the owner's earlier client ended up in a project named for a test. The client steps now start at the project list.

**Prior art (searched 2026-12-19): keep our own forwarder**

- Nothing found does all four: an address per account, the owner's Google sign-ins held and renewed with the owner's own client, a fixed login for the agent, and requests forwarded unchanged.
- Closest: Pomerium and ToolHive hold and renew the sign-ins, but the agent must sign in to them with OAuth, which a cloud agent with one fixed header cannot do. agentgateway speaks the 2026-07-28 protocol but does not keep refresh tokens. Cloudflare's MCP portals and Nango do most of it but rename tools or put MCP code of their own in the middle, which puts Google's approval forms at risk.
- Supports the design: Anthropic's own vault for Managed Agents keys each sign-in by server address, so one address per account is how several accounts reach today's clients. GitHub's gateway spec for agent workflows has the same shape: a route per server, a fixed agent login, no rewriting.
- Usual name: a credential-injecting reverse proxy, or token vault, for MCP.
- Look again at agentgateway or Pomerium if a box ever needs several users or per-agent rules.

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
- [ ] **`./box remove`.** Revoke every account, stop the box, delete its volumes and tunnel, list what must be removed by hand.

## 3. Small

- [ ] `./box logs` with timestamps.
- [ ] A list of the boxes on a computer.
- [ ] Moving a box to another address.
- [ ] Split the account MCP servers setup and troubleshooting out of the README.

## Investigations

- [ ] **Web desktop freezes through the address.** Leading explanation, unproven: the home upload stalls, and the tunnel's QUIC connections all drop and re-register. Test plan: four two-minute runs on the test box (desktop at the address or localhost or closed, agent idle or working) while watching ping, round-trip time, `docker stats`, and the tunnel log. Needs the test box up.

## Owner's to-do (home computer)

- [ ] Update each box once this lands: `./box update` in its folder.
- [ ] Move the nkcc account to a client in a project with a recognizable name, if wanted: `./box account remove google EMAIL`, `./box account add google EMAIL`, paste the new client, `./box account auth google EMAIL`.
- [ ] Finish the test box in `~/browserbox-test`: `git fetch origin && git checkout main && git pull`, then `./box setup`. Its address still answered 502 on 2026-12-21. Done when `./box status` shows the public address as `401 (up)`.

## Decided

- Caddy stays the front door.
- The web desktop starts at 30 fps.
- Google accounts in the browser are managed in the web desktop, not by `./box`.
- Cloudflare Access emails are managed in the Cloudflare dashboard.
- No hardware encoding on this host (Docker on WSL2).
- Agents learn the box's setup from the box itself: `box_status` on `/box/mcp` lists the accounts, their approvals and the `.mcp.json` entries, and the server's instructions say to check it at each session start. `agent-handoff.md` is gone; first contact is the two entries and the login, shown by setup and `./box status`.
- Agents get read-only status only. Commands that change the box (accounts, logins, the access switch, the tunnel, updates) stay with the owner at the computer: the access switch and account approvals exist to limit agents.
- One MCP server entry per account and service, not one shared entry with an account parameter. Claude Code's permission rules match tool names, not arguments, so only separate entries let a repository allow, ask for, or leave out one account; the account also shows in every tool name. A parameter would mean rewriting Google's tool lists, which the pass-through does not do.
