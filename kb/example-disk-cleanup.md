---
type: note
scope: dev-host
status: active
updated: 2026-12-04
tags:
  - windows
  - cleanup
  - runbook
  - rollback
sensitivity: internal
---

# 系统盘分层清理与回滚验收（示例）

## 当前状态与核验

- 核验日期：2026-12-04
- 当前事实：系统盘维护采用「只读盘点 → 安全缓存清理 → 高影响项确认 → 空间复核」四步流程，清理前先确认可用空间基线与可恢复边界。
- 实时核验入口：`Get-PSDrive C | Select-Object Name, @{N='FreeGB';E={[math]::Round($_.Free/1GB,2)}}`

## 分层清理步骤

1. **只读盘点**：先统计各顶层目录体积与包管理器缓存，不凭直觉直接删除。
2. **低风险缓存**：优先清理临时目录、`npm`/`pip`/`pnpm` 冗余缓存和旧构建产物。
3. **高影响目录**：涉及 IDE 工作负载、容器镜像或系统组件存储前，先确认备份与回滚方式（遵循 [[kb/principle-verified-rollback]]）。
4. **端到端复核**：清理后重新检查常用开发工具、终端与服务启动是否正常，并记录释放后的真实可用空间。
