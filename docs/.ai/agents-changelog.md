---
title: AGENTS.md Changelog
type: agents-changelog
project: OK Moment
updated: 2026-12-12
description: >
  AGENTS.md 的变更记录，AGENTS.md 每改动一次就追加一行，不随日常开发更新。
  只追加，不删除或改写历史。AI 在本文件新增或修改任何条目后，必须同步更新 frontmatter 的 updated 字段为当日日期（YYYY-MM-DD）。
---

# AGENTS.md Changelog

> **AGENTS.md 每改动一次，必须在此追加一行**；无对应记录即视为静默丢失。
> 模式：半程合成
> 来源文件：无既有契约；依据源代码、用户要求与 README.md
> 格式：一行一条 `<旧值> → keep|update|drop|merge → <新值/去处/原因>`
> 全新初始化无旧约定可处置时，写一行 `<无旧约定> → 全新初始化 → 直建当前 AGENTS.md`

---

## 2026-11-07 初始化

- 无旧契约 → 半程合成 → 新建 AGENTS.md，状态 A；已有源码。
- iOS 原生、本地处理和 V0 范围 → keep → README.md 与 Permissions。
- 原图及拍摄快照不可变 → keep → Conventions。
- JSON 配方与 Beauty 独立存储 → keep → README.md。
- 用户要求跨 chat 记忆 → keep → 指定 Basic Memory 项目 ok-moment。
- 技能默认每阶段等待用户验证 → update → 遵循用户自主推进授权，继续完成工作，并区分测试与真机验收。

## 2026-12-12 V1 范围扩展（路线 C 授权）

- IMPORTANT: 保持 iOS 原生本地相机 V0 范围 → update → 用户明确授权路线 C（iPhone Duo 双屏适配 + Pro 长焦 + 可选 Gemini 拍摄助手/AI 调色师），同步更新为「保持 iOS 原生本地非破坏渲染核心，允许自备 Keychain API Key 的可选 Gemini 能力，仍不含账号/社区/云端成片」。严禁把 API Key 写入仓库、文档或记忆的红线保持不变。
