# NKCC Browser Box

One always-available Chromium for NKCC's web accounts, hosted on Fly.io. Board members use it through a web desktop; Claude sessions started from this repository use it through Playwright MCP. Sign-ins live in the box, filled from Proton Pass, so any member can reach the organization's accounts without asking someone else to log them in.

**Status:** pilot, not yet deployed. For now it runs on a personal Fly.io account for one user; see *Adding members later*.

## Why it is built this way

Google and other sites lock accounts that appear to sign in from a new device or place every time. The box is designed to look like the same machine on every wake:

| Signal sites check | How the box keeps it stable |
|---|---|
| Device (cookies, saved profile) | Chromium profile at `/config/browser-profile` on a Fly volume that stays attached to one physical host |
| Location | One machine, pinned to one region (`iad`, Ashburn VA) |
| IP address | A static egress IP allocated to the app |
| Browser details | Same image each deploy; the boot log records the Chromium version |

It sleeps when nobody is using it (you pay only while it runs) and wakes on the next request.

## Parts

| Path | Role |
|---|---|
| `Dockerfile` | linuxserver.io Chromium web desktop + Playwright MCP + Caddy |
| `fly.toml` | Fly app: one machine, 2 GB, volume at `/config`, sleep and wake on demand |
| `root/usr/bin/wrapped-chromium` | Starts Chromium with the persistent profile; debugging port on 127.0.0.1 only when `NKCC_AGENT_ACCESS=on` |
| `root/etc/caddy/Caddyfile` | Front door: `/mcp` and `/nkcc/boot-log` need the agent token; everything else needs the desktop password |
| `root/custom-services.d/` | Runs Caddy and Playwright MCP |
| `root/custom-cont-init.d/10-nkcc-secrets` | Moves the Fly secrets into root-only files in memory so the desktop session and Chromium never receive them |
| `root/custom-cont-init.d/50-nkcc-identity-log` | Appends a line per boot: machine id, region, egress IP, volume age, profile present |
| `smoke-test.sh` | Runs a throwaway copy of a built image and checks the password and token gates, Claude's access to Chromium, and that a restart keeps the profile |
| `../../.github/workflows/browser-box.yml` | Tests the recipe and asks Fly to rebuild the box, only when the recipe changes |

Fly secrets (set in the Fly dashboard; keep copies in Proton Pass):

- `NKCC_GUI_PASSWORD` — password for the web desktop, username `nkcc`, 12+ characters
- `NKCC_AGENT_TOKEN` — token Claude sessions present, 32+ letters and digits

Without both secrets the front door does not start, so the box is never reachable unauthenticated.

## One-time setup

1. **Fly account.** Create a personal Fly.io account and add a payment method. In it, create an organization named for NKCC and deploy there rather than in the personal organization, so members can be invited to it later without moving anything.
2. **Fly token.** In the Fly dashboard create a token for that organization. Add it to this repository under Settings → Secrets and variables → Actions as the secret `FLY_API_TOKEN`, and add the organization's short name as the variable `FLY_ORG`.
3. **Merge** the branch with these files into `main`. Manual workflow runs only appear once the workflow is on `main`.
4. **Create the app.** Actions → *Browser box (Fly.io)* → Run workflow, action `first-time-setup`. This creates the app and its static egress IP. If the name `nkcc-browser` is taken, change `app` in `fly.toml` and run it again.
5. **Secrets.** In the Fly dashboard, app → Secrets, add `NKCC_GUI_PASSWORD` and `NKCC_AGENT_TOKEN`. Generate both with Proton Pass and save them there.
6. **Deploy.** Run the workflow with action `deploy`. The web desktop is then at `https://<app>.fly.dev`.

After setup, the box updates itself only when its recipe changes: a commit to `main` that touches `Dockerfile`, `fly.toml`, or `root/` makes GitHub smoke-test the recipe and then has Fly rebuild the image and restart the same machine. Other commits, including edits to this README, do nothing to the box.
7. **Connect Claude.** In a Claude session for this repository, ask Claude to connect the browser box. It will ask you to save the agent token as a credential for `<app>.fly.dev` (entered in a secure form, never in chat), which also allows that host. After the pilot, a `.mcp.json` entry makes every session of this repository load the browser tools automatically, and sessions for other projects never see them.

## Pilot checklist

Run in order; nothing with real accounts happens until step 2.

1. **Same machine on every wake (no accounts).** Let the box sleep and wake it at least 10 times over a few days, from Claude sessions and from a phone. Then read `/nkcc/boot-log`: every line should show the same `machine`, `region`, `egress_ipv4`, and `volume_created`, with `profile_present=yes` after the first boot. Any change is a stop sign.
2. **Sign-ins.** Run the workflow with `agent_access=off` (Google has refused sign-ins from browsers with a debugging port open). On the web desktop: install Proton Pass from the Chrome Web Store, sign in to it, set Chromium to *Continue where you left off*, then sign in to both Google accounts. Then deploy again with `agent_access=on`.
3. **Claude access.** From a repository session, confirm Claude can list tabs, open a page, and read Gmail in each account without Google asking you to verify.
4. **Sleep behavior.** Try `auto_stop_machines = "suspend"` in `fly.toml`, which may keep open tabs and an unlocked Proton Pass in memory across sleeps. Check whether Proton Pass needs unlocking after each wake under both settings.
5. **Check costs** in the Fly dashboard after two weeks.

## Adding members later

Invite them to the Fly organization; nothing moves. If the app was deployed in the personal organization instead, `fly apps move` transfers it, with its volume, to another organization you belong to. Whether the static egress IP survives a move is not documented, so plan for one re-verification with Google if it changes. Each member then needs the desktop password (share it through Proton Pass) and their own Claude setup to use the agent token.

## Rules for Claude in the box

- Act only in tabs Claude opened unless asked to use an existing one; reading open tabs is fine.
- Never sign out, change passwords or security settings, or read passwords out of Proton Pass.
- Fill forms but stop before submit, payment, signature, or attestation; a person does that step.

## Security notes

- Anyone with the desktop password controls every account signed in to the box, and the desktop includes a terminal with root access inside the container. Treat the password like the keys to all of NKCC's accounts and rotate it when a board member leaves.
- Password protection is fine for the pilot. Before relying on the box, put it behind Cloudflare Access with sign-in limited to `@nokillcatcollective.org` accounts.
- Chromium's debugging port listens only inside the machine; Claude reaches it only through Playwright MCP behind the token.

## One copy only

The Fly box is the only copy. Do not run the image anywhere else with the real accounts signed in: to Google that is a second device, and two devices taking turns on the same accounts is the pattern that gets them locked. `smoke-test.sh` starts throwaway copies with no accounts, which is fine.
