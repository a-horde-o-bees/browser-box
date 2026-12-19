# Browser Box

A persistent Chromium for one set of web accounts, run in Docker on a computer at home. People use it through a web desktop; AI agents such as Claude Code use it through MCP. Its sign-ins stay out of your own Chrome profiles, and only an agent holding the box's MCP login can reach it.

With that one login, an agent gets:

- **The browser** (`/mcp`): Playwright MCP, driving the same Chromium you see.
- **A hand-over tool** (`/box/mcp`): `hand_to_person` brings a tab to the front and gives you a link, for CAPTCHAs, sign-ins, and final submits.
- **A files folder** (`/box/files`): files in and out of the browser's downloads and uploads.
- **Google Workspace** (`/gws/mcp`, optional): Drive, Docs, and Sheets through Google's APIs, for the accounts you approve.

Each box starts as a fresh browser and keeps its sign-ins across restarts and updates. For another set of accounts, run another box.

**Status:** pilot. Tested on GitHub on every change.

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

- **Containers:** the box; `cloudflared`, which connects out to Cloudflare, so no router changes or open ports; and `gws`, once you add a Google Workspace account. `./box setup --local-only` leaves out the tunnel.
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
4. **Check it:** open `http://localhost:8080` on that computer (on Windows, in a Windows browser), or the address from elsewhere, and sign in with the desktop login.
5. **Make the address private** (recommended). Otherwise anyone who learns the address reaches the login prompt. Cloudflare Access, free for up to 50 people, adds an email check. In the Cloudflare dashboard, under *Zero Trust → Access controls → Applications*:
   1. *Create new application → Self-hosted and private → Add public hostname*, with the box's address and no path. Add a policy with *Action: Allow* and an *Include* rule of *Emails*, listing the people who use the box.
   2. Create a second application the same way for the agents' paths: the box's address with the paths `mcp`, `box/mcp`, `box/files`, `box/boot-log`, and `gws/mcp`. Give it a policy with *Action: Bypass* and *Include: Everyone*. Agents cannot answer the email check, and these paths still need the MCP login.

   The address then asks for a code sent to your email, then for the desktop login. To add or remove people later, edit the first application's policy.
6. **Check the box keeps its identity,** before adding accounts. Restart the box and the computer a few times over a few days. After each start, `./box status` should show the same `volume_created`, `profile_present=yes` after the first, and your home address.
7. **Sign in to the accounts:**
   1. **Turn agent access off,** at `https://<address>/box/agent` (desktop login; works on a phone) or with `./box agent off`. Google has refused sign-ins from browsers open to automation. Chromium restarts and reopens its tabs.
   2. **Sign in, in the web desktop.** Set Chromium to *Continue where you left off*, then sign in to each account on its website. For Google, sign in at `gmail.com`, and add more accounts with your picture, then *Add another account*. Signing in to Chromium itself (sync) and *Add profile* are turned off, so everything stays in the one profile the agent uses. Password-manager extensions from the Chrome Web Store work; set the auto-lock to suit restarts.
   3. **Turn agent access back on,** with the same switch or `./box agent on`.
8. **Connect an agent.** Setup writes `agent-handoff.md` in the box's folder; `./box handoff` writes it again, for example after adding Google Workspace. It holds no password. Give it to an agent in a session for the repository the box serves: it explains the box, the MCP servers to add, the rules, and how to get the MCP login without it appearing in a chat. If that repository is public, it also says how to keep the address out of it. On Windows, `explorer.exe .` opens the folder.

   In Claude Code on the web, Claude asks you to save the MCP login in a secure form, as the environment's network secret for the box's address, and adds to `.mcp.json`: `browser-box` (`/mcp`), `browser-box-person` (`/box/mcp`), and `gws` (`/gws/mcp`) if set up. Other MCP clients send the MCP login as an `Authorization` header; the file says how.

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

## Google Workspace (optional)

An MCP server for Drive, Docs, and Sheets through Google's APIs, for the Google accounts you choose. It is [workspace-mcp](https://github.com/taylorwilsdon/google_workspace_mcp), every package pinned by hash, in its own container (`gws`) with no port of its own. Agents reach it at `/gws/mcp` with the MCP login, while agent access is on. One server serves every account; each tool call names the account in `user_google_email`. Each account is approved once, in the box's browser, and its refresh token stays in the `<name>-gws` volume and renews itself.

