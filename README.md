# Browser Box

A separate, persistent Chromium for one set of web accounts, run in Docker on a computer you choose. People use it through a web desktop. AI agents, such as Claude Code, use it through Playwright MCP. Sign-ins stay out of your own Chrome profiles, and only an agent given the box's MCP login can use it.

Each box starts as a fresh browser. Sign in to whatever accounts it should hold; it keeps them across restarts and updates. For a different set of accounts, run another box.

**Status:** pilot. Tested on GitHub on every change; not yet run on a home computer.

## How it fits together

```
your browser ──localhost:8080──┐
                               ├─ Caddy ─┬─ web desktop (desktop login) ────── Chromium ── volume: profile, sign-ins
AI agent ─────── Cloudflare ───┘         ├─ /box/agent (desktop login): agent access on/off ────┤
                 Tunnel                  ├─ /mcp (MCP login) ─ Playwright MCP ──────────────────┤
                                         ├─ /box/mcp (MCP login) ─ hand_to_person ──────────────┤
                                         ├─ /box/files (MCP login) ─ files folder ──────────────┘
                                         └─ /gws/mcp (MCP login) ───────── Google Workspace MCP, every account (optional)
```

- **The computer** runs two containers: the box, and `cloudflared`, which connects out to Cloudflare. No router changes or open ports. `./box setup --local-only` leaves the tunnel out, for a box used only on that computer.
- **The address** is one name on a domain in your Cloudflare account, `browserbox-<box name>.<domain>`, such as `browserbox-work.example.com`. Setup adds only that one DNS record; nothing else on the domain changes.
- **You** open `http://localhost:8080` on that computer, or the box's address from anywhere, phones included.
- **An agent** reaches `https://<address>/mcp` to drive the browser, `https://<address>/box/mcp` to hand a page to a person, and `https://<address>/box/files` to move files in and out, with the MCP login. In Claude Code on the web, the environment holds that login as a network secret for the address; other agents send it as a header. An agent without it is refused.
- **Availability:** whenever that computer is on and Docker is running. When it is off or asleep, the agent's browser tools fail to connect; nothing else breaks.

## What you need

- **A computer that stays home and stays on.** Google sees the box at that computer's internet connection, and agents reach it only while the computer is awake. A desktop, or a laptop that stays plugged in at home, works. It needs about 4 GB of memory free for the box.
- **Docker**, and on Windows also WSL (Ubuntu). Step 1 below installs them.
- **A Cloudflare account with a domain on it** (its DNS run by Cloudflare), for reaching the box from anywhere and for agents in the cloud. Not needed for a box used only on that computer (`./box setup --local-only`).
- **A password manager** for the two logins setup makes.

## Install

Do these in order. Where a step differs by system, do only the part for yours.

1. **Prepare the computer, so Docker can run the box and the box stays reachable.**
   - **Windows:**
     1. **Install WSL, the Linux the box's commands run in.** Open PowerShell as Administrator, run the command below, and restart. After the restart an Ubuntu window asks for a Linux username and password; they are only for Ubuntu. If it reports that virtualization is off, turn it on in the computer's firmware (BIOS) settings.

        ```powershell
        wsl --install
        ```

     2. **Install Docker Desktop and connect it to Ubuntu.** In its Settings turn on *General → Use the WSL 2 based engine* (the default), *General → Start Docker Desktop when you sign in*, and *Resources → WSL integration → Ubuntu*, then *Apply & restart*. Docker's memory limit is WSL's, half the computer's memory by default, so on a computer with 8 GB or more there is nothing to set.
     3. **Work in Ubuntu from here on.** Open Ubuntu from the Start menu and run every command below in it, not in PowerShell.
   - **macOS: install Docker Desktop and let it start by itself.** In its Settings turn on *Start Docker Desktop when you sign in*, and give it at least 4 GB of memory under *Resources*.
   - **Linux: install Docker Engine and let your user run it.** Install it with the Compose plugin, make it start at boot, let your user run it without `sudo`, then sign out and back in:

     ```bash
     sudo systemctl enable --now docker
     ```

     ```bash
     sudo usermod -aG docker "$USER"
     ```

   - **Every system: keep the computer awake.** Set it never to sleep while plugged in (Windows: *Settings → System → Power*; macOS: *System Settings → Energy*, or *Battery → Options* on a laptop). The screen may still turn off.

   Check Docker with `docker info`: it should print details, not an error.

   Docker Desktop starts only once someone signs in to the computer, so on macOS and Windows the box is down after any restart, including one for an update, until then. Docker Engine on Linux starts at boot. Either way the box starts with Docker; no command is needed.
