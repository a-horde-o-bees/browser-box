# Browser Box — Project Map

A Docker-hosted Chromium with a web desktop for people and Playwright MCP for AI agents such as Claude Code, run on a home computer and reached through a Cloudflare Tunnel. One box per set of accounts; each agent or Claude environment holds only its own box's MCP login.

## Paths

- `work-list.md` — open work, ordered by how much each item could change the structure and dependencies; the goal questions come first
- `spike/` — throwaway tests behind open decisions in the work list; not packaged, deleted when the decision is made
- `README.md` — what the box is, install and setup, commands, where secrets live, recovery, keeping Google's device checks quiet, pilot checklist, rules for an agent's use of a box
- `box` — the script people run: setup (asks the box name and Cloudflare domain, shows the address, writes `agent-handoff.md` for the agent that will use the box), start and stop, status, agent access switch, login and tunnel replacement, updates, cleanup, Google Workspace server (`./box gws`)
- `Dockerfile`, `compose.yaml`, `.env.example` — the image, the containers and volumes, and the settings template
- `gws/` — the optional Google Workspace container: one workspace-mcp server for every listed Google account, which each call names, its packages pinned by hash in `requirements.txt` (regenerate from `requirements.in` with the `uv pip compile` command in its Dockerfile)
- `root/` — files copied into the image: Chromium launcher and policy (no browser sign-in or extra profiles, downloads to the files folder), agent access switch (`box-agent`), cleanup of agent tool output (`box-clean`), helper for the `/box/agent` page, `hand_to_person` tool, and `/box/files` folder, Caddy front door and its generated Google Workspace route, startup scripts, services
- `test.sh` — every check CI runs, runnable locally: package, lint, build, `smoke-test.sh`, then `./box` run the way a person would
- `smoke-test.sh` — throwaway-container checks, run by `test.sh`
- `.github/workflows/test.yml` — runs `test.sh`, publishes the tested package on `main`

## Working rules

- **Before pushing:** run `./test.sh --fast` (seconds: packages the box and parses and lints every script) and push only when it passes. Run the full `./test.sh` too wherever Docker can download the base image and packages; CI runs it on every pull request in about two minutes. A cloud session's containers cannot reach its network proxy, so there the full test is left to CI.
- **Secrets:** the box and this repository never hold a usable password, only one-way hashes; the tunnel's credentials stay in a Docker volume. Never ask anyone to paste a login into a chat.
- **Merging pull requests:** Claude merges its own pull requests into `main` once every check on them has passed, using squash merge. A failing check gets fixed, never skipped. Pull requests opened by anyone else are not merged without asking.
