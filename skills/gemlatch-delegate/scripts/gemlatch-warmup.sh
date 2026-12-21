#!/usr/bin/env bash
# One-time read-only permission warm-up for GemLatch.
#
# Triggers Gemini Web to invoke the core read-only + delegation MCP tools once so
# you can click "Always allow" in Chrome up front. After all read-only tools are
# approved once, daily recon/review/plan delegations run hands-free in the background.
#
# Safety boundary: this script NEVER clicks Allow/Deny cards. It focuses the exact
# Chrome tab when an approval card appears and waits for you to review and click.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUN_SCRIPT="${SCRIPT_DIR}/gemlatch-delegate-run.sh"

WORKSPACE=""
PORT="${GEMLATCH_PORT:-3006}"
CDP_PORT="${GEMLATCH_CDP_PORT:-9222}"
MENTION="${GEMLATCH_MENTION:-GemLatch}"
TIMEOUT_SEC="${GEMLATCH_TIMEOUT_SEC:-240}"
MAX_ROUNDS=8
INTERACTIVE=1

usage() {
  cat <<'EOF'
Usage: gemlatch-warmup.sh --workspace <DIR> [OPTIONS]

Run a tiny read-only warm-up task that exercises GemLatch's read-only and delegate
MCP tools (get_pending_task, workspace_snapshot, code_outline, code_search,
batch_read, git_diff, report_task_done) so you can approve them once with
"Always allow" in Gemini Web.

Options:
  --workspace <DIR>       Absolute directory inside the gateway sandbox root (default: current directory)
  --mention <APP_NAME>    Custom MCP App name (default: GemLatch or $GEMLATCH_MENTION)
  --port <PORT>           Gateway port (default: 3006)
  --cdp-port <PORT>       Chrome CDP port (default: 9222)
  --timeout-sec <SEC>     Per-attempt timeout in seconds (default: 240)
  --max-rounds <N>        Maximum approval rounds in interactive mode (default: 8)
  --non-interactive       Run one pass and exit 4 immediately if an approval card appears
  -h, --help              Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --workspace) WORKSPACE="$2"; shift 2 ;;
    --mention) MENTION="$2"; shift 2 ;;
    --port) PORT="$2"; shift 2 ;;
    --cdp-port) CDP_PORT="$2"; shift 2 ;;
    --timeout-sec) TIMEOUT_SEC="$2"; shift 2 ;;
    --max-rounds) MAX_ROUNDS="$2"; shift 2 ;;
    --non-interactive) INTERACTIVE=0; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ -z "$WORKSPACE" ]]; then
  WORKSPACE="$(pwd)"
fi
WORKSPACE="$(cd "$WORKSPACE" && pwd)"

TMP_TASK="$(mktemp "${TMPDIR:-/tmp}/gemlatch-warmup-XXXXXX.md")"
cleanup_tmp() {
  rm -f "$TMP_TASK"
}
trap cleanup_tmp EXIT

cat >"$TMP_TASK" <<'EOF'
# One-time read-only permission warm-up

You are a read-only subagent performing a quick permission warm-up.
Do NOT modify, create, or delete any file. Do NOT run any write or shell tool.

Execute these read-only MCP calls once each on the current workspace:
1. Call `get_pending_task` with the task id from the prompt.
2. Call `workspace_snapshot` (top-level overview).
3. Call `code_search` for a short common word (e.g. "README" or "import").
4. Call `batch_read` on one small text/README file (at most 20 lines).
5. Call `code_outline` on one code or markdown file if present (skip if none).
6. Call `git_diff` (read-only status/diff check; ok if not a git repo).
7. Finish by calling `report_task_done` with a one-sentence summary confirming
   which read-only tools succeeded and `changed_files: []`.
EOF

echo "[gemlatch-warmup] Starting read-only permission warm-up in: ${WORKSPACE}" >&2
echo "[gemlatch-warmup] When Chrome pops up an approval card, review it and click 'Always allow'." >&2

ROUND=1
while [[ "$ROUND" -le "$MAX_ROUNDS" ]]; do
  echo "[gemlatch-warmup] Round ${ROUND}/${MAX_ROUNDS}..." >&2
  REPORT_PATH="${WORKSPACE}/.mcp-trash/reports/warmup-r${ROUND}-$(date +%Y%m%d-%H%M%S).json"
  SESSION_FLAG="--new-chat"
  if [[ "$ROUND" -gt 1 ]]; then
    SESSION_FLAG="--continue"
  fi

  RC=0
  if "$RUN_SCRIPT" \
    --workspace "$WORKSPACE" \
    --template recon \
    --task-file "$TMP_TASK" \
    --mention "$MENTION" \
    --port "$PORT" \
    --cdp-port "$CDP_PORT" \
    --timeout-sec "$TIMEOUT_SEC" \
    --report-path "$REPORT_PATH" \
    "$SESSION_FLAG"; then
    RC=0
  else
    RC=$?
  fi

  if [[ "$RC" -eq 0 ]]; then
    echo "[gemlatch-warmup] All read-only tools completed cleanly! Future delegations should run hands-free." >&2
    exit 0
  fi

  if [[ "$RC" -eq 4 ]]; then
    if [[ "$INTERACTIVE" -eq 0 || ! -t 0 ]]; then
      echo "[gemlatch-warmup] Approval card is waiting in Chrome (exit 4). Click 'Always allow', then re-run warmup." >&2
      exit 4
    fi
    printf "\n[gemlatch-warmup] Approval card shown in Chrome. Click 'Always allow', then press Enter to continue (or Ctrl+C to stop)... " >&2
    read -r _
    ROUND=$((ROUND + 1))
    continue
  fi

  echo "[gemlatch-warmup] Stopped with exit code ${RC}. Check report: ${REPORT_PATH}" >&2
  exit "$RC"
done

echo "[gemlatch-warmup] Reached max rounds (${MAX_ROUNDS}) before completing all tools." >&2
exit 4
