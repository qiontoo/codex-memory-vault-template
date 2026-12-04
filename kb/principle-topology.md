---
type: note
scope: network-architecture
status: active
updated: 2026-12-04
tags:
  - network
  - architecture
  - operations
sensitivity: internal
---

# 优先保持直连、可观测的拓扑

## 原则

能由本体监听、验证和回滚时，不额外叠加转发、代理跳板或隐藏中间层。

## 应用

- 每增加一层转发，都要说明它解决的具体问题和新的故障面。
- 路由规则按用途拆分，避免把 SSH、模型 API 和普通流量混为同一出口。
- 验证应覆盖实际请求路径，而不是只看进程存在。

## 示例页面

- [[kb/example-network-proxy]]
- [[kb/example-api-gateway]]
