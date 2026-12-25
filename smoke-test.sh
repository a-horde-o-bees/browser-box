#!/usr/bin/env bash
# Builds nothing: runs an already-built image and checks that
#  - the front door refuses requests without the right login,
#  - the web desktop answers with its login, checked against a hash,
#  - the agent endpoint reaches the running Chromium (lists its open tab),
#  - the hand_to_person tool needs the MCP login, brings a tab forward,
#    and returns the box's link; box_status lists the accounts, their
#    approvals, and the .mcp.json entries,
#  - /box/files needs the MCP login, takes a file in and gives it back
#    unchanged, refuses unsafe names and oversized files, and deletes,
#  - the switch page needs the desktop login, refuses forms from other
#    sites, and turns agent access off (debugging port closed, Playwright
#    MCP stopped, Chromium back up) and on again,
#  - Chromium's own sign-in and new profiles are turned off by policy, and
#    its downloads go to the files folder,
#  - box-clean deletes old tool output, and old files only with --files,
#    and the cleanup service runs,
#  - a restart on the same volume keeps the profile and the boot log,
#  - no password is written to the volume,
#  - with an accounts image and a stand-in for Google: each account's
#    servers at /accounts/<provider>/<account>/<service> behind the MCP
#    login; an approval finishes at the box's localhost, which reaches the
#    callback and nothing else; calls go on with the account's token and
#    without the box's login; an approval request and its answer pass
#    through; a web page in the box cannot reach the container directly;
#    refused while agent access is off; signing out before a new approval
#    revokes the sign-in and keeps the client; removal deletes both.
# Usage: smoke-test.sh <image> [<accounts image>]
set -euo pipefail

IMAGE="${1:?usage: smoke-test.sh <image> [<accounts image>]}"
ACC_IMAGE="${2:-}"
HERE="$(cd "$(dirname "$0")" && pwd)"
NAME="browser-box-smoke-$$"
ACC_NAME="${NAME}-accounts"
MOCK_NAME="${NAME}-mock"
NET="${NAME}-net"
ACC_DATA="$(mktemp -d)"
ACCOUNTS="google/one@example.com/drive+docs,google/two@example.com/drive"
PORT=18080
DATA="$(mktemp -d)"
WORK="$(mktemp -d)"
TOKEN="$(openssl rand -hex 20)"
PASS="$(openssl rand -hex 20)"
URL="http://127.0.0.1:${PORT}"

# The box only ever sees hashes, made the way ./box makes them.
hash() { printf '%s\n' "$1" | docker run --rm -i --entrypoint caddy "${IMAGE}" hash-password | base64 | tr -d '\n'; }
GUI_HASH="$(hash "${PASS}")"
MCP_HASH="$(hash "${TOKEN}")"

cleanup() {
  docker rm -f "${NAME}" "${ACC_NAME}" "${MOCK_NAME}" >/dev/null 2>&1 || true
  docker network rm "${NET}" >/dev/null 2>&1 || true
  sudo rm -rf "${ACC_DATA}" 2>/dev/null || rm -rf "${ACC_DATA}"
  sudo rm -rf "${DATA}" 2>/dev/null || rm -rf "${DATA}"
  rm -rf "${WORK}"
}
trap cleanup EXIT

fail() {
  echo "FAIL: $*" >&2
  docker logs "${NAME}" 2>&1 | tail -40 >&2
  if [ -n "${ACC_IMAGE}" ]; then docker logs "${ACC_NAME}" 2>&1 | tail -20 >&2; fi
  exit 1
}
pass() { echo "ok - $*"; }
code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }

docker network create "${NET}" >/dev/null

