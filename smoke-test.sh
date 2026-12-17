#!/usr/bin/env bash
# Builds nothing: runs an already-built image and checks that
#  - the front door refuses requests without the right login,
#  - the web desktop answers with its login, checked against a hash,
#  - Claude's endpoint reaches the running Chromium (lists its open tab),
#  - a restart on the same volume keeps the profile and the boot log,
#  - no password is written to the volume.
# Usage: smoke-test.sh <image>
set -euo pipefail

IMAGE="${1:?usage: smoke-test.sh <image>}"
NAME="browser-box-smoke-$$"
PORT=18080
DATA="$(mktemp -d)"
TOKEN="$(openssl rand -hex 20)"
PASS="$(openssl rand -hex 20)"
URL="http://127.0.0.1:${PORT}"

# The box only ever sees hashes, made the way ./box makes them.
hash() { printf '%s\n' "$1" | docker run --rm -i --entrypoint caddy "${IMAGE}" hash-password | base64 | tr -d '\n'; }
GUI_HASH="$(hash "${PASS}")"
AGENT_HASH="$(hash "${TOKEN}")"

cleanup() { docker rm -f "${NAME}" >/dev/null 2>&1 || true; sudo rm -rf "${DATA}" 2>/dev/null || rm -rf "${DATA}"; }
trap cleanup EXIT

fail() { echo "FAIL: $*" >&2; docker logs "${NAME}" 2>&1 | tail -40 >&2; exit 1; }
pass() { echo "ok - $*"; }
code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }

start() {
  docker run -d --name "${NAME}" --shm-size=1g -p "${PORT}:8080" \
    -e PUID=1000 -e PGID=1000 -e BOX_GUI_USER=box \
    -e BOX_GUI_HASH="${GUI_HASH}" -e BOX_AGENT_HASH="${AGENT_HASH}" \
    -v "${DATA}:/config" "${IMAGE}" >/dev/null
  for _ in $(seq 1 90); do
    [ "$(code -u "box:${PASS}" "${URL}/")" = 200 ] && return 0
    sleep 2
  done
  fail "web desktop did not come up"
}

H=(-u "claude:${TOKEN}" -H "Content-Type: application/json" -H "Accept: application/json, text/event-stream")
mcp_tabs() {
  local sid
  sid=$(curl -s -D - -o /dev/null "${H[@]}" -X POST "${URL}/mcp" \
    -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"smoke","version":"0"}}}' \
    | awk 'tolower($1)=="mcp-session-id:"{print $2}' | tr -d '\r')
  [ -n "${sid}" ] || return 1
  curl -s "${H[@]}" -H "mcp-session-id: ${sid}" -X POST "${URL}/mcp" -d '{"jsonrpc":"2.0","method":"notifications/initialized"}' >/dev/null
  curl -s "${H[@]}" -H "mcp-session-id: ${sid}" -X POST "${URL}/mcp" \
    -d '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"browser_tabs","arguments":{"action":"list"}}}'
}

start
pass "web desktop answers with its login"
[ "$(code "${URL}/")" = 401 ] || fail "desktop reachable without a login"
[ "$(code -u "claude:${TOKEN}" "${URL}/")" = 401 ] || fail "desktop accepts Claude's login"
pass "desktop refuses no login and Claude's login"
[ "$(code "${URL}/mcp")" = 401 ] || fail "Claude's endpoint reachable without a login"
[ "$(code -u "claude:wrong" "${URL}/mcp")" = 401 ] || fail "Claude's endpoint accepts a wrong password"
[ "$(code -u "box:${PASS}" "${URL}/mcp")" = 401 ] || fail "Claude's endpoint accepts the desktop login"
pass "Claude's endpoint refuses no login, a wrong one, and the desktop's"

for _ in $(seq 1 30); do
  OUT="$(mcp_tabs || true)"
  grep -q '(current)' <<<"${OUT}" && break
  sleep 2
done
grep -q '(current)' <<<"${OUT}" || fail "Playwright MCP could not list Chromium's tabs: ${OUT}"
pass "Claude's endpoint sees Chromium's open tab"

docker restart "${NAME}" >/dev/null
for _ in $(seq 1 90); do [ "$(code -u "box:${PASS}" "${URL}/")" = 200 ] && break; sleep 2; done
LOG="$(curl -s -u "claude:${TOKEN}" "${URL}/box/boot-log")"
echo "${LOG}"
[ "$(echo "${LOG}" | grep -c volume_created=)" -ge 2 ] || fail "boot log did not survive the restart"
[ "$(echo "${LOG}" | sed -n 's/.*volume_created=\([^ ]*\).*/\1/p' | sort -u | wc -l)" = 1 ] || fail "volume_created changed across restart"
grep -q 'profile_present=yes' <<<"$(tail -1 <<<"${LOG}")" || fail "browser profile missing after restart"
pass "restart keeps the volume, boot log, and browser profile"

for SECRET in "${TOKEN}" "${PASS}"; do
  if sudo grep -rqs "${SECRET}" "${DATA}" 2>/dev/null || grep -rqs "${SECRET}" "${DATA}" 2>/dev/null; then
    fail "a password was written to the volume"
  fi
done
pass "no password written to the volume"

echo "all smoke tests passed"
