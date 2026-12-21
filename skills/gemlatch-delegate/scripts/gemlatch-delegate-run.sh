#!/usr/bin/env bash
# Low-friction, read-only GemLatch delegate wrapper:
# - Checks gateway /health and CDP readiness before running
# - Smart session reuse: defaults to --continue for same-workspace follow-ups
#   (bounded by age and turn count) and falls back cleanly to --new-chat
# - Automatically recovers from non-human blockers:
#     exit 12 (stuck composer)  -> CDP reload + single --new-chat retry
#     exit 7  (unreported)      -> cancel residual task + single --new-chat retry
#     exit 5  (timeout)         -> cancel residual task + single retry with higher timeout
#     exit 15 (short rate-limit)-> wait retry_after_sec (<=60s) + single retry
# - Respects human approval boundaries:
#     exit 4  (Allow/Deny card) -> NEVER auto-clicks; activates the exact CDP tab,
#                                  brings the debugging Chrome to front, sends a desktop
#                                  notification, and exits 4 cleanly.
# - Resets gateway workspace back to its original root on exit.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FOCUS_SCRIPT="${SCRIPT_DIR}/focus-gemini.sh"

PORT="${GEMLATCH_PORT:-3006}"
CDP_PORT="${GEMLATCH_CDP_PORT:-9222}"
MENTION="${GEMLATCH_MENTION:-GemLatch}"
TEMPLATE="recon"
WORKSPACE=""
TASK_FILE=""
PROMPT=""
REPORT_PATH=""
TIMEOUT_SEC="${GEMLATCH_TIMEOUT_SEC:-180}"
SESSION_MODE="${GEMLATCH_SESSION_MODE:-auto}" # auto | continue | new-chat
CONTINUE_MAX_AGE_SEC="${GEMLATCH_CONTINUE_MAX_AGE_SEC:-21600}" # 6 hours
CONTINUE_MAX_TURNS="${GEMLATCH_CONTINUE_MAX_TURNS:-5}"
RESET_ROOT="${GEMLATCH_RESET_ROOT:-}"
NO_RESET=0
NO_FOCUS=0
WEB_MODEL="${GEMLATCH_WEB_MODEL:-Helium}"
UI_MODE="${GEMLATCH_UI_MODE:-}"
EXTRA_ARGS=()

