---
title: 相机分级调节与固定快门
updated: 2026-11-15
status: implemented
---

# 相机分级调节与固定快门

用户提供四张交互参考，要求暖黑底、米白细线、固定取景内的单滑杆调节，以及居中快门。用户随后框出分类栏，确认首页先显示「滤镜／调色／美颜」，点击后再进入具体选项。

用户追加 Liquid Glass 质感及底部镜头操作。分类栏与选择胶囊、取消完成、快门和两侧入口在 iOS 26+ 使用原生玻璃材质，放在 GlassEffectContainer 内。较旧系统使用系统 ultra-thin material。镜头倍率与切换前后摄固定在快门上方一排。

首页配方缩略图条改为三个一级入口。展开后分类栏固定在滑杆上方，具体滤镜、十三项调色和现有三项美颜分别横向选择。快门左侧最近照片直接进入本卷大图，右侧修图进入本卷网格。本卷提供返回拍照。取景与快门的位置保持固定，调节时也能拍照。

进入时记录配方、参数与撤销状态，预览实时更新。取消恢复进入前状态，完成后保存配方和独立美颜偏好。切后台或离开拍照会取消未完成的调节。首页关闭不可见的滤镜缩略图工作，辅助环境分析继续运行。

新增 `CameraAdjustmentBar.swift` 后重生成工程，签名标识仍为 `com.khyronlu.okmoment`，共享 scheme 使用正常启动参数。iOS 模拟器 20 项相关测试通过，其中两项覆盖草稿与偏好落盘。原缩略图测试误将 BGRA 原始存储字节与 RGBA 参考直接比较，现通过 Core Image 统一输出布局后比较，颜色回归通过。

临时 XCUITest 已验证三个调节分类、连续拖动、取消与完成、调节中拍照、最近照片和本卷返回。最终一级入口版复测及截图见 [界面记录](../ui-mock/camera-controls-20261115/README.md)。签名构建已安装并启动 Odile鹅 (2)，运行日志收到正常相机首帧。真机触摸、美颜近脸效果和导出观感仍按原有未验收事项记录。

本轮验证证据：

- `LiveAdjustmentTests` 15 项、`ViewfinderServicesTests` 5 项通过，日志 `/tmp/okmoment-ui-20261115-tests-final.log`。
- 最终 Liquid Glass 版的临时 `CameraLayoutUITests/testFixedPreviewAndInlineAdjustments` 通过（37.58 秒）；结果 `/tmp/okmoment-ui-glass-verification.xcresult`，截图已选入上述界面记录。临时 UI 测试工程位于 `/tmp/okmoment-ui-verification`，未新增正式测试 target。
- 最新真机签名构建成功，日志 `/tmp/okmoment-ui-glass-device-build.log`；安装后运行收到 `firstFrameReady`，取景区域 402×566，日志 `/tmp/okmoment-ui-glass-live.log`。这些证据不代表真机帧率和美颜效果验收。

代码继续提交到 `codex/face-model-assets-20261114`，原先延后的近脸与后摄透亮验收仍保留，主分支尚未合并。
