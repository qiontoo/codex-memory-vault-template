---
type: protocol
scope: codex-memory
status: active
updated: 2026-12-04
tags:
  - memory
  - metadata
  - rules
sensitivity: internal
---

# 写入规范

> 记忆库怎么写、写到哪、用什么 frontmatter。启动不读，写入前读。**动手改库前先读 [[agent/kb-update-rules]] 门禁页**（本页的强制入口，含提交流程与 eval 联动约束）。

## 目录职责

| 目录 | 放什么 |
| --- | --- |
| `now.md` | 会影响下次会话判断的当前事实，一句话 + kb 链接 |
| `TODO.md` | 未完成事项与开放问题 |
| `user.md` | 用户长期协作偏好 |
| `kb/` | 全部实质知识：runbook、项目状态、主机与服务事实、避坑、通用原则 |
| `agent/` | 治理规范、工作方法、脚本、评测 |
| `tasks/` | 跨会话复杂任务 |
| `references/` | 长期外部参考索引 |
| `archive/` | 冻结历史，只读不写 |

`kb/` 平铺不建子目录，建议用命名前缀分域：例如 `infra-*` 远程基础设施、`net-*` 网络代理、`dev-*` 本机开发、`device-*` 移动或边缘设备、`principle-*` 可迁移原则，其余用项目 slug。

## 写入判断

- 可复用的方法、路径、接口、命令、避坑和判断规则 → 对应 kb 页。单次执行结果不单独记录，只在改变当前状态时更新 kb 页的当前状态节。
- 通用执行纪律、跨任务长期适用的行为规则 → [[AGENTS]]；工作方法细则 → [[agent/practices]]。
- 一条规则一句话能说清就不写两句。新增前先查是否已有同类条目，有则合并。
- 优先修改已有页面，不制造重复文件。同一事实只有一个权威落点，其他页面用 wikilink 指过去，禁止多页各写一版。
- 不把猜测写成事实；不确定的标「待确认」。
- 从外部仓库或长材料吸收知识时按 [[agent/practices]] 的摄取门禁执行。

## 敏感信息

在私有库中，运维路径、主机、端口、账号线索、代理拓扑和当前状态可按事实记录，优先保证执行效率与准确性。密码、token、API key、完整凭证包和可批量滥用的原始 secret 绝不写入库中，只记录安全存放位置、用途和复核方法。此类页面标 `sensitivity: sensitive`，并必须设置 `review_after`。

## current-first 结构

`status: active` 且 `sensitivity: sensitive` 的 kb 页必须满足：

- `## 当前状态与核验` 是第一个二级标题，包含核验日期、当前事实、实时核验入口。
- 其后依次是当前认证/拓扑/运行基线、操作流程、避坑。
- 历史事故和变更记录统一收进末尾 `## 历史变更记录（非当前入口）`，每个事件用三级标题。
- 任何改变登录方式、首选方案、拓扑、版本、端口、动态地址、资源规格、凭证数量或恢复顺序的更新，必须在同一次修改中刷新顶部当前状态。禁止只在文末追加新日期，让旧方案继续占据「当前」位置。
- 被取代的命令必须注明「已被某日期方案取代」或删除，不能继续以无条件祈使句出现。
- PID、WSL IP、容器数量、凭证数量、版本、额度等动态值只有写明证据日期才作为快照；当前可执行命令优先用 `WSL_IP`、`<current-value>` 占位符或实时查询命令。
- 核验日期只能来自已有证据。无法实时复核时保留旧日期，把新结论标为待确认，不得伪造。
- 收口前检查同主题交叉页面，避免一页已切新路径、另一页仍把旧路径写成首选。

## Frontmatter

```yaml
---
type: note | protocol | index | ledger | task | person | project
scope: 短关键词或项目名
status: active | draft | paused | done | archived | stale
updated: YYYY-MM-DD
tags:
  - keyword
sensitivity: public | internal | sensitive
review_after: YYYY-MM-DD
---
```

- `type`：`index` 导航页；`protocol` 规则与流程；`ledger` 账本；`task` 任务；`person` 偏好；`project` 项目；`note` 其余知识页。
- `scope`：短横线小写英文或稳定项目名。不放日期、密钥、邮箱或临时状态。**同域页面复用同一 scope**（例如多篇基础设施页同用 `infra-ops`），不要一文件一 scope。
- `status`：`active` 当前有效；`draft` 未确认；`paused` 暂缓；`done` 已完成；`archived` 已归档但保留入口；`stale` 过期待处理。
- `updated`：最后一次有意义更新的日期，改内容必须同步改它。
- `sensitivity`：涉及主机、账号、代理、凭证数量、服务地址的页面用 `sensitive` 并设 `review_after`；普通工作流经验用 `internal`。
- `tags`：检索关键词，不放敏感信息。超过 5 个时删泛词留会被搜的词。新 tag 若只是已有 tag 的同义词就复用旧的。

常用 tags：治理 `memory` `audit` `retrieval` `metadata` `dashboard`；系统 `windows` `wsl` `docker` `proxy` `ssh` `network` `ops`；工作流 `git` `runbook` `quota` `tasks`；人类视图 `preferences` `moc` `template`。

`AGENTS.md`、`MOC.md`、`README.md` 可以没有 frontmatter。

## 归档

- 内容过期、被取代或不再影响执行时，移入 `archive/` 或在页内降级为历史节，不要留在当前区。
- `archive/` 只读：不再新增文件，不再更新已有内容。需要的历史证据用 `rg` 或 `-IncludeHistory` 检索。
- 项目收口后把 kb 页标 `status: archived`，保留长期入口与结论摘要。
