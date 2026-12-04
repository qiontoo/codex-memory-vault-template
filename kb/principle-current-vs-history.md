---
type: note
scope: memory-governance
status: active
updated: 2026-12-04
tags:
  - memory
  - governance
  - current
sensitivity: internal
---

# 当前事实与历史证据分离

## 原则

把会影响下一次决策的当前事实放在页面顶部；把已取代方案、事故过程和旧版本放到历史节。历史证据可以保留，但默认检索不应让它覆盖当前入口。

## 应用

- 主机、代理、设备和服务页使用「当前事实、核验日期、实时核验入口」三件套。
- 已撤销或已下线方案改为 `status: archived` 或移入 `archive/`。
- 当前页只保留执行所需的最短路径，完整事故证据链接到历史节或 `archive/`。

## 示例页面

- [[kb/example-network-proxy]]
- [[kb/example-retired-service]]
- [[kb/example-api-gateway]]
