---
type: receipt
scope: infra-ops
status: archived
updated: 2026-09-15
tags:
  - archive
  - receipt
  - ssh
sensitivity: internal
---

# 2026-09-15 SSH 加固操作收据（示例历史）

## 变更摘要

- 日期：2026-09-15。
- 动作：为示例节点 `app-prod-01.example.com` 切换为 ED25519 密钥登录并关闭密码认证，切换前先验证了带外控制台入口与 `sshd -t`。
- 当前运行基线见 [[kb/example-remote-ssh]]。
