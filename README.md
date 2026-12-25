<div align="center">

# GemLatch Delegate Skill

**A portable Agent Skill that lets coding agents delegate read-only repository recon, code review, planning, and second opinions to Gemini Web through [GemLatch](https://github.com/DicSeek/gemlatch).**

English | [简体中文](README.zh-CN.md)

[![Agent Skill](https://img.shields.io/badge/Agent%20Skill-portable-6f42c1)](#repository-layout)
[![GemLatch](https://img.shields.io/badge/GemLatch-v0.7.0%2B-0b7285)](https://github.com/DicSeek/gemlatch)
[![License: MITNC-1.0](https://img.shields.io/badge/License-MITNC--1.0-red.svg)](LICENSE)

</div>

---

> **Prerequisites:** This repository is a companion **Agent Skill and docs**, not a one-command prompt. Before use you need a local GemLatch v0.7.0+ gateway, a public HTTPS tunnel, a dedicated debugging Chrome (CDP 9222), and a personal Google account with Developer Mode / Custom MCP Apps and English (US) UI. If these are not set up, the host agent should not invoke this skill.

## Why this skill exists

Host agents such as Antigravity have relatively limited quota, and
repository-wide reading, repeated reviews, and second-opinion checks drain it
quickly. Gemini Web (the consumer Gemini app) usually has a much larger quota
pool with separate limits. This skill exists to move that context-heavy,
read-only work onto Gemini Web so the scarce Antigravity/host-model quota stays
available for planning, edits, and final verification.

GemLatch exposes Gemini Web to local agents through Google's official Custom MCP
Apps / Developer Mode. The two quota pools remain separate — this is deliberate
offloading, not credential sharing or quota relaying.

This repository packages that workflow as a **battle-tested, leak-safe Agent
Skill**:

- **Model-discovered, not rule-driven** — hosts can auto-discover the skill and
  choose it when repo-wide read-only recon or review is useful; no always-on
  background dispatch.
- **Any host model** — Antigravity, DeepSeek/pi workers, Codex, Claude Code,
  OpenCode, or any host with shell access can call the same CLI.
- **Optional plan-first handoff** — Gemini Web can propose a read-only plan;
  the executing model verifies it against the repository before editing.
- **Read-only first** — `recon` and `review` templates for research and
  independent review; no accidental edits.
- **One task at a time** — avoids workspace races on a single gateway.
- **Human approval respected** — Allow/Deny prompts are never clicked by scripts.
- **Low-friction wrapper and safe recovery (v1.3.0)** — same-project smart
  `--continue` session reuse, one-time read-only permission warm-up
  (**Always allow**), bounded self-recovery for non-human errors (exit codes
  `5/7/12/15`), and automatic focus of the exact debugging Chrome tab plus a
  desktop notification when an approval card blocks the run (exit `4`) — never
  clicked on the user's behalf.
- **Portable** — placeholders and configuration guidance instead of hard-coded
  machine paths, hostnames, or secrets.

## What you get

| File | Purpose |
| --- | --- |
| [`skills/gemlatch-delegate/SKILL.md`](skills/gemlatch-delegate/SKILL.md) | Core Agent Skill: when to use, workflow, exit codes, safety boundaries |
| [`skills/gemlatch-delegate/scripts/`](skills/gemlatch-delegate/scripts/) | Auditable shell helpers: low-friction wrapper (`gemlatch-delegate-run.sh`), one-time permission warm-up (`gemlatch-warmup.sh`), CDP tab focus/reload (`focus-gemini.sh`), standalone Chrome launcher (`launch-chrome.sh`) |
| [`references/setup.md`](skills/gemlatch-delegate/references/setup.md) | Complete setup: gateway, public HTTPS tunnel, dedicated Chrome, Gemini Developer Mode |
| [`references/troubleshooting.md`](skills/gemlatch-delegate/references/troubleshooting.md) | Symptom → fix playbook for tunnel, CDP, approval cards, timeouts, and permissions |
| [`examples/task-recon.md`](examples/task-recon.md) | Ready-to-copy read-only repository recon task file |
| [`examples/task-review.md`](examples/task-review.md) | Ready-to-copy independent code review task file |
| [`examples/task-plan.md`](examples/task-plan.md) | Ready-to-copy read-only planning task file for a verify-then-execute handoff |
| [`examples/task-warmup.md`](examples/task-warmup.md) | One-time read-only permission warm-up task file |
| [`docs/domestic-platforms.md`](docs/domestic-platforms.md) | Listing metadata and compliance checklist for Chinese skill platforms (does not affect the installable skill package) |
| [`SECURITY.md`](SECURITY.md) | Secret handling and vulnerability reporting |

## Architecture

```mermaid
flowchart LR
    U["User"] --> A["Host agent or worker<br/>(Antigravity, DeepSeek/pi, Codex, Claude Code, OpenCode)"]
    A -->|"gemlatch delegate"| G["GemLatch gateway<br/>127.0.0.1:3006"]
    G -->|"CDP 9222"| B["Dedicated Chrome<br/>Gemini Web chat"]
    B <-->|"MCP over public HTTPS tunnel"| G
    G -->|"JSON report"| A
    A -->|"verified summary"| U
```

- Your host agent prepares a self-contained task and calls the recommended
  read-only wrapper `scripts/gemlatch-delegate-run.sh` (the raw `gemlatch
  delegate` CLI still works).
- The wrapper reuses the current project's active Gemini Web conversation with
  smart `--continue` (`--session auto` by default), skipping the `@AppName`
  mention; it falls back to a new conversation for a new project, an
  aged/over-turn or no-longer-open session, or a self-healing retry.
- GemLatch sends the task id and waits while Gemini Web calls MCP tools to
  inspect the selected workspace.
- Gemini Web returns a nonce-delimited result; GemLatch writes a compact JSON
  report (status, summary, risks, changed files) for the host agent.
- The host agent verifies the report and continues planning or editing itself —
  the Gemini subagent never becomes the source of truth by itself.

## Repository layout

```text
.
├── README.md
├── README.zh-CN.md
├── LICENSE
├── SECURITY.md
├── .gitignore
├── docs/
│   └── domestic-platforms.md
├── examples/
│   ├── task-plan.md
│   ├── task-recon.md
│   ├── task-review.md
│   └── task-warmup.md
└── skills/
    └── gemlatch-delegate/
        ├── SKILL.md
        ├── scripts/
        │   ├── focus-gemini.sh
        │   ├── gemlatch-delegate-run.sh
        │   ├── gemlatch-warmup.sh
        │   └── launch-chrome.sh
        └── references/
            ├── setup.md
            └── troubleshooting.md
```

## Quick start

> Full walkthrough with platform notes: [`references/setup.md`](skills/gemlatch-delegate/references/setup.md).

1. **Install GemLatch** from the [upstream releases](https://github.com/DicSeek/gemlatch/releases/latest)
   (tested with v0.7.0) and verify checksums.
2. **Configure the gateway** with a private config directory, a 0600 key file,
   and delegation enabled:
   ```bash
   gemlatch \
     --root "$HOME/Projects" \
     --allowlist "$HOME/.gemlatch/allowlist.toml" \
     --key-file "$HOME/.gemlatch/secret.key" \
     --host 127.0.0.1 --port 3006 \
     --enable-delegate
   ```
   Keep `enable_delegate = true` in `allowlist.toml`.
3. **Expose it over public HTTPS** with a tunnel (for example Tailscale Funnel,
   Cloudflare Tunnel, or ngrok):
   ```bash
   tailscale funnel --bg --yes --https=443 http://127.0.0.1:3006
   ```
   The MCP URL is `https://<public-host>/mcp/<key>`. Treat it as a password.
4. **Start dedicated Chrome** with the bundled launcher (idempotent; skips if
   CDP is already up on that port):
   ```bash
   skills/gemlatch-delegate/scripts/launch-chrome.sh --cdp-port 9222
   ```
   It starts a separate-profile, standalone `--app` window with background
   throttling disabled. Manual alternative with the same flags (see
   [`references/setup.md`](skills/gemlatch-delegate/references/setup.md)):
   ```bash
   open -na "Google Chrome" --args \
     --remote-debugging-port=9222 \
     --user-data-dir="$HOME/.gemlatch-chrome-profile" \
     --disable-background-timer-throttling \
     --disable-backgrounding-occluded-windows \
     --disable-renderer-backgrounding \
     --app="https://gemini.google.com/app?hl=en"
   ```
   Sign in to Gemini Web in English (US), keep the window open, and enable
   Developer Mode.
5. **Register the Custom MCP App** in Gemini Developer Mode using the full MCP
   URL and *Streamable HTTP*. Expect **10 tools** with `--enable-delegate`.
6. **Check readiness**:
   ```bash
   gemlatch doctor --port 3006 --cdp-port 9222
   ```
7. **Install this skill** into your host agent's skills directory and start a new
   session.

   **One-command install via [`skills`](https://github.com/vercel-labs/skills) (Node.js >= 22.20):**

   ```bash
   # Interactive (pick host agents and scope)
   npx skills add Zoybzo/gemlatch-delegate-skill --skill gemlatch-delegate

   # Or target a specific host globally (-g; omit -g for project-local install)
   npx skills add Zoybzo/gemlatch-delegate-skill --skill gemlatch-delegate -g -a claude-code
   npx skills add Zoybzo/gemlatch-delegate-skill --skill gemlatch-delegate -g -a codex
   npx skills add Zoybzo/gemlatch-delegate-skill --skill gemlatch-delegate -g -a opencode
   npx skills add Zoybzo/gemlatch-delegate-skill --skill gemlatch-delegate -g -a gemini-cli
   ```

   **Manual symlink/copy (no Node.js required, macOS/Linux):**

   Clone the repository once, then link or copy `skills/gemlatch-delegate` into
   your host's skills directory:

   | Host agent | User-wide skills directory | Project-local directory |
   | --- | --- | --- |
   | Claude Code | `~/.claude/skills/gemlatch-delegate` | `.claude/skills/gemlatch-delegate` |
   | Codex | `~/.agents/skills/gemlatch-delegate` | `.agents/skills/gemlatch-delegate` |
   | OpenCode | `~/.config/opencode/skills/gemlatch-delegate` (also reads `~/.agents/skills/`) | `.opencode/skills/gemlatch-delegate` |
   | Gemini CLI | `~/.gemini/skills/gemlatch-delegate` (also reads `~/.agents/skills/`) | `.gemini/skills/gemlatch-delegate` |

   ```bash
   git clone https://github.com/Zoybzo/gemlatch-delegate-skill.git ~/.local/share/gemlatch-delegate-skill

   # Example: symlink for Claude Code (swap target path from the table above for other hosts)
   mkdir -p ~/.claude/skills && ln -sfn ~/.local/share/gemlatch-delegate-skill/skills/gemlatch-delegate ~/.claude/skills/gemlatch-delegate
   ```

   On Windows, copy the folder instead of symlinking, for example into
   `%USERPROFILE%\.claude\skills\gemlatch-delegate`.

   Start a new agent session so the host picks up `SKILL.md`. For Antigravity,
   see the host-specific path in
   [`references/setup.md`](skills/gemlatch-delegate/references/setup.md).

## Using it with an agent

When the skill is installed in the host's skills directory, a capable host agent
can discover it and choose it automatically for multi-file recon or review. You
can also ask explicitly:

> Use the `gemlatch-delegate` skill to do a read-only review of
> `<PROJECT_DIR>`, focusing on `<area>`. Do not modify any files. Verify its
> findings before adding them to your plan.

Or run the bundled low-friction wrapper (handles health checks, defaults to
`--web-model Helium`, smart `--continue` session reuse, automatic recovery for
exit codes 5/7/12/15, workspace reset, and automatic Chrome tab focus +
notification on exit 4):

```bash
skills/gemlatch-delegate/scripts/gemlatch-delegate-run.sh \
  --workspace "<PROJECT_DIR>" \
  --template recon \
  --task-file "<TASK_FILE>" \
  --mention GemLatch \
  --timeout-sec 180 \
  --report-path "<REPORT_JSON>"
```

Run the one-time warm-up once so you can click **Always allow** for the
read-only tools up front and avoid repeated browser interruptions:

```bash
skills/gemlatch-delegate/scripts/gemlatch-warmup.sh --workspace "<PROJECT_DIR>"
```

Or run the raw CLI directly:

```bash
gemlatch delegate \
  --workspace "<PROJECT_DIR>" \
  --template recon \
  --task-file "<TASK_FILE>" \
  --mention GemLatch \
  --continue --format json \
  --timeout-sec 180 \
  --report-path "<REPORT_JSON>"
```

- Use `--template review` for code review and `--template recon` for
  orientation/research.
- Pass the exact Custom MCP App name to `--mention` if you did not name it
  `GemLatch`.
- Keep tasks serial; one gateway has one active workspace.
- Read the JSON report (`status`, `exit_code`, `summary`, `risk_points`,
  `changed_files`) and treat it as untrusted advice until verified.

### Calling from DeepSeek, Codex, or worker agents

GemLatch is host-agnostic: DeepSeek/pi workers, Codex, Claude Code, OpenCode,
and Orca workers use the same `gemlatch delegate` command as Antigravity; no
per-host MCP setup is needed. The caller only needs shell access. If the host
does not auto-load skills, include the explicit read-only delegation request in
the worker prompt.

- **Sandbox root matters:** check `/health` for `root`. Worker worktrees are
  often outside the gateway root (for example outside `$HOME/Projects`). Do not
  widen the root to your home directory; either run the delegate from the
  orchestrator against a checkout inside the root and pass the report to the
  worker, or configure a deliberate narrow root containing the worktree.
- **Serialize every caller:** one gateway has one active workspace and one
  Gemini Web browser session. Use an external queue/lock across all agents and
  workers; do not pass `--concurrent` or dispatch a second task before the first
  returns.
- **Stop at human boundaries:** `gemlatch-delegate-run.sh` performs one safe
  automatic recovery pass for exit codes 5/7/12/15; if a failure persists after
  that pass, or exit code 4 (Allow/Deny card) appears, the worker must report it
  to the orchestrator and stop. It must not click approval cards or add
  `--allow-write`/`--force`.

### Plan with Gemini Web, verify, then execute

For larger tasks where Gemini Web should act as the planning consultant for a
DeepSeek/Codex/host-model executor:

1. Write a self-contained task from
   [`examples/task-plan.md`](examples/task-plan.md) and run it with
   `--template recon` (there is no `plan` template flag). Require read-only
   output: assumptions, ordered steps with files/symbols, risks, open questions,
   and verification commands.
2. The executing model must **check the plan against the repository** first:
   verify files and symbols exist, constraints and acceptance criteria are
   covered, test commands are real, and no destructive/out-of-scope or secret
   access is requested.
3. Revise or reject a wrong plan with concrete evidence; never execute an
   unverified plan. The host model performs all edits, tests, and commits.
4. Optionally run a separate read-only `--template review` pass afterward and
   verify its findings before accepting them.

Existing `recon` and `review` workflows remain unchanged; planning is opt-in for
work that benefits from a stronger read-only second model.

### Exit codes

| Code | Meaning | What to do |
| --- | --- | --- |
| `0` | Completed | Verify the report and continue |
| `4` | `needs_human` — Allow/Deny card shown | The wrapper focuses the exact CDP tab and sends a desktop notification (it never clicks); ask the user to click **Always allow** for read-only tools, or run `gemlatch-warmup.sh` up front |
| `5` | Timed out | The wrapper cancels the residual task and retries once with `--timeout-sec 300` (keeps a larger value if already set) |
| `7` | `completed_unreported` / invalid result | The wrapper cancels the residual task and retries once with `--new-chat` |
| `12` | Trigger/submission failed (e.g. `@GemLatch` completion popup not dismissed) | The wrapper cancels the residual task, reloads the Gemini tab via `focus-gemini.sh --reload`, and retries once with `--new-chat`; only if both attempts fail does it focus the tab for inspection |
| `15` | Rate limited | Respect `retry_after_sec`; if `<= 60s` the wrapper waits and retries once; do not rotate accounts |

## Security model

- **The MCP URL is a bearer secret.** Its 43-character key grants access to the
  local gateway. Never commit `secret.key`, `current-mcp-url.txt`, or screenshots
  of the URL. The gateway is loopback-only and guards public control-plane paths.
- **Use a dedicated Chrome profile.** Do not reuse your daily browser profile or
  keep unrelated sessions open in the debugging window.
- **Least-privilege workspace.** Point `--workspace` at the specific project
  needed. Do not delegate credentials, `.env` files, customer data, or private
  material. Redaction is a safety net, not a license to share secrets.
- **Human approval is non-negotiable.** Gemini Web's Allow/Deny card is a native
  security boundary; scripts must never click it.
- **Read-only by default.** This skill intentionally does not enable
  `install-rule` auto-delegation or mutating flows. Review any write task and its
  diff explicitly.
- **Quota and terms.** This workflow uses Gemini Web's consumer quota for the
  signed-in account. Do not relay OAuth credentials, rotate accounts to bypass
  limits, or use it in ways that violate Google's terms.

See [`SECURITY.md`](SECURITY.md) for reporting and secret-handling guidance.

## Design choices

| Choice | Rationale |
| --- | --- |
| Model-discovered, no always-on rule | Lets the host choose it for read-only recon/review without forced background calls |
| Serial tasks | One gateway workspace and browser session; concurrent delegates across any hosts can collide |
| Read-only templates | Keeps the subagent in an advisory role; host owns edits |
| `--task-file` for long prompts | Avoids shell quoting bugs and makes tasks reviewable |
| Verify-before-adopt | Consumer web models can be slow or confidently wrong |
| Web plans, host verifies, host executes | Stronger web model contributes planning without gaining write access |
| Smart `--continue` reuse + one-time permission warm-up | Keeps same-project follow-ups in one live chat (skipping `@AppName` popups) and avoids repeated Allow/Deny prompts for read-only tools |
| Safe auto-recovery + approval-boundary focus | Non-human failures (5/7/12/15) recover once automatically; exit `4` only focuses the tab and notifies, preserving the no-auto-click boundary |
| Separate debugging Chrome | Isolates cookies, language, and automation from daily browsing |

## Troubleshooting

Quick symptoms:

- **"MCP server could not be reached"** → check gateway `/health`, tunnel target,
  and public reachability; if using Tailscale Funnel, try
  `tailscale debug pick-new-derp`.
- **Allow/Deny card** → `gemlatch-delegate-run.sh` automatically focuses the
  matching debugging Chrome tab and sends a desktop notification; ask the user
  to click **Always allow** for read-only tools, or run `gemlatch-warmup.sh`
  once up front to reduce future interruptions; never auto-click.
- **`exit 12` / `send_state_unknown` (`@GemLatch` completion popup stuck)** → the
  wrapper automatically reloads the Gemini tab via `focus-gemini.sh --reload`
  and retries once with `--new-chat`; for everyday same-project follow-ups,
  `--continue` skips the `@AppName` trigger.
- **Timeout / stuck "Connecting to GemLatch"** → Gemini Web may leave that
  label visible while working or after finishing; check `gemlatch task status`
  for `completed_calls` / `last_activity_at` first. Prefer `--web-model Helium`
  (wrapper default) over slower `Neon` for routine recon.
- **Tool count is 8 instead of 10** → start with `--enable-delegate`, then
  refresh and re-save the MCP app in Developer Mode.
- **Skill not visible to agent** → start a new session after copying the skill
  folder.

Full playbook: [`references/troubleshooting.md`](skills/gemlatch-delegate/references/troubleshooting.md).

## Compatibility

The skill follows the portable `SKILL.md` layout and is designed for
Agent Skills–compatible hosts such as Orca / Antigravity, Claude Code, Codex, and
OpenCode. DeepSeek/pi workers, Codex, and other shell-capable hosts use the same CLI;
hosts differ in how they load skills and whether their agent may run shell
commands. If the host cannot run the CLI, it should hand the command and task
file to the user. Platform details follow the upstream GemLatch project.

## Attribution and disclaimer

- [GemLatch](https://github.com/DicSeek/gemlatch) is a separate project by
  DicSeek and is licensed under GPL-3.0. This repository contains no GemLatch
  source code or binaries; it only provides a skill and documentation for using
  it.
- Gemini, Google, and Chrome are trademarks of Google LLC. This project is not
  affiliated with or endorsed by Google or DicSeek.
- You are responsible for complying with Google's terms and your organization's
  policies. Availability of Gemini Web features (Developer Mode, Custom MCP
  Apps, quota) varies by account and region.

## License

[MIT + NO CLAUDE License (MITNC-1.0)](LICENSE) © GemLatch Delegate Skill contributors