# The accounts container, with a stand-in for Google's token address and
# MCP servers: Google is never called.
if [ -n "${ACC_IMAGE}" ]; then
  sudo chown -R 1000:1000 "${ACC_DATA}" 2>/dev/null || chmod -R a+rwX "${ACC_DATA}"
  docker run -d --name "${MOCK_NAME}" --network "${NET}" --network-alias mock \
    -v "${HERE}/accounts/mock-google.py:/mock.py:ro" --entrypoint python3 "${ACC_IMAGE}" /mock.py 9100 >/dev/null
  docker run -d --name "${ACC_NAME}" --network "${NET}" --network-alias accounts \
    -e BOX_ACCOUNTS="${ACCOUNTS}" -e BOX_ACCOUNTS_TEST_UPSTREAM=http://mock:9100 \
    -v "${ACC_DATA}:/data" "${ACC_IMAGE}" >/dev/null
fi

start() {
  docker run -d --name "${NAME}" --network "${NET}" --shm-size=1g -p "${PORT}:8080" \
    -e PUID=1000 -e PGID=1000 -e BOX_GUI_USER=box -e BOX_ACCOUNTS="${ACC_IMAGE:+${ACCOUNTS}}" \
    -e BOX_GUI_HASH="${GUI_HASH}" -e BOX_MCP_HASH="${MCP_HASH}" \
    -e BOX_FILES_MAX_MB=1 \
    -v "${DATA}:/config" "${IMAGE}" >/dev/null
  for _ in $(seq 1 90); do
    [ "$(code -u "box:${PASS}" "${URL}/")" = 200 ] && return 0
    sleep 2
  done
  fail "web desktop did not come up"
}

H=(-u "mcp:${TOKEN}" -H "Content-Type: application/json" -H "Accept: application/json, text/event-stream")
INIT='{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"smoke","version":"0"}}}'
# mcp_call PATH BODY: initializes a session at PATH, then sends BODY in it.
mcp_call() {
  local sid
  sid=$(curl -s -D - -o /dev/null "${H[@]}" -X POST "${URL}$1" -d "${INIT}" \
    | awk 'tolower($1)=="mcp-session-id:"{print $2}' | tr -d '\r')
  [ -n "${sid}" ] || return 1
  curl -s "${H[@]}" -H "mcp-session-id: ${sid}" -X POST "${URL}$1" -d '{"jsonrpc":"2.0","method":"notifications/initialized"}' >/dev/null
  curl -s "${H[@]}" -H "mcp-session-id: ${sid}" -X POST "${URL}$1" -d "$2"
}
mcp_tabs() {
  mcp_call /mcp '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"browser_tabs","arguments":{"action":"list"}}}'
}
# One request to an account's server, as Claude Code sends it: no session,
# and what the client can do stated in the request.
DRIVE=/accounts/google/one@example.com/drive
CAN_ASK='"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{"elicitation":{"form":{}}}}'
acc_call() { curl -s "${H[@]}" -H "MCP-Protocol-Version: 2026-07-28" -H "Mcp-Method: tools/call" -H "Mcp-Param-File-Id: smoke" -X POST "${URL}$1" -d "$2"; }
acc() { docker exec "${ACC_NAME}" box-accounts "$@"; }

start
pass "web desktop answers with its login"

# Chromium's own sign-in (sync) cannot work in Chromium and leaves a blank
# window, and other profiles would be invisible to the agent: the image
# turns both off with a policy file where this Chromium reads them.
docker exec "${NAME}" node -e '
  const p = JSON.parse(require("fs").readFileSync("/etc/chromium/policies/managed/browser-box.json", "utf8"));
  if (p.BrowserSignin !== 0 || p.BrowserAddPersonEnabled !== false) process.exit(1);
  if (p.DownloadDirectory !== "/config/box/mcp-output/files") process.exit(1);' \
  || fail "browser policy missing or wrong"
docker exec "${NAME}" grep -qa /etc/chromium/policies /usr/lib/chromium/chromium \
  || fail "this Chromium does not read /etc/chromium/policies"
[ "$(docker exec "${NAME}" stat -c %U /config/box/mcp-output/files)" = abc ] \
  || fail "files folder missing or not owned by the browser's user"