usage() {
  cat <<'EOF'
Usage: gemlatch-delegate-run.sh --workspace <DIR> (--task-file <FILE> | --prompt <TEXT>) [OPTIONS]

Read-only GemLatch delegation wrapper with smart session reuse, safe auto-recovery,
workspace reset, and automatic browser focus on human-approval boundaries.

Required:
  --workspace <DIR>          Absolute project directory inside the gateway sandbox root
  --task-file <FILE>         Path to a self-contained read-only task file
  --prompt <TEXT>            Inline read-only prompt (prefer --task-file for long tasks)

Options:
  --template <recon|review>  Read-only task template (default: recon)
  --mention <APP_NAME>       Custom MCP App name (default: GemLatch or $GEMLATCH_MENTION)
  --report-path <FILE>       JSON report output path (default: <workspace>/.mcp-trash/reports/delegate-<ts>.json)
  --timeout-sec <SEC>        Initial timeout in seconds (default: 180)
  --session <MODE>           Session mode: auto (default), continue, or new-chat
  --continue                 Shortcut for --session continue
  --new-chat                 Shortcut for --session new-chat
  --tab-url <URL>            Attach to a specific open Gemini Web tab URL
  --web-model <MODELS>       Required Gemini Web model(s) (default: Helium; pass "auto" to skip, or e.g. "Neon")
  --ui-mode <MODE>           Required Gemini Web UI mode (optional)
  --port <PORT>              Gateway port (default: 3006)
  --cdp-port <PORT>          Chrome CDP port (default: 9222)
  --reset-root <DIR>         Workspace root to restore after completion (defaults to pre-run /health root)
  --no-reset                 Do not reset the gateway workspace root afterward
  --no-focus                 Do not focus Chrome or notify on exit code 4/12
  -h, --help                 Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --workspace) WORKSPACE="$2"; shift 2 ;;
    --task-file) TASK_FILE="$2"; shift 2 ;;
    --prompt) PROMPT="$2"; shift 2 ;;
    --template) TEMPLATE="$2"; shift 2 ;;
    --mention) MENTION="$2"; shift 2 ;;
    --report-path) REPORT_PATH="$2"; shift 2 ;;
    --timeout-sec) TIMEOUT_SEC="$2"; shift 2 ;;
    --session) SESSION_MODE="$2"; shift 2 ;;
    --continue) SESSION_MODE="continue"; shift ;;
    --new-chat) SESSION_MODE="new-chat"; shift ;;
    --tab-url) SESSION_MODE="tab-url"; EXTRA_ARGS+=(--tab-url "$2"); shift 2 ;;
    --web-model) WEB_MODEL="$2"; shift 2 ;;
    --ui-mode) UI_MODE="$2"; shift 2 ;;
    --port) PORT="$2"; shift 2 ;;
    --cdp-port) CDP_PORT="$2"; shift 2 ;;
    --reset-root) RESET_ROOT="$2"; shift 2 ;;
    --no-reset) NO_RESET=1; shift ;;
    --no-focus) NO_FOCUS=1; shift ;;
    --allow-write|--force|--concurrent)
      echo "[gemlatch-run] Refusing unsafe flag '$1' in read-only wrapper." >&2
      exit 2
      ;;
    -h|--help) usage; exit 0 ;;
    *)
      echo "[gemlatch-run] Unknown or unsupported option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "$WORKSPACE" ]]; then
  echo "[gemlatch-run] --workspace is required." >&2
  exit 2
fi
if [[ ! -d "$WORKSPACE" ]]; then
  echo "[gemlatch-run] Workspace directory does not exist: $WORKSPACE" >&2
  exit 2
fi
WORKSPACE="$(cd "$WORKSPACE" && pwd)"

if [[ -z "$TASK_FILE" && -z "$PROMPT" ]]; then
  echo "[gemlatch-run] Provide --task-file or --prompt." >&2
  exit 2
fi
if [[ -n "$TASK_FILE" && ! -f "$TASK_FILE" ]]; then
  echo "[gemlatch-run] Task file not found: $TASK_FILE" >&2
  exit 2
fi
if [[ "$TEMPLATE" != "recon" && "$TEMPLATE" != "review" ]]; then
  echo "[gemlatch-run] Only read-only templates (recon, review) are allowed here; got: $TEMPLATE" >&2
  exit 2
fi

GEMLATCH_BIN="$(command -v gemlatch || true)"
if [[ -z "$GEMLATCH_BIN" && -x "$HOME/.local/bin/gemlatch" ]]; then
  GEMLATCH_BIN="$HOME/.local/bin/gemlatch"
fi
if [[ -z "$GEMLATCH_BIN" ]]; then
  echo "[gemlatch-run] gemlatch CLI not found on PATH." >&2
  exit 127
fi

# 1. Gateway health check & active task guard
HEALTH_JSON="$(curl --noproxy '*' -fsS "http://127.0.0.1:${PORT}/health" 2>/dev/null || true)"
if [[ -z "$HEALTH_JSON" ]]; then
  echo "[gemlatch-run] GemLatch gateway is not reachable at http://127.0.0.1:${PORT}/health." >&2
  exit 10
fi

eval "$(python3 - "$HEALTH_JSON" <<'PY'
import json, shlex, sys
try:
    h = json.loads(sys.argv[1])
except Exception as exc:
    print("HEALTH_ERR=" + shlex.quote(str(exc)))
    sys.exit(0)
