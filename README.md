# Browser Box

A separate, persistent Chromium for one set of web accounts, run in Docker on a computer you choose. People use it through a web desktop. Claude sessions use it through Playwright MCP. Sign-ins stay out of your own Chrome profiles, and Claude's access stays with the one Claude environment that holds the box's login.

Each box starts as a fresh browser. Sign in to whatever accounts it should hold; it keeps them across restarts and updates. For a different set of accounts, run another box.

**Status:** pilot. Tested on GitHub on every change; not yet run on a home computer.

## How it fits together

```
your browser ──localhost:8080──┐
                               ├─ Caddy ─┬─ web desktop (your login) ──── Chromium ── volume: profile, sign-ins
Claude session ─ Cloudflare ───┘         └─ /mcp (Claude's login) ─ Playwright MCP ─┘
                 Tunnel
```

- **The computer** runs two containers: the box, and `cloudflared`, which connects out to Cloudflare. No router changes or open ports. `./box setup --local-only` leaves the tunnel out, for a box used only on that computer.
- **You** open `http://localhost:8080` on that computer, or the box's address from anywhere.
- **Claude** reaches `https://<address>/mcp`. The Claude environment holds Claude's login as a network secret for that address, and the repository's `.mcp.json` names the address. Sessions in other environments have no login and are refused.
- **Availability:** whenever that computer is on and Docker is running. When it is off or asleep, Claude's browser tools fail to connect; nothing else breaks.

## What you need

- **A computer that stays home and stays on.** Google sees the box at that computer's internet connection, and Claude reaches it only while the computer is awake. A desktop, or a laptop that stays plugged in at home, works. It needs about 4 GB of memory free for the box.
- **Docker**, and on Windows also WSL (Ubuntu). Step 1 below installs them.
- **A Cloudflare account with a domain on it** (its DNS run by Cloudflare), for reaching the box from anywhere and for Claude. Not needed for a box used only on that computer (`./box setup --local-only`).
- **A password manager** for the two logins setup makes.

## Install

Do these in order. Where a step differs by system, do only the part for yours.

1. **Prepare the computer.**
   - **Windows:**
     1. Open PowerShell as Administrator, run the command below, and restart. After the restart an Ubuntu window asks for a Linux username and password; they are only for Ubuntu. If it reports that virtualization is off, turn it on in the computer's firmware (BIOS) settings.

        ```powershell
        wsl --install
        ```

     2. Install Docker Desktop. In its Settings turn on *General → Use the WSL 2 based engine* (the default), *General → Start Docker Desktop when you sign in*, and *Resources → WSL integration → Ubuntu*, then *Apply & restart*. Docker's memory limit is WSL's, half the computer's memory by default, so on a computer with 8 GB or more there is nothing to set.
     3. Open Ubuntu from the Start menu. Run every command from here on in it, not in PowerShell.
   - **macOS:** install Docker Desktop. In its Settings turn on *Start Docker Desktop when you sign in*, and give it at least 4 GB of memory under *Resources*.
   - **Linux:** install Docker Engine with the Compose plugin. Make it start at boot and let your user run it without `sudo`, then sign out and back in:

     ```bash
     sudo systemctl enable --now docker
     ```

     ```bash
     sudo usermod -aG docker "$USER"
     ```

   - **Every system:** set the computer never to sleep while plugged in (Windows: *Settings → System → Power*; macOS: *System Settings → Energy*, or *Battery → Options* on a laptop). The screen may still turn off.

   Check Docker with `docker info`: it should print details, not an error.

   Docker Desktop starts only once someone signs in to the computer, so on macOS and Windows the box is down after any restart, including one for an update, until then. Docker Engine on Linux starts at boot. Either way the box starts with Docker; no command is needed.
2. **Get the box.** In a terminal (Ubuntu on Windows), in your home folder:

   ```bash
   cd ~
   ```

   ```bash
   curl -fsSL https://github.com/a-horde-o-bees/browser-box/releases/latest/download/browser-box.tar.gz | tar -xz
   ```

   That makes a `browser-box` folder. It holds settings and one-way hashes, nothing that unlocks anything, but keep it out of iCloud Drive, OneDrive, and Dropbox anyway. On Windows, keep it in Ubuntu's home folder, never under `/mnt/c`: there it is slow, and its `.env` cannot be made private. On macOS or Linux, [downloading the file](https://github.com/a-horde-o-bees/browser-box/releases/latest/download/browser-box.tar.gz) and double-clicking it, or cloning this repository, works the same.
