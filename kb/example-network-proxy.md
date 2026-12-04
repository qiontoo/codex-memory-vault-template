---
type: note
scope: net-proxy
status: active
updated: 2026-12-04
tags:
  - proxy
  - network
  - routing
  - runbook
sensitivity: sensitive
review_after: 2027-03-04
---

# 本机网络代理与内网直连拓扑（示例）

## 当前状态与核验

- 核验日期：2026-12-04
- 当前事实：本机采用单一客户端 TUN 分流模式（`fake-ip` + 规则分流），不再设置用户级全局 `HTTP_PROXY`/`HTTPS_PROXY` 环境变量；内网网段与 SSH 管理主机走显式直连规则，与组网工具共存。
- 实时核验入口：`Get-NetIPInterface -InterfaceAlias '*Meta*','*Tun*' -ErrorAction SilentlyContinue` 与 `curl.exe -sI --max-time 5 https://example.com`

## 当前拓扑与原则

- 优先保持单层、可观测的出站拓扑，不叠加双代理级联（遵循 [[kb/principle-topology]]）。
- SSH 运维流量与本地 API 网关（`127.0.0.1`）必须命中直连规则，避免远程会话因代理节点波动中断（遵循 [[kb/principle-single-control-plane]]）。
- 修改规则集前先导出当前配置快照，确认异常时可一键切回旧配置。

## 历史变更记录（非当前入口）

### 2026-09-10 弃用全局端口代理与旧版级联方案

- 已被 2026-12-04 当前 TUN 分流方案取代：此前通过用户环境变量硬编码 `HTTP_PROXY=http://127.0.0.1:7890` 并叠套双层本地转发导致 CLI 与容器回环异常，现已彻底移除。详见冻结归档 [[archive/2026-08-legacy-proxy-migration]]。
