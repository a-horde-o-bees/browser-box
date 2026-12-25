# Browser Box

The one place an AI agent goes to act as a chosen set of your signed-in accounts. A box runs in Docker on a computer at home and holds those accounts' sign-ins there. It gives an agent such as Claude Code a Chromium signed in to them and, for Google accounts, Google's own MCP servers for each account. People use the same browser through a web desktop. The sign-ins stay out of your own Chrome profiles, the agent never holds one, and only an agent with the box's MCP login can reach it.

With that one login, an agent gets:

- **The browser** (`/mcp`): Playwright MCP, driving the same Chromium you see.
- **The box's own tools** (`/box/mcp`): `hand_to_person` brings a tab to the front and gives you a link, for CAPTCHAs, sign-ins, and final submits; `box_status` tells the agent the box's accounts, whether each is approved, and the `.mcp.json` entries it needs.
- **A files folder** (`/box/files`): files in and out of the browser's downloads and uploads.
- **Account MCP servers** (`/accounts/...`, optional): Google's own MCP servers for Drive, Docs, Sheets, Gmail, Calendar, and more, one address per account and service, for the accounts you approve.

Each box starts as a fresh browser and keeps its sign-ins across restarts and updates. For another set of accounts, run another box.

## What it is for

Problems an agent runs into when it works with your accounts, and what a box does about each:

| Problem | What a box does |
|---|---|
| **Which profile?** With several Chrome profiles open, an agent that drives your own browser cannot tell which one holds the accounts for the job. | A box is one named set of accounts. The agent is pointed at a box, so there is nothing to guess. For another set, run another box. |
| **Two accounts at one service.** Google's Drive server has one address for everyone, and agent tools that keep one sign-in per server address can hold only one account there. | Each account gets its own address in the box, so an agent can use several at once and names the one it means. |
| **Cloud agents cannot sign in.** An agent running in the cloud has no browser of yours to sign in with and cannot reach a browser on your computer. It can send a fixed login. | One login reaches the box from anywhere, and the box holds the sign-ins. |
| **The agent holding your sign-ins.** Giving an agent passwords, or handing your tokens to a hosted service, puts them out of your hands. | Sign-ins stay in the box, on your computer. The agent holds only the box's login, which you can replace or switch off. |
| **Agents in your everyday browser.** An agent working in your own Chrome works among everything else you are signed in to. | A box starts as a fresh browser and holds only the accounts you sign in to there. |
| **Most services have no API for agents.** | The agent uses the service's website, in a real browser signed in to the account. |
| **Steps only a person can do,** such as CAPTCHAs, sign-ins, and final submits. | The agent hands the tab to you with a link, and you do the step from any device. |
| **Google's rules for AI agents.** From 2027-02-01 Google's terms require an agent that reaches Workspace data to use Google's own MCP servers or its command-line tool. | The box forwards to Google's own MCP servers and changes nothing, so Google's tools and its approval requests reach the agent as Google sent them. |
| **Google's new-device checks.** A browser that turns up from a new place or as a new device gets challenged. | The box is always the same browser at your home connection. |

**Status:** pilot. Tested on GitHub on every change.

## How it fits together

```
your browser ──localhost:8080──┐
                               ├─ Caddy ─┬─ web desktop (desktop login) ────── Chromium ── volume: profile, sign-ins
AI agent ─────── Cloudflare ───┘         ├─ /box/agent (desktop login): agent access, restart ─┤
                 Tunnel                  ├─ /mcp (MCP login) ─ Playwright MCP ──────────────────┤
                                         ├─ /box/mcp (MCP login) ─ hand_to_person ──────────────┤
                                         ├─ /box/files (MCP login) ─ files folder ──────────────┘
                                         └─ /accounts/... (MCP login) ─ accounts container ── each account's own MCP servers at its provider (optional)
```

- **Containers:** the box; `cloudflared`, which connects out to Cloudflare, so no router changes or open ports; and `accounts`, once you add an account with MCP servers of its own. `./box setup --local-only` leaves out the tunnel.
- **Address:** `browserbox-<name>.<domain>`, on a domain in your Cloudflare account. Setup adds only that one DNS record.
- **People** open `http://localhost:8080` on the box's computer, or the address from anywhere, phones included.
- **Agents** use the address with the MCP login: in Claude Code on the web, as the environment's network secret for the address; elsewhere, as a header.
- **Availability:** while the computer is on and Docker is running. Otherwise the agent's tools fail to connect; nothing else breaks.

