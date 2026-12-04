---
type: note
scope: operations
status: active
updated: 2026-12-04
tags:
  - runbook
  - rollback
  - safety
sensitivity: internal
---

# 回滚路径必须独立验证

## 原则

备份文件、回滚脚本或计划任务只有在真正执行并确认恢复结果后，才算可用回滚路径。

## 应用

- 高影响变更前保存带时间戳的备份。
- 回滚入口应独立于被修改的唯一控制面。
- 记录恢复后的可观测证据，而不是只记录“已创建备份”。

## 示例页面

- [[kb/example-remote-ssh]]
- [[kb/example-disk-cleanup]]
