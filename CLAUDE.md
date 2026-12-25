# Browser Box — Project Map

The one place an AI agent such as Claude Code goes to act as a chosen set of signed-in accounts: a Docker-hosted Chromium signed in to them, with a web desktop for people and Playwright MCP for agents, and a pass-through to the accounts' own MCP servers (Google's so far). Run on a home computer and reached through a Cloudflare Tunnel. One box per set of accounts; each agent or Claude environment holds only its own box's MCP login.

## Paths

- `work-list.md` — open work, ordered by how much each item could change the structure and dependencies; the goal questions come first
- `README.md` — what the box is, install and setup, commands, where secrets live, recovery, keeping Google's device checks quiet, pilot checklist, rules for an agent's use of a box
- `box` — the script people run: setup (asks the box name and Cloudflare domain, shows the address and how to connect an agent), start and stop, status, agent access switch, browser restart, login and tunnel replacement, updates, cleanup, account MCP servers (`./box account`: `list`, `add` an account and its client, `auth` to choose its services and approve them, `remove`)
- `Dockerfile`, `compose.yaml`, `.env.example` — the image, the containers and volumes, and the settings template
- `accounts/` — the optional accounts container: `server.py` forwards calls at `/accounts/<provider>/<account>/<service>` to that service's own MCP server with the account's token, unchanged, and finishes sign-ins; standard library only. `mock-google.py` stands in for Google in the tests
- `root/` — files copied into the image: Chromium launcher and policy (no browser sign-in or extra profiles, downloads to the files folder), agent access switch and browser restart (`box-agent`), cleanup of agent tool output (`box-clean`), helper for the `/box/agent` page, the `hand_to_person` and `box_status` tools, and the `/box/files` folder, Caddy front door and its generated route to the accounts container, startup scripts, services
- `test.sh` — every check CI runs, runnable locally: package, lint, build, `smoke-test.sh`, then `./box` run the way a person would
- `smoke-test.sh` — throwaway-container checks, run by `test.sh`
- `.github/workflows/test.yml` — runs `test.sh`, publishes the tested package on `main`

## Working rules

- **Before pushing:** run `./test.sh --fast` (seconds: packages the box and parses and lints every script) and push only when it passes. Run the full `./test.sh` too wherever Docker can download the base image and packages; CI runs it on every pull request in about two minutes. A cloud session's containers cannot reach its network proxy, so there the full test is left to CI.
- **Secrets:** the box and this repository never hold a usable password, only one-way hashes; the tunnel's credentials stay in a Docker volume. Never ask anyone to paste a login into a chat.
- **Merging pull requests:** when every check on one of its own pull requests has passed and it can merge, Claude says so and asks the owner to confirm the merge. The owner confirms, or asks for more changes first. Once confirmed, Claude squash-merges it into `main`. A failing check gets fixed, never skipped. Pull requests opened by anyone else are not merged without asking.
