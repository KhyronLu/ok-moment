---
title: Decision Log
type: decision-log
project: OK Moment
updated: 2026-11-07
priority: higher-than-prd
description: >
  开发过程决策日志，优先级高于 PRD；冲突时以本文件最新条目为准并回写 PRD/ADR。
  只追加，不删除或改写历史。AI 在本文件新增或修改任何条目后，必须同步更新 frontmatter 的 updated 字段为当日日期（YYYY-MM-DD）。
---

# Decision Log

> 偏离 PRD 或做出重要技术选择时在此追加记录。只追加，不删除或改写历史。
> **优先级高于 PRD**：冲突时以本文件最新决策为准，并回写 PRD/ADR。
> 格式：`## DEC-NNN: 标题`，新条目置顶，NNN 三位递增。
> 字段：`- **日期**：` / `- **背景**：` / `- **决策**：` / `- **验证**：`

## DEC-002: 固定重算基线与有限实时渲染

- **日期**：2026-11-07
- **背景**：同一原图必须能恢复拍摄效果，回看与导出不能被隐藏预览或旧滑杆任务阻塞。
- **决策**：保存 capturedStack 与 recipeSnapshot，颗粒使用固定种子；新增 LUT 时使用版本化文件名保留旧资源。MTKView 限制 30 fps、1440 最长边、最多两帧 GPU 在途，离开取景时暂停；过期回看任务检查取消。
- **验证**：18 项核心测试通过，含相同参数像素级还原与 Metal 方向测试；最终 iPhone Release / Simulator 测试产物构建通过。实际 fps 仍待真机测量。

## DEC-001: 先交付本地非破坏垂直切片

- **日期**：2026-11-07
- **背景**：用户锁定原生 iOS V0，要求先跑通拍摄、预览和参数回改，不扩展社区、云端或 Agent UI。
- **决策**：共用 Core Image 调色链；先使用 JSON 数值近似三种风格，正式 LUT 保持占位。保留完整采集图像、拍摄参数快照和配方数值快照；本地保存先于相册导出。详细数据路径与行为见 README.md。
- **验证**：代码中 CaptureStore 只更新当前 stack；主 agent 已验证共享核心测试通过。真机画面、权限与性能验收仍待完成。