pass "browser policy turns off Chromium sign-in and new profiles, and downloads to the files folder"
[ "$(code "${URL}/")" = 401 ] || fail "desktop reachable without a login"
[ "$(code -u "mcp:${TOKEN}" "${URL}/")" = 401 ] || fail "desktop accepts the MCP login"
pass "desktop refuses no login and the MCP login"
[ "$(code "${URL}/mcp")" = 401 ] || fail "agent endpoint reachable without a login"
[ "$(code -u "mcp:wrong" "${URL}/mcp")" = 401 ] || fail "agent endpoint accepts a wrong password"
[ "$(code -u "box:${PASS}" "${URL}/mcp")" = 401 ] || fail "agent endpoint accepts the desktop login"
pass "agent endpoint refuses no login, a wrong one, and the desktop's"

for _ in $(seq 1 30); do
  OUT="$(mcp_tabs || true)"
  grep -q '(current)' <<<"${OUT}" && break
  sleep 2
done
grep -q '(current)' <<<"${OUT}" || fail "Playwright MCP could not list Chromium's tabs: ${OUT}"
pass "agent endpoint sees Chromium's open tab"

# hand_to_person: the MCP login only; brings the named tab forward.
[ "$(code -X POST "${URL}/box/mcp")" = 401 ] || fail "hand_to_person reachable without a login"
[ "$(code -u "box:${PASS}" -X POST "${URL}/box/mcp")" = 401 ] || fail "hand_to_person accepts the desktop login"
docker exec "${NAME}" curl -fs -X PUT "http://127.0.0.1:9222/json/new?about:blank%23smoke-tab" >/dev/null \
  || fail "could not open a test tab"
OUT="$(curl -s "${H[@]}" -X POST "${URL}/box/mcp" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"hand_to_person","arguments":{"reason":"smoke test","url":"smoke-tab"}}}')"
grep -q 'http://localhost:8080/' <<<"${OUT}" || fail "hand_to_person gave no link: ${OUT}"
grep -q 'is now in front' <<<"${OUT}" || fail "hand_to_person did not bring the tab forward: ${OUT}"
pass "hand_to_person needs the MCP login, brings the tab forward, and gives the link"

# /box/files: the MCP login only; a file goes in and comes back unchanged.
F="${URL}/box/files"
M=(-u "mcp:${TOKEN}")
[ "$(code "${F}")" = 401 ] || fail "files reachable without a login"
[ "$(code -u "box:${PASS}" "${F}")" = 401 ] || fail "files accept the desktop login"
head -c 300000 /dev/urandom > "${WORK}/small"
head -c 1100000 /dev/urandom > "${WORK}/big"
ENC='smoke%20file%20(1).bin'
[ "$(code "${M[@]}" --upload-file "${WORK}/small" "${F}/${ENC}")" = 201 ] || fail "upload refused"
grep -q '"path": "/config/box/mcp-output/files/smoke file (1).bin"' <<<"$(curl -fs "${M[@]}" "${F}")" \
  || fail "upload not listed with its path"
curl -fs "${M[@]}" "${F}/${ENC}" | cmp -s - "${WORK}/small" || fail "download differs from upload"
[ "$(docker exec "${NAME}" stat -c %U "/config/box/mcp-output/files/smoke file (1).bin")" = abc ] \
  || fail "upload not in the files folder as the browser's user"
# Refused by the helper (400), or by the front door before it gets there.
for BAD in '..%2Fescape.bin' '.hidden' 'a%00b'; do
  case "$(code "${M[@]}" --upload-file "${WORK}/small" "${F}/${BAD}")" in
    400|401|404) ;;
    *) fail "accepted the name ${BAD}" ;;
  esac
