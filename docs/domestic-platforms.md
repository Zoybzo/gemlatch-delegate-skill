# 国内 Skill 平台上架与合规说明

本文档用于维护本仓库在国内 Skill 平台（腾讯 SkillHub、魔搭 ModelScope Skills 市场、Gitee / GitCode 镜像等）的上架元数据与合规自检清单。它**故意放在 `skills/gemlatch-delegate/` 目录之外**，以保证可安装的 Skill 包只包含 `SKILL.md`、`scripts/` 与 `references/`，不随安装体积分发运营类文档。

> 定位提醒：本仓库是配套的 **Agent Skill 与文档**，不是“一键安装即用”的纯提示词。任何平台的上架简介都必须先说明使用前提，避免未部署环境的用户在安装后被宿主 Agent 误触发。

## 平台匹配度与推荐顺序

| 平台 / 渠道 | 匹配度 | 建议顺序 | 说明 |
| --- | --- | --- | --- |
| 腾讯 SkillHub（`skillhub.cn`） | 高 | 优先 | 面向 Agent Skill 的目录型平台，适合作为安装入口与发现渠道 |
| 魔搭 ModelScope Skills 市场 | 高 | 优先 | 开发者社区与模型/Skill 分发结合，适合中文说明与标签检索 |
| Gitee / GitCode 镜像仓库 | 高 | 必做 | 与现有 GitHub 仓库及 `skills.sh` 安装方式互补，作为国内可达源码入口 |
| 阿里云百炼 / 云 Skills 门户 | 低 | 可选 | 偏云端 Agent 运行环境，通常不提供本地 Chrome + CLI 的调试环境 |
| 扣子 Coze / 飞书等办公市场 | 低 | 可选 | 偏工作流与办公机器人，不匹配本地只读委派场景 |
| 智谱 AgentMore 等厂商广场 | 低 | 可选 | 以上架元数据占位为主，不做针对性优化 |

> 不编造具体收费模式、流量数据或各平台未公开的上架规则；实际提交前以平台当期文档为准。

## 上架元数据（可直接复制）

### 基础字段

- **技能名称 / Slug**：`gemlatch-delegate`
- **中文展示名**：`GemLatch 只读委派（Gemini 网页端调研/评审/规划）`
- **英文展示名**：`GemLatch Delegate (read-only Gemini Web recon, review, planning)`
- **中文一句话简介（≤ 50 字）**：`需自备 GemLatch 网关与 Gemini 网页，把只读调研、评审和规划委派给 Gemini。`
- **英文一句话简介（≤ 160 字符）**：`Requires your own local GemLatch gateway and Gemini Web account; delegates read-only repo recon, review, and planning to Gemini.`
- **推荐分类（中文）**：`代码评审`、`仓库调研`、`方案规划`、`只读工作流`、`Agent Skill`
- **推荐标签（中文）**：`代码评审`、`仓库调研`、`只读`、`工作流`、`MCP`、`GemLatch`、`Gemini`、`Claude Code`、`Codex`、`OpenCode`、`DeepSeek`
- **Recommended categories (EN)**：`Code Review`, `Repository Research`, `Planning`, `Read-only Workflow`, `Agent Skill`
- **Recommended tags (EN)**：`agent-skill`, `mcp`, `gemlatch`, `gemini`, `read-only`, `code-review`, `recon`, `workflow`, `claude-code`, `codex`, `opencode`, `deepseek`
- **License**：MIT + NO CLAUDE License (MITNC-1.0)（本仓库）；上游 GemLatch 为 GPL-3.0，二者独立。

> 说明：`skills/gemlatch-delegate/SKILL.md` 目前保持英文，以兼容国际生态与 `npx skills add` 安装方式；国内平台表单字段使用中文标题、摘要与标签即可。

### 详细说明模板（Markdown）

````markdown
## 能做什么

把耗上下文的只读仓库调研、代码评审、方案规划与二次核对委派给 Gemini 网页端，保留宿主 Agent 的额度用于改代码与最终判断。宿主通过同一套 `gemlatch delegate` CLI 调用，返回紧凑 JSON 报告；结论仍需宿主核对后采用。

## 使用前提（必读）

- 本地已安装并运行 GemLatch v0.7.0+ 网关，`/health` 返回 `status=ok` 且 `delegate=true`。
- 已有公网 HTTPS 隧道，仅暴露受 43 位 Bearer Key 保护的 `/mcp/<key>` 端点；控制面仅监听 `127.0.0.1`。
- 独立调试 Chrome（CDP 9222），登录个人 Google 账号，界面为英文（US），并启用 Developer Mode 与 Custom MCP Apps。
- 未部署以上前提时，宿主 Agent 不应调用本 Skill，只需说明前提并继续当前任务。

## 安装方式

```bash
npx skills add Zoybzo/gemlatch-delegate-skill --skill gemlatch-delegate
```

或克隆仓库后，将 `skills/gemlatch-delegate` 复制/软链接到宿主 Agent 的 skills 目录并新开会话。完整部署见 `references/setup.md` 与仓库 README。

## 典型用法

- `--template recon`：仓库速览、只读调研与方案规划。
- `--template review`：针对 diff 或模块的独立只读评审。
- 先由 Gemini 网页端输出只读计划，执行模型对照仓库核对后再动手改代码。
- 一次只跑一个任务；网关只有一个全局 workspace 与浏览器会话。

