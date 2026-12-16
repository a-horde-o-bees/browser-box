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

- **The computer** runs two containers from `compose.yaml`: the box, and `cloudflared`, which connects out to Cloudflare. No router changes or open ports.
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
| `compose.yaml` | Runs the box and the tunnel; profile volume; local port bound to this computer only |
| `.env.example` | Settings and secrets to copy into `.env`, which git ignores |
| `root/usr/bin/wrapped-chromium` | Starts Chromium with the persistent profile; debugging port on 127.0.0.1 only when `BOX_AGENT_ACCESS=on` |
| `root/etc/caddy/Caddyfile` | Front door: `/mcp` and `/box/boot-log` need the agent token; everything else needs the desktop password |
| `root/custom-cont-init.d/10-box-secrets` | Moves the secrets into root-only files in memory so the desktop session and Chromium never receive them |
| `root/custom-cont-init.d/50-box-identity-log` | Appends the per-start identity line |
| `root/custom-services.d/` | Runs Caddy and Playwright MCP |
| `smoke-test.sh` | Runs a throwaway copy of an image and checks the gates, Claude's access to Chromium, restart persistence, and that no secret lands on the volume |
| `../../.github/workflows/browser-box.yml` | Runs the smoke test on pull requests that change the recipe |

## Setup

1. **Docker.** Install Docker Desktop (Mac or Windows) or Docker Engine (Linux) on the computer that will host the box. Give Docker at least 4 GB of memory. Images exist for Intel and Apple-silicon machines.
2. **The repository.** Clone it on that computer and open a terminal in `infra/browser-box`.
3. **Secrets.** Copy `.env.example` to `.env`. Generate `BOX_GUI_PASSWORD` and `BOX_AGENT_TOKEN` in Proton Pass and save them there.
4. **Tunnel.** In Cloudflare: Zero Trust → Networks → Tunnels → Create a tunnel (Cloudflared). Name it after the box. Copy its token into `TUNNEL_TOKEN`. Add a public hostname, such as `nkcc-browser.ahordeobees.com`, with service `http://browser:8080`.
5. **The profile volume**, once ever:

   ```bash
   docker volume create nkcc-browser-profile
   ```

6. **Start it:**

   ```bash
   docker compose up -d --build
   ```

   It restarts on its own after a reboot while Docker is running. `docker compose down` stops it; the profile stays.
7. **Connect Claude.** In a Claude session for this repository, ask Claude to connect the browser box. It will ask you to save `BOX_AGENT_TOKEN` as the network secret for the tunnel address, in a secure form, never in chat, and then add the box to `.mcp.json`.

## Pilot checklist

1. **Identity, before any accounts.** Restart the box and the computer a few times over a few days. Every line in `/box/boot-log` should show the same `volume_created`, `profile_present=yes` after the first, and your home address.
2. **Sign-ins.** Set `BOX_AGENT_ACCESS=off` in `.env` and run `docker compose up -d` (Google has refused sign-ins from browsers with a debugging port open). In the web desktop: install Proton Pass from the Chrome Web Store and sign in, set Chromium to *Continue where you left off*, then sign in to the Google accounts. Set it back to `on` and run `docker compose up -d` again.
3. **Claude access.** From a session in this repository, check that Claude can list tabs, open pages, and read Gmail in each account without Google asking to verify.
4. **Proton Pass after restarts.** Note whether it needs unlocking after each start, and choose its auto-lock setting accordingly.

## Updating

Pull the repository and run `docker compose up -d --build`. The new image starts on the same volume, so sign-ins and identity carry over; only the Chromium version changes, like a normal browser update.

## Rules for Claude in the box

- Act only in tabs Claude opened unless asked to use an existing one; reading open tabs is fine.
- Never sign out, change passwords or security settings, or read passwords out of Proton Pass.
- Fill forms but stop before submit, payment, signature, or attestation; a person does that step.

## Security notes

- Anyone with the desktop password controls every account signed in to the box, and the desktop includes a terminal with root access inside the container. Treat it as the keys to all of the accounts in it.
- The tunnel address is public, guarded by the password and token. For more, put the address behind Cloudflare Access: protect the whole hostname with a login limited to your email addresses, plus a bypass rule for `/mcp*` and `/box/*`, which carry their own token.
- Chromium's debugging port listens only inside the container.

## Another box for another repository

Each box is its own `.env`: a new `BOX_NAME`, token, password, tunnel and hostname, and `BOX_LOCAL_PORT` if two run on one computer. Copy `infra/browser-box` into the other repository, or point a second checkout's `.env` at a new name. Save that box's token only in the Claude environment for that repository, so each environment reaches only its own box. Boxes on one computer share its home address, which is normal for several browsers in one household.
