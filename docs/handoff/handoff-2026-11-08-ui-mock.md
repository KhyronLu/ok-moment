---
title: 静态 UI 示意与真机方向待修复交接
type: handoff
project: OK Moment
updated: 2026-11-08
---

用户已反馈 V0 可真机拍摄，但预览倒、导出正；当前 UI 不合格且缺少删除。后续明确要求先出至少三张静态界面，方向 bug 另任务。本轮已交付 `docs/ui-mock/`：四张竖屏 PNG（取景、回看、偏好、删除确认）、总览、离线 index.html、独立 SwiftUI render.swift 与说明。没有改动 App 业务源码、存储结构或个人签名配置。

## 后续顺序

1. 先解决方向。重点读 `CameraController.swift` 的连接设置、`FilteredCameraPreview.swift` 的像素输入与 drawable render、`ImagePipeline.swift` 的 imageForMetalDrawable 和 decoded。
2. 真实目标包含 UP/LEFT 文字和不同颜色的四角标记，不能只用左右对称的两行色块。比较视频 buffer 经 CGImage、MTK 实显、JPEG EXIF 解码。先确认手机安装代码版本，再选最小修复边界。
3. 真机拍两张，检查取景、参数重烘焙回看、系统相册成片。用户要求方向通过后再接入新 UI。后置固定竖屏，前置镜像仅明确约定，不新增前置功能。
4. 接入新 UI，并补删除：回看左上垃圾桶，确认后删除 App 内该条原图及参数，保留相册副本。先收束保存/导出任务再删除；删除失败不关页面，成功刷新列表与最近缩略图，最后一张为空态。不得改 EditStack 或存储目录结构。

## 验证与限制

示意用固定静物插画占位，已编译导出并检查排版；`bash scripts/test_core.sh` 18 项通过。未修改或安装 App，未完成本轮真机方向/帧率验收。旧 macOS Metal 纹理测试只证明合成图的内存行序，不能证明 iOS 实际显示方向。

原有 `OKMoment.xcodeproj/project.pbxproj` 是 Xcode 个人签名改动，保留为本地修改。提交静态示意时不要带入它。README 新增索引和真机方向专项；项目过程文档与 Basic Memory 项目 ok-moment 同步必要结论，不保存完整聊天或秘密。

## Git 同步状态

静态稿本地提交 `94daf0f`，分支 `codex/ui-mock-20261108`。推送 `origin` 返回 Repository not found，未同步 GitHub。旧临时 gh 可执行文件已不存在；尝试恢复官方 CLI 时 GitHub API 返回 403、已知版本下载返回 404。未变更 Git 凭证，也未证明远端仓库被删除；后续核对 khyronlu 的私有仓库访问再推送。
