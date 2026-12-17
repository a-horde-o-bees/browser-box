# Browser Box

A separate, persistent Chromium for one environment's web accounts. It runs in Docker on a computer you choose. You use it through a web desktop; Claude sessions for this repository use it through Playwright MCP. It keeps the organization's sign-ins out of your own Chrome profiles, and keeps Claude's browser access confined to the one Claude environment that holds this box's token.

This copy is NKCC's box (`BOX_NAME=nkcc-browser`). The recipe is generic: see *Another box for another repository*.

**Status:** pilot. Recipe smoke-tested on GitHub; not yet running on a home computer.

## How it fits together

```
your browser ──localhost:8080──┐
                               ├─ Caddy ─┬─ web desktop (password) ── Chromium ── volume: profile, sign-ins
Claude session ─ Cloudflare ───┘         └─ /mcp (token) ── Playwright MCP ──┘
                 Tunnel
```

- **The computer** runs two containers from `compose.yaml`: the box, and `cloudflared`, which connects out to Cloudflare. No router changes or open ports. `./box setup --local-only` leaves the tunnel out, for a box used only on that computer.
- **You** open `http://localhost:8080` on that computer, or the tunnel address from elsewhere.
- **Claude** reaches `https://<address>/mcp` through the tunnel. The Claude environment holds the token as a network secret for that address, and the repository's `.mcp.json` names the address. Sessions in other environments have no token and are refused.
- **Availability:** whenever that computer is on and Docker is running. When it is off or asleep, Claude's browser tools fail to connect; nothing else breaks.

## Keeping Google from seeing a new device

Google locks or challenges accounts that seem to sign in from new devices or places, which also hits everyone else using a shared account.

- **Same device:** the profile lives in the Docker volume `<BOX_NAME>-profile`. The volume is marked external, so no `docker compose` command can delete it. Rebuilding or updating the box keeps it.
- **Same place:** the box's outgoing address is the computer's internet connection. Run it on a computer that stays home, so Google sees the same home network you already sign in from.
- **One copy only:** never run the box with real accounts on a second computer, and never copy the volume. Two copies on the same tunnel would also split Claude's connections between them.
- **Watch it:** `/box/boot-log` (token required) gets a line on every start with the outgoing address, where it appears to be, whether the volume is the original, and the Chromium version.

## Parts

| Path | Role |
|---|---|
| `Dockerfile` | linuxserver.io Chromium web desktop + Playwright MCP + Caddy |
| `box` | Sets up and runs everything: `setup`, `up`, `down`, `status`, `agent on\|off`, `update`, `secrets`, `logs` |
| `compose.yaml` | Runs the box and the tunnel; profile volume; local port bound to this computer only |
| `.env.example` | Template for `.env`, which `./box setup` fills in and git ignores |
| `.cloudflared/` | Made by `./box setup`: this box's tunnel config and credentials; git ignores it |
| `root/usr/bin/wrapped-chromium` | Starts Chromium with the persistent profile; debugging port on 127.0.0.1 only when `BOX_AGENT_ACCESS=on` |
| `root/etc/caddy/Caddyfile` | Front door: `/mcp` and `/box/boot-log` need the agent token; everything else needs the desktop password |
| `root/custom-cont-init.d/10-box-secrets` | Moves the secrets into root-only files in memory so the desktop session and Chromium never receive them |
| `root/custom-cont-init.d/50-box-identity-log` | Appends the per-start identity line |
| `root/custom-services.d/` | Runs Caddy and Playwright MCP |
| `box-release` | Only in the download: where and when the package was made, for `./box update` and `./box status` |
| `smoke-test.sh` | Runs a throwaway copy of an image and checks the gates, Claude's access to Chromium, restart persistence, and that no secret lands on the volume |
| `../../.github/workflows/browser-box.yml` | Packages the recipe, tests the unpacked package on pull requests, and publishes it to the `browser-box` release on `main` |

## Setup