## 安全与合规边界

- 只读优先，默认不修改文件；写任务需用户明确要求并人工检查 diff。
- 不绕过人工审批：Allow/Deny 卡片必须由用户在 Chrome 中自行点击。
- 不转发 OAuth 凭据、不共享密钥、不轮换账号；不提交 `secret.key`、`current-mcp-url.txt` 或完整 MCP URL。
- 最小权限 workspace，不委派密钥、`.env`、客户数据或未公开材料。

## License 与上游声明

本仓库采用 MIT + NO CLAUDE License (MITNC-1.0)。GemLatch 是 DicSeek 的独立项目，采用 GPL-3.0 许可证；本仓库不包含其源代码或二进制文件。Gemini、Google、Chrome 是 Google LLC 的商标，本项目与其无关联。
````

## 审核降敏与合规自检清单

### 文案口径对照

| 容易触发自动审核误判的表达 | 建议使用的客观中性表述 |
| --- | --- |
| “获取额外免费额度”类表述 | 基于官方 Custom MCP Apps 的独立额度池只读任务分流 |
| “绕过限制”类表述 | 明确禁止绕过人工审批与凭据转接 |
| “公网暴露本地服务” | 仅通过 HTTPS 隧道暴露受 43 位 Bearer Key 保护的 `/mcp/<key>` 端点，控制面仅监听 `127.0.0.1` |
| “远程调试控制浏览器” | 使用独立调试 Chrome Profile，仅用于已登录账号的会话交互 |
| “OAuth 转发 / 凭据共享” | 不转发 OAuth 凭据，不共享密钥，不轮换账号 |

### 安全扫描自检

- [ ] 无二进制与第三方隐藏依赖；`scripts/` 下的辅助脚本均为明文可审计 shell 脚本，仅做健康检查、会话复用、安全重试与窗口置顶，绝不自动点击 Allow/Deny 审批卡。
- [ ] 无硬编码密钥、真实 MCP URL、个人本机路径或真实任务 ID；全部使用占位符（如 `<PROJECT_DIR>`、`<TASK_FILE>`、`<REPORT_JSON>`）。
- [ ] 明确声明 Allow/Deny 审批卡不代点，必须人工处理。
- [ ] 内置 `recon` / `review` 模板保持只读，不默认开启写权限。
- [ ] 明确区分许可证：本仓库 MIT + NO CLAUDE License (MITNC-1.0)，上游 GemLatch GPL-3.0，且不包含上游源码或二进制。
- [ ] 不使用夸张营销词或规避风控类表述，不承诺额度、成功率或平台兼容性。

## 国内分发与社区种草建议

本 Skill 属于“方案型 / 工具链型”内容：商店页面主要承担安装入口与基础背书，转化更依赖技术社区的实战文章。建议渠道：V2EX、掘金、少数派、知乎、CSDN 等（按平台规则自行选择，不买量、不堆词）。

文章提纲建议：

1. **痛点**：宿主 Agent 额度有限，仓库级阅读与反复评审消耗快。
2. **架构图**：宿主 Agent → 本地 GemLatch 网关 → 专用 Chrome → Gemini 网页端，经公网 HTTPS 隧道回传。
3. **实测流程**：`recon` 调研、`review` 评审，以及「Gemini 只读规划 + DeepSeek 核对并执行」的协作方式。
4. **踩坑与排查**：引用 `references/troubleshooting.md`，例如 `@GemLatch` 未成为可点击应用标签、`mcp_tool_calls: 0`、超时与退出码 12。
5. **安全边界**：只读默认、人工审批不代点、URL 视为密钥、最小权限 workspace。
6. **安装链接**：指向 Gitee / GitCode 镜像或 GitHub 仓库，以及 `npx skills add` 一行命令。

## 发布前校验清单

在仓库根目录执行：

```sh
git status -sb
git diff --stat
git diff --check

# 1) 校验 SKILL.md frontmatter 合法且名称/版本一致
python3 -c "import re, pathlib; s = pathlib.Path('skills/gemlatch-delegate/SKILL.md').read_text(); m = re.match(r'^---\n(.*?)\n---\n', s, re.S); assert m, 'missing frontmatter'; fm = m.group(1); assert 'name: gemlatch-delegate' in fm; assert 'version: \"1.3.0\"' in fm; print('FRONTMATTER_OK', len(fm))"

# 2) 泄露检查（占位符写法避免检查命令自身命中）
grep -rnE '/Use[r]s/|\.ts\.ne[t]|secret\.ke[y]=|current-mcp-url\.tx[t]=|task_[0-9]{8}_' \
  README.md README.zh-CN.md docs/domestic-platforms.md \
  skills/gemlatch-delegate/SKILL.md skills/gemlatch-delegate/references/ \
  skills/gemlatch-delegate/scripts/ \
  || echo "NO_LEAKS_FOUND"

# 3) 风险文案检查
grep -rnE '白[嫖]|无限[额]度|破[解]|翻[墙]|科学上[网]' \
  docs/domestic-platforms.md README.zh-CN.md \
  || echo "NO_RISKY_COPY_FOUND"
```

预期结果：`git diff --check` 无输出；输出 `FRONTMATTER_OK`；输出 `NO_LEAKS_FOUND` 与 `NO_RISKY_COPY_FOUND`；仅改动许可范围内的文件且不产生未跟踪的二进制文件。