3. **Set it up:**

   ```bash
   cd ~/browser-box && ./box setup
   ```

   It asks for a name for the box and its address, such as `my-browser.example.com` (any name under a domain in your Cloudflare account). Then it:
   - creates the box's two Docker volumes, one for the browser profile and one for the tunnel's credentials;
   - builds the box (several minutes the first time);
   - makes the desktop login (username `box`) and Claude's login (username `claude`), and hands each to you once: **save both in your password manager**. Where it can, setup copies the password to the clipboard (the Windows clipboard, on Windows) and shows nothing; paste it into your password manager, then press Enter, which clears the clipboard. Otherwise it shows the password, and Enter clears the screen. No copy is kept anywhere else;
   - shows a long `https://dash.cloudflare.com/...` link: copy all of it (it may wrap across lines; in Windows Terminal, select it and press Ctrl+Shift+C), open it in a browser, sign in, and pick the domain. Setup creates the tunnel and its address, then deletes that Cloudflare sign-in;
   - starts the box and prints its addresses.

   Running `./box setup` again repairs and keeps what exists.
4. **Open it.** On that computer, go to `http://localhost:8080` (on Windows, in your Windows browser) and sign in with the desktop login; from anywhere else, `https://<address>`.
5. **Check its identity, before any accounts** (while this is a pilot). Restart the box and the computer a few times over a few days. After each start, `./box status` shows that start's line: it should show the same `volume_created` every time, `profile_present=yes` after the first, and your home address.
6. **Sign in to the accounts.** Turn Claude's access off first, since Google has refused sign-ins from browsers with a debugging port open:

   ```bash
   cd ~/browser-box && ./box agent off
   ```

   In the web desktop: install your password manager's extension from the Chrome Web Store if you want it there, set Chromium to *Continue where you left off*, and sign in to the accounts. Chromium is not Google Chrome: websites, Google accounts, and Chrome Web Store extensions work, but *Sign in to Chrome* sync does not, so nothing arrives from your other Chrome profiles. Then turn Claude's access back on:

   ```bash
   cd ~/browser-box && ./box agent on
   ```

   If you installed a password manager, note whether it needs unlocking after the next restart, and set its auto-lock to suit.
7. **Connect Claude.** In a Claude session for the repository this box serves, say "the browser box is up at" and the address. Claude asks you to save its login (username `claude`) in a secure form as the network secret for that address, never in the chat, and adds the box to that repository's `.mcp.json`:

   ```json
   { "mcpServers": { "browser-box": { "type": "http", "url": "https://my-browser.example.com/mcp" } } }
   ```

   Then check, from a session in that repository, that Claude can list tabs, open pages, and use each account without Google asking to verify.

## Commands

| Command | What it does |
|---|---|
| `./box setup [--local-only]` | First run, or repair |
| `./box up`, `./box down` | Start, stop; volumes are kept |
| `./box status` | Containers, whether it answers locally and at its address, recipe version, last boot |
| `./box agent off`, `./box agent on` | Turn Claude's access off (needed while signing in to Google) and on |
| `./box new-secrets [desktop\|claude]` | Replace a lost or leaked login |
| `./box new-tunnel` | Replace the tunnel, same address |
| `./box update [FILE]` | Newest recipe (or a downloaded `browser-box.tar.gz`), rebuild, restart |
| `./box logs` | Follow the logs |

## Where the secrets are

| What | Where | Notes |
|---|---|---|
| Browser sign-ins | `<name>-profile` volume | The thing to protect. Readable by anyone who can use Docker on that computer |
| Desktop and Claude logins | Your password manager; the Claude environment | The box keeps only one-way hashes, in `.env` |
| Tunnel credentials | `<name>-tunnel` volume | Only run this one tunnel. Never in the folder |
| Cloudflare sign-in | Nowhere | Made during setup or `new-tunnel`, deleted right after |

Docker restarts the box after a reboot without anyone present, so whatever it needs at start has to be readable on that computer. That is why the tunnel credentials sit beside the profile, the one place that must be protected anyway. Turn on the computer's disk encryption (FileVault on macOS; BitLocker, or *Device encryption* on Windows Home) to protect both at rest.

## If something is lost

| Lost | Do | What changes |
|---|---|---|
| Desktop password | `./box new-secrets desktop` | Nothing in the browser |
| Claude's login | `./box new-secrets claude`, then update the Claude environment's network secret | Nothing in the browser |
| Tunnel credentials, or a leak suspected | `./box new-tunnel` (one Cloudflare sign-in) | Old tunnel deleted; same address; Claude's settings unchanged |
| The folder | Get the box again, copy `.env.example` to `.env`, set the same `BOX_NAME`, run `./box setup` | Finds both volumes: the same browser and tunnel; new logins |
| The profile volume | Sign in to the accounts again | A new browser to Google |

## If something goes wrong

Start with `./box status`, then `./box logs`.

