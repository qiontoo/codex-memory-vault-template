---
type: index
scope: codex-memory
status: active
updated: 2026-12-04
tags:
  - moc
  - navigation
sensitivity: internal
---

# 记忆库地图

启动只读 [[AGENTS]] 和 [[now]]。本页是需要「库里有什么」时的地图，不是启动必读。

## 入口

- [[AGENTS]] — 启动协议、检索规则、执行纪律
- [[now]] — 当前事实（一句话 + kb 链接）
- [[TODO]] — 未完成事项与开放问题
- [[user]] — 用户长期协作偏好

## kb — 知识层

**可迁移工程原则（内置干货）**

- [[kb/principle-root-cause-first]] — 先找根因，再修入口，按原始场景端到端验收
- [[kb/principle-current-vs-history]] — 当前事实与历史证据分离
- [[kb/principle-dynamic-runtime-values]] — 动态运行时值必须实时读取
- [[kb/principle-single-control-plane]] — 唯一远程控制面保护
- [[kb/principle-topology]] — 优先保持直连、可观测的拓扑
- [[kb/principle-verified-rollback]] — 回滚路径必须独立验证

**示例知识页（按需替换为你的个人笔记）**

- [[kb/example-remote-ssh]] — 远程服务器 SSH 接入与带外恢复（sensitive 示例）
- [[kb/example-network-proxy]] — 本机代理 TUN 与内网直连共存拓扑（current-first 含历史节示例）
- [[kb/example-api-gateway]] — 本机 API 网关与额度巡检（sensitive 动态值示例）
- [[kb/example-local-dev]] — 本机开发环境与 WSL2 动态网络基线（internal 示例）
- [[kb/example-disk-cleanup]] — 系统盘分层清理与回滚验收 runbook（runbook 示例）
- [[kb/example-retired-service]] — 已退役旧服务归档页（archived 隔离示例）

## agent — 治理层

- [[agent/kb-update-rules]] — **知识库更新规则（写前必读门禁）**
- [[agent/writing-rules]] — 写入规范、frontmatter、分类口径
- [[agent/practices]] — 工作方法细则（检索、摄取、文件、Git、提权）
- [[agent/tooling]] — 脚本、结构评分、检索回归
- [[agent/dashboard]] — Obsidian 人类控制台

## 其他

- [[tasks/_index]] — 跨会话复杂任务
- [[references/README]] — 长期外部参考
- `archive/` — 冻结历史层（只读，不参与默认检索，含示例历史页）
- `raw/` — 本地原始证据入口（凭证型 JSON 禁止入库）
