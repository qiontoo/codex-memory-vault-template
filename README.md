# Codex Memory Vault Template

面向 Codex、Claude Code、Gemini CLI 和 OpenCode 的纯 Markdown 跨项目 AI 记忆库脱敏模板。Obsidian 负责人工浏览与编辑，GitHub 负责版本化备份与质量门禁，各家 Agent 通过全局指令文件按需读取同一份知识真源。

> [!IMPORTANT]
> 本仓库是**公开脱敏模板**，仅包含通用规则、6 篇可迁移工程原则、自动化脚本与虚构示例。点击 **Use this template** 创建你自己的记忆库时，请务必将新仓库设为 **Private（私有）**，避免将个人主机、拓扑或本地环境信息公开暴露。

## 为什么用这套结构

- **启动超轻**：每次会话只读 `AGENTS.md` + `now.md` 两个文件，避免把整库塞进上下文。
- **三层分离**：规则层（`AGENTS.md` / `agent/`）、当前事实层（`now.md` / `kb/` / `user.md`）、冻结历史层（`archive/`）互不污染。
- **Current-first**：高敏感运维页强制把 `## 当前状态与核验` 放在最前面，历史变更沉底，防止旧方案盖过新方案。
- **确定性检索**：内置零依赖 PowerShell 词法检索器 `find-memory.ps1`（可选对接混合引擎 `recall-memory.ps1`），默认屏蔽历史层并对敏感页打码。
- **自动体检与回归**：内置结构健康分（0-100）、40 场景检索回归测试与提交前密钥扫描，且带 GitHub Actions 自动门禁。
- **多 Agent 一键桥接**：一条命令安全写入 Codex、Claude Code、Gemini CLI、OpenCode 的全局指令文件，自动备份旧配置且支持卸载。

## 3 分钟快速上手

### 1. 基于模板创建你自己的私有仓库

点击本页右上角 **Use this template → Create a new repository**，选择 **Private**，然后克隆到本地（以 Windows 为例）：

```powershell
gh repo clone <your-username>/<your-memory-vault> "$HOME\Obsidian\AgentMemory"
Set-Location "$HOME\Obsidian\AgentMemory"
```

### 2. 一键接入你的 AI Agent

```powershell
# 先预览将要修改哪些全局配置文件
.\scripts\install-agent-bridge.ps1 -Agent All -WhatIf

# 确认无误后安装（也可只选部分，例如 -Agent Codex,Claude）
.\scripts\install-agent-bridge.ps1 -Agent All
```

### 3. 运行全套验证（体检 + 密钥门禁 + 检索回归）

```powershell
.\scripts\verify.ps1
```

看到类似输出即表示整套框架已就绪：

```text
SECRET CHECK PASS: ...
VERIFY PASS: ... Markdown files, structure 100/100, retrieval 40/40, Top-3 recall 1.
```

### 4. 用 Obsidian 打开并替换成你的个人内容

用 Obsidian 打开克隆后的目录即可开始维护，按以下顺序替换模板内容：

1. 修改 `AGENTS.md` 顶部的主目录路径为你本机的实际路径。
2. 填写 `user.md` 中的个人沟通与协作偏好。
3. 清空或改写 `now.md` 和 `TODO.md`，开始记录你当前的项目与待办。
4. 参考 `kb/example-*.md` 的写法，把你的服务器、本机环境、项目与排障笔记写进 `kb/`，再逐步清理示例页并更新 `agent/evals/retrieval-cases.json`。
5. 日常改动完成后，用一条命令校验并同步到你的私有仓库：

```powershell
.\scripts\sync.ps1 -Message "docs: update current context"
```

## 目录结构

```text
AGENTS.md                 启动协议、检索规则与执行纪律（启动必读）
now.md                    当前事实：一句话 + kb 链接（启动必读）
TODO.md                   未完成事项与开放问题
user.md                   用户长期协作偏好
MOC.md                    库地图，按需阅读
kb/                       实质知识层：6 篇可迁移工程原则 + 示例 runbook
agent/                    治理规范（写前门禁、写入规范、工作方法）、脚本与检索评测
tasks/                    跨会话复杂任务跟踪
archive/                  冻结历史层：只读不写，默认不进入检索
raw/                      本地原始证据入口；凭证型 JSON 禁止入库
references/               长期外部参考索引
templates/                Obsidian 笔记/项目/任务/日记模板
scripts/                  多 Agent 桥接、体检、安全扫描与 GitHub 同步
docs/                     架构设计、多 Agent 接入与同步指南
.github/workflows/        GitHub Actions 自动质量门禁
```

## 内置的 6 篇通用工程原则

模板直接附带了长期实践沉淀下来的 6 篇可迁移原则（位于 `kb/principle-*.md`），可按需保留或扩展：

- `kb/principle-root-cause-first.md` — 根因优先于入口，按原始场景端到端验收
- `kb/principle-current-vs-history.md` — 当前事实与历史证据分离
- `kb/principle-dynamic-runtime-values.md` — 动态运行时值必须实时读取
- `kb/principle-single-control-plane.md` — 唯一远程控制面保护
- `kb/principle-topology.md` — 优先保持直连、可观测的拓扑
- `kb/principle-verified-rollback.md` — 回滚路径必须独立验证

## 文档导航

- [架构与设计原则](docs/ARCHITECTURE.md)
- [多 Agent 接入指南](docs/AGENT-INTEGRATION.md)
- [GitHub 同步与公开脱敏规范](docs/SYNC.md)
- [安全策略](SECURITY.md)
- [维护与贡献指南](CONTRIBUTING.md)

## 许可

本脱敏模板基于 [MIT License](LICENSE) 开源，欢迎自由复刻与改造。