st = str(h.get("status") or "")
dg = str(h.get("delegate", False)).lower()
rt = str(h.get("root") or "")
ac = str(h.get("active_task_id") or "")
print("HEALTH_STATUS=" + shlex.quote(st))
print("HEALTH_DELEGATE=" + shlex.quote(dg))
print("HEALTH_ROOT=" + shlex.quote(rt))
print("HEALTH_ACTIVE=" + shlex.quote(ac))
PY
)"

if [[ -n "${HEALTH_ERR:-}" || "$HEALTH_STATUS" != "ok" || "$HEALTH_DELEGATE" != "true" ]]; then
  echo "[gemlatch-run] Gateway unhealthy or delegate mode disabled (status=${HEALTH_STATUS:-?}, delegate=${HEALTH_DELEGATE:-?})." >&2
  exit 10
fi
if [[ -n "$HEALTH_ACTIVE" ]]; then
  echo "[gemlatch-run] Another task is already active (${HEALTH_ACTIVE}). Refusing to collide; inspect with 'gemlatch task status --port ${PORT}'." >&2
  exit 11
fi

# 2. Chrome CDP check
if ! curl --noproxy '*' -fsS "http://127.0.0.1:${CDP_PORT}/json/version" >/dev/null 2>&1; then
  echo "[gemlatch-run] Dedicated Chrome CDP is not reachable on 127.0.0.1:${CDP_PORT}." >&2
  echo "[gemlatch-run] Start it with: ${SCRIPT_DIR}/launch-chrome.sh --cdp-port ${CDP_PORT}" >&2
  exit 10
fi

# 3. Restore original workspace root on exit
if [[ -z "$RESET_ROOT" ]]; then
  RESET_ROOT="$HEALTH_ROOT"
fi
cleanup_workspace() {
  if [[ "$NO_RESET" -eq 0 && -n "$RESET_ROOT" && "$RESET_ROOT" != "$WORKSPACE" ]]; then
    "$GEMLATCH_BIN" workspace set "$RESET_ROOT" --port "$PORT" >/dev/null 2>&1 || true
  fi
}
trap cleanup_workspace EXIT

# 4. Prepare report path
if [[ -z "$REPORT_PATH" ]]; then
  mkdir -p "${WORKSPACE}/.mcp-trash/reports"
  REPORT_PATH="${WORKSPACE}/.mcp-trash/reports/delegate-$(date +%Y%m%d-%H%M%S).json"
else
  mkdir -p "$(dirname "$REPORT_PATH")"
fi

REUSE_STATE_FILE="${WORKSPACE}/.mcp-trash/delegate-reuse.json"

# Decide whether --continue is safe and fresh in auto mode
decide_session_flag() {
  if [[ "$SESSION_MODE" == "new-chat" ]]; then
    echo "new-chat"
    return
  fi
  if [[ "$SESSION_MODE" == "tab-url" ]]; then
    echo "tab-url"
    return
  fi
  if [[ "$SESSION_MODE" == "continue" ]]; then
    echo "continue"
    return
  fi

  # auto mode: reuse existing workspace Gemini tab if alive, fresh, and under turn limit
  python3 - "$WORKSPACE" "$CDP_PORT" "$MENTION" "$CONTINUE_MAX_AGE_SEC" "$CONTINUE_MAX_TURNS" "$REUSE_STATE_FILE" <<'PY'
import datetime, json, os, sys, urllib.request

workspace, cdp_port, mention, max_age, max_turns, reuse_file = (
    sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]), int(sys.argv[5]), sys.argv[6]
)
session_file = os.path.join(workspace, ".mcp-trash", "delegate-session.json")
if not os.path.isfile(session_file):
    print("new-chat")
    sys.exit(0)

try:
    with open(session_file, "r", encoding="utf-8") as f:
        sess = json.load(f)
except Exception:
    print("new-chat")
    sys.exit(0)

tid = sess.get("target_id") or ""
sess_mention = sess.get("mentioned_app") or ""
updated_at = sess.get("updated_at") or ""

