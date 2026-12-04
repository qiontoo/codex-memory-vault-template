---
type: index
scope: references
status: active
updated: 2026-12-04
tags:
  - references
  - evidence
sensitivity: internal
---

# References

> 稳定参考资料层。放外部文档索引、长期参考链接、规格说明摘要和可复查来源；默认不放临时日志。

## 与 raw 的区别

- `raw/` 放一次任务中产生或剪藏的原始证据（凭证型 JSON 绝不入库）。
- `references/` 放长期会反复查的外部参考、规范、官方文档入口或资料索引。
- 结论仍应沉淀到 `kb/` 或 `agent/`，不要让 `references/` 变成第二套记忆库。

## 维护规则

- 记录来源 URL、获取日期和适用范围（遵循 [[agent/practices]] 的外部资料摄取门禁）。
- 容易过期的参考页加 `review_after`。
- 不复制大段版权内容，只放摘要、链接、关键参数和本地适用结论。
