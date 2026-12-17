# Browser Box

A separate, persistent Chromium for one set of web accounts, run in Docker on a computer you choose. People use it through a web desktop. Claude sessions use it through Playwright MCP. Sign-ins stay out of your own Chrome profiles, and Claude's access stays with the one Claude environment that holds the box's login.

Each box starts as a fresh browser. Sign in to whatever accounts it should hold; it keeps them across restarts and updates. For a different set of accounts, run another box.

**Status:** pilot. Tested on GitHub on every change; not yet run on a home computer.

## How it fits together

```
your browser ──localhost:8080──┐
                               ├─ Caddy ─┬─ web desktop (desktop login) ────── Chromium ── volume: profile, sign-ins
Claude session ─ Cloudflare ───┘         ├─ /box/agent (desktop login): Claude's access on/off ─┤
                 Tunnel                  ├─ /mcp (MCP login) ─ Playwright MCP ──────────────────┤
                                         └─ /box/mcp (MCP login) ─ hand_to_person ──────────────┘
```

- **The computer** runs two containers: the box, and `cloudflared`, which connects out to Cloudflare. No router changes or open ports. `./box setup --local-only` leaves the tunnel out, for a box used only on that computer.
- **The address** is one name on a domain in your Cloudflare account, `browserbox-<box name>.<domain>`, such as `browserbox-work.example.com`. Setup adds only that one DNS record; nothing else on the domain changes.
- **You** open `http://localhost:8080` on that computer, or the box's address from anywhere, phones included.
- **Claude** reaches `https://<address>/mcp` to drive the browser and `https://<address>/box/mcp` to hand a page to a person. The Claude environment holds the MCP login as a network secret for that address, and the repository's `.mcp.json` names the address. Sessions in other environments have no login and are refused.
- **Availability:** whenever that computer is on and Docker is running. When it is off or asleep, Claude's browser tools fail to connect; nothing else breaks.

## What you need

- **A computer that stays home and stays on.** Google sees the box at that computer's internet connection, and Claude reaches it only while the computer is awake. A desktop, or a laptop that stays plugged in at home, works. It needs about 4 GB of memory free for the box.
- **Docker**, and on Windows also WSL (Ubuntu). Step 1 below installs them.
- **A Cloudflare account with a domain on it** (its DNS run by Cloudflare), for reaching the box from anywhere and for Claude. Not needed for a box used only on that computer (`./box setup --local-only`).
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
   - makes two logins and shows them once, together: the **desktop login** (username `box`), for you in a browser, and the **MCP login** (username `mcp`), which Claude uses for `/mcp` and `/box/mcp`. **Save both in your password manager.** Setup also offers to add them to a text file outside the box's folder, such as `~/browserbox-<name>-logins.txt`; otherwise the box keeps only one-way hashes of them. If you miss them, `./box new-secrets` makes new ones;
   - shows a long `https://dash.cloudflare.com/...` link: copy all of it (it may wrap across lines; in Windows Terminal, select it and press Ctrl+Shift+C), open it in a browser, sign in, and pick the domain. Setup creates the tunnel and adds the address, then deletes that Cloudflare sign-in;
   - starts the box and prints its addresses.

   Running `./box setup` again repairs and keeps what exists.
4. **Open the box to check it works.** On that computer, go to `http://localhost:8080` (on Windows, in your Windows browser) and sign in with the desktop login; from anywhere else, `https://<address>`.
5. **Make the address private, so nobody else even reaches the login** (recommended). Anyone who learns the address can reach the box's login prompt. Cloudflare Access, free for up to 50 people, puts an email check in front of it, while Claude's paths stay behind Claude's own login. In the Cloudflare dashboard, go to *Zero Trust → Access controls → Applications*, then:
   1. **Guard the whole address with your email.** Select *Create new application → Self-hosted and private → Add public hostname*, and enter the box's address with no path. Create a policy with *Action: Allow* and an *Include* rule of *Emails*, listing the addresses of the people who use the box. Save the application.
   2. **Let Claude's paths through to the MCP login.** Create a second application the same way, with three public hostnames: the box's address with the paths `mcp`, `box/mcp`, and `box/boot-log`. Create a policy with *Action: Bypass* and an *Include* rule of *Everyone*. Save it. Claude cannot answer Access's email check, and these paths still require the MCP login.

   Opening the box then asks first for a code sent to your email, then for the desktop login.
