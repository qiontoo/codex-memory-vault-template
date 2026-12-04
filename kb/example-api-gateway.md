---
type: project
scope: infra-ops
status: active
updated: 2026-12-04
tags:
  - gateway
  - quota
  - api
  - runbook
sensitivity: sensitive
review_after: 2027-03-04
---

# 本机 API 网关与额度巡检（示例）

## 当前状态与核验

- 核验日期：2026-12-04
- 当前事实：本机 API 网关监听 `127.0.0.1:8080`（仅回环访问），管理密钥存放于本机环境变量 `GATEWAY_ADMIN_KEY`，不在笔记中留存明文；可用上游账号数与剩余额度均属动态值，使用前通过接口实时查询。
- 实时核验入口：`curl.exe -sf http://127.0.0.1:8080/healthz`

## 巡检与操作流程

- 实时检查服务存活与监听端口（遵循 [[kb/principle-dynamic-runtime-values]]）：

```powershell
Get-NetTCPConnection -LocalAddress 127.0.0.1 -LocalPort 8080 -State Listen -ErrorAction SilentlyContinue
curl.exe -sf http://127.0.0.1:8080/healthz
```

- 额度查询需实时读取接口响应，不把历史文档里的余额数字当作当前状态。
- 修改上游路由或限流配置后，必须用真实模型请求验证流式输出与工具调用续轮。

## 避坑

- 不要把网关监听地址改成 `0.0.0.0` 暴露到局域网，除非已启用独立认证与防火墙白名单。
- 禁止把 `.env`、导出凭证 JSON 或 Bearer Token 粘贴进任何 `kb/` 页面。

## 历史变更记录（非当前入口）

### 2026-10-01 拆分旧版单体转发端口

- 早期在 `127.0.0.1:10100` 运行的旧版单体转发进程已下线，迁移至当前 `127.0.0.1:8080` 网关并启用健康检查端点。
