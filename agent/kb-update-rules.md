---
type: protocol
scope: codex-memory
status: active
updated: 2026-12-04
tags:
  - memory
  - rules
  - kb
  - metadata
sensitivity: internal
---

# 知识库更新规则（写前必读）

> 本页是修改/更新本知识库（`kb/`、`now.md`、`TODO.md`、`tasks/`、`agent/`）前的**强制阅读门禁**。无论改动多小，先通读本页再动手。

## 触发时机（MUST）

凡是要**新建、修改、重命名、移动、删除**以下任何文件，必须先读本页：

- `now.md` / `TODO.md` / `user.md`
- `kb/*.md`
- `tasks/*.md` 与 `tasks/_index.md`
- `agent/` 下的规则、账本、脚本（`writing-rules`、`practices`、`check-memory-health.ps1`、`find-memory.ps1` 等）
- `MOC.md`

只读不写时不需要本页。纯新增一个 TODO 勾选框这类微改动也读一遍，防止漏检 frontmatter。

## 硬性规则（MUST）

1. **frontmatter 同步**：改内容必须同步改 `updated: YYYY-MM-DD` 为当天。敏感页检查 `sensitivity: sensitive` + `review_after` 是否在位。
2. **current-first**：`## 当前状态与核验` 必须是 sensitive/active note 的第一个 H2，含三要素：`核验日期`、`当前事实`、`实时核验入口`。历史事件一律放 `## 历史变更记录（非当前入口）` 下的三级标题，**禁止**用顶层日期式 H2（`## 2026-08-16 …`）散在正文。
3. **核验日期不伪造**：只能写真实核验过的日期；没实时复核就保留旧日期、新结论标「待确认」。
4. **单落点**：同一事实只有一个权威页，其他位置用 wikilink 指过去。改 A 页前 `rg` 搜同主题页，避免一页新路径、另一页旧说法。
5. **now.md 瘦身**：单条 ≤200 字符，只写「一句话现状 + kb 链接」，执行细节进 kb 页。写不下说明该进 kb 页了。
6. **动态值**：PID、IP、端口、数量、版本只有带证据日期才是快照；当前命令优先用占位符（`WSL_IP`、`<current-value>`）或实时查询命令。
7. **同日改 sensitive 页后**：检查核验日期是否 ≥ 历史事件最新日期，否则健康检查会报 `dated history newer than verification`。

## 提交流程（MUST）

1. 写完先自查本页「硬性规则」逐条过一遍。
2. 跑 `pwsh -NoProfile -File scripts/verify.ps1`，必须**全绿**才能提交（结构 100/100 + 检索 40/40）。它失败时按诊断 findings 逐条修，不许绕过或改脚本放水。
3. Git 提交，信息写清「改了什么、为什么」；日常同步用 `scripts/sync.ps1`。

## 检索器与 eval 的联动约束

- `find-memory.ps1` 的排序以匹配质量优先、`UpdatedTicks` 只作平局裁决。改排序字段前先评估是否会让已有 eval 用例退化。
- 调整 `kb/` 页面命名或替换模板示例页后，同步维护 `agent/evals/retrieval-cases.json`，并运行 `test-memory-retrieval.ps1` 确认 40/40 通过。

## 维护教训

- 大段未提交工作区会让健康检查的 `updated_before_modified` 累积：改完当天提交，不留尾巴。
- `archive/` 是冻结层：不写新内容；健康检查对其豁免 `review_due`，但不要把新页面挪进去绕过检查。
- 多个会话或 Agent 并行改同一批 kb 页时，`updated` 漂移很容易发生，收口前跑一次 `check-memory-health.ps1` 逐条清零。

## 相关入口

- [[agent/writing-rules]] — frontmatter 字段、目录职责、分类口径（本页的母规范）
- [[agent/practices]] — 工作方法细则与价值门禁
- [[AGENTS]] — 启动协议与执行纪律
- `agent/scripts/check-memory-health.ps1` — 结构健康检查（verify 的数据源）
- `agent/scripts/find-memory.ps1` / `test-memory-retrieval.ps1` — 检索器与回归用例