2. **Get the box's files.** In a terminal (Ubuntu on Windows), in your home folder:

   ```bash
   cd ~
   ```

   ```bash
   curl -fsSL https://github.com/a-horde-o-bees/browser-box/releases/latest/download/browser-box.tar.gz | tar -xz
   ```

   That makes a `browser-box` folder. It holds settings and one-way hashes, nothing that unlocks anything, but keep it out of iCloud Drive, OneDrive, and Dropbox anyway. On Windows, keep it in Ubuntu's home folder, never under `/mnt/c`: there it is slow, and its `.env` cannot be made private. On macOS or Linux, [downloading the file](https://github.com/a-horde-o-bees/browser-box/releases/latest/download/browser-box.tar.gz) and double-clicking it, or cloning this repository, works the same.
3. **Set up the box, its logins, and its address.**

   ```bash
   cd ~/browser-box && ./box setup
   ```

   It asks two things and shows what they make:

   ```
   Name for this box:        work
   Your Cloudflare domain:   example.com
   Your box's address:       https://browserbox-work.example.com
   ```

   - **The name** tells boxes apart: it names this box's containers, volumes, and tunnel, and goes into its address. Use lowercase letters, digits, and dashes.
   - **The domain** is one already in your Cloudflare account. Press Enter to take the address shown, or type another one level below the domain; Cloudflare's free certificate does not cover deeper names such as `work.browserbox.example.com`. Setup refuses an address that already has a DNS record, so it never takes over a site or app. Type `none` for a box used only on this computer.

   Then it:
   - creates the box's two Docker volumes, one for the browser profile and one for the tunnel's credentials;
   - builds the box (several minutes the first time);
   - makes two logins and shows them once, together: the **desktop login** (username `box`), for you in a browser, and the **MCP login** (username `mcp`), which the agent uses for `/mcp` and `/box/mcp`. **Save both in your password manager.** Setup also offers to add them to a text file outside the box's folder, such as `~/browserbox-<name>-logins.txt`; otherwise the box keeps only one-way hashes of them. If you miss them, `./box new-secrets` makes new ones;
   - shows a long `https://dash.cloudflare.com/...` link: copy all of it (it may wrap across lines; in Windows Terminal, select it and press Ctrl+Shift+C), open it in a browser, sign in, and pick the domain. Setup creates the tunnel and adds the address, then deletes that Cloudflare sign-in;
   - starts the box and prints its addresses.

   Running `./box setup` again repairs and keeps what exists.
4. **Open the box to check it works.** On that computer, go to `http://localhost:8080` (on Windows, in your Windows browser) and sign in with the desktop login; from anywhere else, `https://<address>`.
5. **Make the address private, so nobody else even reaches the login** (recommended). Anyone who learns the address can reach the box's login prompt. Cloudflare Access, free for up to 50 people, puts an email check in front of it, while the agent's paths stay behind the MCP login. In the Cloudflare dashboard, go to *Zero Trust → Access controls → Applications*, then:
   1. **Guard the whole address with your email.** Select *Create new application → Self-hosted and private → Add public hostname*, and enter the box's address with no path. Create a policy with *Action: Allow* and an *Include* rule of *Emails*, listing the addresses of the people who use the box. Save the application.
   2. **Let the agent's paths through to the MCP login.** Create a second application the same way, with three public hostnames: the box's address with the paths `mcp`, `box/mcp`, and `box/boot-log` (add `box/files` and `gws/mcp` if agents use them). Create a policy with *Action: Bypass* and an *Include* rule of *Everyone*. Save it. An agent cannot answer Access's email check, and these paths still require the MCP login.

   Opening the box then asks first for a code sent to your email, then for the desktop login.
