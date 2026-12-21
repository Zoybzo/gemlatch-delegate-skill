#!/usr/bin/env bash
# Bring the dedicated GemLatch debugging Chrome window and Gemini tab to the front,
# send a desktop notification, or reload a stuck Gemini tab via Chrome CDP.
#
# Safety boundary: this script NEVER clicks Allow/Deny approval cards or interacts
# with approval dialogs. It only focuses/reloads tabs and notifies the user.

set -euo pipefail

CDP_PORT="${GEMLATCH_CDP_PORT:-9222}"
TARGET_ID=""
REPORT_PATH=""
MESSAGE=""
TITLE="GemLatch"
DO_FOCUS=1
DO_NOTIFY=1
DO_RELOAD=0
RELOAD_URL="https://gemini.google.com/app?hl=en"

usage() {
  cat <<'EOF'
Usage: focus-gemini.sh [OPTIONS]

Options:
  --cdp-port <PORT>      Chrome remote debugging port (default: 9222)
  --target-id <ID>       Specific CDP page target ID to activate/reload
  --report-path <FILE>   Read target_id, chat_url, and excerpt from a GemLatch JSON report
  --message <TEXT>       Notification message (optional)
  --title <TEXT>         Notification title (default: GemLatch)
  --reload               Navigate the Gemini tab to a fresh app URL via CDP (no focus/notify unless requested)
  --reload-url <URL>     URL used with --reload (default: https://gemini.google.com/app?hl=en)
  --no-focus             Do not bring the browser window to front
  --no-notify            Do not send a desktop notification
  -h, --help             Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --cdp-port) CDP_PORT="$2"; shift 2 ;;
    --target-id) TARGET_ID="$2"; shift 2 ;;
    --report-path) REPORT_PATH="$2"; shift 2 ;;
    --message) MESSAGE="$2"; shift 2 ;;
    --title) TITLE="$2"; shift 2 ;;
    --reload) DO_RELOAD=1; DO_FOCUS=0; DO_NOTIFY=0; shift ;;
    --reload-url) RELOAD_URL="$2"; shift 2 ;;
    --no-focus) DO_FOCUS=0; shift ;;
    --no-notify) DO_NOTIFY=0; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

CHAT_URL=""
REPORT_EXCERPT=""

if [[ -n "$REPORT_PATH" && -f "$REPORT_PATH" ]]; then
  eval "$(python3 - "$REPORT_PATH" <<'PY'
import json, shlex, sys
try:
    with open(sys.argv[1], "r", encoding="utf-8") as f:
        data = json.load(f)
except Exception:
    data = {}
tid = str(data.get("target_id") or "")
url = str(data.get("chat_url") or "")
excerpt = (data.get("web_reply_excerpt") or data.get("action_required") or "").strip().splitlines()
first_line = ""
for line in excerpt:
    s = line.strip()
    if s and s.lower() != "gemlatch":
        first_line = s
        break
print("REPORT_TID=" + shlex.quote(tid))
print("CHAT_URL=" + shlex.quote(url))
print("REPORT_EXCERPT=" + shlex.quote(first_line[:160]))
PY
)"
  if [[ -z "$TARGET_ID" && -n "${REPORT_TID:-}" ]]; then
    TARGET_ID="$REPORT_TID"
  fi
fi

# Resolve target_id and ws_url from CDP /json/list (bypassing any HTTP_PROXY)
eval "$(python3 - "$CDP_PORT" "$TARGET_ID" "$CHAT_URL" <<'PY'
import json, shlex, sys, urllib.request

cdp_port = sys.argv[1]
want_tid = sys.argv[2]
want_url = sys.argv[3]
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))

try:
    with opener.open("http://127.0.0.1:" + cdp_port + "/json/list", timeout=3) as resp:
        targets = json.loads(resp.read().decode("utf-8"))
except Exception as exc:
    print("CDP_ERROR=" + shlex.quote(str(exc)))
    sys.exit(0)

pages = [t for t in targets if t.get("type") == "page"]
chosen = None
if want_tid:
    for t in pages:
        if t.get("id") == want_tid:
            chosen = t
            break
if chosen is None and want_url:
    base = want_url.split("?", 1)[0]
    for t in pages:
        if (t.get("url") or "").split("?", 1)[0] == base:
            chosen = t
            break
if chosen is None:
    for t in pages:
        if "gemini.google.com" in (t.get("url") or ""):
            chosen = t
            break

if chosen:
    tid_val = str(chosen.get("id") or "")
    url_val = str(chosen.get("url") or "")
    ws_val = str(chosen.get("webSocketDebuggerUrl") or "")
    print("RESOLVED_TID=" + shlex.quote(tid_val))
    print("RESOLVED_URL=" + shlex.quote(url_val))
    print("RESOLVED_WS=" + shlex.quote(ws_val))
PY
)"

if [[ -n "${CDP_ERROR:-}" ]]; then
  echo "[focus-gemini] Could not reach Chrome CDP on 127.0.0.1:${CDP_PORT}: ${CDP_ERROR}" >&2
  exit 1
fi

if [[ -n "${RESOLVED_TID:-}" ]]; then
  TARGET_ID="$RESOLVED_TID"
fi
if [[ -z "$CHAT_URL" && -n "${RESOLVED_URL:-}" ]]; then
  CHAT_URL="$RESOLVED_URL"
fi

