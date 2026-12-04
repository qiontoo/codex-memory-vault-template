---
type: note
scope: dev-host
status: active
updated: 2026-12-04
tags:
  - windows
  - wsl
  - git
  - toolchain
sensitivity: internal
---

# 本机开发环境与 WSL2 动态网络基线（示例）

## 当前状态与核验

- 核验日期：2026-12-04
- 当前事实：Windows 开发基线使用 PowerShell 7、Git UTF-8 编码配置与 WSL2 默认发行版；WSL2 IP 在重启后会漂移，所有脚本一律动态读取 `<WSL_IP>`，不写死固定地址。
- 实时核验入口：`$PSVersionTable.PSVersion` 与 `wsl -e hostname -I`

## 工具链约定

- 文本搜索优先使用 `rg` / `rg --files`。
- PowerShell 脚本使用 UTF-8 编码，跨平台文件默认 LF（`.gitattributes` 已配置）。
- 访问 WSL2 内服务时，总是动态获取地址（遵循 [[kb/principle-dynamic-runtime-values]]）：

```powershell
$wslIp = (wsl -e hostname -I).Trim().Split(' ')[0]
Test-NetConnection -ComputerName $wslIp -Port 8080
```

## 避坑

- PowerShell 显示中文乱码时先检查 `[Console]::OutputEncoding`，不要误判为源文件损坏。
- 遇到 Windows 自启或权限异常反复修入口无效时，按 [[kb/principle-root-cause-first]] 检查目录 ACL 与进程完整性级别。
