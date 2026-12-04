---
type: protocol
scope: codex-memory
status: active
updated: 2026-12-04
tags:
  - memory
  - audit
  - retrieval
sensitivity: internal
---

# 工具与质量门禁

> 记忆库的脚本、评分口径和检索回归。启动不读，维护时读。

`scripts/verify.ps1` 会将结构、索引和检索报告写到临时目录并自动清理，不覆盖本地持久报告；需要查看诊断细节时，可直接运行 `agent/scripts/check-memory-health.ps1` 生成本地报告。不得通过移动页面、改评分或仅推迟日期来掩盖真实问题。

## 脚本

位于 `agent/scripts/`，默认只扫描并写出生成报告，不删除、不移动、不改写笔记正文。

- `recall-memory.ps1` — 默认检索入口。若配置了 `MEMORY_HARBOR_ENGINE`（或传入 `-EnginePath`）且兼容 `kb/` 布局，则调用混合检索引擎；否则自动降级到零依赖的 `find-memory.ps1`。`-AsOf` / `-ContextLevel` / `-Audit` 无法安全降级，引擎不可用时以退出码 2 明确失败。
- `find-memory.ps1` — 零依赖确定性词法排序器。输入 1-8 个非秘密关键词，默认只返回 current 语料，`-IncludeHistory` 才加历史层，敏感页不输出正文 snippet。
- `check-memory-health.ps1` — 结构健康扫描，生成 `last-health.json`、`memory-index.json`、`audit-score.json`。
- `test-memory-retrieval.ps1` — 校验固定 fixture 并生成检索回归结果。
- `run-memory-maintenance.ps1` — 依次运行工作树快照、结构健康与检索回归，原子写入运行状态。
- `capture-memory.ps1` — 把落点不确定的长期事实写成带 secret 扫描和原子落盘的候选草稿，供人工裁定落点。

**检索边界**：默认语料排除 `archive/`、`raw/`、`templates/`、`agent/evals/` 和 `*.md.bak-*`。历史层必须显式启用。

## 生成文件

- `agent/last-health.json` — 健康检查完整报告（被 `.gitignore` 忽略）。
- `agent/memory-index.json` — 文件、tags、scope、sensitivity 的机器索引；人类视图见 [[agent/dashboard]]。
- `agent/audit-score.json` — 0-100 结构健康分与扣分项。
- `agent/memory-eval-results.json` — 检索回归结果，不保存 prompt、关键词或正文。
- `agent/last-maintenance.json` — 最近一次组合维护的 run id 与阶段退出码。

## Structure Audit Score

满分 100，`score_kind` 固定为 `structure_health`。它只衡量结构，不衡量语义理解、回答正确率或知识库整体质量；与检索回归分开报告，不合成总分。

扣分维度：

- **启动完整性** — 缺 `AGENTS.md`、`now.md`、`TODO.md`，或 `now.md` 单条超长。
- **Metadata 完整性** — 长期页面缺 frontmatter，`type`/`status`/`scope` 不符合 [[agent/writing-rules]] 枚举，或 `updated` 不可解析。
- **链接完整性** — wikilink 断链。
- **生命周期** — active 页面超过陈旧阈值，或 `review_after` 到期。
- **任务闭环** — `tasks/` 文件未进入 [[tasks/_index]]。
- **敏感记忆复查** — `sensitivity: sensitive` 页面缺 `review_after`。
- **事实新鲜度** — active sensitive kb 页缺完整「当前状态与核验」节，或把当前状态放在其他二级标题之后、保留顶级日期流水、日期事件晚于核验日期却未同步权威摘要。
- **漂移风险** — 文件修改时间明显晚于 frontmatter `updated`。
- **联动完整性** — Dataview / Templater / Periodic Notes 启用时缺对应插件、manifest 或模板映射。

**分数解释**：`95-100` 结构健康；`85-94` 有少量治理噪声；`70-84` 检索质量开始受影响；`<70` 高噪声状态，先修问题再依赖它执行高影响任务。

## Retrieval Regression

固定场景用于发现词法候选排序退化，不代表通用语义理解或知识库总质量。

- Fixture：`agent/evals/retrieval-cases.json`。字段 `id`、`category`、`prompt`、`keywords`、`expected_paths`、`forbidden_paths`、`required_facts`、`must_abstain`、`include_history`、`top_k`。
- 类别覆盖 exact (8)、paraphrase (8)、knowledge-update (5)、temporal (4)、multi-hop (4)、operational (8)、abstention (3)，共 40 项。
- 通过条件：总体 Top-3 ≥ 90%；exact/paraphrase Top-1 ≥ 85%；knowledge-update / temporal / operational 事实覆盖 100%；abstention 全部正确；multi-hop 与 operational 全部通过；forbidden 与敏感泄漏均为 0。

## 运行方式

```powershell
$root = '<YOUR_VAULT_PATH>'
& $root\agent\scripts\check-memory-health.ps1 -VaultPath $root
& $root\agent\scripts\recall-memory.ps1 -VaultPath $root -Keywords '关键词1','关键词2' -TopK 5
Get-Content $root\agent\audit-score.json -Encoding UTF8 | ConvertFrom-Json
```

提交前门禁：`scripts/verify.ps1` 要求健康检查零 finding、结构分 100、检索回归全过；`scripts/test-repository-secrets.ps1` 拦截凭证路径与 secret pattern。