done
docker exec "${NAME}" sh -c '! find /config -name escape.bin | grep -q .' || fail "a file escaped the files folder"
[ "$(code "${M[@]}" --upload-file "${WORK}/big" "${F}/big.bin")" = 413 ] || fail "accepted a file over the limit"
[ "$(code "${M[@]}" -X DELETE "${F}/${ENC}")" = 200 ] || fail "delete refused"
[ "$(code "${M[@]}" "${F}/${ENC}")" = 404 ] || fail "deleted file still there"
[ "$(curl -fs "${M[@]}" "${F}" | tr -d ' \n')" = '[]' ] || fail "files folder not empty after delete"
pass "files need the MCP login; upload, list, download, and delete work; bad names and big files refused"

# Account MCP servers: a pass-through, behind the MCP login.
if [ -n "${ACC_IMAGE}" ]; then
  [ "$(code -X POST "${URL}${DRIVE}")" = 401 ] || fail "account server reachable without a login"
  [ "$(code -u "box:${PASS}" -X POST "${URL}${DRIVE}")" = 401 ] || fail "account server accepts the desktop login"
  [ "$(code -u "mcp:wrong" -X POST "${URL}${DRIVE}")" = 401 ] || fail "account server accepts a wrong password"
  for _ in $(seq 1 30); do
    OUT="$(acc_call "${DRIVE}" '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' || true)"
    grep -q 'cannot use the google account one@example.com' <<<"${OUT}" && break
    sleep 2
  done
  grep -q './box account auth google one@example.com' <<<"${OUT}" || fail "an account not yet approved does not say so: ${OUT}"
  [ "$(code "${H[@]}" -X POST -d '{}' "${URL}/accounts/google/three@example.com/drive")" = 404 ] || fail "an account the box does not have is served"
  [ "$(code "${H[@]}" -X POST -d '{}' "${URL}/accounts/google/two@example.com/docs")" = 404 ] || fail "a service the account does not have is served"
  pass "account servers need the MCP login, and say when an account is not approved"

  # The owner's side: a made-up OAuth client, the approval link, and the
  # provider's redirect back as the box's Chromium would follow it.
  printf '123-smoke.apps.googleusercontent.com\nGOCSPX-smoke_secret\n' | docker exec -i "${ACC_NAME}" box-accounts client-set google one@example.com >/dev/null \
    || fail "the OAuth client was not installed"
  LINK="$(acc auth-url google one@example.com)"
  grep -q 'redirect_uri=http%3A%2F%2F127.0.0.1%3A8701%2Foauth%2Fcallback' <<<"${LINK}" || fail "approval link does not return to the box's localhost: ${LINK}"
  grep -q 'login_hint=one%40example.com' <<<"${LINK}" || fail "approval link does not name the account"
  STATE="$(grep -o 'state=[^&]*' <<<"${LINK}" | cut -d= -f2)"
  OUT="$(docker exec "${NAME}" curl -s "http://127.0.0.1:8701/oauth/callback?state=${STATE}&code=code-for:other@example.com")"
  grep -q 'not one@example.com, so it was not kept' <<<"${OUT}" || fail "an approval given as another account was kept: ${OUT}"
  STATE="$(acc auth-url google one@example.com | grep -o 'state=[^&]*' | cut -d= -f2)"
  OUT="$(docker exec "${NAME}" curl -s "http://127.0.0.1:8701/oauth/callback?state=${STATE}&code=code-for:one@example.com")"
  grep -q 'the box can now act as one@example.com' <<<"${OUT}" || fail "the box's localhost does not finish an approval: ${OUT}"
  OUT="$(docker exec "${NAME}" curl -s "http://127.0.0.1:8701/oauth/callback?state=${STATE}&code=code-for:one@example.com")"
  grep -q 'not one the box is waiting for' <<<"${OUT}" || fail "an approval link worked twice: ${OUT}"
  [ "$(docker exec "${NAME}" curl -s -o /dev/null -w '%{http_code}' -X POST "http://127.0.0.1:8701${DRIVE}")" = 404 ] \
    || fail "the callback listener passes more than the callback"
  [ "$(docker exec "${NAME}" curl -s -o /dev/null -w '%{http_code}' -X POST "http://accounts:8701${DRIVE}")" = 403 ] \
    || fail "the accounts container forwards a request that did not come through the front door"
  [ "$(code -u "mcp:${TOKEN}" "${URL}/oauth/callback")" = 401 ] || fail "callback reachable through the front door"
  grep -q 'google one@example.com drive+docs approve-again' <<<"$(acc status)" || fail "status does not show the approval: $(acc status)"
  [ "$(docker exec "${ACC_NAME}" id -u)" = 1000 ] || fail "accounts container runs as root"
  [ "$(docker exec "${ACC_NAME}" stat -c %a /data/google/one@example.com.json)" = 600 ] || fail "the stored sign-in is readable by others"
  pass "an approval finishes at the box's localhost, which reaches only the callback, and only for the account asked for"

  # box_status: the accounts, their approvals, and the .mcp.json entries.
  OUT="$(curl -s "${H[@]}" -X POST "${URL}/box/mcp" -d '{"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"box_status"}}')"
  grep -q 'one@example.com: drive, docs; needs approving again' <<<"${OUT}" || fail "box_status does not show an approval that is short of a service: ${OUT}"
  grep -q 'two@example.com: drive; has no OAuth client yet' <<<"${OUT}" || fail "box_status does not show an account with no client: ${OUT}"
  grep -q 'http://localhost:8080/accounts/google/two@example.com/drive' <<<"${OUT}" || fail "box_status does not list an account's entry: ${OUT}"
  [ "$(docker exec "${NAME}" curl -s -o /dev/null -w '%{http_code}' http://accounts:8701/status)" = 403 ] \
    || fail "a web page in the box can read the accounts' approvals"
  pass "box_status lists each account's approval and the .mcp.json entries; the accounts' status is not open to web pages"

  OUT="$(acc_call "${DRIVE}" '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"seen"}}')"
  grep -q 'Bearer mock-access' <<<"${OUT}" || fail "the call did not go on with the account's token: ${OUT}"
  grep -q 'service\\": \\"drive' <<<"${OUT}" || fail "the call did not reach the drive server: ${OUT}"
  grep -q 'mcp-param-file-id\\": \\"smoke' <<<"${OUT}" || fail "an Mcp-Param header did not go on to the provider: ${OUT}"
  if grep -qi -e 'Basic ' -e x-forwarded -e x-box-front <<<"${OUT}"; then fail "the box's login or headers went on to the provider: ${OUT}"; fi
  OUT="$(acc_call "${DRIVE}" '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"trash_file","arguments":{"fileId":"x"},'"${CAN_ASK}"'}}')"
  grep -q '"resultType": "input_required"' <<<"${OUT}" || fail "the approval request did not come through: ${OUT}"
  grep -q 'elicitation/create' <<<"${OUT}" || fail "the approval request lost its form: ${OUT}"
  OUT="$(acc_call "${DRIVE}" '{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"trash_file","arguments":{"fileId":"x"},"inputResponses":{"approval_choice":{"action":"accept","content":{"approval_choice":"ALLOW_ONCE"}}},'"${CAN_ASK}"'}}')"
  grep -q '"trashed"' <<<"${OUT}" || fail "the approval's answer did not go through: ${OUT}"
  OUT="$(acc_call /accounts/google/one@example.com/docs '{"jsonrpc":"2.0","id":6,"method":"tools/list"}')"
  grep -q 'not approved yet for docs' <<<"${OUT}" || fail "a service the approval does not cover was served: ${OUT}"
  pass "calls go on with the account's token and without the box's login; an approval request and its answer pass through"
