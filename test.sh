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
    docker volume rm -f "${TEST_NAME}-profile" "${TEST_NAME}-tunnel" "${TEST_NAME}-accounts" >/dev/null 2>&1 || true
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
for f in box smoke-test.sh root/usr/bin/box-agent root/usr/bin/box-clean root/usr/bin/wrapped-chromium \
         root/custom-services.d/* root/custom-cont-init.d/*; do
  bash -n "${f}"
done
shellcheck box smoke-test.sh
shellcheck -s bash root/usr/bin/box-agent root/usr/bin/box-clean root/usr/bin/wrapped-chromium \
  root/custom-services.d/* root/custom-cont-init.d/*
node --check root/usr/local/lib/box/helper.js
python3 -c 'import ast, sys
for name in sys.argv[1:]:
    ast.parse(open(name).read(), name)' accounts/server.py accounts/mock-google.py
bash -n "${SELF}" && shellcheck "${SELF}"
echo "ok - scripts parse and pass shellcheck; helper.js and the accounts programs parse"

if [ "${FAST}" = 1 ]; then
  step "Fast checks passed (no build, smoke test, or ./box run)"
  exit 0
fi

step "Build a test copy"
docker build --pull -t browser-box:test .
docker build --pull -t browser-box-accounts:test accounts

step "Smoke test it (no accounts, discarded afterwards)"
./smoke-test.sh browser-box:test browser-box-accounts:test

step "Run ./box the way a person would (local-only, discarded afterwards)"
sed -e "s/^BOX_NAME=.*/BOX_NAME=${TEST_NAME}/" -e "s/^BOX_LOCAL_PORT=.*/BOX_LOCAL_PORT=${TEST_PORT}/" \
  .env.example > .env
chmod 600 .env
# The box's box_status tool, asked inside the box past the login, which
# this test does not know.
box_status() {
  docker exec "${TEST_NAME}-browser-1" curl -s --unix-socket /run/box/helper.sock -X POST http://box/box/mcp \
    -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"box_status"}}'
}
./box setup --local-only </dev/null
grep -q '^BOX_GUI_HASH=.' .env && grep -q '^BOX_MCP_HASH=.' .env
OUT="$(box_status)"; grep -q "http://localhost:${TEST_PORT}/box/mcp" <<<"${OUT}"
./box status
./box agent off
# Captured first: grep -q stops reading early, and pipefail would then
# count ./box status's broken pipe as a failure.
STATUS="$(./box status)"; grep -q 'Agent access: *off' <<<"${STATUS}"
./box agent on
STATUS="$(./box status)"; grep -q 'Agent access: *on' <<<"${STATUS}"
./box clean 14
# Account MCP servers: an account; its made-up OAuth client pasted through
# a pipe the way a person pastes it at the prompt, after a bad one is
# refused; its services chosen and its approval page; a new choice; removal.
if ./box account add google one@example.com drive </dev/null >/dev/null 2>&1; then
  echo "FAIL: add took services, which auth chooses"; exit 1
fi
OUT="$(./box account add google One@Example.com </dev/null)"; grep -q "No OAuth client yet" <<<"${OUT}"
grep -q '^BOX_ACCOUNTS=google/one@example.com/-$' .env
if printf '123-selftest.apps.googleusercontent.com\nnot a secret!\n' | ./box account add google one@example.com >/dev/null 2>&1; then
  echo "FAIL: a malformed client secret was accepted"; exit 1
fi
OUT="$(./box account remove one@example.com 2>&1 || true)"; grep -q "Name the provider before the account: google one@example.com" <<<"${OUT}"
if ./box account add github someone </dev/null >/dev/null 2>&1; then
  echo "FAIL: an unknown provider was accepted"; exit 1
