# Browser Box — Project Map

A Docker-hosted Chromium with a web desktop for people and Playwright MCP for AI agents such as Claude Code, run on a home computer and reached through a Cloudflare Tunnel. One box per set of accounts; each agent or Claude environment holds only its own box's MCP login.

## Paths

- `README.md` — what the box is, install and setup, commands, where secrets live, recovery, keeping Google's device checks quiet, pilot checklist, rules for an agent's use of a box
- `box` — the script people run: setup (asks the box name and Cloudflare domain, shows the address, writes `agent-handoff.md` for the agent that will use the box), start and stop, status, agent access switch, login and tunnel replacement, updates
- `Dockerfile`, `compose.yaml`, `.env.example` — the image, the containers and volumes, and the settings template
- `root/` — files copied into the image: Chromium launcher, agent access switch (`box-agent`), helper for the `/box/agent` page and `hand_to_person` tool, Caddy front door, startup scripts, services
- `smoke-test.sh` — throwaway-container checks run by CI
- `.github/workflows/test.yml` — packages the box, tests the unpacked package, publishes it on `main`

## Working rules

- **Secrets:** the box and this repository never hold a usable password, only one-way hashes; the tunnel's credentials stay in a Docker volume. Never ask anyone to paste a login into a chat.
- **Merging pull requests:** Claude merges its own pull requests into `main` once every check on them has passed, using squash merge. A failing check gets fixed, never skipped. Pull requests opened by anyone else are not merged without asking.