6. **Check the box keeps its identity, before any accounts** (while this is a pilot). Restart the box and the computer a few times over a few days. After each start, `./box status` shows that start's line: it should show the same `volume_created` every time, `profile_present=yes` after the first, and your home address.
7. **Sign in to the accounts the box will hold.**
   1. **Turn Claude's access off.** Google has refused sign-ins from browsers open to automation. Use the switch at `https://<address>/box/agent` (desktop login; it works from a phone), or on the computer:

      ```bash
      cd ~/browser-box && ./box agent off
      ```

      The browser restarts and reopens its tabs.
   2. **Sign in, in the web desktop.** Install your password manager's extension from the Chrome Web Store if you want it there, set Chromium to *Continue where you left off*, and sign in to the accounts. Chromium is not Google Chrome: websites, Google accounts, and Chrome Web Store extensions work, but *Sign in to Chrome* sync does not, so nothing arrives from your other Chrome profiles.
   3. **Turn Claude's access back on**, with the same switch or `./box agent on`.

   If you installed a password manager, note whether it needs unlocking after the next restart, and set its auto-lock to suit.
8. **Connect an agent to the box, so it can use the browser.** Setup writes `agent-handoff.md` in the box's folder (`./box handoff` writes it again). It holds no password: it tells an agent that has never heard of a browser box what the box is, its two MCP servers, how to get the MCP login without it appearing in a chat, the rules, and how to save a note about the box in the repository. Give it to the agent in a session for the repository this box serves, by pasting it in or attaching it. On Windows, `explorer.exe .` in the folder opens it in Windows.

   For Claude Code on the web, Claude asks you to save the MCP login (username `mcp`) in a secure form as the environment's network secret for the box's address, and adds the box to the repository's `.mcp.json` as two servers: `browser-box` (`/mcp`, which drives the browser) and `browser-box-person` (`/box/mcp`, which hands a page to a person). Other agents and MCP clients use the same two servers, sending the MCP login as an `Authorization` header from an environment variable; the file says how.

   Then check, from a session in that repository, that the agent can list tabs, open pages, and use each account without Google asking to verify. If that repository is public, the file explains how to keep the address out of it.

## When a page needs a person

Claude does not get past CAPTCHAs, sign-ins, "verify it's you" checks, or final submits, payments, and signatures. It calls `hand_to_person`, which brings that tab to the front of the box's browser, and gives you a link to the box with what to do. Open it on any computer or phone, do that step in the web desktop, and tell Claude you are done; it checks the page and carries on. Nothing waits on you being at the box's computer, as long as it is on.

If Google signs the box out, turn Claude's access off at `https://<address>/box/agent` before signing back in, then on again.

## Commands

| Command | What it does |
|---|---|
| `./box setup [--local-only]` | First run, or repair |
| `./box up`, `./box down` | Start, stop; volumes are kept |
| `./box status` | Containers, whether it answers locally and at its address, Claude's access, recipe version, last boot |
| `./box agent off`, `./box agent on` | Turn Claude's access off (needed while signing in to Google) and on; the same as the switch at `/box/agent` |
| `./box new-secrets [desktop\|mcp]` | Replace a lost or leaked login, and show the new one |
| `./box new-tunnel` | Replace the tunnel, same address |
| `./box handoff` | Write `agent-handoff.md` again, for an agent to connect to and use the box |
| `./box update [FILE]` | Newest recipe (or a downloaded `browser-box.tar.gz`), rebuild, restart |
| `./box logs` | Follow the logs |

## Where the secrets are

| What | Where | Notes |
|---|---|---|
| Browser sign-ins | `<name>-profile` volume | The thing to protect. Readable by anyone who can use Docker on that computer |
| Desktop and MCP logins | Your password manager (and the text file, if setup made one); the MCP login also in the Claude environment | The box keeps only one-way hashes, in `.env` |
| Tunnel credentials | `<name>-tunnel` volume | Only run this one tunnel. Never in the folder |
| Cloudflare sign-in | Nowhere | Made during setup or `new-tunnel`, deleted right after |

Docker restarts the box after a reboot without anyone present, so whatever it needs at start has to be readable on that computer. That is why the tunnel credentials sit beside the profile, the one place that must be protected anyway. Turn on the computer's disk encryption (FileVault on macOS; BitLocker, or *Device encryption* on Windows Home) to protect both at rest.

## If something is lost

| Lost | Do | What changes |
|---|---|---|
| Desktop login | `./box new-secrets desktop` | Nothing in the browser |
| MCP login | `./box new-secrets mcp`, then update the Claude environment's network secret | Nothing in the browser |
| Tunnel credentials, or a leak suspected | `./box new-tunnel` (one Cloudflare sign-in) | Old tunnel deleted; same address; Claude's settings unchanged |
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
| The address shows Cloudflare error 1033, or does not answer while `localhost` does | The tunnel is not connected. Check `./box status`; if the tunnel container is running and it still fails, `./box new-tunnel`. |
| Setup stopped partway, or the Cloudflare sign-in timed out | Run `./box setup` again; it keeps what is done. |
| Claude's browser tools fail to connect | The computer is asleep or off, Docker is not running, or Claude's access is off (`/box/agent` or `./box agent on`). |
| Google asks to verify, or refuses a sign-in | Sign in with Claude's access off, from the computer's usual network. |