fi

# The switch page: desktop login only, same-site forms only.
[ "$(code "${URL}/box/agent")" = 401 ] || fail "switch page reachable without a login"
[ "$(code -u "mcp:${TOKEN}" "${URL}/box/agent")" = 401 ] || fail "switch page accepts the MCP login"
grep -q "Agent access is on" <<<"$(curl -s -u "box:${PASS}" "${URL}/box/agent")" || fail "switch page does not show access on"
[ "$(code -u "box:${PASS}" -X POST -H 'Origin: https://elsewhere.example' -d access=off "${URL}/box/agent")" = 403 ] \
  || fail "switch page accepts a form from another site"
pass "switch page needs the desktop login and refuses forms from other sites"

debug_port_open() { docker exec "${NAME}" curl -fs --max-time 2 http://127.0.0.1:9222/json/version >/dev/null 2>&1; }
[ "$(code -u "box:${PASS}" -X POST -H "Origin: ${URL}" -d access=off "${URL}/box/agent")" = 303 ] \
  || fail "switch page did not take the switch"
OFF=0
for _ in $(seq 1 30); do
  if ! debug_port_open && [ "$(code "${H[@]}" -X POST -d '{}' "${URL}/mcp")" = 502 ] \
     && docker exec "${NAME}" pgrep -x chromium >/dev/null; then OFF=1; break; fi
  sleep 2
done
[ "${OFF}" = 1 ] || fail "turning access off did not close the port, stop Playwright MCP, and bring Chromium back"
grep -q "Agent access is off" <<<"$(curl -s -u "box:${PASS}" "${URL}/box/agent")" || fail "switch page does not show access off"
[ "$(code "${M[@]}" "${F}")" = 503 ] || fail "files reachable while agent access is off"
if [ -n "${ACC_IMAGE}" ]; then
  [ "$(code "${H[@]}" -X POST -d '{}' "${URL}${DRIVE}")" = 503 ] || fail "account server reachable while agent access is off"
fi
pass "access off: debugging port closed, Playwright MCP stopped, files and account servers closed, Chromium running"

docker exec -u abc "${NAME}" box-agent on >/dev/null
for _ in $(seq 1 30); do
  OUT="$(mcp_tabs || true)"
  grep -q '(current)' <<<"${OUT}" && break
  sleep 2
done
grep -q '(current)' <<<"${OUT}" || fail "agent access did not come back on: ${OUT}"
if [ -n "${ACC_IMAGE}" ]; then
  OUT="$(acc_call "${DRIVE}" '{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"seen"}}')"
  grep -q 'Bearer mock-access' <<<"${OUT}" || fail "account server did not come back with agent access: ${OUT}"
  # Before a new approval, the sign-in ends at the provider; the client stays.
  grep -q '^revoked$' <<<"$(acc sign-out google one@example.com)" || fail "signing out did not revoke the sign-in"
  grep -q 'google one@example.com drive+docs not-approved 123-smoke' <<<"$(acc status)" || fail "signing out kept the sign-in or lost the client: $(acc status)"
  # Removing an account deletes what the box keeps for it, client included.
  grep -q '^no-sign-in$' <<<"$(acc remove google one@example.com)" || fail "removing a signed-out account did not say it had no sign-in"
  docker exec "${ACC_NAME}" test ! -e /data/google/one@example.com.json || fail "removing an account left its record"
  docker exec "${ACC_NAME}" test ! -e /data/clients/123-smoke.apps.googleusercontent.com.json || fail "removing an account left its unused client"
fi
pass "access on again: agent endpoint sees Chromium's tabs"

# Chromium closed, as when its last tab is closed: it starts again by
# itself. A second launch, as from the desktop's menu, starts no second
# launcher.
main_chromium() {
  for pid in $(docker exec "${NAME}" pgrep -x chromium); do
    docker exec "${NAME}" grep -qa -- '--type=' "/proc/${pid}/cmdline" 2>/dev/null || { echo "${pid}"; return; }
  done
}
OLD="$(main_chromium)"
[ -n "${OLD}" ] || fail "no Chromium main process found"
docker exec "${NAME}" kill -TERM "${OLD}"
BACK=0
for _ in $(seq 1 40); do
  NEW="$(main_chromium || true)"
  if [ -n "${NEW}" ] && [ "${NEW}" != "${OLD}" ] && debug_port_open; then BACK=1; break; fi
  sleep 1
done
[ "${BACK}" = 1 ] || fail "Chromium did not start again after it was closed"
for _ in $(seq 1 30); do
  OUT="$(mcp_tabs || true)"
  grep -q '(current)' <<<"${OUT}" && break
  sleep 2
done
grep -q '(current)' <<<"${OUT}" || fail "the agent endpoint did not reach Chromium after it started again: ${OUT}"
docker exec -u abc "${NAME}" timeout 20 wrapped-chromium || fail "a second launch did not return"
[ "$(docker exec "${NAME}" pgrep -fc 'bash /usr/bin/wrapped-chromium')" = 1 ] || fail "a second launch left two launchers"
pass "Chromium closed: it starts again by itself, agents reach it, and a second launch starts no second launcher"

# The restart button on the page at /box/agent.
grep -q "Restart the browser" <<<"$(curl -s -u "box:${PASS}" "${URL}/box/agent")" || fail "the page has no restart button"
[ "$(code -u "box:${PASS}" -X POST -H 'Origin: https://elsewhere.example' -d restart=1 "${URL}/box/agent")" = 403 ] \
  || fail "the restart button accepts a form from another site"
OLD="$(main_chromium)"
[ "$(code -u "box:${PASS}" -X POST -H "Origin: ${URL}" -d restart=1 "${URL}/box/agent")" = 303 ] \
  || fail "the restart button did not take the request"
BACK=0
for _ in $(seq 1 40); do
  NEW="$(main_chromium || true)"
  if [ -n "${NEW}" ] && [ "${NEW}" != "${OLD}" ] && debug_port_open; then BACK=1; break; fi
  sleep 1
done
[ "${BACK}" = 1 ] || fail "the restart button did not restart Chromium"
grep -q "Agent access is on" <<<"$(curl -s -u "box:${PASS}" "${URL}/box/agent")" || fail "restarting changed agent access"
pass "restart button: same-site forms only, restarts Chromium, leaves agent access as it was"

# The switch also applies after a restart that finds it off.
docker exec "${NAME}" test ! -e /config/box/agent-off || fail "agent-off marker left while access is on"

# Cleanup: old tool output goes daily; the files folder only when asked.
docker exec -u abc "${NAME}" sh -c 'cd /config/box/mcp-output &&
  touch -d "20 days ago" old-snapshot.yml files/old-download.pdf && touch new-snapshot.yml' \
  || fail "could not make test files"
grep -q old-snapshot.yml <<<"$(docker exec -u abc "${NAME}" box-clean 14)" || fail "box-clean did not report the old file"
docker exec "${NAME}" test ! -e /config/box/mcp-output/old-snapshot.yml || fail "box-clean kept old tool output"
docker exec "${NAME}" test -e /config/box/mcp-output/new-snapshot.yml || fail "box-clean deleted new tool output"
docker exec "${NAME}" test -e /config/box/mcp-output/files/old-download.pdf || fail "box-clean touched the files folder"
docker exec -u abc "${NAME}" box-clean --files 14 >/dev/null
docker exec "${NAME}" test ! -e /config/box/mcp-output/files/old-download.pdf || fail "box-clean --files kept an old file"
docker exec "${NAME}" test -d /config/box/mcp-output/files || fail "box-clean removed the files folder"
# Captured first: grep -q stops reading early, and pipefail would count
# docker logs' broken pipe as a failure.
grep -q 'agent tool output older than 14 days' <<<"$(docker logs "${NAME}" 2>&1)" || fail "cleanup service did not run"
pass "box-clean deletes old tool output, old files only with --files; the cleanup service runs"

docker restart "${NAME}" >/dev/null
for _ in $(seq 1 90); do [ "$(code -u "box:${PASS}" "${URL}/")" = 200 ] && break; sleep 2; done
LOG="$(curl -s -u "mcp:${TOKEN}" "${URL}/box/boot-log")"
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