if not tid or (sess_mention and sess_mention != mention):
    print("new-chat")
    sys.exit(0)

# Check age
if updated_at:
    try:
        dt = datetime.datetime.fromisoformat(updated_at.replace("Z", "+00:00"))
        age = (datetime.datetime.now(datetime.timezone.utc) - dt).total_seconds()
        if age > max_age:
            print("new-chat")
            sys.exit(0)
    except Exception:
        pass

# Check reuse count
turns = 0
if os.path.isfile(reuse_file):
    try:
        with open(reuse_file, "r", encoding="utf-8") as f:
            r = json.load(f)
        if r.get("target_id") == tid:
            turns = int(r.get("turns", 0))
    except Exception:
        pass
if turns >= max_turns:
    print("new-chat")
    sys.exit(0)

# Verify the target_id is still open in CDP and sits on an active /app/<id> chat
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
try:
    with opener.open("http://127.0.0.1:" + cdp_port + "/json/list", timeout=3) as resp:
        targets = json.loads(resp.read().decode("utf-8"))
except Exception:
    print("new-chat")
    sys.exit(0)

for t in targets:
    if t.get("type") == "page" and t.get("id") == tid:
        url = t.get("url") or ""
        path = url.split("?", 1)[0].rstrip("/")
        # Must be an established conversation (/app/<chat_id>), not blank /app
        if "gemini.google.com/app/" in path and not path.endswith("/app"):
            print("continue")
            sys.exit(0)

print("new-chat")
PY
}

read_report_fields() {
  python3 - "$REPORT_PATH" <<'PY'
import json, shlex, sys
try:
    with open(sys.argv[1], "r", encoding="utf-8") as f:
        d = json.load(f)
except Exception:
    d = {}
tid = str(d.get("task_id") or "")
st = str(d.get("status") or "")
tg = str(d.get("target_id") or "")
cu = str(d.get("chat_url") or "")
ra = str(d.get("retry_after_sec") or "")
changed = d.get("changed_files") or []
tool_calls = d.get("mcp_tool_calls")
try:
    tool_calls_int = int(tool_calls) if tool_calls is not None else -1
except Exception:
    tool_calls_int = -1
summary_l = (str(d.get("summary") or "") + "\n" + str(d.get("web_reply_excerpt") or "")).lower()
error_markers = (
    "no tool calls are remaining",
    "tool is not available",
    "not available in this environment",
    "no tool calls can be executed",
    "cannot retrieve task",
    "wasn't able to call the get_pending_task",
)
false_done = 1 if (tool_calls_int == 0 and any(m in summary_l for m in error_markers)) else 0
print("R_TASK_ID=" + shlex.quote(tid))
print("R_STATUS=" + shlex.quote(st))
print("R_TARGET_ID=" + shlex.quote(tg))
print("R_CHAT_URL=" + shlex.quote(cu))
print("R_RETRY_AFTER=" + shlex.quote(ra))
print("R_CHANGED_COUNT=" + str(len(changed)))
print("R_TOOL_CALLS=" + str(tool_calls_int))
print("R_FALSE_DONE=" + str(false_done))
PY
}

record_reuse_turn() {
  local mode="$1"
  local tid="$2"
  [[ -z "$tid" ]] && return 0
  mkdir -p "$(dirname "$REUSE_STATE_FILE")"
  python3 - "$REUSE_STATE_FILE" "$mode" "$tid" <<'PY'
import json, os, sys
path, mode, tid = sys.argv[1], sys.argv[2], sys.argv[3]
turns = 1
if mode == "continue" and os.path.isfile(path):
    try:
        with open(path, "r", encoding="utf-8") as f:
            prev = json.load(f)
        if prev.get("target_id") == tid:
            turns = int(prev.get("turns", 0)) + 1
    except Exception:
        turns = 1
with open(path, "w", encoding="utf-8") as f:
    json.dump({"target_id": tid, "turns": turns}, f)
PY
}

