---
type: note
scope: operations
status: active
updated: 2026-12-04
tags:
  - safety
  - ssh
  - remote-ops
sensitivity: internal
---

# 唯一远程控制面保护

## 原则

不要为了外观、隐藏进程或便利性修改唯一远程入口；任何可能中断入口的变更都要先建立并实测带外恢复路径。

## 应用

- 远程 SSH、带外控制台、内网隧道和本地代理的职责要分开。
- 变更控制面前先确认仍有独立的登录或现场恢复方式。
- 失败时优先恢复入口，再处理外围服务。

## 示例页面

- [[kb/example-remote-ssh]]
- [[kb/example-network-proxy]]
