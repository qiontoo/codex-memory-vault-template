---
type: index
scope: codex-memory
status: active
updated: 2026-12-04
tags:
  - now
sensitivity: sensitive
review_after: 2027-03-04
---

# Now

> 启动摘要。每条只写「一句话现状 + 指向 kb 页的链接」，执行细节、命令和历史全部留在 kb 页。单条不超过 200 字符；写不下说明该进 kb 页。

> **最高优先级执行原则：先找根因，再修入口；沿“触发条件 → 实际行为 → 期望结果”验收，修复会在更新或重启后重新产生错误的控制点。** → [[kb/principle-root-cause-first]]

## 基础设施（示例）

- 生产节点 `app-prod-01.example.com` 通过密钥 SSH 与带外控制台双入口维护，禁用密码登录 → [[kb/example-remote-ssh]]
- 本机 API 网关监听 `127.0.0.1:8080`（健康检查 `/healthz`），额度与状态每次实时查询 → [[kb/example-api-gateway]]
- 旧版单体代理节点已退役归档，仅作历史参考 → [[kb/example-retired-service]]

## 本机网络与开发（示例）

- 本机网络采用 TUN 分流与内网直连共存方案，旧版全局端口代理方案已弃用 → [[kb/example-network-proxy]]
- 本机基线已对齐 PowerShell 7、Git UTF-8 与动态获取 WSL2 IP 脚本，不再写死容器地址 → [[kb/example-local-dev]]
- 系统盘分层清理基线与回滚验收流程已沉淀，清理前必须先做只读盘点 → [[kb/example-disk-cleanup]]

## 当前任务（示例）

- 网关配置迁移任务进行中，待完成端到端压测与回滚演练 → [[tasks/20261204-gateway-plan]]
