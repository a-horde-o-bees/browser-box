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
- **Docker:** Docker Desktop on macOS or Windows, Docker Engine on Linux.
- **On Windows, WSL (Ubuntu).** The box's commands run in an Ubuntu terminal. See [On Windows](#on-windows) before you start.
- **A Cloudflare account with a domain on it** (its DNS run by Cloudflare), for reaching the box from anywhere and for Claude. Not needed for a box used only on that computer (`./box setup --local-only`).
- **A password manager** for the two logins setup makes.

## Install

1. **Docker.** Install Docker on the computer that will host the box, and start it.
   - **macOS and Windows:** Docker Desktop. In its Settings, turn on *Start Docker Desktop when you sign in*, so the box comes back after a restart. On macOS, give it at least 4 GB of memory under Resources. On Windows, also see [On Windows](#on-windows).
   - **Linux:** Docker Engine with the Compose plugin. Make it start at boot and let your user run it without `sudo`, then sign out and back in:

     ```bash
     sudo systemctl enable --now docker
     ```

     ```bash
     sudo usermod -aG docker "$USER"
     ```

   Check it with `docker info`: it should print details, not an error.
2. **Get the box.** In a terminal, in the folder where it should live:

   ```bash
   curl -fsSL https://github.com/a-horde-o-bees/browser-box/releases/latest/download/browser-box.tar.gz | tar -xz
   ```

   That makes a `browser-box` folder. On macOS or Linux, [downloading the file](https://github.com/a-horde-o-bees/browser-box/releases/latest/download/browser-box.tar.gz) and double-clicking it, or cloning this repository, works the same. On Windows, run the command in Ubuntu.
   - **Where:** any folder in your home folder. The folder holds settings and one-way hashes, nothing that unlocks anything, but keep it out of iCloud Drive, OneDrive, and Dropbox anyway. On Windows, use the WSL home folder (`~`), not `/mnt/c`.
3. **Set it up:**

   ```bash
   cd browser-box && ./box setup
   ```

   It asks for a name for the box and its address, such as `my-browser.example.com` (any name under a domain in your Cloudflare account). Then it:
   - creates the box's two Docker volumes, one for the browser profile and one for the tunnel's credentials;
   - builds the box (a few minutes the first time);
   - makes the desktop login (username `box`) and Claude's login (username `claude`), and hands each to you once: **save both in your password manager**. Where it can, setup copies the password to the clipboard and shows nothing; paste it into your password manager, then press Enter, which clears the clipboard. Otherwise it shows the password, and Enter clears the screen. No copy is kept anywhere else;
   - shows a long `https://dash.cloudflare.com/...` link: copy all of it (it may wrap across lines; in Windows Terminal, select it and press Ctrl+Shift+C), open it in a browser, sign in, and pick the domain. Setup creates the tunnel and its address, then deletes that Cloudflare sign-in;
   - starts the box and prints its addresses.

   Running `./box setup` again repairs and keeps what exists. The box restarts on its own after a reboot while Docker is running; see [Keeping it reachable](#keeping-it-reachable).
4. **Open it.** On that computer, go to `http://localhost:8080` and sign in with the desktop login; from anywhere else, `https://<address>`. Then follow the [pilot checklist](#pilot-checklist) to sign in to the box's accounts.
5. **Connect Claude.** In a Claude session for the repository this box serves, say "the browser box is up at" and the address. Claude asks you to save its login (username `claude`) in a secure form as the network secret for that address, never in the chat, and adds the box to that repository's `.mcp.json`:

   ```json
   { "mcpServers": { "browser-box": { "type": "http", "url": "https://my-browser.example.com/mcp" } } }
   ```

## On Windows

The box runs in Docker Desktop and its commands run in an Ubuntu terminal under WSL. Do this before the Install steps.

1. **WSL.** Open PowerShell as Administrator and run the command below, then restart. After the restart an Ubuntu window asks for a Linux username and password; they are only for Ubuntu. If it reports that virtualization is off, turn it on in the computer's firmware (BIOS) settings.

   ```powershell
   wsl --install
   ```

2. **Docker Desktop.** Install it, and in its Settings turn on:
   - *General → Use the WSL 2 based engine* (the default);
   - *General → Start Docker Desktop when you sign in*;
   - *Resources → WSL integration → Ubuntu*, then *Apply & restart*.

   With the WSL engine, Docker's memory limit is WSL's, half the computer's memory by default, so on a computer with 8 GB or more there is nothing to set.
3. **Work in Ubuntu.** Open Ubuntu from the Start menu and run every command in this README there: the download (step 2 of Install, with `curl`, rather than downloading in Windows), `./box setup`, and the rest. Keep the box in the Ubuntu home folder (`cd ~`), not under `/mnt/c`: there it is slow, and its `.env` cannot be made private.
4. **Using it.** Setup's passwords go to the Windows clipboard. `http://localhost:8080` opens in your Windows browser.

## Keeping it reachable

The box answers only while its computer is awake and Docker is running.

- **Sleep:** set the computer never to sleep while plugged in: Windows, *Settings → System → Power*; macOS, *System Settings → Energy* (on a laptop, *Battery → Options*). The screen may still turn off.
- **After a restart:** Docker Desktop starts when someone signs in to the computer, not before, so on macOS and Windows the box stays down until then. Docker Engine on Linux starts at boot. Either way the box starts with Docker; no command is needed.
- **Updates that restart the computer** take the box down until it is back and signed in.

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
| "permission denied" talking to Docker, on Linux | Add your user to the `docker` group (Install, step 1), then sign out and back in. |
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

## Pilot checklist

1. **Identity, before any accounts.** Restart the box and the computer a few times over a few days. Every boot line should show the same `volume_created`, `profile_present=yes` after the first, and your home address.
2. **Sign-ins.** Run `./box agent off` (Google has refused sign-ins from browsers with a debugging port open). In the web desktop: install your password manager's extension from the Chrome Web Store if you want it there, set Chromium to *Continue where you left off*, and sign in to the accounts. Then run `./box agent on`.
3. **Claude access.** From a session in the box's repository, check that Claude can list tabs, open pages, and use each account without Google asking to verify.
4. **Password manager after restarts.** If you installed one, note whether it needs unlocking after each start, and set its auto-lock to suit.

Chromium is not Google Chrome: websites, Google accounts, and Chrome Web Store extensions work, but *Sign in to Chrome* sync does not, so nothing arrives from your other Chrome profiles.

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
| `.github/workflows/test.yml` | Packages the box, tests the unpacked package, and on `main` publishes it as the latest release |
