<div align="center">

# GemLatch Delegate Skill（中文）

**一个可移植的 Agent Skill：让编程 Agent 通过 [GemLatch](https://github.com/DicSeek/gemlatch) 把只读仓库调研、代码评审、方案规划与独立复核委派给 Gemini 网页端。**

[English](README.md) | 简体中文

[![Agent Skill](https://img.shields.io/badge/Agent%20Skill-portable-6f42c1)](#仓库结构)
[![GemLatch](https://img.shields.io/badge/GemLatch-v0.7.0%2B-0b7285)](https://github.com/DicSeek/gemlatch)
[![License: MITNC-1.0](https://img.shields.io/badge/License-MITNC--1.0-red.svg)](LICENSE)

</div>

---

> **使用前提（必读）：** 本仓库是配套的 **Agent Skill 与文档**，不是“一键安装即用”的纯提示词。使用前需自备：本地 GemLatch v0.7.0+ 网关、公网 HTTPS 隧道、专用调试 Chrome（CDP 9222），以及支持 Developer Mode / Custom MCP Apps 且界面为英文（US）的个人 Google 账号。未部署好这些前提时，宿主 Agent 不应调用本 Skill。

## 为什么做这个 Skill

**反重力（Antigravity）等宿主 Agent 的额度相对较少，仓库级阅读、反复评审和二次核对很快就会把额度消耗掉；而 Gemini 网页端（消费级 Gemini App）的额度通常多得多，限制也彼此独立。** 这个 Skill 就是为了把耗上下文的只读调研和代码评审挪到 Gemini 网页端，省下宝贵的反重力 / 宿主模型额度，留给规划、改代码和最终核对。

GemLatch 借助 Google 官方的 Custom MCP Apps / Developer Mode，把 Gemini 网页端接给本地 Agent 使用。两边额度池仍然彼此独立——这里做的是有意的任务分流，不是凭据转接或额度代充。

这个仓库把实际跑通的流程沉淀成一个**去敏、可移植、可直接分发的 Agent Skill**：

- **自动发现、模型自主决定**：宿主 Agent 可以发现该 Skill，在需要多文件只读调研或评审时自行选用；不安装 always-on 规则，不做强制后台派单。
- **任意宿主模型都能调用**：Antigravity、DeepSeek/pi worker、Codex、Claude Code、OpenCode 等有 shell 权限的宿主共用同一套 CLI。
- **可选「先规划再执行」**：Gemini 网页端只读出方案，执行模型先对照仓库核对，再自己动手改代码。
- **只读优先**：内置 `recon` / `review` 模板，调研、评审不碰文件。
- **一次一个任务**：避免单网关的 workspace 并发冲突。
- **尊重人工审批**：Gemini 的 Allow/Deny 卡片永远不交给脚本代点。
- **低摩擦封装与安全自愈（v1.3.0）**：同项目默认智能 `--continue` 复用会话、一次性只读权限预热（**Always allow**）、对非人工错误（退出码 `5/7/12/15`）做有限次安全自愈；遇到审批卡（退出码 `4`）时自动置顶对应调试 Chrome 标签页并发送桌面通知，绝不代点。
- **可移植**：只用占位符和配置说明，不包含任何个人路径、主机名、账号或密钥。

## 仓库内容

| 文件 | 用途 |
| --- | --- |
| [`skills/gemlatch-delegate/SKILL.md`](skills/gemlatch-delegate/SKILL.md) | 核心 Skill：适用场景、流程、退出码、安全边界 |
| [`skills/gemlatch-delegate/scripts/`](skills/gemlatch-delegate/scripts/) | 明文可审计辅助脚本：一键低摩擦封装（`gemlatch-delegate-run.sh`）、一次性只读权限预热（`gemlatch-warmup.sh`）、CDP 自动置顶/刷新（`focus-gemini.sh`）、独立后台 Chrome 启动（`launch-chrome.sh`） |
| [`references/setup.md`](skills/gemlatch-delegate/references/setup.md) | 完整部署：网关、公网 HTTPS 隧道、专用 Chrome、Gemini Developer Mode |
| [`references/troubleshooting.md`](skills/gemlatch-delegate/references/troubleshooting.md) | 故障排查：隧道、CDP、审批卡、超时、权限 |
| [`examples/task-recon.md`](examples/task-recon.md) | 可直接复制使用的只读调研任务文件 |
| [`examples/task-review.md`](examples/task-review.md) | 可直接复制使用的独立代码评审任务文件 |
| [`examples/task-plan.md`](examples/task-plan.md) | 可直接复制使用的只读规划任务文件，用于「先核对再执行」流程 |
| [`examples/task-warmup.md`](examples/task-warmup.md) | 一次性只读工具权限预热任务文件 |
| [`docs/domestic-platforms.md`](docs/domestic-platforms.md) | 面向国内 Skill 平台的上架元数据与合规清单（不影响可安装 Skill 包内容） |
| [`SECURITY.md`](SECURITY.md) | 密钥处理与漏洞报告说明 |

## 架构

```mermaid
flowchart LR
    U["用户"] --> A["宿主 Agent / Worker<br/>（Antigravity、DeepSeek/pi、Codex、Claude Code、OpenCode）"]
    A -->|"gemlatch delegate"| G["GemLatch 网关<br/>127.0.0.1:3006"]
    G -->|"CDP 9222"| B["专用 Chrome<br/>Gemini 网页端对话"]
    B <-->|"经公网 HTTPS 隧道的 MCP"| G
    G -->|"JSON 报告"| A
    A -->|"核对后的结论"| U
```

- 宿主 Agent 写一份自包含的任务描述，然后调用推荐的只读封装脚本 `scripts/gemlatch-delegate-run.sh`（原始 `gemlatch delegate` CLI 仍可直接使用）。
- 封装脚本默认用智能 `--continue`（`--session auto`）复用当前项目活跃的 Gemini 网页端对话，跳过 `@应用名` 触发；只有在新项目、对话超龄/超轮或已不在打开状态，以及自愈重试时才新开对话。
- GemLatch 发送任务 id，等待 Gemini 通过 MCP 工具读指定 workspace 里的文件。
- Gemini 用 nonce 定界符返回结果，GemLatch 生成紧凑 JSON 报告（状态、摘要、风险、改动文件）交给宿主。
- 宿主 Agent 核对报告后再继续规划或改代码——Gemini 只是顾问，不直接当最终事实来源。

## 仓库结构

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

## 快速开始

> 完整部署步骤和平台说明见 [`references/setup.md`](skills/gemlatch-delegate/references/setup.md)。

1. **安装 GemLatch**：从[上游 Releases](https://github.com/DicSeek/gemlatch/releases/latest) 下载对应平台包（已按 v0.7.0 验证），并校验 `SHA256SUMS`。
2. **配置网关**：使用独立配置目录、权限 0600 的密钥文件，并开启 delegate：
   ```bash
   gemlatch \
     --root "$HOME/Projects" \
     --allowlist "$HOME/.gemlatch/allowlist.toml" \
     --key-file "$HOME/.gemlatch/secret.key" \
     --host 127.0.0.1 --port 3006 \
     --enable-delegate
   ```
   在 `allowlist.toml` 中设置 `enable_delegate = true`。
3. **暴露公网 HTTPS**：任选隧道（Tailscale Funnel、Cloudflare Tunnel、ngrok 等）：
   ```bash
   tailscale funnel --bg --yes --https=443 http://127.0.0.1:3006
   ```
   MCP 地址形如 `https://<公网域名>/mcp/<key>`，**把完整 URL 当密码保管**。
4. **启动专用 Chrome**：优先使用自带启动脚本（幂等，端口上已有 CDP 时会直接跳过）：
   ```bash
   skills/gemlatch-delegate/scripts/launch-chrome.sh --cdp-port 9222
   ```
   它使用独立 profile 启动 `--app` 单窗模式，并关闭后台节流。也可以手动用相同参数启动（详见 [`references/setup.md`](skills/gemlatch-delegate/references/setup.md)）：
   ```bash
   open -na "Google Chrome" --args \
     --remote-debugging-port=9222 \
     --user-data-dir="$HOME/.gemlatch-chrome-profile" \
     --disable-background-timer-throttling \
     --disable-backgrounding-occluded-windows \
     --disable-renderer-backgrounding \
     --app="https://gemini.google.com/app?hl=en"
   ```
   登录 Gemini 网页端，把 Google 账号语言设为 English (United States)，保持窗口开启，并打开 Developer Mode。
5. **注册 Custom MCP App**：在 Gemini Developer Mode 中填入完整 MCP URL，选择 *Streamable HTTP*。使用 `--enable-delegate` 时应看到 **10 个工具**。
6. **就绪检查**：
   ```bash
   gemlatch doctor --port 3006 --cdp-port 9222
   ```
7. **安装 Skill**：将本 Skill 安装到宿主 Agent 的 skills 目录，并新开一个会话。

   **通过 [`skills`](https://github.com/vercel-labs/skills) 一行命令安装（需 Node.js >= 22.20）：**

   ```bash
   # 交互式选择宿主和安装范围
   npx skills add Zoybzo/gemlatch-delegate-skill --skill gemlatch-delegate

   # 或按宿主全局安装（去掉 -g 则仅安装到当前项目）
   npx skills add Zoybzo/gemlatch-delegate-skill --skill gemlatch-delegate -g -a claude-code
   npx skills add Zoybzo/gemlatch-delegate-skill --skill gemlatch-delegate -g -a codex
   npx skills add Zoybzo/gemlatch-delegate-skill --skill gemlatch-delegate -g -a opencode
   npx skills add Zoybzo/gemlatch-delegate-skill --skill gemlatch-delegate -g -a gemini-cli
   ```

   **手动软链接/复制（无需 Node.js，适用于 macOS/Linux）：**

   克隆仓库后，将 `skills/gemlatch-delegate` 软链接或复制到对应宿主的 skills 目录：

   | 宿主 Agent | 全局 skills 目录 | 项目级目录 |
   | --- | --- | --- |
   | Claude Code | `~/.claude/skills/gemlatch-delegate` | `.claude/skills/gemlatch-delegate` |
   | Codex | `~/.agents/skills/gemlatch-delegate` | `.agents/skills/gemlatch-delegate` |
   | OpenCode | `~/.config/opencode/skills/gemlatch-delegate`（也读取 `~/.agents/skills/`） | `.opencode/skills/gemlatch-delegate` |
   | Gemini CLI | `~/.gemini/skills/gemlatch-delegate`（也读取 `~/.agents/skills/`） | `.gemini/skills/gemlatch-delegate` |

   ```bash
   git clone https://github.com/Zoybzo/gemlatch-delegate-skill.git ~/.local/share/gemlatch-delegate-skill

   # 示例：为 Claude Code 创建软链接（其他宿主按上表替换目标路径即可）
   mkdir -p ~/.claude/skills && ln -sfn ~/.local/share/gemlatch-delegate-skill/skills/gemlatch-delegate ~/.claude/skills/gemlatch-delegate
   ```

   在 Windows 上请复制文件夹而不是创建软链接，例如复制到
   `%USERPROFILE%\.claude\skills\gemlatch-delegate`。

   安装后新开一个会话，宿主即可自动发现 `SKILL.md`。Antigravity 的专用路径见
   [`references/setup.md`](skills/gemlatch-delegate/references/setup.md)。

## 在 Agent 对话里怎么用

当 Skill 安装到宿主的 skills 目录后，能力足够的宿主 Agent 可以在多文件调研或评审时自动发现并选用它；也可以明确地说：

> 用 `gemlatch-delegate` Skill，对 `<项目目录>` 做一次只读评审，重点看 `<模块>`。不要修改任何文件，拿到结果后先核对，再纳入你的计划。

推荐直接用自带的低摩擦封装脚本（自动健康检查、默认 `--web-model Helium`、同项目智能 `--continue` 复用对话、自动处理退出码 5/7/12/15 并在结束时重置 workspace；遇到退出码 4 审批卡时自动把对应 Chrome 标签页置顶并弹窗通知，绝不代点）：

```bash
skills/gemlatch-delegate/scripts/gemlatch-delegate-run.sh \
  --workspace "<PROJECT_DIR>" \
  --template recon \
  --task-file "<TASK_FILE>" \
  --mention GemLatch \
  --timeout-sec 180 \
  --report-path "<REPORT_JSON>"
```

首次使用建议先跑一次只读权限预热，把常用只读工具一次性点成 **Always allow**，后续日常任务基本全程后台静默完成：

```bash
skills/gemlatch-delegate/scripts/gemlatch-warmup.sh --workspace "<PROJECT_DIR>"
```

或者手动执行原始 CLI：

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

- 代码评审用 `--template review`，调研/项目速览用 `--template recon`。
- 如果你的 Custom MCP App 不叫 `GemLatch`，把真实名称传给 `--mention`。
- 一次只跑一个任务：单个网关只有一个全局 workspace。
- 读取 JSON 报告里的 `status`、`exit_code`、`summary`、`risk_points`、`changed_files`，核对后再采用。

### 让 DeepSeek、Codex 或 worker 调用

GemLatch 与宿主模型无关：DeepSeek/pi worker、Codex、Claude Code、OpenCode、Orca worker 都能用和反重力相同的 `gemlatch delegate` 命令，不需要给每个宿主单独接 MCP；宿主只要能执行 shell 命令即可。如果宿主不会自动加载 Skill，在派工 prompt 里明确写清只读委派要求即可。

- **注意沙箱根目录**：先看 `/health` 里的 `root`。worker 的 worktree 往往不在网关 root 下（例如不在 `$HOME/Projects`）。不要为了方便把 root 放大到整个 home 目录；可以让编排层针对 root 内的项目目录跑完规划、把 JSON 报告交给 worker，或专门配置一个包含该 worktree 的窄 root。
- **所有调用方串行**：一个网关只有一个全局 workspace 和一个 Gemini 网页端会话。多个 Agent/worker 要配外部队列或锁，不能 `--concurrent`，也不能在上一个任务返回前派下一个；结束后重置 workspace。
- **遇到人工边界就停**：`gemlatch-delegate-run.sh` 会对退出码 5/7/12/15 做一次安全自愈；若自愈后仍失败，或出现退出码 4（Allow/Deny 审批卡），worker 必须停止并上报编排层；绝不能用脚本点审批卡，也不能自己加 `--allow-write`/`--force`。

### 先让 Gemini 网页端规划，再核对执行

适合中大型任务、现有 `recon`/`review` 流程不变：

1. 按 [`examples/task-plan.md`](examples/task-plan.md) 写自包含任务，仍然使用 `--template recon`（CLI 没有单独的 `plan` 模板）。要求只读输出：假设、按文件/符号列出的步骤、风险、待确认问题和验证命令。
2. 执行模型（例如 DeepSeek worker）先对照仓库检查：涉及的文件和符号是否真的存在、约束和验收标准有没有遗漏、测试命令是否有效、有没有破坏性/越界操作或敏感信息访问。
3. 有错误或不完整就带证据退回修改或自己修正；不要执行未核对的计划。所有改动、测试和提交都由宿主模型完成。
4. 需要的话，执行完再跑一次只读 `--template review`，同样是先核对再采纳。

### 退出码

| 退出码 | 含义 | 处理 |
| --- | --- | --- |
| `0` | 完成 | 核对报告，继续 |
| `4` | `needs_human`，出现 Allow/Deny 卡片 | 封装脚本自动置顶精确 CDP 标签页并发送桌面通知（绝不代点）；请用户对只读工具点击 **Always allow**，或提前运行一次 `gemlatch-warmup.sh` |
| `5` | 超时 | 封装脚本自动取消残留任务，并以 `--timeout-sec 300`（若当前已大于等于 300 则保持）重试一次 |
| `7` | `completed_unreported` / 结果格式无效 | 封装脚本自动取消残留任务，并以 `--new-chat` 重试一次 |
| `12` | 触发/提交失败（如 `@GemLatch` 补全弹层未收起） | 封装脚本自动取消残留任务、通过 `focus-gemini.sh --reload` 刷新页面并以 `--new-chat` 重试一次；两次仍失败才置顶标签页提示检查 |
| `15` | 触发限流 | 遵守 `retry_after_sec`；若 `<= 60s`，封装脚本自动等待后重试一次；不要轮换账号 |

## 安全模型

- **MCP URL 是 Bearer 密钥**：路径里的 43 位 key 可以访问本地网关。不要把 `secret.key`、`current-mcp-url.txt` 或含完整 URL 的截图提交到仓库。网关只监听本机回环地址，并对公网控制面路径做保护。
- **独立 Chrome Profile**：不要复用日常浏览器配置，也不要在调试窗口里做无关登录。
- **最小权限 workspace**：`--workspace` 只指向当前需要的项目；不要委派密钥、`.env`、客户数据或未公开材料。自动脱敏只是兜底，不是允许把秘密交给第三方 AI 的理由。
- **人工审批不可绕过**：Allow/Deny 卡片是 Google 原生安全边界，脚本不得代点。
- **默认只读**：本 Skill 故意不开启上游的 `install-rule` 自动派单，也不默认做写任务；写任务必须由用户明确要求并人工检查 diff。
- **额度与条款**：走的是已登录账号的 Gemini 网页端额度。不要用它转接 OAuth 凭据、轮换账号绕过限额，或违反 Google 服务条款。

更多说明见 [`SECURITY.md`](SECURITY.md)。

## 设计取舍

| 选择 | 原因 |
| --- | --- |
| 自动发现、不装 always-on 规则 | 让宿主在只读调研/评审时自行选用，同时避免强制后台调用 |
| 串行任务 | 单网关单 workspace + 浏览器会话，跨宿主的并发会互相干扰 |
| 只读模板 | Gemini 只做顾问，改代码权留给宿主 Agent |
| 长任务用 `--task-file` | 避免 shell 引号问题，任务也可审阅 |
| 先核对再采用 | 网页端模型可能慢，也可能自信地答错 |
| 网页端规划、宿主核对并执行 | 发挥更强模型的规划能力，同时不给它写权限 |
| 智能 `--continue` 复用 + 一次性权限预热 | 同项目任务留在同一对话里（跳过 `@应用名` 弹层），也避免日常任务反复弹窗 |
| 安全自愈与审批边界自动唤醒 | 非人工故障（5/7/12/15）自动恢复一次；退出码 `4` 仅置顶标签页并通知用户，守住不代点边界 |
| 专用调试 Chrome | 与日常浏览的 cookie、语言、自动化隔离 |

## 故障排查

常见症状：

- **提示 MCP server could not be reached** → 检查网关 `/health`、隧道目标、公网可达性；Tailscale Funnel 下可试 `tailscale debug pick-new-derp`。
- **弹出 Allow/Deny 卡片** → `gemlatch-delegate-run.sh` 会自动置顶对应的调试 Chrome 标签页并发送桌面通知；请用户对只读工具点击 **Always allow**，或首次运行一次 `gemlatch-warmup.sh` 显著减少打断；绝不脚本代点。
- **`exit 12` / `send_state_unknown`（`@GemLatch` 补全弹层挂起）** → 封装脚本会自动通过 `focus-gemini.sh --reload` 刷新页面并改用 `--new-chat` 重试一次；日常多轮同项目任务使用 `--continue` 可跳过 `@应用名` 触发。
- **超时 / 一直显示 `Connecting to GemLatch`** → Gemini 网页端在执行中甚至结束后都可能常驻该文案；先看 `gemlatch task status` 里的 `completed_calls` / `last_activity_at` 判断是否真卡住。常规调研优先用 `Helium`（封装脚本默认），少用慢很多的 `Neon`。
- **工具数是 8 而不是 10** → 用 `--enable-delegate` 启动，然后在 Developer Mode 刷新并重新保存 MCP App。
- **Agent 看不到 Skill** → 复制目录后新开会话。

完整排查手册：[`references/troubleshooting.md`](skills/gemlatch-delegate/references/troubleshooting.md)。

## 兼容性

本 Skill 采用通用的 `SKILL.md` 目录结构，面向支持 Agent Skills 的宿主，例如 Orca / Antigravity、Claude Code、Codex、OpenCode 等。DeepSeek/pi worker、Codex 等能执行 shell 的宿主共用同一套 CLI；各宿主加载 Skill、授予 shell 权限的方式不同。如果宿主不能执行命令，应把命令和任务文件交给用户代跑。平台细节以上游 GemLatch 项目为准。

## 来源与声明

- [GemLatch](https://github.com/DicSeek/gemlatch) 是 DicSeek 的独立项目，使用 GPL-3.0 许可证。本仓库不包含 GemLatch 的源代码或二进制文件，只提供使用它的 Skill 与文档。
- Gemini、Google、Chrome 是 Google LLC 的商标。本项目与 Google、DicSeek 均无关联，也未获其背书。
- 使用本流程时请自行遵守 Google 的服务条款及所在组织政策。Gemini 网页端功能（Developer Mode、Custom MCP Apps、额度）的可用性因账号和地区而异。

## License

[MIT + NO CLAUDE License (MITNC-1.0)](LICENSE) © GemLatch Delegate Skill contributors
