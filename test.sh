#!/usr/bin/env bash
# Tests the browser box the way CI does, so a change can be checked before
# it is pushed. CI runs this same script.
#
#   ./test.sh          package, lint, build, smoke test, then ./box run the
#                      way a person would (local-only); needs Docker that
#                      can download the base image and packages, takes a
#                      few minutes
#   ./test.sh --fast   package and lint only; seconds, no Docker
#
# It tests the files as they are now, uncommitted changes to tracked files
# included (new files only once they are added to git). The package is left
# in dist/browser-box.tar.gz. Everything it starts uses its own names and
# ports and is removed afterwards, so a real box on this computer is safe.
set -euo pipefail

cd "$(dirname "$0")"
SELF="$(pwd)/test.sh"
FAST=0
if [ "${1:-}" = --fast ]; then FAST=1; fi

# The test box: never the name or port a real box would use.
TEST_NAME="box-selftest"
TEST_PORT=28080

WORK="$(mktemp -d)"
UNPACKED="${WORK}/browser-box"
step() { printf '\n==> %s\n' "$*"; }

cleanup() {
  if [ "${FAST}" = 0 ] && [ -f "${UNPACKED}/.env" ]; then
    (cd "${UNPACKED}" && ./box down >/dev/null 2>&1) || true
    docker volume rm -f "${TEST_NAME}-profile" "${TEST_NAME}-tunnel" "${TEST_NAME}-gws" >/dev/null 2>&1 || true
  fi
  rm -rf "${WORK}"
}
trap cleanup EXIT

step "Package"
# git stash create makes a commit of the working tree without touching it;
# with nothing changed it prints nothing, and HEAD is what gets packaged.
TREE="$(git stash create)"
TREE="${TREE:-HEAD}"
if [ "${TREE}" != HEAD ]; then echo "Includes uncommitted changes to tracked files."; fi
mkdir -p dist "${WORK}/stage/browser-box"
rm -f dist/browser-box.tar dist/browser-box.tar.gz
git archive --format=tar --prefix=browser-box/ -o dist/browser-box.tar "${TREE}"
printf 'repo=%s\ncommit=%s\npackaged=%s\n' \
  "${GITHUB_REPOSITORY:-local}" "${GITHUB_SHA:-$(git rev-parse HEAD)}" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  > "${WORK}/stage/browser-box/box-release"
tar -rf dist/browser-box.tar -C "${WORK}/stage" browser-box/box-release
gzip -9n dist/browser-box.tar
tar -tzvf dist/browser-box.tar.gz
PACKAGE="$(pwd)/dist/browser-box.tar.gz"

step "Unpack it outside the checkout"
tar -xzf "${PACKAGE}" -C "${WORK}"
cd "${UNPACKED}"

step "Lint"
for f in box smoke-test.sh gws/run root/usr/bin/box-agent root/usr/bin/box-clean root/usr/bin/wrapped-chromium \
         root/custom-services.d/* root/custom-cont-init.d/*; do
  bash -n "${f}"
done
shellcheck box smoke-test.sh gws/run
shellcheck -s bash root/usr/bin/box-agent root/usr/bin/box-clean root/usr/bin/wrapped-chromium \
  root/custom-services.d/* root/custom-cont-init.d/*
node --check root/usr/local/lib/box/helper.js
bash -n "${SELF}" && shellcheck "${SELF}"
echo "ok - scripts parse and pass shellcheck; helper.js parses"

if [ "${FAST}" = 1 ]; then
  step "Fast checks passed (no build, smoke test, or ./box run)"
  exit 0
fi

step "Build a test copy"
docker build --pull -t browser-box:test .
docker build --pull -t browser-box-gws:test gws

step "Smoke test it (no accounts, discarded afterwards)"
./smoke-test.sh browser-box:test browser-box-gws:test

step "Run ./box the way a person would (local-only, discarded afterwards)"
sed -e "s/^BOX_NAME=.*/BOX_NAME=${TEST_NAME}/" -e "s/^BOX_LOCAL_PORT=.*/BOX_LOCAL_PORT=${TEST_PORT}/" \
  .env.example > .env
chmod 600 .env
./box setup --local-only </dev/null
grep -q '^BOX_GUI_HASH=.' .env && grep -q '^BOX_MCP_HASH=.' .env
grep -q "http://localhost:${TEST_PORT}/mcp" agent-handoff.md && ! grep -q '@[A-Z]' agent-handoff.md
./box status
./box agent off
# Captured first: grep -q stops reading early, and pipefail would then
# count ./box status's broken pipe as a failure.
STATUS="$(./box status)"; grep -q 'Agent access: *off' <<<"${STATUS}"
./box agent on
STATUS="$(./box status)"; grep -q 'Agent access: *on' <<<"${STATUS}"
./box clean 14
# Google Workspace: an account; its made-up OAuth client pasted through a
# pipe the way a person pastes it at the prompt, after a bad one and a file
# argument are refused; a download in the files folder is left alone; its
# approval page.
./box gws add One@Example.com </dev/null
printf '%s' '{"installed":{"client_id":"123-download.apps.googleusercontent.com"}}' \
  | docker compose --env-file .env exec -T browser sh -c 'cat > /config/box/mcp-output/files/client_secret_123-download.json'
if printf '123-selftest.apps.googleusercontent.com\nnot a secret!\n' | ./box gws client >/dev/null 2>&1; then
  echo "FAIL: a malformed client secret was accepted"; exit 1
fi
if ./box gws client /dev/null </dev/null >/dev/null 2>&1; then
  echo "FAIL: ./box gws client took a file"; exit 1
fi
OUT="$(printf '123-selftest.apps.googleusercontent.com\nGOCSPX-selftest_secret\n' | ./box gws client 2>&1)"
if grep -q GOCSPX <<<"${OUT}"; then echo "FAIL: ./box gws client printed the secret"; exit 1; fi
docker compose --env-file .env exec -T browser test -s /config/box/mcp-output/files/client_secret_123-download.json
docker compose --env-file .env exec -T browser rm -f /config/box/mcp-output/files/client_secret_123-download.json
docker run --rm --entrypoint sh -v "${TEST_NAME}-gws:/v" "${TEST_NAME}:local" -c 'grep -q "\"client_secret\":\"GOCSPX-selftest_secret\"" /v/client_secret.json && [ "$(stat -c %a /v/client_secret.json)" = 600 ]'
OUT="$(./box gws auth one@example.com)"; grep -q "approval page is open in the box" <<<"${OUT}"
OUT="$(./box gws)"; grep -q "one@example.com" <<<"${OUT}" && grep -q "not approved yet" <<<"${OUT}" && grep -q "OAuth client: 123-selftest.apps.googleusercontent.com" <<<"${OUT}"
grep -q '^COMPOSE_PROFILES=gws$' .env
./box handoff; grep -q "http://localhost:${TEST_PORT}/gws/mcp" agent-handoff.md
./box gws remove one@example.com
grep -q '^BOX_GWS_ACCOUNTS=$' .env && grep -q '^COMPOSE_PROFILES=$' .env
./box new-secrets mcp </dev/null
./box update "${PACKAGE}"
./box down

step "All tests passed"
