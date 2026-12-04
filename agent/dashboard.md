---
type: index
scope: codex-memory
status: active
updated: 2026-12-04
tags:
  - dashboard
  - memory
sensitivity: internal
---

# Memory Dashboard

> Obsidian 人类控制台。Dataview 插件开启时自动汇总待办、待复查页面和高价值运维页。提交验收请以 `scripts/verify.ps1` 当次输出为准。

## 快速入口

- [[now]] — 当前事实
- [[TODO]] — 待办与开放问题
- [[MOC]] — 库地图
- [[agent/kb-update-rules]] / [[agent/writing-rules]] / [[agent/practices]] / [[agent/tooling]]
- [[tasks/_index]] — 跨会话任务

## Quality Signals

- `agent/audit-score.json` — 结构健康，`score_kind: structure_health`
- `agent/memory-eval-results.json` — 检索回归，不与结构分合成
- `agent/last-maintenance.json` — 最近一次组合维护运行状态

## 未完成事项

```dataview
TASK
FROM "TODO" OR "tasks"
WHERE !completed
SORT file.path ASC
```

## 待复查页面

```dataview
TABLE scope, updated, review_after, sensitivity
FROM "kb" OR "agent"
WHERE review_after AND date(review_after) <= date(today)
SORT review_after ASC
```

## 知识层总览

```dataview
TABLE scope, status, updated, sensitivity, review_after
FROM "kb"
SORT scope ASC, updated DESC
```

## 高价值运维页

```dataview
TABLE scope, updated, review_after
FROM "kb"
WHERE sensitivity = "sensitive"
SORT updated DESC
```

## 最近更新

```dataview
TABLE type, scope, updated
FROM "kb" OR "agent" OR "tasks"
WHERE updated
SORT updated DESC
LIMIT 15
```

## 治理页面

```dataview
TABLE type, scope, updated
FROM "agent"
WHERE contains(tags, "memory") OR contains(tags, "metadata") OR contains(tags, "audit") OR contains(tags, "retrieval")
SORT updated DESC
```