## What you need

- **A computer that stays home and stays on,** with about 4 GB of memory free. Google sees the box at that computer's internet connection.
- **Docker**, and on Windows also WSL. Step 1 installs them.
- **A domain on Cloudflare** (its DNS run by Cloudflare), to reach the box from anywhere and from cloud agents. Not needed with `--local-only`.
- **A password manager** for the two logins setup makes.

## Install

1. **Prepare the computer.**
   - **Windows:**
     1. In PowerShell as Administrator, run `wsl --install`, then restart. Ubuntu then asks for a Linux username and password, used only in Ubuntu. If it reports that virtualization is off, turn it on in the firmware (BIOS) settings.
     2. Install Docker Desktop. In its *Settings*, turn on *General → Start Docker Desktop when you sign in* and *Resources → WSL integration → Ubuntu*, then *Apply & restart*.
     3. Run every command below in Ubuntu, not PowerShell.
   - **macOS:** install Docker Desktop. In its *Settings*, turn on *Start Docker Desktop when you sign in*, and give it at least 4 GB of memory under *Resources*.
   - **Linux:** install Docker Engine with the Compose plugin, start it at boot, and let your user run it, then sign out and back in:

     ```bash
     sudo systemctl enable --now docker
     ```

     ```bash
     sudo usermod -aG docker "$USER"
     ```

   - **Every system:** set the computer never to sleep while plugged in. The screen can still turn off.

   `docker info` should print details, not an error. The box starts whenever Docker does. Docker Desktop starts only once someone signs in, so on macOS and Windows the box is down after a restart until then; Docker Engine on Linux starts at boot.
2. **Get the box's files.** In a terminal (Ubuntu on Windows):

   ```bash
   cd ~ && curl -fsSL https://github.com/a-horde-o-bees/browser-box/releases/latest/download/browser-box.tar.gz | tar -xz
   ```

   That makes `~/browser-box`. Keep it out of synced folders such as iCloud Drive, OneDrive, and Dropbox. On Windows, keep it in Ubuntu's home folder, not under `/mnt/c`, where it is slow and `.env` cannot be made private. A clone of this repository works too, and `./box update` then pulls it.