6. **Check the box keeps its identity, before any accounts** (while this is a pilot). Restart the box and the computer a few times over a few days. After each start, `./box status` shows that start's line: it should show the same `volume_created` every time, `profile_present=yes` after the first, and your home address.
7. **Sign in to the accounts the box will hold.**
   1. **Turn agent access off.** Google has refused sign-ins from browsers open to automation. Use the switch at `https://<address>/box/agent` (desktop login; it works from a phone), or on the computer:

      ```bash
      cd ~/browser-box && ./box agent off
      ```

      The browser restarts and reopens its tabs.
   2. **Sign in, in the web desktop.** Install your password manager's extension from the Chrome Web Store if you want it there, set Chromium to *Continue where you left off*, and sign in to the accounts. Sign in to Google on the website, such as `gmail.com`, and add more Google accounts with your picture, then *Add another account*; "Sign in with Google" on other sites then offers each of them. Keep everything in this one profile: the agent sees only this profile. Chromium is not Google Chrome, so signing in to the browser itself, for sync, does not work: the box turns off that option and *Add profile*, and its menu shows it as managed. Websites, Google accounts, and Chrome Web Store extensions work; nothing arrives from your other Chrome profiles.
   3. **Turn agent access back on**, with the same switch or `./box agent on`.

   If you installed a password manager, note whether it needs unlocking after the next restart, and set its auto-lock to suit.
8. **Connect an agent to the box, so it can use the browser.** Setup writes `agent-handoff.md` in the box's folder (`./box handoff` writes it again). It holds no password: it tells an agent that has never heard of a browser box what the box is, its two MCP servers, how to get the MCP login without it appearing in a chat, the rules, and how to save a note about the box in the repository. Give it to the agent in a session for the repository this box serves, by pasting it in or attaching it. On Windows, `explorer.exe .` in the folder opens it in Windows.

   For Claude Code on the web, Claude asks you to save the MCP login (username `mcp`) in a secure form as the environment's network secret for the box's address, and adds the box to the repository's `.mcp.json` as two servers: `browser-box` (`/mcp`, which drives the browser) and `browser-box-person` (`/box/mcp`, which hands a page to a person). Other agents and MCP clients use the same two servers, sending the MCP login as an `Authorization` header from an environment variable; the file says how.

   Then check, from a session in that repository, that the agent can list tabs, open pages, and use each account without Google asking to verify. If that repository is public, the file explains how to keep the address out of it.

## When a page needs a person

The agent does not get past CAPTCHAs, sign-ins, "verify it's you" checks, or final submits, payments, and signatures. It calls `hand_to_person`, which brings that tab to the front of the box's browser, and gives you a link to the box with what to do. Open it on any computer or phone, do that step in the web desktop, and tell Claude you are done; it checks the page and carries on. Nothing waits on you being at the box's computer, as long as it is on.

If Google signs the box out, turn agent access off at `https://<address>/box/agent` before signing back in, then on again.

## Files

The box keeps one folder for files, `/config/box/mcp-output/files` in its volume:

- **Downloads** land there, whether you or an agent download them. Chromium's policy sets it as the download folder.
- **Uploads:** the Playwright tools' `browser_file_upload` reads only inside `/config/box/mcp-output`, so an agent can upload anything in this folder to a website, such as a downloaded PDF into Google Drive.
- **In and out:** `https://<address>/box/files`, with the MCP login, lets an agent list the folder, download or upload a file of up to 100 MB, and delete one. That is how files move between a cloud agent and the box. It answers 503 while agent access is off.

Nothing else on the computer is reachable this way: one folder, plain file names only.

The Playwright tools also write a page snapshot, screenshot, or console log to `/config/box/mcp-output` for many of their steps. The box deletes those after 14 days (set `BOX_KEEP_DAYS` in `.env` to change it). Files in the files folder are yours and stay until you delete them, or until `./box clean` deletes those older than 14 days (`./box clean 30` for 30). Downloads from before this change are in `/config/Downloads`; delete them in the web desktop's file manager or move them across.

