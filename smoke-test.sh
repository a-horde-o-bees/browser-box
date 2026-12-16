#!/usr/bin/env bash
# Builds nothing: runs an already-built image and checks that
#  - the front door refuses requests without a password or token,
#  - the web desktop answers with the password,
#  - Claude's endpoint reaches the running Chromium (lists its open tab),
#  - a restart on the same volume keeps the profile and the boot log,
#  - no secret is written to the volume by Caddy.
# Usage: smoke-test.sh <image>
set -euo pipefail

IMAGE="${1:?usage: smoke-test.sh <image>}"
NAME="nkcc-browser-smoke-$$"
PORT=18080
DATA="$(mktemp -d)"
TOKEN="$(openssl rand -hex 24)"
PASS="smoke-test-password-$$"
URL="http://127.0.0.1:${PORT}"

cleanup() { docker rm -f "${NAME}" >/dev/null 2>&1 || true; sudo rm -rf "${DATA}" 2>/dev/null || rm -rf "${DATA}"; }
trap cleanup EXIT

fail() { echo "FAIL: $*" >&2; docker logs "${NAME}" 2>&1 | tail -40 >&2; exit 1; }
pass() { echo "ok - $*"; }
code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }

start() {
  docker run -d --name "${NAME}" --shm-size=1g -p "${PORT}:8080" \
    -e PUID=1000 -e PGID=1000 -e NKCC_GUI_USER=nkcc \
    -e NKCC_GUI_PASSWORD="${PASS}" -e NKCC_AGENT_TOKEN="${TOKEN}" \
    -v "${DATA}:/config" "${IMAGE}" >/dev/null
  for _ in $(seq 1 90); do
    [ "$(code -u "nkcc:${PASS}" "${URL}/")" = 200 ] && return 0
    sleep 2
  done
  fail "web desktop did not come up"
}

H=(-H "Authorization: Bearer ${TOKEN}" -H "Content-Type: application/json" -H "Accept: application/json, text/event-stream")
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
pass "web desktop answers with the password"
[ "$(code "${URL}/")" = 401 ] || fail "desktop reachable without password"
pass "desktop refuses requests without the password"
[ "$(code "${URL}/mcp")" = 401 ] || fail "agent endpoint reachable without token"
[ "$(code -H "Authorization: Bearer wrong" "${URL}/mcp")" = 401 ] || fail "agent endpoint accepts a wrong token"
pass "agent endpoint refuses missing and wrong tokens"

for _ in $(seq 1 30); do
  OUT="$(mcp_tabs || true)"
  echo "${OUT}" | grep -q '(current)' && break
  sleep 2
done
echo "${OUT}" | grep -q '(current)' || fail "Playwright MCP could not list Chromium's tabs: ${OUT}"
pass "Claude's endpoint sees Chromium's open tab"

docker restart "${NAME}" >/dev/null
for _ in $(seq 1 90); do [ "$(code -u "nkcc:${PASS}" "${URL}/")" = 200 ] && break; sleep 2; done
LOG="$(curl -s -H "Authorization: Bearer ${TOKEN}" "${URL}/nkcc/boot-log")"
echo "${LOG}"
[ "$(echo "${LOG}" | grep -c volume_created=)" -ge 2 ] || fail "boot log did not survive the restart"
[ "$(echo "${LOG}" | sed -n 's/.*volume_created=\([^ ]*\).*/\1/p' | sort -u | wc -l)" = 1 ] || fail "volume_created changed across restart"
echo "${LOG}" | tail -1 | grep -q 'profile_present=yes' || fail "browser profile missing after restart"
pass "restart keeps the volume, boot log, and browser profile"

if sudo grep -rqs "${TOKEN}" "${DATA}" 2>/dev/null || grep -rqs "${TOKEN}" "${DATA}" 2>/dev/null; then
  fail "agent token was written to the volume"
fi
pass "no secret written to the volume"

echo "all smoke tests passed"