fi
OUT="$(printf '123-selftest.apps.googleusercontent.com\nGOCSPX-selftest_secret\n' | ./box account add google one@example.com 2>&1)"
if grep -q GOCSPX <<<"${OUT}"; then echo "FAIL: ./box account add printed the secret"; exit 1; fi
docker run --rm --entrypoint sh -v "${TEST_NAME}-accounts:/v" "${TEST_NAME}:local" -c 'f=/v/clients/123-selftest.apps.googleusercontent.com.json; grep -q "GOCSPX-selftest_secret" "$f" && [ "$(stat -c %a "$f")" = 600 ]'
OUT="$(./box account list)"; grep -q "one@example.com: no services chosen yet" <<<"${OUT}"
if ./box account auth google one@example.com </dev/null >/dev/null 2>&1; then
  echo "FAIL: auth ran without a terminal and without services named"; exit 1
fi
OUT="$(./box account auth google one@example.com drive docs sheets </dev/null)"
grep -q "^https://.*login_hint=one%40example.com" <<<"${OUT}" && grep -q "auth%2Fdocuments" <<<"${OUT}"
if grep -q "auth%2Fgmail" <<<"${OUT}"; then echo "FAIL: the approval link asks for a service not chosen"; exit 1; fi
grep -q '^BOX_ACCOUNTS=google/one@example.com/drive+docs+sheets$' .env
OUT="$(./box account list)"; grep -q "one@example.com: not approved yet" <<<"${OUT}" && grep -q "OAuth client: 123-selftest.apps.googleusercontent.com" <<<"${OUT}"
OUT="$(./box accounts list)"; grep -q "one@example.com: not approved yet" <<<"${OUT}"  # the earlier name still works
grep -q '^COMPOSE_PROFILES=accounts$' .env
OUT="$(box_status)"; grep -q "http://localhost:${TEST_PORT}/accounts/google/one@example.com/drive" <<<"${OUT}" \
  && grep -q "one@example.com: drive, docs, sheets; not approved yet" <<<"${OUT}"
# A new choice replaces the old one.
OUT="$(./box account auth google one@example.com gmail </dev/null)"; grep -q "auth%2Fgmail" <<<"${OUT}"
if grep -q "auth%2Fdocuments" <<<"${OUT}"; then echo "FAIL: the new approval link still asks for a service dropped"; exit 1; fi
grep -q '^BOX_ACCOUNTS=google/one@example.com/gmail$' .env
OUT="$(./box account remove google one@example.com)"; grep -q "Removed one@example.com" <<<"${OUT}"
OUT="$(box_status)"; if grep -q "/accounts/google/one@example.com/" <<<"${OUT}"; then echo "FAIL: box_status still lists a removed account"; exit 1; fi
grep -q '^BOX_ACCOUNTS=$' .env && grep -q '^COMPOSE_PROFILES=$' .env
# A box from before account MCP servers: its old setting is cleared on update.
echo 'BOX_GWS_ACCOUNTS=old@example.com' >> .env
./box new-secret mcp </dev/null
if ./box new-secret </dev/null >/dev/null 2>&1; then echo "FAIL: ./box new-secret ran without saying which login"; exit 1; fi
OUT="$(./box update "${PACKAGE}")"; grep -q "Google Workspace has moved" <<<"${OUT}"
grep -q '^BOX_GWS_ACCOUNTS=$' .env
./box down
# A stopped box whose port is taken moves to the next free one and says so.
python3 -m http.server "${TEST_PORT}" --bind 127.0.0.1 >/dev/null 2>&1 &
SQUATTER=$!
sleep 1
OUT="$(./box up)"; kill "${SQUATTER}"
grep -q "now opens at http://localhost:$((TEST_PORT + 1))" <<<"${OUT}" && grep -q "^BOX_LOCAL_PORT=$((TEST_PORT + 1))\$" .env
OUT="$(box_status)"; grep -q "http://localhost:$((TEST_PORT + 1))/mcp" <<<"${OUT}"
STATUS="$(./box status)"; grep -q "Local front door:  http://localhost:$((TEST_PORT + 1)) 401" <<<"${STATUS}"
./box down

step "All tests passed"
