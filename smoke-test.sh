#!/usr/bin/env bash
# Builds nothing: runs an already-built image and checks that
#  - the front door refuses requests without the right login,
#  - the web desktop answers with its login, checked against a hash,
#  - the agent endpoint reaches the running Chromium (lists its open tab),
#  - the hand_to_person tool needs the MCP login, brings a tab forward,
#    and returns the box's link,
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
#  - with a Google Workspace image: one server for every account at
#    /gws/mcp behind the MCP login, where each call names its account,
#    with sharing tools left out; its approval link points at the box's
#    localhost, which reaches the server's OAuth callback and nothing
#    else; refused while agent access is off.
# Usage: smoke-test.sh <image> [<gws image>]
set -euo pipefail

IMAGE="${1:?usage: smoke-test.sh <image> [<gws image>]}"
GWS_IMAGE="${2:-}"
NAME="browser-box-smoke-$$"
GWS_NAME="${NAME}-gws"
NET="${NAME}-net"
GWS_DATA="$(mktemp -d)"
ACCOUNTS="one@example.com, legacy:Two@example.com"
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
  docker rm -f "${NAME}" "${GWS_NAME}" >/dev/null 2>&1 || true
  docker network rm "${NET}" >/dev/null 2>&1 || true
  sudo rm -rf "${GWS_DATA}" 2>/dev/null || rm -rf "${GWS_DATA}"
  sudo rm -rf "${DATA}" 2>/dev/null || rm -rf "${DATA}"
  rm -rf "${WORK}"
}
trap cleanup EXIT

fail() {
  echo "FAIL: $*" >&2
  docker logs "${NAME}" 2>&1 | tail -40 >&2
  if [ -n "${GWS_IMAGE}" ]; then docker logs "${GWS_NAME}" 2>&1 | tail -20 >&2; fi
  exit 1
}
pass() { echo "ok - $*"; }
code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }

docker network create "${NET}" >/dev/null

# The Google Workspace server, with a made-up OAuth client: enough to
# start, route, and make approval links; Google is never called.
if [ -n "${GWS_IMAGE}" ]; then
  printf '%s' '{"installed":{"client_id":"123-smoke.apps.googleusercontent.com","client_secret":"smoke","auth_uri":"https://accounts.google.com/o/oauth2/auth","token_uri":"https://oauth2.googleapis.com/token","redirect_uris":["http://localhost"]}}' \
    > "${GWS_DATA}/client_secret.json"
  sudo chown -R 1000:1000 "${GWS_DATA}" 2>/dev/null || chmod -R a+rwX "${GWS_DATA}"
  docker run -d --name "${GWS_NAME}" --network "${NET}" --network-alias gws \
    -e BOX_GWS_ACCOUNTS="${ACCOUNTS}" \
    -e BOX_GWS_DISABLED_TOOLS=manage_drive_access,set_drive_file_permissions \
    -v "${GWS_DATA}:/data" "${GWS_IMAGE}" >/dev/null
fi

start() {
  docker run -d --name "${NAME}" --network "${NET}" --shm-size=1g -p "${PORT}:8080" \
    -e PUID=1000 -e PGID=1000 -e BOX_GUI_USER=box -e BOX_GWS_ACCOUNTS="${ACCOUNTS}" \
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
gws_tools() { mcp_call /gws/mcp '{"jsonrpc":"2.0","id":2,"method":"tools/list"}'; }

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

# Google Workspace server: one for every account, behind the MCP login.
if [ -n "${GWS_IMAGE}" ]; then
  [ "$(code -X POST "${URL}/gws/mcp")" = 401 ] || fail "Workspace server reachable without a login"
  [ "$(code -u "box:${PASS}" -X POST "${URL}/gws/mcp")" = 401 ] || fail "Workspace server accepts the desktop login"
  [ "$(code -u "mcp:wrong" -X POST "${URL}/gws/mcp")" = 401 ] || fail "Workspace server accepts a wrong password"
  for _ in $(seq 1 45); do
    OUT="$(gws_tools || true)"
    grep -q get_doc_content <<<"${OUT}" && break
    sleep 2
  done
  grep -q get_doc_content <<<"${OUT}" || fail "Workspace server did not list its tools: ${OUT}"
  grep -q modify_sheet_values <<<"${OUT}" || fail "Workspace server lacks the Sheets tools"
  grep -q '"user_google_email"' <<<"${OUT}" || fail "Workspace tools do not take the account: ${OUT}"
  if grep -q -e manage_drive_access -e set_drive_file_permissions <<<"${OUT}"; then fail "sharing tools offered"; fi
  OUT="$(curl -s "${H[@]}" -X POST "${URL}/gws/mcp" -d "${INIT}")"
  grep -q 'can act as: one@example.com, two@example.com' <<<"${OUT}" || fail "server instructions do not name both accounts: ${OUT}"
  pass "Workspace server needs the MCP login, names both accounts, and has no sharing tools"

  OUT="$(mcp_call /gws/mcp '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"start_google_auth","arguments":{"service_name":"Google Drive","user_google_email":"two@example.com"}}}')"
  grep -q 'redirect_uri=http%3A%2F%2Flocalhost%3A8701%2Foauth2callback' <<<"${OUT}" \
    || fail "approval link does not return to the box's localhost: ${OUT}"
  grep -q 'login_hint=two%40example.com' <<<"${OUT}" || fail "approval link does not name the account"
  # Google's redirect back, as the box's Chromium would follow it: it
  # reaches the server's callback (which wants a code), and nothing else.
  OUT="$(docker exec "${NAME}" curl -s -w ' %{http_code}' http://localhost:8701/oauth2callback)"
  grep -q 'No authorization code' <<<"${OUT}" || fail "the box's localhost does not reach the callback: ${OUT}"
  [ "$(docker exec "${NAME}" curl -s -o /dev/null -w '%{http_code}' http://localhost:8701/mcp)" = 404 ] \
    || fail "the callback listener passes more than the callback"
  [ "$(code -u "mcp:${TOKEN}" "${URL}/gws/oauth2callback")" = 401 ] || fail "callback reachable through the front door"
  [ "$(docker exec "${GWS_NAME}" id -u)" = 1000 ] || fail "Workspace server runs as root"
  pass "approval link returns to the box's localhost, which reaches only the server's callback"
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
if [ -n "${GWS_IMAGE}" ]; then
  [ "$(code "${H[@]}" -X POST -d "${INIT}" "${URL}/gws/mcp")" = 503 ] || fail "Workspace server reachable while agent access is off"
fi
pass "access off: debugging port closed, Playwright MCP stopped, files and Workspace closed, Chromium running"

docker exec -u abc "${NAME}" box-agent on >/dev/null
for _ in $(seq 1 30); do
  OUT="$(mcp_tabs || true)"
  grep -q '(current)' <<<"${OUT}" && break
  sleep 2
done
grep -q '(current)' <<<"${OUT}" || fail "agent access did not come back on: ${OUT}"
if [ -n "${GWS_IMAGE}" ]; then
  OUT="$(gws_tools || true)"
  grep -q get_doc_content <<<"${OUT}" || fail "Workspace server did not come back with agent access: ${OUT}"
fi
pass "access on again: agent endpoint sees Chromium's tabs"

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
