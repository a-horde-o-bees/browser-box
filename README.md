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

## Install

1. **Docker.** Install Docker Desktop (Mac or Windows) or Docker Engine (Linux) on the computer that will host the box, and start it. Give Docker at least 4 GB of memory. On Windows, run everything below in a WSL (Ubuntu) terminal with Docker Desktop's WSL integration on.
2. **Get the box.** In a terminal, in the folder where it should live:

   ```bash
   curl -fsSL https://github.com/a-horde-o-bees/browser-box/releases/latest/download/browser-box.tar.gz | tar -xz
   ```

   That makes a `browser-box` folder. [Downloading the file](https://github.com/a-horde-o-bees/browser-box/releases/latest/download/browser-box.tar.gz) and double-clicking it, or cloning this repository, works the same.
   - **Where:** any folder in your home folder. The folder holds settings and one-way hashes, nothing that unlocks anything, but keep it out of iCloud Drive, OneDrive, and Dropbox anyway. On Windows, use the WSL home folder (`~`), not `/mnt/c`.
3. **Set it up:**

   ```bash
   cd browser-box && ./box setup
   ```

   It asks for a name for the box and its address, such as `my-browser.example.com` (any name under a domain in your Cloudflare account). Then it:
   - creates the box's two Docker volumes, one for the browser profile and one for the tunnel's credentials;
   - builds the box (a few minutes the first time);
   - makes the desktop login and Claude's login, and hands each to you once (copied to the clipboard where it can be): **save both in your password manager**;
   - shows a Cloudflare link: open it, sign in, and pick the domain. Setup creates the tunnel and its address, then deletes that Cloudflare sign-in;
   - starts the box.

   Running `./box setup` again repairs and keeps what exists. The box restarts on its own after a reboot while Docker is running.
4. **Connect Claude.** In a Claude session for the repository this box serves, say "the browser box is up at" and the address. Claude asks you to save its login (username `claude`) in a secure form as the network secret for that address, never in the chat, and adds the box to that repository's `.mcp.json`:

   ```json
   { "mcpServers": { "browser-box": { "type": "http", "url": "https://my-browser.example.com/mcp" } } }
   ```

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

Docker restarts the box after a reboot without anyone present, so whatever it needs at start has to be readable on that computer. That is why the tunnel credentials sit beside the profile, the one place that must be protected anyway. Turn on the computer's disk encryption (FileVault, BitLocker) to protect both at rest.

## If something is lost

| Lost | Do | What changes |
|---|---|---|
| Desktop password | `./box new-secrets desktop` | Nothing in the browser |
| Claude's login | `./box new-secrets claude`, then update the Claude environment's network secret | Nothing in the browser |
| Tunnel credentials, or a leak suspected | `./box new-tunnel` (one Cloudflare sign-in) | Old tunnel deleted; same address; Claude's settings unchanged |
| The folder | Get the box again, copy `.env.example` to `.env`, set the same `BOX_NAME`, run `./box setup` | Finds both volumes: the same browser and tunnel; new logins |
| The profile volume | Sign in to the accounts again | A new browser to Google |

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
