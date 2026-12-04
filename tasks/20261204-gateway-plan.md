---
type: task
scope: infra-ops
status: active
updated: 2026-12-04
tags:
  - task
  - gateway
  - migration
  - rollback
sensitivity: internal
---

# 本机 API 网关配置迁移与回滚演练（示例）

## 目标

- 将示例网关配置统一为声明式模板，并完成端到端压测与带外回滚演练。

## 状态

- active

## 背景

- 关联知识页：[[kb/example-api-gateway]]、[[kb/principle-verified-rollback]]。

## 计划

- [x] 盘点当前 `127.0.0.1:8080` 健康检查与路由配置
- [ ] 在测试环境演练配置回滚并记录恢复耗时
- [ ] 完成 20 轮并发流式压测后同步更新知识页核验日期

## 阻塞

- 暂无。

## 完成标准

- 新配置通过健康检查与 20 轮并发压测，且旧配置快照经真实回滚验证可恢复。