## Google Workspace (Drive, Docs, Sheets)

Optional. Besides the browser, the box can run a Google Workspace MCP server for the Google accounts you choose, so an agent reads and edits Drive files, Docs, and Sheets through their APIs instead of the web pages. It is [workspace-mcp](https://github.com/taylorwilsdon/google_workspace_mcp), pinned with every package it needs checked against a hash, in a second container (`gws`) that has no port of its own. The agent reaches it at `https://<address>/gws/mcp`, with the MCP login, and only while agent access is on. One server serves every account: each tool call names the account to act as, in `user_google_email`, so adding an account adds no tools to the agent's context.

Each account is approved once, in the box's browser. Its sign-in (a refresh token) stays in the `<name>-gws` volume on the box's computer and renews itself, so no agent session ever signs in.

1. **Make an OAuth client in Google Cloud**, once per box, as a Google account that will use it (for Google Workspace, any account in the organization). Use your own browser, not the box's: agents can read the box's screen and its downloads, and step 4 shows the client's secret. At [console.cloud.google.com](https://console.cloud.google.com):
   1. Create a project, such as `browser-box-mcp`.
   2. Under *APIs & Services → Library*, enable the **Google Drive API**, **Google Docs API**, and **Google Sheets API**.
   3. Under *Google Auth Platform*, choose *Get started*: an app name, a support email, and **Audience: Internal**. Internal lets only your organization's accounts use the client, and needs no review by Google. (A personal Gmail account cannot choose Internal: choose External, add the account as a test user, and *Publish app*; in *Testing* Google ends the sign-in after 7 days.)
   4. Under *Clients*, *Create client*, **Application type: Desktop app**. Leave the dialog that shows the new client open: Google shows the client's secret only there, once. (If it was closed first, open the client, choose *Add secret*, copy that one, and delete the old secret once the box works.)
2. **Install the client, then add each account:** on the box's computer,

   ```bash
   cd ~/browser-box && ./box gws client
   ```

   asks for the client ID and secret: copy each from Google's dialog and paste it (the secret is not shown as you paste). The box writes them into the `<name>-gws` volume, readable only by the `gws` container, and never into its browser or files folder. To install a downloaded client JSON instead, give its path, `./box gws client FILE`, and delete the file afterwards. Then, for each account,

   ```bash
   ./box gws add <email>
   ```

   such as `./box gws add me@example.com`. The first one also restarts the browser once, to route the server's address, and it reopens its tabs.
3. **Approve each account's access, once:** the account must be signed in to Google in the box's browser (Install, step 7). Then

   ```bash
   ./box gws auth <email>
   ```

   opens Google's approval page in the box's browser. In the box, choose the account if asked, check the access listed (see, edit, create, and delete Drive files, Docs, and Sheets; the account's email address), and choose *Allow*. The page then says the authentication succeeded, and `./box gws` shows the account as approved. An agent connected to the box can do this step up to the approval page, and hand that page to you.
4. **Connect the agent:** `./box handoff` adds the server to `agent-handoff.md`. In Claude Code, it is one more entry in `.mcp.json`, with the same login as the other two: `"gws": { "type": "http", "url": "https://<address>/gws/mcp" }`.

Notes:
- **What it can do:** the server acts as whichever approved account a call names, with that account's access to Drive, shared drives included, Docs, and Sheets. Tools that change who a file is shared with are left out; set `BOX_GWS_DISABLED_TOOLS=` (empty) in `.env` to offer them, or list other tools to leave out. `BOX_GWS_TOOLS` adds other services, such as `gmail` or `calendar`, after the APIs are enabled; approve each account again afterwards, since that asks for more access.
- **Adding an account later** needs only steps 2 (`./box gws add`) and 3: the client is installed once per box. An Internal client serves only its organization's accounts, so a personal Gmail account cannot use it; to add one, switch the project's audience to External and add the account as a test user (see step 1).
- **The approval link works only in the box's browser:** Google sends the browser back to `http://localhost:<port>`, which inside the box reaches the server's OAuth callback and nothing else.
- **Taking access away:** `./box gws remove <email>` deletes the stored sign-in. To end Google's side too, remove the app at [myaccount.google.com/connections](https://myaccount.google.com/connections) while signed in as that account. A Google Workspace admin can also block or limit the client in the Admin console.
- **If a tool says Google authentication is needed,** the approval was never given, was withdrawn, or the account's password changed: run `./box gws auth <email>` again.

## Commands

| Command | What it does |
|---|---|
| `./box setup [--local-only]` | First run, or repair |
| `./box up`, `./box down` | Start, stop; volumes are kept |
| `./box status` | Containers, whether it answers locally and at its address, agent access, recipe version, last boot |
| `./box agent off`, `./box agent on` | Turn agent access off (needed while signing in to Google) and on; the same as the switch at `/box/agent` |
| `./box new-secrets [desktop\|mcp]` | Replace a lost or leaked login, and show the new one |
| `./box new-tunnel` | Replace the tunnel, same address |
| `./box handoff` | Write `agent-handoff.md` again, for an agent to connect to and use the box |
| `./box update [FILE]` | Newest recipe (or a downloaded `browser-box.tar.gz`), rebuild, restart |
| `./box logs` | Follow the logs |
| `./box clean [DAYS]` | Delete agent tool output and files-folder files (downloads) older than DAYS days, 14 if not given |
| `./box gws` | Show the Google Workspace server's address, its accounts, and whether each is approved |
| `./box gws add EMAIL`, `./box gws remove EMAIL` | Add an account to the Google Workspace server, or remove one and its stored sign-in |
| `./box gws auth EMAIL` | Open Google's approval page for that account in the box's browser |
| `./box gws client [FILE]` | Install the OAuth client: asks for its ID and secret, or reads a client JSON from FILE. Deletes any client file left in the box's files folder |

## Where the secrets are

| What | Where | Notes |
|---|---|---|
| Browser sign-ins | `<name>-profile` volume | The thing to protect. Readable by anyone who can use Docker on that computer |
| Desktop and MCP logins | Your password manager (and the text file, if setup made one); the MCP login also wherever the agent keeps it | The box keeps only one-way hashes, in `.env` |
| Tunnel credentials | `<name>-tunnel` volume | Only run this one tunnel. Never in the folder |
| Google Workspace sign-ins and OAuth client | `<name>-gws` volume | One refresh token per account, readable only by the `gws` container's user. Never in the folder |
| Cloudflare sign-in | Nowhere | Made during setup or `new-tunnel`, deleted right after |

Docker restarts the box after a reboot without anyone present, so whatever it needs at start has to be readable on that computer. That is why the tunnel credentials sit beside the profile, the one place that must be protected anyway. Turn on the computer's disk encryption (FileVault on macOS; BitLocker, or *Device encryption* on Windows Home) to protect both at rest.

## If something is lost

| Lost | Do | What changes |
|---|---|---|
| Desktop login | `./box new-secrets desktop` | Nothing in the browser |
| MCP login | `./box new-secrets mcp`, then give the agent the new one (in Claude Code on the web, the environment's network secret) | Nothing in the browser |
| Tunnel credentials, or a leak suspected | `./box new-tunnel` (one Cloudflare sign-in) | Old tunnel deleted; same address; the agent's settings unchanged |
| The folder | Get the box again, copy `.env.example` to `.env`, set the same `BOX_NAME` and `BOX_HOSTNAME`, run `./box setup` | Finds both volumes: the same browser and tunnel; new logins |
| The profile volume | Sign in to the accounts again | A new browser to Google |

## If something goes wrong

Start with `./box status`, then `./box logs`.

| What you see | Do |
|---|---|
| "Docker is not installed" or "not running" | Start Docker Desktop (or the docker service). On Windows, check that *Resources → WSL integration → Ubuntu* is on. |
| The build fails with "parent snapshot ... does not exist" or another build-cache error | Docker's saved build steps are out of step with its images. Run `docker builder prune -af`, then the same `./box` command again. Volumes and sign-ins are untouched. |
| "permission denied" talking to Docker, on Linux | Run `sudo usermod -aG docker "$USER"`, then sign out and back in. |
| "port is already allocated", or nothing at `localhost:8080` | Another program uses the port. Set `BOX_LOCAL_PORT` in `.env` to another, such as `8081`, then `./box up`. |
| Setup says the address is already in use | Something on the domain already has that name. Choose another, or remove that DNS record first if it is a leftover from an earlier box. |
| The browser says the address's connection is not secure | The address is more than one level below the domain. Set `BOX_HOSTNAME` in `.env` to one like `browserbox-<name>.<domain>` and run `./box new-tunnel`. |
| The desktop lags or freezes at the address | Try `http://localhost:8080` on the box's computer. Smooth there means the box is fine and the trouble is the path through the internet: the home upload (the stream leaves home on it) or the tunnel reconnecting (`docker logs -t <name>-tunnel-1`). At the box's computer, use `localhost` instead of the address. The desktop starts at 30 frames a second; a rate set in its sidebar is kept by that browser for that address, so `localhost` can run 60 and the address 30. |
| The address shows Cloudflare error 1033, or does not answer while `localhost` does | The tunnel is not connected. Check `./box status`; if the tunnel container is running and it still fails, `./box new-tunnel`. |
| Setup stopped partway, or the Cloudflare sign-in timed out | Run `./box setup` again; it keeps what is done. |
| The agent's browser tools fail to connect | The computer is asleep or off, Docker is not running, or agent access is off (`/box/agent` or `./box agent on`). |
| A blank window with only a back arrow, after *Add profile* or signing in to Chromium itself | Chromium cannot sign in to the browser; the Google sign-in itself is fine. Restart Chromium by turning agent access off (and on again later), then sign in on the website instead (Install, step 7). `./box update` brings the version that turns that option off. |
| Google asks to verify, or refuses a sign-in | Sign in with agent access off, from the computer's usual network. |

## Removing a box

This deletes the box's sign-ins for good.

1. In the box's folder, `./box down`.
2. Delete its volumes, where `<name>` is `BOX_NAME` in `.env`: `docker volume rm <name>-profile <name>-tunnel <name>-gws`.
3. In the Cloudflare dashboard, delete the tunnel named `<name>` (under *Networks → Tunnels*), the DNS record for its address, and its two Access applications if you made them.
4. Delete the folder, the box's logins in your password manager, and the MCP login and `.mcp.json` entries wherever an agent used it.

## Keeping Google from seeing a new device

Google locks or challenges accounts that seem to sign in from new devices or places, which also hits everyone else using a shared account.

- **Same device:** the profile lives in the `<name>-profile` volume. It is marked external, so no `docker compose` command deletes it, and rebuilds and updates keep it.
- **Same place:** the box's outgoing address is the computer's internet connection. Run it on a computer that stays home, so Google sees the network you already sign in from.
- **One copy only:** never run a box with real accounts on a second computer, and never copy its volume. Two copies on one tunnel would also split the agent's connections between them.
- **Watch it:** every start adds a line, shown by `./box status` and at `/box/boot-log` (MCP login), with the outgoing address, where it appears to be, whether the volume is the original, and the Chromium version.

## Updating

`./box update` pulls the repository in a clone, or downloads the newest package otherwise; `./box update path/to/browser-box.tar.gz` uses a file you downloaded. It replaces the recipe files, keeps `.env` and both volumes, rebuilds, and restarts, so sign-ins carry over and only the Chromium version changes, like a normal browser update.

## Several boxes

Each box is its own folder with its own name, volumes, logins, tunnel, and address, such as `browserbox-work.example.com` and `browserbox-family.example.com`. Separate addresses also keep the boxes' web desktops apart in your browser. Give each a different `BOX_LOCAL_PORT` in `.env` if two run on one computer. Give each box's MCP login only to the agent, or Claude environment, for its repository, so each reaches only its own box. Boxes on one computer share its home address, which is normal for several browsers in one household.

## Rules for agents in a box

The box gives these to the agent itself, as the instructions of its `browser-box-person` server:

- Act only in tabs the agent opened unless asked to use an existing one; reading open tabs is fine.
- Never sign out, change passwords or security settings, or read passwords out of a password manager.
- Fill forms but stop before submitting a payment, signature, or attestation; a person does that step.
- At a CAPTCHA, sign-in, "verify it's you" check, or anything only the account owner should do, call `hand_to_person` and wait, rather than trying to get past it.
- Never ask anyone for a password in the chat.

## Security notes

- With the Google Workspace server, the MCP login also reads and edits each approved account's Drive, Docs, and Sheets while agent access is on. Their refresh tokens sit in the `<name>-gws` volume, protected like the profile; `./box gws remove` deletes one, and the account's Google settings withdraw it.
- Anyone with the desktop login controls every account signed in to the box, and the desktop includes a terminal with root access inside the container. Treat that login as the keys to all of them.
- Without Cloudflare Access (Install, step 5), the address is public and guarded only by the two logins. They are 40 random characters each, so guessing them is not a realistic attack; Access also keeps everyone else from reaching the login prompt at all.
- The switch page accepts a change only from itself, so another website cannot use a remembered desktop login to flip it.
- Chromium's debugging port listens only inside the container, and only while agent access is on. The helper behind `/box/agent`, `/box/mcp`, and `/box/files` listens on a private socket that the browser cannot reach.
- `/box/files` reaches one folder only: it takes a plain file name, refuses slashes and hidden names, and writes each upload under a hidden name before moving it into place. Anyone with the MCP login can read, replace, or delete what is in that folder, including your downloads, so leave nothing there that the agent should not see.

## Parts

| Path | Role |
|---|---|
| `box` | Sets up and runs everything |
| `Dockerfile` | linuxserver.io Chromium web desktop + Playwright MCP + Caddy |
| `compose.yaml` | The box and its tunnel; both volumes; local port bound to this computer only |
| `.env.example` | Template for `.env`, which `./box setup` fills in and git ignores |
| `root/usr/bin/wrapped-chromium` | Starts Chromium with the persistent profile; debugging port on 127.0.0.1 only while agent access is on; starts it again when the access switches |
| `root/etc/chromium/policies/managed/browser-box.json` | Turns off Chromium's own sign-in (sync) and *Add profile*, which cannot work here or would hide accounts from the agent; sets the download folder to the files folder |
| `root/usr/bin/box-agent` | Turns agent access on or off (kept in the profile volume) and restarts Chromium to match |
| `root/usr/bin/box-clean` | Deletes agent tool output, and with `--files` files-folder files, older than a number of days |
| `root/usr/local/lib/box/helper.js` | The switch page at `/box/agent`, the `hand_to_person` tool at `/box/mcp`, and the files folder at `/box/files` |
| `root/etc/caddy/Caddyfile` | Front door: `/mcp`, `/box/mcp`, `/box/files`, `/box/boot-log`, and `/gws/mcp` need the MCP login, everything else the desktop login, each checked against its hash |
| `root/custom-cont-init.d/55-box-gws` | Writes the front door's route to the Google Workspace server, and its OAuth callback on the box's own localhost |
| `gws/` | The Google Workspace container: its image, the hash-pinned workspace-mcp packages, and `run`, which starts the server for the listed accounts |
| `root/custom-cont-init.d/50-box-identity-log` | Appends the per-start identity line |
| `root/custom-cont-init.d/60-box-files` | Makes the files folder before Chromium starts |
| `root/custom-services.d/` | Runs Caddy, Playwright MCP (only while agent access is on), the helper, and the daily cleanup of agent tool output |
| `smoke-test.sh` | Runs a throwaway copy of an image and checks the logins, agent access to Chromium, the hand-over tool, the files folder, the cleanup, the access switch, restart persistence, and that no password lands on the volume |
| `box-release` | Only in the download: where and when it was packaged |
| `.github/workflows/test.yml` | Packages the box, tests the unpacked package, and on `main` publishes it as the latest release |