1. **Make an OAuth client in Google Cloud,** once per box, signed in as an account that will use it. Use your own browser, not the box's: agents can read the box's screen, and step 4 shows the client's secret. At [console.cloud.google.com](https://console.cloud.google.com):
   1. Create a project, such as `browser-box-mcp`.
   2. Under *APIs & Services → Library*, enable the **Google Drive API**, **Google Docs API**, and **Google Sheets API**.
   3. Under *Google Auth Platform*, choose *Get started*: an app name, a support email, and **Audience: Internal**, which admits only your organization's accounts and needs no review by Google. A personal Gmail account must choose External, add itself as a test user, and *Publish app*; in *Testing*, Google ends the sign-in after 7 days.
   4. Under *Clients*, *Create client*, with **Application type: Desktop app**. Keep the dialog that follows open: it is the only place Google shows the secret. (If it closed, open the client, choose *Add secret*, and delete the old secret once the box works.)
2. **Install the client, then add each account,** on the box's computer:

   ```bash
   cd ~/browser-box && ./box gws client
   ```

   Paste the client ID and secret from Google's dialog; the secret is not shown as you paste. They go into the `<name>-gws` volume only, never the browser or the files folder. To install a downloaded client JSON instead, run `./box gws client FILE`, then delete the file. Then, for each account:

   ```bash
   ./box gws add me@example.com
   ```

   The first account restarts the browser once, which reopens its tabs.
3. **Approve each account,** once. The account must be signed in to Google in the box's browser (Install, step 7). Then

   ```bash
   ./box gws auth me@example.com
   ```

   opens Google's approval page in the box's browser. There, choose the account, check the access listed, and choose *Allow*. `./box gws` then shows the account as approved. An agent can do this step up to the approval page and hand that page to you.
4. **Connect the agent:** `./box handoff` adds the server to `agent-handoff.md`. In `.mcp.json` it is one more entry, with the same login: `"gws": { "type": "http", "url": "https://<address>/gws/mcp" }`.

- **What it can do:** act as any approved account on its Drive (shared drives included), Docs, and Sheets. Tools that change who a file is shared with are left out; set `BOX_GWS_DISABLED_TOOLS=` (empty) in `.env` to offer them, or list other tools to leave out. `BOX_GWS_TOOLS` adds services such as `gmail` or `calendar` once their APIs are enabled; approve each account again afterwards.
- **Adding an account later:** steps 2 (`./box gws add`) and 3. An Internal client serves only its organization; for a personal Gmail account, switch the project's audience to External and add the account as a test user.
- **The approval link works only in the box's browser,** because Google sends it back to the box's own `localhost`.
- **Removing an account:** `./box gws remove EMAIL` deletes its stored sign-in. To end Google's side too, remove the app at [myaccount.google.com/connections](https://myaccount.google.com/connections) while signed in as that account. A Google Workspace admin can also block or limit the client in the Admin console.
- **"Google authentication is needed"** from a tool means the approval was never given, was withdrawn, or the account's password changed: run `./box gws auth EMAIL` again.

## Commands

| Command | What it does |
|---|---|
| `./box setup [--local-only]` | First run, or finish or repair |
| `./box up`, `./box down` | Start, stop; volumes are kept |
| `./box status` | Containers, whether the box answers locally and at its address, agent access, recipe version, last boot |
| `./box agent off`, `./box agent on` | Turn agent access off (needed while signing in to Google) and on; the same as `/box/agent` |
| `./box new-secrets [desktop\|mcp]` | Replace a lost or leaked login, and show the new one |
| `./box new-tunnel` | Replace the tunnel, same address |
| `./box handoff` | Write `agent-handoff.md` again |
| `./box update [FILE]` | Get the newest recipe (or a downloaded `browser-box.tar.gz`), rebuild, restart |
| `./box logs` | Follow the logs |
| `./box clean [DAYS]` | Delete agent tool output and files-folder files older than DAYS days (14) |
| `./box gws` | The Google Workspace server's address, its accounts and whether each is approved, and its OAuth client |
| `./box gws add EMAIL`, `./box gws remove EMAIL` | Add an account, or remove one and its stored sign-in |
| `./box gws auth EMAIL` | Open Google's approval page for that account in the box's browser |
| `./box gws client [FILE]` | Install or replace the OAuth client: asks for its ID and secret, or reads a client JSON. Deletes any client file left in the files folder |

## Where the secrets are

