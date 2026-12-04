---
type: note
scope: net-proxy
status: archived
updated: 2026-08-20
tags:
  - archive
  - proxy
  - legacy
sensitivity: internal
---

# 2026-08 旧版全局端口代理退役记录（示例历史）

## 历史背景

- 记录日期：2026-08-20（已冻结，非当前方案）。
- 当时本机仍使用用户环境变量 `HTTP_PROXY=http://127.0.0.1:7890` 加双层本地转发端口 `17890`，导致 WSL2 与 CLI 工具出现回环超时。
- 该方案已彻底废止，当前方案见 [[kb/example-network-proxy]]。
