---
type: note
scope: infra-ops
status: active
updated: 2026-12-04
tags:
  - ssh
  - remote-ops
  - safety
  - runbook
sensitivity: sensitive
review_after: 2027-03-04
---

# 远程服务器 SSH 接入与带外恢复（示例）

## 当前状态与核验

- 核验日期：2026-12-04
- 当前事实：生产节点 `app-prod-01.example.com`（文档示例 IP `203.0.113.10`）通过专用 ED25519 密钥经 `ssh prod-node` 访问；密码登录已关闭，云厂商网页控制台作为独立带外恢复入口可用。
- 实时核验入口：`ssh -o BatchMode=yes prod-node "hostname && uptime"`

## 接入基线

- SSH 别名：`prod-node`（配置位于本机 `~/.ssh/config`，私钥仅保存在本机密码库与 `~/.ssh/`，绝不写入本仓库）。
- 禁止操作：在未实测云厂商网页控制台可用前，禁止修改 `sshd_config` 监听端口或防火墙 22 端口规则（遵循 [[kb/principle-single-control-plane]]）。
- 变更前备份：修改 `/etc/ssh/sshd_config` 前先备份为 `/etc/ssh/sshd_config.bak-<YYYYMMDD>`，并用 `sshd -t` 校验语法，同时保留一条已连通的旧会话窗口直至新会话验证通过（遵循 [[kb/principle-verified-rollback]]）。

## 标准核验步骤

```powershell
# 1. 验证免密登录与主机身份
ssh -o BatchMode=yes prod-node "hostname && systemctl is-active ssh"

# 2. 核对核心服务状态（动态值每次实时查询）
ssh prod-node "systemctl list-units --type=service --state=failed"
```

## 历史变更记录（非当前入口）

### 2026-09-15 关闭密码认证与加固

- 早期临时使用的密码登录方式已于 2026-09-15 废止，统一改为 ED25519 密钥认证。
