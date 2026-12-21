#!/usr/bin/env bash
# Launch a dedicated, isolated debugging Chrome window for GemLatch.
# - Uses a separate profile directory (never touches your daily browser profile)
# - Defaults to --app mode so Gemini Web stays in one clean standalone window
# - Disables background throttling so delegations still complete while minimized/behind other apps
# - Prefers a distinct Chromium-based browser if requested (e.g. Chrome Canary) to separate Dock icons

set -euo pipefail

CDP_PORT="${GEMLATCH_CDP_PORT:-9222}"
PROFILE_DIR="${GEMLATCH_CHROME_PROFILE:-$HOME/.gemlatch-chrome-profile}"
START_URL="https://gemini.google.com/app?hl=en"
APP_MODE=1
BROWSER_BIN=""

usage() {
  cat <<'EOF'
Usage: launch-chrome.sh [OPTIONS]

Options:
  --cdp-port <PORT>       Remote debugging port (default: 9222)
  --profile-dir <DIR>     Dedicated Chrome user-data-dir (default: ~/.gemlatch-chrome-profile)
  --url <URL>             Initial URL (default: https://gemini.google.com/app?hl=en)
  --browser <PATH|NAME>   Explicit browser binary or macOS app name (e.g. "Google Chrome Canary")
  --normal-window         Launch as a regular tabbed window instead of --app standalone window
  -h, --help              Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --cdp-port) CDP_PORT="$2"; shift 2 ;;
    --profile-dir) PROFILE_DIR="$2"; shift 2 ;;
    --url) START_URL="$2"; shift 2 ;;
    --browser) BROWSER_BIN="$2"; shift 2 ;;
    --normal-window) APP_MODE=0; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if curl --noproxy '*' -fsS "http://127.0.0.1:${CDP_PORT}/json/version" >/dev/null 2>&1; then
  echo "[launch-chrome] Chrome CDP is already running on 127.0.0.1:${CDP_PORT}." >&2
  exit 0
fi

mkdir -p "$PROFILE_DIR"

COMMON_ARGS=(
  "--remote-debugging-port=${CDP_PORT}"
  "--user-data-dir=${PROFILE_DIR}"
  "--disable-background-timer-throttling"
  "--disable-backgrounding-occluded-windows"
  "--disable-renderer-backgrounding"
  "--no-first-run"
)

if [[ "$APP_MODE" -eq 1 ]]; then
  COMMON_ARGS+=("--app=${START_URL}")
else
  COMMON_ARGS+=("$START_URL")
fi

OS="$(uname -s)"
if [[ "$OS" == "Darwin" ]]; then
  APP_NAME="${BROWSER_BIN:-Google Chrome}"
  if [[ -x "$APP_NAME" ]]; then
    nohup "$APP_NAME" "${COMMON_ARGS[@]}" >/dev/null 2>&1 &
  else
    open -na "$APP_NAME" --args "${COMMON_ARGS[@]}"
  fi
else
  if [[ -z "$BROWSER_BIN" ]]; then
    for cand in google-chrome google-chrome-stable chromium chromium-browser; do
      if command -v "$cand" >/dev/null 2>&1; then
        BROWSER_BIN="$cand"
        break
      fi
    done
  fi
  if [[ -z "$BROWSER_BIN" ]]; then
    echo "[launch-chrome] Could not find Chrome or Chromium on PATH. Pass --browser <path>." >&2
    exit 1
  fi
  nohup "$BROWSER_BIN" "${COMMON_ARGS[@]}" >/dev/null 2>&1 &
fi

# Wait briefly for CDP to come up
for _ in $(seq 1 20); do
  if curl --noproxy '*' -fsS "http://127.0.0.1:${CDP_PORT}/json/version" >/dev/null 2>&1; then
    echo "[launch-chrome] Dedicated Chrome ready on 127.0.0.1:${CDP_PORT} (profile: ${PROFILE_DIR})." >&2
    exit 0
  fi
  sleep 0.5
done

echo "[launch-chrome] Launched Chrome, but CDP did not respond on 127.0.0.1:${CDP_PORT} within 10s." >&2
exit 1