# Optional: reload/navigate a stuck Gemini tab via minimal RFC6455 CDP client (no external deps)
if [[ "$DO_RELOAD" -eq 1 ]]; then
  if [[ -z "${RESOLVED_WS:-}" ]]; then
    echo "[focus-gemini] No Gemini page tab found on CDP port ${CDP_PORT} to reload." >&2
    exit 1
  fi
  python3 - "$RESOLVED_WS" "$RELOAD_URL" <<'PY'
import base64, json, os, socket, struct, sys
from urllib.parse import urlparse

ws_url = sys.argv[1]
target_url = sys.argv[2]
parsed = urlparse(ws_url)
host = parsed.hostname or "127.0.0.1"
port = parsed.port or 9222
path = parsed.path or "/"
if parsed.query:
    path += "?" + parsed.query

sock = socket.create_connection((host, port), timeout=5)
try:
    key = base64.b64encode(os.urandom(16)).decode("ascii")
    req = (
        f"GET {path} HTTP/1.1\r\n"
        f"Host: {host}:{port}\r\n"
        f"Upgrade: websocket\r\n"
        f"Connection: Upgrade\r\n"
        f"Sec-WebSocket-Key: {key}\r\n"
        f"Sec-WebSocket-Version: 13\r\n\r\n"
    )
    sock.sendall(req.encode("ascii"))
    buf = b""
    while b"\r\n\r\n" not in buf:
        chunk = sock.recv(4096)
        if not chunk:
            raise RuntimeError("WebSocket handshake closed unexpectedly")
        buf += chunk
    status_line = buf.split(b"\r\n", 1)[0]
    if b"101" not in status_line:
        raise RuntimeError("WebSocket upgrade rejected: " + repr(status_line))

    def send_text(payload_obj):
        data = json.dumps(payload_obj).encode("utf-8")
        mask = os.urandom(4)
        header = bytearray([0x81])
        length = len(data)
        if length < 126:
            header.append(0x80 | length)
        elif length < 65536:
            header.append(0x80 | 126)
            header.extend(struct.pack("!H", length))
        else:
            header.append(0x80 | 127)
            header.extend(struct.pack("!Q", length))
        masked = bytes(b ^ mask[i % 4] for i, b in enumerate(data))
        sock.sendall(bytes(header) + mask + masked)

    send_text({"id": 1, "method": "Page.navigate", "params": {"url": target_url}})
    sock.settimeout(5)
    raw = b""
    while True:
        try:
            chunk = sock.recv(65536)
        except socket.timeout:
            break
        if not chunk:
            break
        raw += chunk
        if b'"id":1' in raw:
            break
    if b'"error"' in raw:
        raise RuntimeError("CDP Page.navigate returned error: " + repr(raw[:200]))
    if b'"id":1' not in raw:
        raise RuntimeError("CDP Page.navigate did not return an acknowledgement")
finally:
    sock.close()
PY
  echo "[focus-gemini] Reloaded Gemini tab (${TARGET_ID}) to ${RELOAD_URL}" >&2
fi

# Activate target tab in Chrome via CDP
if [[ -n "$TARGET_ID" && "$DO_FOCUS" -eq 1 ]]; then
  curl --noproxy '*' -fsS -X PUT "http://127.0.0.1:${CDP_PORT}/json/activate/${TARGET_ID}" >/dev/null 2>&1 \
    || curl --noproxy '*' -fsS "http://127.0.0.1:${CDP_PORT}/json/activate/${TARGET_ID}" >/dev/null 2>&1 \
    || true
fi

# Bring ONLY the dedicated debugging Chrome instance (matched by PID) to the front on macOS
if [[ "$DO_FOCUS" -eq 1 && "$(uname -s)" == "Darwin" ]]; then
  CHROME_PID="$(ps -axo pid=,command= | grep -- "--remote-debugging-port=${CDP_PORT}" | grep -v -- '--type=' | grep -v grep | awk 'NR==1 {print $1}' || true)"
  if [[ -n "$CHROME_PID" ]]; then
    osascript - "$CHROME_PID" <<'APPLESCRIPT' >/dev/null 2>&1 || true
on run argv
  set targetPid to (item 1 of argv) as integer
  tell application "System Events"
    set frontmost of first process whose unix id is targetPid to true
  end tell
end run
APPLESCRIPT
  fi
fi

# Send desktop notification (best-effort)
if [[ "$DO_NOTIFY" -eq 1 ]]; then
  if [[ -z "$MESSAGE" ]]; then
    if [[ -n "$REPORT_EXCERPT" ]]; then
      MESSAGE="${REPORT_EXCERPT} — click Always allow for read-only tools."
    else
      MESSAGE="Gemini Web needs your attention in the dedicated Chrome window."
    fi
  fi
  if [[ "$(uname -s)" == "Darwin" ]]; then
    osascript - "$TITLE" "$MESSAGE" <<'APPLESCRIPT' >/dev/null 2>&1 || true
on run argv
  set notifTitle to item 1 of argv
  set notifBody to item 2 of argv
  display notification notifBody with title notifTitle sound name "Glass"
end run
APPLESCRIPT
  elif command -v notify-send >/dev/null 2>&1; then
    notify-send "$TITLE" "$MESSAGE" >/dev/null 2>&1 || true
  fi
fi

if [[ -n "$CHAT_URL" ]]; then
  echo "[focus-gemini] Gemini chat: ${CHAT_URL}" >&2
fi