3. **Set up the box:**

   ```bash
   cd ~/browser-box && ./box setup
   ```

   It asks for:
   - **A name:** lowercase letters, digits, and dashes. It names the box's containers, volumes, and tunnel, and goes into its address.
   - **Your Cloudflare domain:** press Enter for the address shown, or type another one level below the domain (Cloudflare's free certificate does not cover deeper names). Setup refuses an address that already has a DNS record. Type `none` for a box used only on this computer.

   It then builds the box (several minutes the first time) and shows two logins once:
   - the **desktop login** (username `box`), for people;
   - the **MCP login** (username `mcp`), for agents.

   **Save both in your password manager.** The box keeps only one-way hashes; setup can also write the logins to a text file outside the folder. Next it shows a long `https://dash.cloudflare.com/...` link. Open all of it (it may wrap across lines; in Windows Terminal, select it and press Ctrl+Shift+C), sign in, and pick the domain. Setup creates the tunnel and the address, deletes that Cloudflare sign-in, starts the box, and prints its addresses.

   `./box setup` can run again at any time: it finishes or repairs what is missing and keeps what exists.
4. **Check it:** open `http://localhost:8080` on that computer, or the address setup printed if port 8080 was taken (on Windows, in a Windows browser), or the address from elsewhere, and sign in with the desktop login.
5. **Make the address private** (recommended). Otherwise anyone who learns the address reaches the login prompt. Cloudflare Access, free for up to 50 people, adds an email check. In the Cloudflare dashboard, under *Zero Trust → Access controls → Applications*:
   1. *Create new application → Self-hosted and private → Add public hostname*, with the box's address and no path. Add a policy with *Action: Allow* and an *Include* rule of *Emails*, listing the people who use the box.
   2. Create a second application the same way for the agents' paths: the box's address with the paths `mcp`, `box/mcp`, `box/files`, `box/boot-log`, and `accounts`. Give it a policy with *Action: Bypass* and *Include: Everyone*. Agents cannot answer the email check, and these paths still need the MCP login.

   The address then asks for a code sent to your email, then for the desktop login. To add or remove people later, edit the first application's policy.
6. **Check the box keeps its identity,** before adding accounts. Restart the box and the computer a few times over a few days. After each start, `./box status` should show the same `volume_created`, `profile_present=yes` after the first, and your home address.
7. **Sign in to the accounts:**
   1. **Turn agent access off,** at `https://<address>/box/agent` (desktop login; works on a phone) or with `./box agent off`. Google has refused sign-ins from browsers open to automation. Chromium restarts and reopens its tabs.
   2. **Sign in, in the web desktop.** Set Chromium to *Continue where you left off*, then sign in to each account on its website. For Google, sign in at `gmail.com`, and add more accounts with your picture, then *Add another account*. Signing in to Chromium itself (sync) and *Add profile* are turned off, so everything stays in the one profile the agent uses. Password-manager extensions from the Chrome Web Store work; set the auto-lock to suit restarts.
   3. **Turn agent access back on,** with the same switch or `./box agent on`.
8. **Connect an agent,** in the repository it works in. Setup ends by showing these steps with the box's own address, and `./box status` shows them again.
   1. **Add the box's two servers** to the repository's `.mcp.json`:

      ```json
      {
        "mcpServers": {
          "browser-box": { "type": "http", "url": "https://<address>/mcp" },
          "browser-box-person": { "type": "http", "url": "https://<address>/box/mcp" }
        }
      }
      ```
   2. **Give it the MCP login,** never in a chat. In Claude Code on the web, save it as the environment's network secret for the box's address, with Basic authentication and username `mcp`; Claude offers a secure form for it. Other MCP clients send it in each entry's `"headers": { "Authorization": "Basic ${BROWSER_BOX_AUTH}" }`, with base64 of `mcp:PASSWORD` in that environment variable, set outside the repository. If the repository is public, write the URLs as `${BROWSER_BOX_URL}/mcp` and so on, and set `BROWSER_BOX_URL` in the environment's variables.
   3. **Start a new session.** The `browser-box-person` server gives the agent the box's rules, and tells it to call `box_status` at the start of each session. `box_status` lists the box's account servers and whether each is approved; when `.mcp.json` differs, the agent offers to change it and says that a new session is needed to load the change.

   Then, from a session in that repository, check that the agent can list tabs, open pages, and use each account without Google asking to verify.

## When a page needs a person

Agents stop at CAPTCHAs, sign-ins, "verify it's you" checks, and final submits, payments, and signatures. The agent calls `hand_to_person`, which brings the tab to the front and gives you a link to the box. Do that step in the web desktop from any computer or phone, then tell the agent you are done.

If Google signs the box out, turn agent access off before signing back in, then on again.

## Files

The box has one files folder, `/config/box/mcp-output/files` in the profile volume:

- **Downloads** land there, yours and the agent's.
- **Uploads:** the agent's `browser_file_upload` reads from it, for example to put a downloaded PDF into Google Drive.
- **In and out:** `/box/files`, with the MCP login, lists the folder, downloads and uploads files of up to 100 MB, and deletes them. That is how files move between a cloud agent and the box. It answers 503 while agent access is off.

Nothing else on the computer is reachable this way. The agent's tool output (page snapshots, screenshots, console logs) in `/config/box/mcp-output` is deleted after 14 days; set `BOX_KEEP_DAYS` in `.env` to change that. Files in the files folder stay until you delete them, or until `./box clean [DAYS]` deletes those older than 14 days (or `DAYS`). Boxes set up before the files folder existed kept downloads in `/config/Downloads`; move or delete them in the web desktop's file manager.

## Account MCP servers (optional)

Some services run MCP servers of their own. Google does, for Drive, Docs, Sheets, Slides, Gmail, Calendar, and Tasks. The box passes an agent's calls through to them for the accounts you choose, so an agent can use two accounts at the same service without holding a sign-in for either.

**Status:** new. Tested against a stand-in for Google and, outside the box, against Google's Drive server with a Google Workspace account and a personal Gmail account. Not yet run with real accounts inside a box.

- **Addresses:** one per account and service, `/accounts/<provider>/<account>/<service>`, such as `/accounts/google/me@example.com/drive`. They need the MCP login and answer 503 while agent access is off. Google is the only provider so far.
- **A pass-through:** the tools, replies, and approval requests are Google's own. The `accounts` container drops the box's login, adds that account's Google token, and sends the request on. It does not read, change, or keep what passes.
- **Approvals:** when Google asks for approval of an action, such as sharing or trashing a file, the request reaches the agent as it would from Google directly. Claude Code shows it to the person at that session. This needs Claude Code 2.1.274 or later.
- **Sign-ins:** each account is approved once, in the box's browser. Its refresh token stays in the `<name>-accounts` volume, apart from the browser, and renews itself.

To add a Google account:

1. **Add it,** on the box's computer:

   ```bash
   cd ~/browser-box && ./box account add google me@example.com
   ```

   The first account restarts the browser once, which reopens its tabs.
2. **Make its OAuth client,** when the command asks. Each account gets its own client, in a new Google Cloud project of its own, so it has its own daily limit. Use your own browser, not the box's: agents can read the box's screen. Sign in to Google as that account; if a page shows another, switch with the picture at the top right.
   1. **Open the [Google OAuth client page](#addresses),** the link the command shows.
   2. **Create the project.** *Select Project:* Create a new project. Name it as you like, where the page asks (for a Gmail account it may name it `personal-mode-app` itself); Google's approval page, in step 3 below, shows the name. Suggested: `browserbox-<box>-<account>`, such as `browserbox-nkcc-admin` for `admin@…` in the box `nkcc`, or the page's own `personal-mode-app`. Leave the other project fields, such as *Organization*, as Google fills them in.
   3. **Create the client.** *Application type:* Desktop app. *Name:* as you like; it shows only in Google Cloud console. Suggested: `browserbox-<box>-<account>`, which the command gives. Keep *Use this client for an AI-powered agent*, agree to the policy, and create it.
   4. **Paste its ID and secret** at the prompt. Google shows the secret only then. It shows in the terminal as you paste it, goes into the `<name>-accounts` volume only, and no file holding it is left in the box's folder.

   The client serves only the account that made it. To replace a client pasted wrongly, remove the account and add it again.
3. **Choose its services and approve them.** The account must be signed in to Google in the box's browser (Install, step 7). Then

   ```bash
   ./box account auth google me@example.com
   ```

   lists Google's services, with the account's current ones marked, and asks which it should have: any of Drive, Docs, Sheets, Slides, Gmail, Calendar, Tasks, Chat and People, by number or name, or `all`. Each service is one of Google's MCP servers, and each adds its tools to every agent session that loads it, from 2 for Docs to about 30 for Gmail ([Google's tool lists](https://developers.google.com/workspace/guides/mcp-server-tools)). The box asks Google for all the access each chosen server says it accepts, read from the server at the time, and limits nothing: what an agent may do is set by the tools its client allows and by Google's own approvals. Without a terminal, name them: `./box account auth google me@example.com drive docs sheets`.

   It then prints a link to Google's approval page, asking for exactly the access those services need. Copy it into the box's browser, in the web desktop. Make sure Google shows that account, switching to it if another is shown, then check the access listed and choose *Allow*. The link works for ten minutes, and only in the box's browser, because Google sends it back to the box's own `localhost`. An approval given as a different account is not kept.
4. **Connect the agent:** nothing to do on the box's computer. In its next session, the agent sees the new servers through `box_status`, offers to add them to `.mcp.json`, and then needs a new session to load them: Claude Code reads `.mcp.json` only when a session starts.

- **What an agent can do** is everything Google's servers offer for the services you approved, less any tools its client is told not to use (Claude Code's permission rules, or a connector's tool switches). Google still asks a person before actions such as trashing, sharing, or sending.
- **Changing the services:** run `./box account auth` again and choose differently. It first ends the account's sign-in at Google, so access to services you drop ends too, then gives a new link. Until you approve it, all of the account's servers answer "not approved".
- **Removing an account:** `./box account remove google me@example.com` ends its sign-in at Google and deletes it from the box, with its OAuth client if no other account uses it. To delete the client at Google too, use Google Cloud console, *Google Auth Platform → Clients* (`https://console.cloud.google.com/auth/clients`).
- **"The browser box cannot use the google account…"** from a call means the approval was never given, ended, or does not cover that service: run the `./box account auth` command the message names.
- **Limits:** Google allows 5,000 requests a day for each project and service at no charge, and refuses calls past that until the next day.
- **Boxes that had the earlier Google Workspace server** (`./box gws`): it is gone. `./box update` clears its settings; add each account again as above, then delete its volume with `docker volume rm <name>-gws`.

## Addresses

Every address the box or this README sends you to. `<address>` is the box's public address, such as `browserbox-mybox.example.com`; `<port>` is its local port, `8080` unless setup chose another.

**The box's own**

| Address | Login | What it is |
|---|---|---|
| `http://localhost:<port>` | Desktop | The web desktop, from the box's computer |
| `https://<address>` | Desktop | The web desktop, from anywhere |
| `https://<address>/box/agent` | Desktop | Agent access on and off, and *Restart the browser*; made for a phone |
| `https://<address>/mcp` | MCP | Playwright MCP, the browser |
| `https://<address>/box/mcp` | MCP | The box's rules and its tools: `hand_to_person` and `box_status` |
| `https://<address>/box/files` | MCP | The files folder |
| `https://<address>/box/boot-log` | MCP | One line per start |
| `https://<address>/accounts/<provider>/<account>/<service>` | MCP | An account's MCP server, such as `/accounts/google/me@example.com/drive` |

**Elsewhere, the same every time**

| Address | What it is for |
|---|---|
| `https://github.com/a-horde-o-bees/browser-box/releases/latest/download/browser-box.tar.gz` | The newest box package |
| `https://console.cloud.google.com/cloud-resource-manager` | Your Google Cloud projects, to find or delete one |
| `https://console.cloud.google.com/auth/overview/personal?apis=ws,wsmcp,tasksmcp&clientType=desktop&isAgent=true` | Google OAuth client page: make an account's client (Account MCP servers, step 2), with a new project. Open it signed in as that account. It turns on the Workspace, Workspace MCP and Tasks MCP APIs and selects *Desktop app* and *Use this client for an AI-powered agent*. It makes a new client each time |
| `https://console.cloud.google.com/auth/clients` | The project's OAuth clients, to delete one |
| `https://console.cloud.google.com/auth/branding` | The project's app name, which Google's approval page shows |
| `https://myaccount.google.com/connections` | The apps an account has approved, to end a box's sign-in by hand when `./box account remove` says Google did not confirm it |

**Made fresh each time,** so only the command can give a working one. These show their shape:

- **Cloudflare sign-in,** from `./box setup` and `./box new-tunnel`:

  ```
  https://dash.cloudflare.com/argotunnel?aud=&callback=https%3A%2F%2Flogin.cloudflareaccess.org%2F<one-time-token>
  ```

- **Google approval page,** from `./box account auth google <account>`. Good for ten minutes:

  ```
  https://accounts.google.com/o/oauth2/v2/auth?client_id=<client-id>.apps.googleusercontent.com&redirect_uri=http%3A%2F%2F127.0.0.1%3A8701%2Foauth%2Fcallback&response_type=code&scope=<scopes>&state=<one-time-state>&code_challenge=<pkce-challenge>&code_challenge_method=S256&access_type=offline&prompt=consent&login_hint=<account>
  ```

  `<scopes>` is `openid email` and each chosen service's `https://www.googleapis.com/auth/...` scopes, joined by `+`. `<one-time-state>` and `<pkce-challenge>` match a record the accounts container keeps for ten minutes, which is why a link cannot be written by hand.
- **Google's redirect back,** after *Allow*. Only the box's browser can reach it:

  ```
  http://127.0.0.1:8701/oauth/callback?state=<one-time-state>&code=<one-time-code>&scope=<scopes>
  ```

## Commands

| Command | What it does |
|---|---|
| `./box setup [--local-only]` | First run, or finish or repair |
| `./box up`, `./box down` | Start, stop; volumes are kept |
| `./box status` | Containers, whether the box answers locally and at its address, agent access, recipe version, last boot |
| `./box agent off`, `./box agent on` | Turn agent access off (needed while signing in to Google) and on; the same as `/box/agent` |
| `./box restart-browser` | Close the browser and start it again, with its tabs; the same as *Restart the browser* at `/box/agent` |
| `./box new-secret desktop\|mcp` | Replace the lost or leaked desktop or MCP login, and show the new one. `./box new-secrets`, the earlier name, still works |
| `./box new-tunnel` | Replace the tunnel, same address |
| `./box update [FILE]` | Get the newest recipe (or a downloaded `browser-box.tar.gz`), rebuild, restart; says so and changes nothing when the newest package is the one installed |
| `./box logs` | Follow the logs |
| `./box clean [DAYS]` | Delete agent tool output and files-folder files older than DAYS days (14) |
| `./box account list` | The accounts with MCP servers, their addresses, whether each is approved, and its OAuth client |
| `./box account add google EMAIL` | Add an account; asks for its OAuth client |
| `./box account auth google EMAIL [SERVICE...\|all]` | Choose the account's services (it asks, at a terminal), end its earlier sign-in at Google, and print the link to Google's approval page, to open in the box's browser |
| `./box account remove google EMAIL` | End the account's sign-in at Google and delete it from the box |

`./box accounts`, the earlier name, still works the same way.

## Where the secrets are

| What | Where | Notes |
|---|---|---|
| Browser sign-ins | `<name>-profile` volume | The thing to protect. Readable by anyone who can use Docker on that computer |
| Desktop and MCP logins | Your password manager (and the text file, if setup made one); the MCP login also wherever an agent keeps it | The box keeps only one-way hashes, in `.env` |
| Tunnel credentials | `<name>-tunnel` volume | Never in the folder |
| Accounts' OAuth clients and sign-ins | `<name>-accounts` volume | One refresh token per account, readable only by the `accounts` container. Never in the folder |
| Cloudflare sign-in | Nowhere | Made during setup or `new-tunnel`, deleted right after |

The box restarts after a reboot with no one present, so what it needs at start sits in volumes on that computer. Turn on the computer's disk encryption (FileVault on macOS; BitLocker, or *Device encryption* on Windows Home) to protect them at rest.

## If something is lost

| Lost | Do | What changes |
|---|---|---|
| Desktop login | `./box new-secret desktop` | Nothing in the browser |
| MCP login | `./box new-secret mcp`, then give the agent the new one (in Claude Code on the web, the environment's network secret) | Nothing in the browser |
| Tunnel credentials, or a leak suspected | `./box new-tunnel` (one Cloudflare sign-in) | Old tunnel deleted; same address; the agent's settings unchanged |
| The folder | Get the box again, copy `.env.example` to `.env`, set the same `BOX_NAME` and `BOX_HOSTNAME`, run `./box setup` | Finds the volumes: the same browser and tunnel; new logins. Add accounts' MCP servers again with `./box account add` |
| The `<name>-accounts` volume | `./box account add` and `./box account auth` for each account | Nothing in the browser |
| The profile volume | Sign in to the accounts again | A new browser to Google |

## If something goes wrong

Start with `./box status`, then `./box logs`.

| What you see | Do |
|---|---|
| "Docker is not installed" or "not running" | Start Docker Desktop (or the docker service). On Windows, check *Resources → WSL integration → Ubuntu*. |
| The build fails with "parent snapshot ... does not exist" or another build-cache error | Run `docker builder prune -af`, then the same `./box` command again. Volumes and sign-ins are untouched. |
| "permission denied" talking to Docker, on Linux | Run `sudo usermod -aG docker "$USER"`, then sign out and back in. |
| Nothing at `localhost:8080` | Another program or box had the port when this box started, so the box moved to the next free one and said so. `./box status` shows its address on this computer. |
| "port is already allocated" | Another program took the box's port while the box was running. Run `./box down`, then `./box up`; the box moves to a free port. |
| Setup says the address is already in use | Something on the domain already has that name. Choose another, or remove that DNS record first if it is left from an earlier box. |
| The browser says the address's connection is not secure | The address is more than one level below the domain. Set `BOX_HOSTNAME` in `.env` to one like `browserbox-<name>.<domain>`, then `./box new-tunnel`. |
| The desktop lags or freezes at the address | Try `localhost` on the box's computer. Smooth there means the box is fine and the trouble is the path through the internet: the home upload, which carries the stream, or the tunnel reconnecting (`docker logs -t <name>-tunnel-1`). At the box's computer, use `localhost`. The desktop starts at 30 frames a second; a rate set in its sidebar is kept by that browser for that address, so `localhost` can run 60 and the address 30. |
| The address shows Cloudflare error 1033, or does not answer while `localhost` does | The tunnel is not connected. Check `./box status`; if the tunnel container is running and it still fails, `./box new-tunnel`. |
| Setup stopped partway, or the Cloudflare sign-in timed out | Run `./box setup` again; it keeps what is done. |
| The agent's browser tools fail to connect | The computer is asleep or off, Docker is not running, or agent access is off (`/box/agent` or `./box agent on`). |
| The browser closed, for example after its last tab was closed | Nothing to do: it starts again by itself within a few seconds. |
| The browser runs off the edges of the screen, after switching between a phone and a computer, or it stops responding | *Restart the browser* at `https://<address>/box/agent` (works on a phone), or `./box restart-browser`. It starts again sized to the screen, with its tabs. |
| A blank window with only a back arrow, after *Add profile* or signing in to Chromium itself | Turn agent access off (and later on) to restart Chromium, then sign in on the website instead (Install, step 7). `./box update` brings the version that turns that option off. |
| Google asks to verify, or refuses a sign-in | Sign in with agent access off, from the computer's usual network. |
| An agent session does not show a new account's or service's tools | Claude Code reads `.mcp.json` only when a session starts. Ask the agent to call `box_status` and update `.mcp.json` from it, then start a new session. In a cloud session, the new session must start from a branch that has them, usually the default branch once merged. |
| An account's calls answer "The browser box cannot use the google account…" | The account is not approved, its approval ended, or it does not cover that service. Run the `./box account auth` command the message names. |

## Removing a box

This deletes the box's sign-ins for good.

1. In the box's folder, for each account with MCP servers: `./box account remove google EMAIL`, which ends its sign-in at Google. Then delete each OAuth client, or its project, in Google Cloud console.
2. `./box down`.
3. Delete its volumes, where `<name>` is `BOX_NAME` in `.env`: `docker volume rm <name>-profile <name>-tunnel <name>-accounts`.
4. In the Cloudflare dashboard, delete the tunnel named `<name>` (*Networks → Tunnels*), the DNS record for its address, and its Access applications if you made them.
5. Delete the folder, the logins in your password manager, and the MCP login and `.mcp.json` entries wherever an agent used them.

## Keeping Google from seeing a new device

Google challenges or locks accounts that seem to sign in from a new device or place, which also affects everyone else using a shared account.

- **Same device:** the profile lives in the `<name>-profile` volume, which no `docker compose` command deletes and rebuilds and updates keep.
- **Same place:** the box goes out through the computer's internet connection, so run it on a computer that stays home.
- **One copy only:** never run a box with real accounts on a second computer, and never copy its volume. Two copies on one tunnel would also split the agent's connections between them.
- **Watch it:** every start adds a line, shown by `./box status` and at `/box/boot-log` (MCP login): the outgoing address, where it appears to be, whether the volume is the original, and the Chromium version.

## Updating

`./box update` pulls the repository in a clone, or downloads the newest package; `./box update FILE` uses a package you downloaded. It keeps `.env` and the volumes, rebuilds, and restarts, so sign-ins carry over.

**Chromium updates come only this way.** Chromium is Debian's package inside linuxserver.io's image, which is rebuilt when Debian ships a new version, security fixes included; Chromium's own updater is off. Each rebuild fetches the newest image. When the box's package has not changed, `./box update` still checks for a newer image: with one, it rebuilds and restarts; without, it says the box and Chromium are up to date and changes nothing. Run it at least weekly. `./box status` shows the running version.

## Several boxes

Each box has its own folder, name, volumes, logins, tunnel, and address, such as `browserbox-work.example.com` and `browserbox-family.example.com`. On one computer:

- **Ports:** each box takes the first free port from 8080 up when it starts, keeps it in `.env` as `BOX_LOCAL_PORT`, and keeps using it while it is free. `./box up` and `./box status` show the address on this computer.
- **Folders:** the box is found by `BOX_NAME`, not by its folder, so a folder can be renamed while no `./box` command runs in it.
- **Load:** each running box uses about 2 GB of memory. A web desktop costs CPU and upload only while it is visible: the stream pauses in a hidden tab and stops when no one is connected.
- **Logins:** give each box's MCP login only to the agent, or Claude environment, for its repository.

Boxes on one computer share its home address, which is normal for several browsers in one household.

## Rules for agents in a box

The box gives these to the agent itself, as the instructions of its `browser-box-person` server:

- Act only in tabs the agent opened unless asked to use an existing one; reading open tabs is fine.
- Never sign out, change passwords or security settings, or read passwords out of a password manager.
- Fill forms but stop before submitting a payment, signature, or attestation; a person does that step.
- At a CAPTCHA, sign-in, "verify it's you" check, or anything only the account owner should do, call `hand_to_person` and wait, rather than trying to get past it.
- Never ask anyone for a password in the chat.
- At the start of a session, call `box_status`, compare its entries with `.mcp.json`, and offer any change; then say a new session is needed.

## Security notes

- Anyone with the desktop login controls every account signed in to the box, and the desktop includes a terminal with root access inside the container. Treat that login as the keys to all of them.
- The MCP login drives the browser, reads and replaces what is in the files folder (your downloads included), and, with account MCP servers, does whatever each approved account's servers allow, such as reading its Drive, all while agent access is on.
- Without Cloudflare Access (Install, step 5), the address is public and guarded only by the two logins, 40 random characters each. Access also keeps everyone else from reaching the login prompt.
- The switch page accepts a change only from itself, so another website cannot use a remembered desktop login to flip it.
- Chromium's debugging port listens only inside the container, and only while agent access is on. The helper behind `/box/agent`, `/box/mcp`, and `/box/files` listens on a private socket that the browser cannot reach.
- `/box/files` reaches one folder only: it takes a plain file name, refuses slashes and hidden names, and writes each upload under a hidden name before moving it into place.

## Parts

| Path | Role |
|---|---|
| `box` | Sets up and runs everything |
| `Dockerfile` | linuxserver.io Chromium web desktop + Playwright MCP + Caddy |
| `compose.yaml` | The box, its tunnel, and the `accounts` container; the volumes; the local port, bound to this computer only |
| `.env.example` | Template for `.env`, which `./box setup` fills in and git ignores |
| `accounts/` | The accounts container: its image; `server.py`, which forwards each account's MCP calls to its provider with that account's token and finishes sign-ins; and `mock-google.py`, a stand-in for Google that the tests use |
| `root/usr/bin/wrapped-chromium` | Keeps Chromium running with the persistent profile, starting it again whenever it closes (its last tab closed, a crash, or the access switch); debugging port on 127.0.0.1 only while agent access is on |
| `root/etc/chromium/policies/managed/browser-box.json` | Turns off Chromium's own sign-in (sync) and *Add profile*; sets the download folder to the files folder |
| `root/usr/bin/box-agent` | Turns agent access on or off (kept in the profile volume) and restarts Chromium to match; `restart` restarts Chromium alone |
| `root/usr/bin/box-clean` | Deletes agent tool output, and with `--files` files-folder files, older than a number of days |
| `root/usr/local/lib/box/helper.js` | The page at `/box/agent` (agent access and the browser restart), the `hand_to_person` and `box_status` tools at `/box/mcp`, and the files folder at `/box/files` |
| `root/etc/caddy/Caddyfile` | Front door: `/mcp`, `/box/mcp`, `/box/files`, `/box/boot-log`, and `/accounts/` need the MCP login, everything else the desktop login, each checked against its hash |
| `root/custom-cont-init.d/` | Start-up steps: the per-start identity line, the front door's route to the accounts container and its sign-in callback, and the files folder |
| `root/custom-services.d/` | Runs Caddy, Playwright MCP (only while agent access is on), the helper, and the daily cleanup of agent tool output |
| `smoke-test.sh` | Runs a throwaway copy of an image and checks the logins, agent access to Chromium, the hand-over tool, the files folder, the cleanup, the account pass-through against a stand-in for Google, the access switch, Chromium starting again after it closes, restart persistence, and that no password lands on the volume |
| `box-release` | Only in the download: where and when it was packaged |
| `.github/workflows/test.yml` | Packages the box, tests the unpacked package, and on `main` publishes it as the latest release |