1. **Docker.** Install Docker Desktop (Mac or Windows) or Docker Engine (Linux) on the computer that will host the box, and start it. Give Docker at least 4 GB of memory. On Windows, run the steps below in a WSL (Ubuntu) terminal with Docker Desktop's WSL integration on.
2. **The recipe.** Download [browser-box.tar.gz](https://github.com/a-horde-o-bees/no-kill-cat-collective/releases/download/browser-box/browser-box.tar.gz) while signed in to GitHub with access to this repository, and unpack it (double-click on a Mac, or `tar -xzf browser-box.tar.gz`). It unpacks to a `browser-box` folder that needs nothing else from the repository. Cloning the repository and using `infra/browser-box` works the same.
   - **Where:** any folder in your home folder, for good. That folder will hold the box's secrets (`.env`) and tunnel credentials (`.cloudflared/`), so keep it out of iCloud Drive, OneDrive, Dropbox, and other synced folders. Moving the folder later is fine as long as everything in it moves together. On Windows, put it in the WSL home folder (`~`), not under `/mnt/c`.
3. **Run the setup** in that folder:

   ```bash
   cd browser-box && ./box setup
   ```

   It asks for the address, such as `nkcc-browser.ahordeobees.com` (any name under a domain in your Cloudflare account). The first time on a computer, it shows a Cloudflare link: open it, sign in, pick the domain, and authorize. Then it does the rest on its own: generates the desktop password and agent token, creates the profile volume, creates the tunnel and its DNS record, builds, and starts the box. The first build takes a few minutes.
4. **Save the two secrets** it prints, the desktop password and the agent token, in Proton Pass. `./box secrets` shows them again.
5. **Connect Claude.** In a Claude session for this repository, say "the browser box is up at" and the address. Claude asks you to save the agent token as the network secret for that address, in a secure form, never in chat, and adds the box to `.mcp.json`.

`./box setup` is safe to run again: it keeps the secrets, volume, and tunnel it already made. The box restarts on its own after a reboot while Docker is running. `./box status` shows whether it answers locally and through the tunnel, and its last boot line. `./box down` stops it; the profile stays.

## Pilot checklist

1. **Identity, before any accounts.** Restart the box and the computer a few times over a few days. Every line in `/box/boot-log` should show the same `volume_created`, `profile_present=yes` after the first, and your home address.
2. **Sign-ins.** Run `./box agent off` (Google has refused sign-ins from browsers with a debugging port open). In the web desktop: install Proton Pass from the Chrome Web Store and sign in, set Chromium to *Continue where you left off*, then sign in to the Google accounts. Then run `./box agent on`.
3. **Claude access.** From a session in this repository, check that Claude can list tabs, open pages, and read Gmail in each account without Google asking to verify.
4. **Proton Pass after restarts.** Note whether it needs unlocking after each start, and choose its auto-lock setting accordingly.

## Updating

Run `./box update`. In a clone it pulls the repository. In a downloaded copy it downloads the newest package if the [GitHub CLI](https://cli.github.com) is installed and signed in; otherwise it prints the download link, and you run `./box update path/to/browser-box.tar.gz`. Either way it replaces the recipe files, keeps `.env` and `.cloudflared/`, rebuilds, and restarts. `./box status` shows which recipe is running. The new image starts on the same volume, so sign-ins and identity carry over; only the Chromium version changes, like a normal browser update.

## Rules for Claude in the box

- Act only in tabs Claude opened unless asked to use an existing one; reading open tabs is fine.
- Never sign out, change passwords or security settings, or read passwords out of Proton Pass.
- Fill forms but stop before submit, payment, signature, or attestation; a person does that step.

## Security notes

- Anyone with the desktop password controls every account signed in to the box, and the desktop includes a terminal with root access inside the container. Treat it as the keys to all of the accounts in it.
- The tunnel address is public, guarded by the password and token. For more, put the address behind Cloudflare Access: protect the whole hostname with a login limited to your email addresses, plus a bypass rule for `/mcp*` and `/box/*`, which carry their own token.
- Chromium's debugging port listens only inside the container.

## Another box for another repository

Download the package again into a second folder, or copy `infra/browser-box` into the other repository. Before the first `./box setup` there, copy `.env.example` to `.env` and set a new `BOX_NAME`, and a new `BOX_LOCAL_PORT` if two boxes run on one computer. Setup then makes that box its own token, password, volume, tunnel, and address. The Cloudflare sign-in is shared by every box on the computer, so it is asked for only once. Save that box's token only in the Claude environment for that repository, so each environment reaches only its own box. Boxes on one computer share its home address, which is normal for several browsers in one household.