## Removing a box

This deletes the box's sign-ins for good.

1. In the box's folder, `./box down`.
2. Delete its volumes, where `<name>` is `BOX_NAME` in `.env`: `docker volume rm <name>-profile <name>-tunnel`.
3. In the Cloudflare dashboard, delete the tunnel named `<name>` (under *Networks → Tunnels*), the DNS record for its address, and its two Access applications if you made them.
4. Delete the folder, the box's logins in your password manager, and the MCP login and `.mcp.json` entries in the Claude environment and repository that used it.

## Keeping Google from seeing a new device

Google locks or challenges accounts that seem to sign in from new devices or places, which also hits everyone else using a shared account.

- **Same device:** the profile lives in the `<name>-profile` volume. It is marked external, so no `docker compose` command deletes it, and rebuilds and updates keep it.
- **Same place:** the box's outgoing address is the computer's internet connection. Run it on a computer that stays home, so Google sees the network you already sign in from.
- **One copy only:** never run a box with real accounts on a second computer, and never copy its volume. Two copies on one tunnel would also split Claude's connections between them.
- **Watch it:** every start adds a line, shown by `./box status` and at `/box/boot-log` (MCP login), with the outgoing address, where it appears to be, whether the volume is the original, and the Chromium version.

## Updating

`./box update` pulls the repository in a clone, or downloads the newest package otherwise; `./box update path/to/browser-box.tar.gz` uses a file you downloaded. It replaces the recipe files, keeps `.env` and both volumes, rebuilds, and restarts, so sign-ins carry over and only the Chromium version changes, like a normal browser update.

## Several boxes

Each box is its own folder with its own name, volumes, logins, tunnel, and address, such as `browserbox-work.example.com` and `browserbox-family.example.com`. Separate addresses also keep the boxes' web desktops apart in your browser. Give each a different `BOX_LOCAL_PORT` in `.env` if two run on one computer. Save each box's MCP login only in the Claude environment for its repository, so each environment reaches only its own box. Boxes on one computer share its home address, which is normal for several browsers in one household.

## Rules for Claude in a box

The box gives these to Claude itself, as the instructions of its `browser-box-person` server:

- Act only in tabs Claude opened unless asked to use an existing one; reading open tabs is fine.
- Never sign out, change passwords or security settings, or read passwords out of a password manager.
- Fill forms but stop before submitting a payment, signature, or attestation; a person does that step.
- At a CAPTCHA, sign-in, "verify it's you" check, or anything only the account owner should do, call `hand_to_person` and wait, rather than trying to get past it.
- Never ask anyone for a password in the chat.

## Security notes

- Anyone with the desktop login controls every account signed in to the box, and the desktop includes a terminal with root access inside the container. Treat that login as the keys to all of them.
- Without Cloudflare Access (Install, step 5), the address is public and guarded only by the two logins. They are 40 random characters each, so guessing them is not a realistic attack; Access also keeps everyone else from reaching the login prompt at all.
- The switch page accepts a change only from itself, so another website cannot use a remembered desktop login to flip it.
- Chromium's debugging port listens only inside the container, and only while Claude's access is on. The helper behind `/box/agent` and `/box/mcp` listens on a private socket that the browser cannot reach.

## Parts

| Path | Role |
|---|---|
| `box` | Sets up and runs everything |
| `Dockerfile` | linuxserver.io Chromium web desktop + Playwright MCP + Caddy |
| `compose.yaml` | The box and its tunnel; both volumes; local port bound to this computer only |
| `.env.example` | Template for `.env`, which `./box setup` fills in and git ignores |
| `root/usr/bin/wrapped-chromium` | Starts Chromium with the persistent profile; debugging port on 127.0.0.1 only while Claude's access is on; starts it again when the access switches |
| `root/usr/bin/box-agent` | Turns Claude's access on or off (kept in the profile volume) and restarts Chromium to match |
| `root/usr/local/lib/box/helper.js` | The switch page at `/box/agent` and the `hand_to_person` tool at `/box/mcp` |
| `root/etc/caddy/Caddyfile` | Front door: `/mcp`, `/box/mcp`, and `/box/boot-log` need the MCP login, everything else the desktop login, each checked against its hash |
| `root/custom-cont-init.d/50-box-identity-log` | Appends the per-start identity line |
| `root/custom-services.d/` | Runs Caddy, Playwright MCP (only while Claude's access is on), and the helper |
| `smoke-test.sh` | Runs a throwaway copy of an image and checks the logins, Claude's access to Chromium, the hand-over tool, the access switch, restart persistence, and that no password lands on the volume |
| `box-release` | Only in the download: where and when it was packaged |
| `.github/workflows/test.yml` | Packages the box, tests the unpacked package, and on `main` publishes it as the latest release |