| What you see | Do |
|---|---|
| "Docker is not installed" or "not running" | Start Docker Desktop (or the docker service). On Windows, check that *Resources → WSL integration → Ubuntu* is on. |
| "permission denied" talking to Docker, on Linux | Run `sudo usermod -aG docker "$USER"`, then sign out and back in. |
| "port is already allocated", or nothing at `localhost:8080` | Another program uses the port. Set `BOX_LOCAL_PORT` in `.env` to another, such as `8081`, then `./box up`. |
| The address shows Cloudflare error 1033, or does not answer while `localhost` does | The tunnel is not connected. Check `./box status`; if the tunnel container is running and it still fails, `./box new-tunnel`. |
| Setup stopped partway, or the Cloudflare sign-in timed out | Run `./box setup` again; it keeps what is done. |
| Claude's browser tools fail to connect | The computer is asleep or off, Docker is not running, or Claude's access is off (`./box agent on`). |
| Google asks to verify, or refuses a sign-in | Sign in with Claude's access off (`./box agent off`), from the computer's usual network. |

## Removing a box

This deletes the box's sign-ins for good.

1. In the box's folder, `./box down`.
2. Delete its volumes, where `<name>` is `BOX_NAME` in `.env`: `docker volume rm <name>-profile <name>-tunnel`.
3. In the Cloudflare dashboard, delete the tunnel named `<name>` (under *Networks → Tunnels*) and the DNS record for its address.
4. Delete the folder, the box's logins in your password manager, and Claude's login and `.mcp.json` entry in the Claude environment and repository that used it.

## Keeping Google from seeing a new device

Google locks or challenges accounts that seem to sign in from new devices or places, which also hits everyone else using a shared account.

- **Same device:** the profile lives in the `<name>-profile` volume. It is marked external, so no `docker compose` command deletes it, and rebuilds and updates keep it.
- **Same place:** the box's outgoing address is the computer's internet connection. Run it on a computer that stays home, so Google sees the network you already sign in from.
- **One copy only:** never run a box with real accounts on a second computer, and never copy its volume. Two copies on one tunnel would also split Claude's connections between them.
- **Watch it:** every start adds a line, shown by `./box status` and at `/box/boot-log` (Claude's login), with the outgoing address, where it appears to be, whether the volume is the original, and the Chromium version.

## Updating

`./box update` pulls the repository in a clone, or downloads the newest package otherwise; `./box update path/to/browser-box.tar.gz` uses a file you downloaded. It replaces the recipe files, keeps `.env` and both volumes, rebuilds, and restarts, so sign-ins carry over and only the Chromium version changes, like a normal browser update.

## Several boxes

Each box is its own folder with its own name, volumes, logins, tunnel, and address. Give each a different `BOX_LOCAL_PORT` in `.env` if two run on one computer. Save each box's Claude login only in the Claude environment for its repository, so each environment reaches only its own box. Boxes on one computer share its home address, which is normal for several browsers in one household.

## Rules for Claude in a box

- Act only in tabs Claude opened unless asked to use an existing one; reading open tabs is fine.
- Never sign out, change passwords or security settings, or read passwords out of a password manager.
- Fill forms but stop before submit, payment, signature, or attestation; a person does that step.

## Security notes

- Anyone with the desktop login controls every account signed in to the box, and the desktop includes a terminal with root access inside the container. Treat that login as the keys to all of them.
- The address is public, guarded by the two logins. For more, put it behind Cloudflare Access: protect the hostname with a login limited to your email addresses, plus a bypass rule for `/mcp*` and `/box/*`, which carry Claude's login.
- Chromium's debugging port listens only inside the container.

## Parts

| Path | Role |
|---|---|
| `box` | Sets up and runs everything |
| `Dockerfile` | linuxserver.io Chromium web desktop + Playwright MCP + Caddy |
| `compose.yaml` | The box and its tunnel; both volumes; local port bound to this computer only |
| `.env.example` | Template for `.env`, which `./box setup` fills in and git ignores |
| `root/usr/bin/wrapped-chromium` | Starts Chromium with the persistent profile; debugging port on 127.0.0.1 only when `BOX_AGENT_ACCESS=on` |
| `root/etc/caddy/Caddyfile` | Front door: `/mcp` and `/box/boot-log` need Claude's login, everything else the desktop login, each checked against its hash |
| `root/custom-cont-init.d/50-box-identity-log` | Appends the per-start identity line |
| `root/custom-services.d/` | Runs Caddy and Playwright MCP |
| `smoke-test.sh` | Runs a throwaway copy of an image and checks the logins, Claude's access to Chromium, restart persistence, and that no password lands on the volume |
| `box-release` | Only in the download: where and when it was packaged |
| `.github/workflows/test.yml` | Packages the box, tests the unpacked package (skipped when only `*.md` files changed), and on `main` publishes it as the latest release |
