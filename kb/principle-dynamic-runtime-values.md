---
type: note
scope: operations
status: active
updated: 2026-12-04
tags:
  - runbook
  - verification
  - operations
sensitivity: internal
---

# 动态运行时值必须实时读取

## 原则

IP、端口、PID、容器状态、版本、额度和显示器编号都只能作为带日期的快照；实际操作前必须通过命令或接口重新读取。

## 应用

- 命令入口优先使用动态查询或占位符（例如 `<WSL_IP>`、`<CURRENT_PORT>`），不把旧快照写成无条件固定值。
- 页面记录核验日期和实时核验命令，避免把“曾经可用”误当成“现在可用”。

## 示例页面

- [[kb/example-local-dev]]
- [[kb/example-api-gateway]]
- [[kb/example-remote-ssh]]