cancel_if_active() {
  local tid="$1"
  [[ -z "$tid" ]] && return 0
  "$GEMLATCH_BIN" task cancel --port "$PORT" "$tid" --abort-inflight >/dev/null 2>&1 || true
}

run_once() {
  local mode="$1"
  local timeout_val="$2"
  local cmd=(
    "$GEMLATCH_BIN" delegate
    --workspace "$WORKSPACE"
    --template "$TEMPLATE"
    --mention "$MENTION"
    --port "$PORT"
    --cdp-port "$CDP_PORT"
    --format json
    --timeout-sec "$timeout_val"
    --report-path "$REPORT_PATH"
  )
  if [[ -n "$TASK_FILE" ]]; then
    cmd+=(--task-file "$TASK_FILE")
  else
    cmd+=(--prompt "$PROMPT")
  fi
  if [[ -n "$WEB_MODEL" && "$WEB_MODEL" != "auto" && "$WEB_MODEL" != "none" ]]; then
    cmd+=(--web-model "$WEB_MODEL")
  fi
  if [[ -n "$UI_MODE" ]]; then
    cmd+=(--ui-mode "$UI_MODE")
  fi
  if [[ "$mode" == "continue" ]]; then
    cmd+=(--continue)
  elif [[ "$mode" == "new-chat" ]]; then
    cmd+=(--new-chat)
  fi
  if [[ ${#EXTRA_ARGS[@]} -gt 0 ]]; then
    cmd+=("${EXTRA_ARGS[@]}")
  fi

  echo "[gemlatch-run] Running delegate (mode=${mode}, template=${TEMPLATE}, timeout=${timeout_val}s)..." >&2
  local rc=0
  if "${cmd[@]}"; then
    rc=0
  else
    rc=$?
  fi
  return "$rc"
}

CHOSEN_MODE="$(decide_session_flag)"
CURRENT_TIMEOUT="$TIMEOUT_SEC"
ATTEMPT=1
MAX_ATTEMPTS=2

while true; do
  RC=0
  if run_once "$CHOSEN_MODE" "$CURRENT_TIMEOUT"; then
    RC=0
  else
    RC=$?
  fi

  R_TASK_ID=""
  R_STATUS=""
  R_TARGET_ID=""
  R_CHAT_URL=""
  R_RETRY_AFTER=""
  R_CHANGED_COUNT=0
  R_TOOL_CALLS=-1
  R_FALSE_DONE=0
  if [[ -f "$REPORT_PATH" ]]; then
    eval "$(read_report_fields)"
  fi

  if [[ "$RC" -eq 0 ]]; then
    if [[ "$R_FALSE_DONE" -eq 1 ]]; then
      echo "[gemlatch-run] ERROR: false-completed report detected (mcp_tool_calls=0 and Gemini reported tools unavailable / no tool calls remaining)." >&2
      echo "[gemlatch-run] Cool down 1-2 minutes, keep one clean https://gemini.google.com/app?hl=en tab, and refresh the app in Developer Mode if needed. Report: ${REPORT_PATH}" >&2
      exit 7
    fi
    if [[ "$R_TOOL_CALLS" -eq 0 ]]; then
      echo "[gemlatch-run] WARNING: report completed with mcp_tool_calls=0; verify Gemini actually read the workspace before trusting the answer." >&2
    fi
    record_reuse_turn "$CHOSEN_MODE" "$R_TARGET_ID"
    if [[ "$R_CHANGED_COUNT" -gt 0 ]]; then
      echo "[gemlatch-run] WARNING: report lists ${R_CHANGED_COUNT} changed_files during a read-only run! Inspect git diff immediately." >&2
    fi
    echo "[gemlatch-run] Completed (report=${REPORT_PATH})." >&2
    exit 0
  fi

  # Human approval card (exit 4): NEVER auto-click; bring tab to front and stop cleanly
  if [[ "$RC" -eq 4 ]]; then
    echo "[gemlatch-run] Needs human approval (exit 4). Focusing Gemini tab — click 'Always allow' for read-only tools to avoid future prompts." >&2
    if [[ "$NO_FOCUS" -eq 0 && -x "$FOCUS_SCRIPT" ]]; then
      "$FOCUS_SCRIPT" --cdp-port "$CDP_PORT" --report-path "$REPORT_PATH" --title "GemLatch: Approval Needed" || true
    fi
    exit 4
  fi

  # Automatic self-healing retry (at most once) for non-human recoverable blockers
  if [[ "$ATTEMPT" -lt "$MAX_ATTEMPTS" ]]; then
    if [[ "$RC" -eq 12 ]]; then
      echo "[gemlatch-run] Trigger/submission failed (exit 12). Auto-recovering: cancelling residual task, reloading Gemini tab, and retrying with --new-chat..." >&2
      cancel_if_active "$R_TASK_ID"
      if [[ -x "$FOCUS_SCRIPT" ]]; then
        "$FOCUS_SCRIPT" --cdp-port "$CDP_PORT" --report-path "$REPORT_PATH" --reload || true
        sleep 2
      fi
      CHOSEN_MODE="new-chat"
      EXTRA_ARGS=()
      ATTEMPT=$((ATTEMPT + 1))
      continue
    fi

    if [[ "$RC" -eq 7 ]]; then
      echo "[gemlatch-run] Unreported/invalid answer (exit 7). Auto-recovering: cancelling residual task and retrying with --new-chat..." >&2
      cancel_if_active "$R_TASK_ID"
      CHOSEN_MODE="new-chat"
      EXTRA_ARGS=()
      ATTEMPT=$((ATTEMPT + 1))
      continue
    fi

    if [[ "$RC" -eq 5 ]]; then
      NEXT_TIMEOUT="$CURRENT_TIMEOUT"
      if [[ "$NEXT_TIMEOUT" -lt 300 ]]; then
        NEXT_TIMEOUT=300
      fi
      echo "[gemlatch-run] Timed out (exit 5). Auto-recovering: cancelling residual task and retrying once with timeout=${NEXT_TIMEOUT}s..." >&2
      cancel_if_active "$R_TASK_ID"
      CURRENT_TIMEOUT="$NEXT_TIMEOUT"
      if [[ "$CHOSEN_MODE" == "continue" || "$CHOSEN_MODE" == "tab-url" ]]; then
        CHOSEN_MODE="new-chat"
        EXTRA_ARGS=()
      fi
      ATTEMPT=$((ATTEMPT + 1))
      continue
    fi

    if [[ "$RC" -eq 15 && -n "$R_RETRY_AFTER" ]]; then
      WAIT_SEC="$(python3 - "$R_RETRY_AFTER" <<'PY'
import math, sys
try:
    v = int(math.ceil(float(sys.argv[1])))
except Exception:
    v = 999
print(v)
PY
)"
      if [[ "$WAIT_SEC" -gt 0 && "$WAIT_SEC" -le 60 ]]; then
        echo "[gemlatch-run] Rate limited (exit 15). Sleeping $((WAIT_SEC + 2))s and retrying once..." >&2
        sleep "$((WAIT_SEC + 2))"
        ATTEMPT=$((ATTEMPT + 1))
        continue
      fi
    fi
  fi

  # Persistent failure after auto-recovery: surface browser tab if exit 12 so user can inspect
  if [[ "$RC" -eq 12 && "$NO_FOCUS" -eq 0 && -x "$FOCUS_SCRIPT" ]]; then
    "$FOCUS_SCRIPT" --cdp-port "$CDP_PORT" --report-path "$REPORT_PATH" \
      --title "GemLatch: Refresh Needed" \
      --message "Submission failed twice (exit 12). Check Gemini Web login/composer state." || true
  fi
  exit "$RC"
done