| What | Where | Notes |
|---|---|---|
| Browser sign-ins | `<name>-profile` volume | The thing to protect. Readable by anyone who can use Docker on that computer |
| Desktop and MCP logins | Your password manager (and the text file, if setup made one); the MCP login also wherever an agent keeps it | The box keeps only one-way hashes, in `.env` |
| Tunnel credentials | `<name>-tunnel` volume | Never in the folder |
| Google Workspace OAuth client and sign-ins | `<name>-gws` volume | One refresh token per account, readable only by the `gws` container. Never in the folder |
| Cloudflare sign-in | Nowhere | Made during setup or `new-tunnel`, deleted right after |

The box restarts after a reboot with no one present, so what it needs at start sits in volumes on that computer. Turn on the computer's disk encryption (FileVault on macOS; BitLocker, or *Device encryption* on Windows Home) to protect them at rest.

## If something is lost

| Lost | Do | What changes |
|---|---|---|
| Desktop login | `./box new-secrets desktop` | Nothing in the browser |
| MCP login | `./box new-secrets mcp`, then give the agent the new one (in Claude Code on the web, the environment's network secret) | Nothing in the browser |
| Tunnel credentials, or a leak suspected | `./box new-tunnel` (one Cloudflare sign-in) | Old tunnel deleted; same address; the agent's settings unchanged |
| The folder | Get the box again, copy `.env.example` to `.env`, set the same `BOX_NAME` and `BOX_HOSTNAME`, run `./box setup` | Finds the volumes: the same browser and tunnel; new logins. Add Google Workspace accounts again with `./box gws add` |
| The `<name>-gws` volume | `./box gws client`, then `./box gws auth EMAIL` for each account | Nothing in the browser |
| The profile volume | Sign in to the accounts again | A new browser to Google |

## If something goes wrong

Start with `./box status`, then `./box logs`.

| What you see | Do |
|---|---|
| "Docker is not installed" or "not running" | Start Docker Desktop (or the docker service). On Windows, check *Resources → WSL integration → Ubuntu*. |
| The build fails with "parent snapshot ... does not exist" or another build-cache error | Run `docker builder prune -af`, then the same `./box` command again. Volumes and sign-ins are untouched. |
| "permission denied" talking to Docker, on Linux | Run `sudo usermod -aG docker "$USER"`, then sign out and back in. |
| "port is already allocated", or nothing at `localhost:8080` | Another program or box uses the port. Set `BOX_LOCAL_PORT` in `.env` to another, such as `8081`, then `./box up`. |
| Setup says the address is already in use | Something on the domain already has that name. Choose another, or remove that DNS record first if it is left from an earlier box. |
| The browser says the address's connection is not secure | The address is more than one level below the domain. Set `BOX_HOSTNAME` in `.env` to one like `browserbox-<name>.<domain>`, then `./box new-tunnel`. |
| The desktop lags or freezes at the address | Try `localhost` on the box's computer. Smooth there means the box is fine and the trouble is the path through the internet: the home upload, which carries the stream, or the tunnel reconnecting (`docker logs -t <name>-tunnel-1`). At the box's computer, use `localhost`. The desktop starts at 30 frames a second; a rate set in its sidebar is kept by that browser for that address, so `localhost` can run 60 and the address 30. |
| The address shows Cloudflare error 1033, or does not answer while `localhost` does | The tunnel is not connected. Check `./box status`; if the tunnel container is running and it still fails, `./box new-tunnel`. |
| Setup stopped partway, or the Cloudflare sign-in timed out | Run `./box setup` again; it keeps what is done. |
| The agent's browser tools fail to connect | The computer is asleep or off, Docker is not running, or agent access is off (`/box/agent` or `./box agent on`). |
| A blank window with only a back arrow, after *Add profile* or signing in to Chromium itself | Turn agent access off (and later on) to restart Chromium, then sign in on the website instead (Install, step 7). `./box update` brings the version that turns that option off. |
| Google asks to verify, or refuses a sign-in | Sign in with agent access off, from the computer's usual network. |

## Removing a box

This deletes the box's sign-ins for good.

1. In the box's folder, `./box down`.
2. Delete its volumes, where `<name>` is `BOX_NAME` in `.env`: `docker volume rm <name>-profile <name>-tunnel <name>-gws`.
3. In the Cloudflare dashboard, delete the tunnel named `<name>` (*Networks → Tunnels*), the DNS record for its address, and its Access applications if you made them.
4. If it used Google Workspace: remove the app at [myaccount.google.com/connections](https://myaccount.google.com/connections) for each account, and delete the OAuth client, or its project, in Google Cloud console.
5. Delete the folder, the logins in your password manager, and the MCP login and `.mcp.json` entries wherever an agent used them.

## Keeping Google from seeing a new device

Google challenges or locks accounts that seem to sign in from a new device or place, which also affects everyone else using a shared account.

- **Same device:** the profile lives in the `<name>-profile` volume, which no `docker compose` command deletes and rebuilds and updates keep.
- **Same place:** the box goes out through the computer's internet connection, so run it on a computer that stays home.
- **One copy only:** never run a box with real accounts on a second computer, and never copy its volume. Two copies on one tunnel would also split the agent's connections between them.
- **Watch it:** every start adds a line, shown by `./box status` and at `/box/boot-log` (MCP login): the outgoing address, where it appears to be, whether the volume is the original, and the Chromium version.

## Updating

`./box update` pulls the repository in a clone, or downloads the newest package; `./box update FILE` uses a package you downloaded. It keeps `.env` and the volumes, rebuilds, and restarts, so sign-ins carry over and only the Chromium version changes.

## Several boxes

Each box has its own folder, name, volumes, logins, tunnel, and address, such as `browserbox-work.example.com` and `browserbox-family.example.com`. On one computer:

- **Ports:** each box needs its own `BOX_LOCAL_PORT` in `.env` (8080, 8081, and so on), set before `./box setup`. They are not picked automatically.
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

## Security notes

- Anyone with the desktop login controls every account signed in to the box, and the desktop includes a terminal with root access inside the container. Treat that login as the keys to all of them.
- The MCP login drives the browser, reads and replaces what is in the files folder (your downloads included), and, with Google Workspace, reads and edits each approved account's Drive, Docs, and Sheets, all while agent access is on.
- Without Cloudflare Access (Install, step 5), the address is public and guarded only by the two logins, 40 random characters each. Access also keeps everyone else from reaching the login prompt.
- The switch page accepts a change only from itself, so another website cannot use a remembered desktop login to flip it.
- Chromium's debugging port listens only inside the container, and only while agent access is on. The helper behind `/box/agent`, `/box/mcp`, and `/box/files` listens on a private socket that the browser cannot reach.
- `/box/files` reaches one folder only: it takes a plain file name, refuses slashes and hidden names, and writes each upload under a hidden name before moving it into place.

## Parts

| Path | Role |
|---|---|
| `box` | Sets up and runs everything |
| `Dockerfile` | linuxserver.io Chromium web desktop + Playwright MCP + Caddy |
| `compose.yaml` | The box, its tunnel, and the `gws` container; the volumes; the local port, bound to this computer only |
| `.env.example` | Template for `.env`, which `./box setup` fills in and git ignores |
| `gws/` | The Google Workspace container: its image, the hash-pinned workspace-mcp packages, and `run`, which starts the server for the listed accounts |
| `root/usr/bin/wrapped-chromium` | Starts Chromium with the persistent profile; debugging port on 127.0.0.1 only while agent access is on; starts it again when the access switches |
| `root/etc/chromium/policies/managed/browser-box.json` | Turns off Chromium's own sign-in (sync) and *Add profile*; sets the download folder to the files folder |
| `root/usr/bin/box-agent` | Turns agent access on or off (kept in the profile volume) and restarts Chromium to match |
| `root/usr/bin/box-clean` | Deletes agent tool output, and with `--files` files-folder files, older than a number of days |
| `root/usr/local/lib/box/helper.js` | The switch page at `/box/agent`, the `hand_to_person` tool at `/box/mcp`, and the files folder at `/box/files` |
| `root/etc/caddy/Caddyfile` | Front door: `/mcp`, `/box/mcp`, `/box/files`, `/box/boot-log`, and `/gws/mcp` need the MCP login, everything else the desktop login, each checked against its hash |
| `root/custom-cont-init.d/` | Start-up steps: the per-start identity line, the front door's Google Workspace route and OAuth callback, and the files folder |
| `root/custom-services.d/` | Runs Caddy, Playwright MCP (only while agent access is on), the helper, and the daily cleanup of agent tool output |
| `smoke-test.sh` | Runs a throwaway copy of an image and checks the logins, agent access to Chromium, the hand-over tool, the files folder, the cleanup, the access switch, restart persistence, and that no password lands on the volume |
| `box-release` | Only in the download: where and when it was packaged |
| `.github/workflows/test.yml` | Packages the box, tests the unpacked package, and on `main` publishes it as the latest release |
