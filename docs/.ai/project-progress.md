---
title: Project Progress
type: project-progress
project: OK Moment
updated: 2026-12-15
description: >
  项目开发进度实时记录：阶段、分支、代码状态、最近进展。每次会话更新。
  AI 在本文件新增进展或修改当前状态后，必须同步更新 frontmatter 的 updated 字段为当日日期（YYYY-MM-DD）。
---

# Project Progress

> 记录当前任务状态、分支和最近进展。每次会话更新。
> 新进展插在「当前状态」之后、旧「最后更新」之前。

---

## 当前状态

- **当前分支**：codex/environment-adjustments-20261110
- **阶段** V1 已完成 DEC-032（2026-12-13）。沿用反重力 DEC-029 至 DEC-031，增加仅主取景器可见的同位复拍、本卷胶片试印和实况丝绢／光轨。
- **代码** 新增 FilmProof、SlowShutter、FilmProofSheet、FramingReference。共 61 个 App 源文件与 16 个测试文件。原始文件、拍摄栈与配方快照继续保持不变。
- **工具链**：Xcode 工程、Python 3 工程生成器、macOS 共享核心测试脚本

- **2026-12-15 · 圣诞限定水印与品牌 Logo 视觉提案（仅设计稿，未改 App 源码）**　参考哈苏圣诞限定水印，基于 OK Moment 暗房视觉语言（`#0B0B0C` / `#E8D4A2` / `#F6F4EE`）在同张还原人像底片上以纯 CoreGraphics 程序化渲染产出无边框直叠版、带边框博物馆棉纸典藏版及双版对比图，并同步生成 OK Moment 光学取景环品牌 Logo 供审美比选。App 源码、工程与测试未改，真机验收状态沿用 12 月 13 日记录。

- **2026-12-14 · 本机工具配置**　Magpie 本地网关回读 4 个聊天模型和 2 个路由组，未调用云端生成。OK Moment 源码与工程未改，真机验收状态沿用 12 月 13 日记录。

- **2026-12-13 10:19 PST · 补装 iPhone 18 Pro 真机**　恢复连接后，比对 App 源码及工程与 DEC-032 已验证构建一致。复用 Duo 的同一签名包，严格签名校验、安装和设备端回读通过。OK Moment 1.0（构建 1）包标识和安装路径一致。两台真机现均已安装。本次未改源码、未开相机，实拍与性能待验收。

- **2026-12-13 追加 · 从公开产品调研落地同位复拍、胶片试印与实况慢门（DEC-032、BUG-015）**
  - 复拍可选本卷或系统单张照片，参考仅在取景器内存叠加。试印可滑动比较当前成片和不同胶片，实况另可合成丝绢或光轨。按需另存 JPEG / HEIF，沿用现有导出保护，新增可选任务快照，老记录保持可读。
  - macOS 核心 **93/93**，iPhone 18 Pro 与 Duo 模拟器各 **134/134**，另以隔离 UI 测试核对合成车流、拖动与复拍。真机签名构建及严格校验通过，Duo 安装成功。18 Pro 真机本次离线未更新。详见[实屏、调研与验证记录](../validation/2026-12-13-film-proof.md)。拍摄、相册、实机性能与发热待验收。

### 上一阶段记录

- **阶段** V1 已完成 DEC-030 与 DEC-031（2026-12-13）：（1）新增全机型可选「AI 摆姿与抓拍引导」开关（默认关闭零开销，含 4 套人像轮廓、零相册权限「导样片」骨骼复刻、全身俯拍纠偏、18 Pro 离线语音引导、睁眼无挡脸停稳「自动拍」及 Duo 外屏镜像）；（2）按用户反馈将顶栏「…」由临时弹出菜单升级为全屏独立暗房「相机与取景设置」界面（`CameraSettingsScreen`）；88 核心 / 双模拟器各 126 项全过，已签名安装并自动拉起 iPhone 18 Pro 与 iPhone Duo。
- **代码** 保留 DEC-027/028/029 的 Duo 原生系统竖栏、共享纹理、零延迟顶栏、实况 V2 眼神+姿态动作定格优选、双域高光诊断与非破坏暗房相框，新增 `PoseDirectorGuide.swift`、`PoseDirectorOverlay.swift` 与 `CameraSettingsScreen.swift`；共 57 App 源码 / 16 测试文件。
- **2026-12-13 追加 · 顶栏「…」升级为全屏独立暗房相机与取景设置界面（DEC-031）**
  - **取消临时弹出菜单，改为全屏暗房设置界面**：按用户反馈移除 `CameraScreen.swift` 顶栏 `Menu` 浮动下拉选择，新增 `CameraSettingsScreen.swift` 并以 `.fullScreenCover` 全屏进入独立「相机与取景设置」页（进入时自动暂停取景流降功耗，点右上角暖金「完成」瞬时恢复）。
  - **四大分组卡片与子开关联动**：整合「智能拍摄与实况」（含 AI 摆姿总开关及其展开子项「后置自拍离线语音引导 / 神态停稳自动抓拍」、智能实况优选封面）、「取景器与构图辅助」（4:3/3:2/1:1/16:9 画幅直选、九宫格、水平仪、直方图与高光归因、自动调整建议）、「暗房面板与设备联动」（胶片同景预览持久化至 `@AppStorage`、Duo 外屏双显、半折腰平）与「拍摄助手与暗房样片」（Gemini 密钥状态与本卷张数快捷跳转）。
  - **验证与边界**：重生成工程（57 App 源码 / 16 测试文件）；macOS 核心 **88/88** 全过；iPhone 18 Pro 与 iPhone Duo 模拟器各 **126/126** 全过（`/tmp/okmoment-settings-{18pro,duo}-tests.log`）；双机型全屏设置页实屏截图复核通过（`docs/ui-mock/redesign-20261212/12-camera-settings-18pro.png`、`13-camera-settings-duo.png`）；真机 Debug 签名（`/tmp/okmoment-settings-device-build.log`）与 strict `codesign` 通过，已成功安装并自动拉起 **iPhone 18 Pro** 与 **iPhone Duo**。真机设置切换手感与实拍体验待用户验收。

- **2026-12-13 追加 · 全机型可选 AI 摆姿与抓拍引导开关（DEC-030）**
  - **显式双入口开关与零常驻开销**：顶栏胶囊新增双人摆姿快捷开关，「…」菜单同步提供「AI 摆姿与抓拍引导」Toggle（`@AppStorage("okmoment.poseDirectorEnabled")` 默认关闭）；`PoseDirectorMonitor` 挂在非发布容器 `CameraScreenRuntime` 下，保持根 `CameraScreen` 0Hz 静态无延迟，关闭时帧回调零耗时直接返回。
  - **模板 + 导样片 + 语音教练 + 自动拍 + Duo 外屏镜像**：新增 `PoseDirectorGuide.swift` 与 `PoseDirectorOverlay.swift`，内置「半身人像 / 街拍三分 / 松弛坐姿 / 全身显高」双色高对比虚线轮廓，支持 `PhotosPicker` 零权限导入参考图提取人体轮廓；6Hz 单飞 Vision 结合 `HorizonLevelMonitor` 重力俯角（全身俯拍 >11° 纠偏），提供被摄者左右视角的端侧离线普通话「语音」引导、自适应睁眼+无挡脸+动作停稳连续 2 拍触发「自动拍」（3.6s 冷却），并在 iPhone Duo 外屏同步渲染水平镜像的 `DuoOuterPoseDirectorOverlay`。
  - **验证与边界**：macOS 核心 **88/88** 全过（`/tmp/okmoment-pose-core.log`）；iPhone 18 Pro 与 iPhone Duo 模拟器各 **126/126** 全过（`/tmp/okmoment-pose-{18pro,duo}-tests.log`）；模拟器双机型截图复核双排胶囊单行无裁切（`docs/ui-mock/redesign-20261212/10-pose-director-18pro.png`、`11-pose-director-duo.png`）；真机 Debug 签名构建（`/tmp/okmoment-pose-device-build.log`）与 strict `codesign` 校验通过，已成功安装并自动拉起 **iPhone 18 Pro**（`00008160-0010790C34680036`）与 **iPhone Duo**（`00008160-000E2CD436C0000A`）。真机实拍人像对齐准度、语音外放音量、自动抓拍手感、帧率与发热待用户实测验收。

- **2026-12-13 追加 · 实况 V2 眼神+姿态动作定格算法、REA 双域高光归因与暗房冲印相框（DEC-029，BUG-014）**
  - **实况 V2 定格优选（修复 BUG-014）**：定位 V1 真机仍出现闭眼与怪动作的三大根因（`normalizedPoints` 拉伸 + 固定阈值漏检 Revision 3 闭眼、`+0.11` 12MP 偏置过强、缺骨骼姿态与帧间运动速度）。`LiveKeyFrameSelector.swift` 改用 `pointsInImage` 等比像素坐标与中央 60% 眼睑弦高，引入同条实况 88 分位个人睁眼基准相对眨眼判定；同批接入 `VNDetectHumanBodyPoseRequest` 检测手腕挡脸与姿态失衡；加密至 24 帧融合主体光流与关节速度，奖励局部速度谷值「动作定格点（Action Apex）」与双侧无眨眼平稳窗口正中。`LiveKeyFramePickerSheet.swift` 同步展示逐帧「眼神 / 神态 / 定格点」或告警胶囊及「重新优选」按钮。
  - **落地 Codex REA 剩余高价值能力**：（1）双域高光溢出归因（`HighlightClippingDiagnosis`），实时区分「现场过曝 · 减 EV」与「胶片致白 · 降高光」；（2）非破坏暗房冲印相框（`DarkroomFrameStyle`：`无框 / 留白相纸 / 暗房黑边`），保持画布分辨率不变、兼容胶片记忆及静态/实况 `.mov` 同步导出，`original.img` 与 `original.mov` 始终不可变。
  - **验证与边界**：macOS 核心 **87/87** 全过（`/tmp/okmoment-v2live-core.log`）；iPhone 18 Pro 与 iPhone Duo 模拟器各 **125/125** 全过（`/tmp/okmoment-v2live-{18pro,duo}-tests.log`）；模拟器调色相框面板实屏复核通过（`docs/ui-mock/redesign-20261212/09-v2-tuning-frames-18pro.png`）；真机 Debug 签名与 strict `codesign` 校验通过，已成功安装至 **iPhone 18 Pro** 与 **iPhone Duo**（两机当前锁屏未自动拉起）。真机实拍人像防闭眼与姿态定格效果待用户解锁验收。

- **2026-12-12 追加 · 智能实况优选封面、消除顶栏延迟与暗房高级感升级（DEC-028，BUG-013）**
  - **智能实况优选封面**：新增 `LiveKeyFrameSelector.swift`（端侧 Vision 旋转无关 EAR 睁眼检测、嘴部自然度/微笑评分、`VNDetectFaceCaptureQualityRequest` 与人脸加权 Sobel 清晰度，保留 12MP 原帧滞回保护）与 `LiveKeyFramePickerSheet.swift`（35mm 胶片条手选封面 + 智能最佳帧星标 + 一键恢复 12MP 原快门帧）。`LivePhotoRenderer.swift` 与 `ImagePipeline.swift` 支持按 `live.v1.keyTime` 提取直立封面并同步重定时导出 `.mov` 的 `still-image-time` 元数据，同时打通 `CaptureModel` 拍摄后自动优选、`ThumbnailCache` 缩略图与 `CameraRollScreen` 预览/导出，严格保证 `original.img`、`original.mov`、`capturedStack` 与 `recipeSnapshot` 不可变。
  - **零延迟顶栏与顶栏重组（BUG-013）**：隔离 20Hz `HorizonLevelMonitor`（加 `0.003 rad` 死区）与 `ViewfinderServices` 至独立叶子视图，根 `CameraScreen` 与顶栏零高频重绘；`CameraController.setLiveEnabled` 乐观即时反馈并在权限已决时跳过 async；全机型将 Live Photo 开关置于顶栏与闪光灯、倒计时、Gemini 同排，九宫格构图线与「智能实况优选封面」开关移入「…」菜单。
  - **暗房高级感升级**：顶栏收拢为阳极氧化高光胶囊，升级 12pt 光学倒角取景框、拉丝金属光学快门（严格保持 DEC-016 居中与 BUG-007 中心命中）、精修直方图、微克制 `LIVE` 取景徽标与 35mm 乳剂条胶片卡；完整保留 DEC-027 的 Duo 原生系统竖栏与横竖屏/半折布局。
  - **验证与边界**：macOS 核心 **84/84** 全过（`/tmp/okmoment-smartlive-core.log`）；iPhone 18 Pro 与 iPhone Duo 模拟器各 **122/122** 全过（`/tmp/okmoment-smartlive-{18pro,duo}-tests.log`，含 `PHLivePhoto` 重定时加载回归）；模拟器实屏截图复核通过（`docs/ui-mock/redesign-20261212/06-luxury-18pro.png`、`07-luxury-18pro-arcwheel.png`、`08-luxury-duo.png`）；真机 Debug 签名构建（`/tmp/okmoment-smartlive-device-build.log`）与 strict `codesign` 校验通过，**iPhone 18 Pro** 与 **iPhone Duo** 均已安装并拉起成功（`/tmp/okmoment-smartlive-duo-{install2,launch2}.json`）。真机实拍防闭眼命中率、系统相册实况播放过渡、顶栏瞬时手感、帧率与发热待用户实测验收。

- **2026-12-12 追加 · V1 双屏、调色与实况（DEC-027，BUG-011、BUG-012）**
  - 根据用户提供的系统边栏示例移除右侧自绘栏，改用系统竖栏。展开横屏保留左侧工作台，竖屏按需从底部调色，半折按物理中线分区。37% 强度左侧点亮，双击仍恢复默认值。
  - 新增双显共享调色帧、物理换镜短过渡、热状态与帧率降级、黑柔／金柔／光晕／感光颗粒、按胶片记忆、直方图与高光警告、33³ LUT。实况原片与静态原图一起入卷，双资源调色与配对导出。待处理任务中断恢复，已进入系统写入的任务须人工核对。
  - 核心 82/82。iOS 27.2 的 Duo、18 Pro 模拟器各 120/120，均 0 失败、0 跳过。Device Hub 检查横竖屏、半折及三个系统栏入口。真机 Debug 签名通过，已安装两台，未验证真实拍摄、收音、相册回放、方向、发热与帧率。
  - [验证与截图](../validation/2026-12-12-duo-live.md) · [交接](../handoff/handoff-2026-12-12-colorfulcam.md)

**本次实现前的阶段记录**

- **阶段**：已完成路线 C 全部能力并修复弧形变焦轮盘与松手回弹 1× 问题（BUG-010）——iPhone 18 Pro 物理三摄 4× 长焦与苹果同款半圆弧形变焦轮盘、iPhone Duo 原生 `CameraCaptureAccessory` 外屏实时预览与展开态暗房分屏工作台、可选 Gemini 拍前构图教练与 AI 胶片调色师（Keychain 存 Key）；72 核心 / 108 模拟器测试全过，双机（18 Pro 与 Duo）已重新签名安装待解锁真机复验。
- **代码**：原生多镜采集（0.5×/1×/35mm/50mm/2×/4× + 半圆弧形变焦轮盘）、Duo 折叠双屏/分屏暗房、实时配方、非破坏本卷精修与多选删除、可选 Gemini AI 调色师已实现；详见 README.md
- **2026-12-12 追加 · ColorfulCam 1.9.54 实现评估（DEC-026）**
  - 按 Antigravity 中的 Duo 取景与变焦讨论核对了用户提供的 IPA，区分 ColorfulCam 的展开态和苹果相机的弧形轮盘。已用 REA 7.1.0 与 Xcode 工具交叉核对采集、换镜、双屏、预览降级、调色和待处理照片任务，见[实现评估与证据](../validation/2026-12-12-colorfulcam-1.9.54.md)。
  - 36 个通用色表文件均为 33³。Mac 隔离实验用自生成恒等表确认项目原解析器拒绝 33³。仅在临时副本扩展尺寸后，32³、33³、64³ 各测 4,096 色块，最大绝对分量误差均低于 0.005，5 组异常输入均被拒绝。
  - 本轮只新增研究记录。未改 App 源码或资源，未运行目标 App，未重跑整套回归或进行手机实测。BUG-010 的松手倍率和换镜停顿仍需分别验收。
- **2026-12-12 追加：苹果同款半圆弧形变焦轮盘重做与松手回弹 1× 修复（BUG-010）**
  - 按用户真机反馈与截图，定位并修复拖动焦段后松手自动退回 1× 的根因（原 SwiftUI `Button` + `.simultaneousGesture` 抬手触发 `selectZoom(wide)` 与 `VStack` 布局漂移）。
  - `ZoomDialControl.swift` 重构为固定 `156pt` 非卸载 `ZStack` 单一 `.highPriorityGesture(DragGesture(minimumDistance: 6))` + 纯 `Text` 轻点胶囊；重绘半圆弧形 `CurvedArcZoomWheel`（100pt/octave 贴指对数旋转、细刻度 + `0.5/1/2/4/8` 与 `MM` 同心弧旋转、12 点暖金倒三角指针、底部 `MM · 物理镜头` 胶囊、弧外穿透点击与光学切换磁吸防抖）；`CameraScreen.swift` 在轮盘展开时自动隐藏底部自动建议条。
  - `CameraController.swift` 改用 `OSAllocatedUnfairLock` 真合并 `setContinuousDisplayZoom` 写入消除切镜排队卡顿，统一放宽交互变焦上限至 `max(wideRaw * 8, teleRaw * 2.5)` 并放宽预设高亮容差至 `0.02`。
  - **验证与边界**：macOS 核心 72/72 全过；iPhone 18 Pro Simulator 108/108 全过（新增 `ZoomDialMath` 弧形旋转/格式化/自定义归属/主刻度回归，`/tmp/okmoment-arcwheel-ios-final.log`）；模拟器 `--demo --demo-zoom-wheel` 实屏检查并修正文字重叠与提示条遮挡（`docs/ui-mock/redesign-20261212/05-arc-zoom-wheel-18pro.png`）；真机签名构建（`/tmp/okmoment-arcwheel-device-build.log`）、strict `codesign` 校验通过，已成功安装至 **iPhone 18 Pro**（`00008160-0010790C34680036`）与 **iPhone Duo**（`00008160-000E2CD436C0000A`）（两机锁屏未自动拉起）。真机滑动变焦停留、4× 切镜手感、Duo 展开/外屏与长时性能仍待用户真机验收。
- **2026-12-12 路线 C 完整落地：Pro 4× 长焦与变焦轮盘、Duo 折叠双屏、Gemini AI 拍摄助手（DEC-025）**
  - **Pro 4× 长焦与对数变焦轮盘**：`CameraController.swift` 改优先选择 `.builtInTripleCamera` 并新增动态光学长焦选项（18 Pro 4×）；新增 `ZoomDialControl.swift`（轻点原生 ramp、左右拖动展开对数刻度轮盘，光学切换点磁吸防抖 + `sessionQueue` 合并写入 + 实时显示当前物理镜头超广/主摄/光学长焦）。
  - **iPhone Duo 双屏与展开工作台**：新增 `OuterDisplayPreview.swift`（iOS 27.1+ 原生 `CameraCaptureAccessory` 投屏实时镜像滤镜预览与倒计时，零改动 DEC-014 主方向路径）与 `DuoSplitStudio.swift`（展开宽度 ≥560pt 时自动启用左屏三模式暗房工作台「胶片与调色台 / 即拍即检台 / AI 副屏」+ 右侧拇指浮动条）。
  - **Gemini AI 助手**：新增 `GeminiKeychainStore.swift`（仅存本机 iOS Keychain，仓库/文档零密钥）、`GeminiFilmAdvisor.swift`（≤640px JPEG + 严格 JSON 裁剪解析 + `Intent -> EditStack` 映射）与 `GeminiAssistantSheet.swift`，打通取景页「拍前构图教练 / 一句话调色」与本卷大图页「AI 胶片调色师」（本卷严格保留 `recipeSnapshot` / `capturedStack` / `original.img` 不可变）。同步更新 `AGENTS.md` 与 `docs/.ai/agents-changelog.md`。
  - **验证与边界**：macOS 核心 72 项全过（`/tmp/okmoment-routeC-core-final.log`）；iPhone 18 Pro Simulator 108 项全过（`/tmp/okmoment-routeC-ios-tests.log`）；真机签名构建与 strict `codesign` 通过，已成功安装并拉起 **iPhone 18 Pro**（`00008160-0010790C34680036`），同步成功安装 **iPhone Duo**（`00008160-000E2CD436C0000A`，息屏未自动拉起）。真机 4× 长焦画质、轮盘切镜手感、Duo 展开分屏与外屏双显、Gemini 实拍延迟/审美、长时帧率/发热与 BUG-006 待用户真机验收。
- **2026-12-12 追加：本卷多选批量删除、独立胶片选择面板与双机实装（DEC-024）**
  - 按用户反馈新增本卷多选删除（`CaptureModel.deleteRecords(_:)` + `CameraRollScreen` 选择/全选/批量删除确认，自动跳过正在向系统相册导出的照片并同步清理 `ThumbnailCache` 与更新首页最新缩略图）。
  - 取消取景器下方横向拥挤的 8 格滤镜栏，改为快门右侧独立胶片胶囊入口（`• shortCode`），点击弹出无遮罩纯黑分组胶片面板（原图 / 我的 3 套个人配方 / 经典 4 款），内建按需「同景预览」开关，关闭面板即停后台 8 路缩略图渲染。
  - 通过模拟器实屏自检发现快门因右侧宽度略偏左，改为 `ZStack` 数学严格居中布局（满足 DEC-016 与 BUG-007），在 iPhone 18 Pro 与 iPhone Duo 模拟器复核截图通过（`docs/ui-mock/redesign-20261212/02-camera-18pro-clean.png`、`03-camera-duo-cover.png`）。
  - 验证：macOS 核心 71 项、iOS Simulator 105 项全过（新增多选批量删除单测，`/tmp/okmoment-v2-ios-tests.log`）；真机签名构建与 strict `codesign` 通过，已成功安装到 **iPhone 18 Pro**（`00008160-0010790C34680036`）与 **iPhone Duo**（`00008160-000E2CD436C0000A`）（新签 7 天 profile 覆盖双机）。两台真机安装后因息屏未自动拉起，请用户解锁直接点图标实测；实机帧率、手感、发热与 BUG-006 仍待真机验收。
  - 另查实 iOS 27.2 SDK 提供原生双屏拍摄 API `SwiftUI.CameraCaptureAccessory` / `UIKit.UISceneAccessory.cameraCapture(sceneConfiguration:)`，可作为下一轮 iPhone Duo 展开态暗房分屏 + 外屏实时预览的技术依据。
- **2026-12-12 相机能力补齐、去美颜、暗房 UI 重构与本卷打通（DEC-023）**
  - 按用户要求先挂载 Basic Memory MCP 至 `~/.gemini/config/mcp_config.json`（使用 `/Users/khyronlu/.local/bin/uvx basic-memory mcp`，实测 CLI 1.1.0 可读写 `ok-moment` 项目），并完整回读仓库与 Basic Memory 既有决策。
  - **去美颜与操控补齐**：移除首页与调色面板全部瘦脸/美颜入口，首次启动一次性清理旧美颜偏好，底层保留历史记录解码/重算兼容。新增 `CameraAspectRatio.swift`（4:3/3:2/1:1/16:9 画幅、闪光灯、倒计时）、`HorizonLevelMonitor.swift`（20Hz 水平仪）、`CameraHaptics.swift`（触觉反馈）；`CameraController.swift` 新增硬件闪光控制、长按 AE/AF 锁定与连续双指捏合变焦，完整保留 DEC-014 系统角 connection 方向路径。
  - **性能优化**：`ViewfinderServices.swift` 新增 `setThumbnailsEnabled(_:)`，默认收起 8 路同景缩略图为紧凑胶片条以降低常驻 GPU 负载，点击「同景」按需展开；新增 `ThumbnailCache.swift`（SHA-256 栈摘要内存+磁盘缓存）加速本卷网格加载。
  - **暗房 UI 与本卷打通**：重构 `ParameterSlider.swift`（`PrecisionRulerSlider` 刻度尺、暖琥珀金体系）、`ColorAdjustmentControls.swift`、`CameraScreen.swift`（去掉顶部厚黑条、底部双标签栏与重复 ✨，保留无遮罩调色面板与 `contentShape(Circle())` 快门）及 `CameraRollScreen.swift`（Contact Sheet 网格、长按对比原图、inline 非破坏调色与还原拍摄快照）。新增 `Tests/CameraUpgradesTests.swift`，更新 `scripts/test_core.sh` 并重生成工程（本机个人 Team 仅留工作区）。
  - **验证与边界**：macOS 核心 71 项全过（`/tmp/okmoment-redesign-core.log`）；iPhone 18 Pro iOS 27.2 Simulator 104 项全过（`/tmp/okmoment-redesign-ios-final-tests.log`）；模拟器 `--demo` 实屏检查并微调间距（`docs/ui-mock/redesign-20261212/01-camera.png`）；真机 Debug 签名构建（`/tmp/okmoment-redesign-device-final.log`）与 `ditto --norsrc --noextattr` 后 strict `codesign` 验证通过。已成功安装至有线连接的 iPhone 18 Pro（`00008160-0010790C34680036`，`/tmp/okmoment-redesign-18pro-install.json` outcome=success）；因 7 天 Personal Team 签名文件为当日新签（2026-12-13 至 2026-12-20），自动启动返回 `FBSOpenApplicationErrorDomain 3` 等待用户在手机「设置 → 通用 → VPN 与设备管理」重新信任开发者。iPhone Duo（`00008160-000E2CD436C0000A`）因锁屏未安装。真机实拍手感、闪光、水平仪、帧率、发热与 BUG-006 均待用户信任后实测。
- **2026-11-14 GitHub认证修复与最新版推送**
  - 用户明确要求解决GitHub访问并推送KhyronLu/ok-moment私有仓库，补充“git换成Khyronlu”。已验证Git原先从osxkeychain解析出OdilerCai，而CLI已授权KhyronLu存于系统钥匙串；两者不是同一套活动凭据。
  - 安装官方GitHub CLI2.104.0并按官方checksums核验；沿用既有KhyronLu钥匙串登录，无需重新设备授权。本项目.git/config限定GitHub helper/username为KhyronLu，后续提交使用该账号已验证ID生成的noreply邮箱；原其他项目osxkeychain不改，不重写历史作者。
  - REST身份/仓库权限实读：KhyronLu、private=true、push/admin=true；git fetch成功。远端main与本地HEAD关系0远端独有/22本地独有，可快进而无覆盖他人提交。个人Team仅工作区，未暂存；没有上传密钥或凭据文件。
  - 功能分支已推送成功；远端main从c7ed885快进到ef09f40（含全部22个滞留提交），最新App代码可由默认main获取。收尾文档随后同步两分支，最终SHA由远端复核记录；本轮没有修改App/重跑构建，68/97为既有验证记录。
  - 全新克隆默认main到/tmp独立目录成功，SHA与本地ef09f40一致，git fsck --full通过，7张LUT按manifest的SHA256全部匹配，8个入口齐全且无个人Team。多Mac指南见docs/development/multiple-macs.md；认证经验与新交接已保存，旧not found记录保留为历史。
- **2026-11-14 多台Mac开发流程说明（未迁移）**
  - 用户询问如何在不同MacBook继续同一App；说明采用同一私有Git仓库、每机独立checkout与Xcode环境，换机前commit/push、开工前pull；并行开发用不同分支。当前功能分支为codex/environment-adjustments-20261110，不能只clone过期main当最新代码。
  - 本次只读复核：Xcode27.2(27B52)，工作区仅个人Team配置；Git ls-remote仍返回Repository not found，因此最新本地代码不能说已同步到GitHub或另一台Mac。需先核实仓库与访问权限，再推送该分支。
  - 签名建议每机Xcode登录同开发账号或同Team成员，保持同Bundle ID并使用自动签名；私钥不进Git。源码/配方/仓库交接可同步，手机沙盒照片、聊天与Basic Memory存储并非git clone内容。Basic Memory另行连同一存储或迁移必要笔记。
  - 本轮是操作说明和只读验证，未修改App、未配置新电脑、未重跑构建/测试；68/97及手机验收仍为此前记录。建议尚不构成已完成多机迁移。
- **2026-11-10 VSCO 智能配方推荐评估**
  - 回读 Basic Memory 的原包四款、环境测量与个人三配方记录，核对当前分支代码。取景已能在同一张 96px 小图试算七款真实风格，按显示域缺陷比较。源画面没有明显缺陷时，配方比较会提前退出。
  - 核对 VSCO 工程团队原文与 iOS 复盘。建议用用户选过的实拍样片验证审美排序，先离线盲选，再决定是否放进取景。参见决策日志的待确认评估。
  - 本轮完成资料和代码核对。68 核心／97 模拟器来自既有个人配方日志。本轮未执行新测试、采集新真机数据或验证审美命中率。
- **最后更新**：2026-11-10 三套个人配方上机、强度面板遮罩修复
  - 用户反馈“没看到新的个人配方”后，从评估转为实际接入，并要求普通竖屏iPhone。独立版本前缀colorstyle_20261110_recipes_trial1_，新增完整LUT→明暗→清晰度→细节→整体强度；原图+我的3款+旧4款，原列表仅增加横滑。旧5条配置/旧LUT/旧shader逐字节或逐字段核验不变，未重置默认/偏好。
  - 新CI处理器fullROI、任务内last-use复用纹理，不跨帧共享；preview/full显式系数，显示最长边1280，完整导出不偷缩图，超过14MP明示错误保留原图与参数。Duo实际original读到4032×3024。8缩略图初始6fps；候选改96px完整处理、健康预算≤600ms，保持确认后才切换。
  - 68核心/97模拟器通过；三款×preview/full黄金图max1、0强度max0、半强度max1、crop/nonzero max0、并发max1。Mac12MP个人配方full→JPEG峰值physical footprint约607MiB；JPEG解码+全13项约1.15GiB，1.328s；不是手机峰值。日志/tmp/okmoment-personal-{core,ios,golden,12mp-smoke,12mp-combined-smoke}.log。
  - 同一已核验签名包在18Pro与Duo安装/启动成功，profile包含两台。用户确认三个条目能看到；18Pro沙盒新增我的富士NC记录、capturedStack强度1且当前stack相同。对三款实景美感不作代验结论。166窗18Pro采样均28.95fps、最低14.6、6窗<24；Duo仅1启动窗。均不宣称所有配方/长时/发热通过。
  - 用户反馈打开强度面板画面灰；模拟器复现系统sheet遮罩。仅改CameraScreen的presentationBackgroundInteraction(.enabled(upThrough:.large))及纯黑面板，图像管线/参数不动。900×450可见取景区域对关闭面板：修复前平均分量差105.93/max122，修复后均0。模拟器/签名构建与strict codesign通过，修复包两机安装并无诊断参数启动；用户回复“现在清楚了，打开面板不变灰”，BUG-008关闭。
  - GitHub只读验证仍Repository not found，未推送；个人Team只保留工作区。新实现本地提交、Basic Memory与交接同步见本轮收尾。
- **最后更新**：2026-11-10 环境测量与整组应用/撤销
  - 用户明确保留已验收系统角connection方案，并要求配方建议结合真实滤镜；已删除固定场景映射。192px/1.5Hz测明暗/色度/边缘，源与渲染同方向交集保护滤镜刻意风格；建议稳定后仅提示，普通应用只改13项，可选配方单独确认。beauty不变、快门不等分析、一次撤销；本卷同算法明确触发，原图与两快照不变。
  - 62核心/91模拟器测试全过，日志/tmp/okmoment-autoadjust-full-core.log、/tmp/okmoment-auto-ios.log；新测试覆盖停止/改栈/关页迟到结果、事务保存失败、待导出保护、原键缺失还原。初次roll整record比较失败源于既有ISO8601只存秒，fixture改为回读磁盘基线后保留全部严格断言，未改存储行为。
  - 模拟器真实操作通过取景应用/撤销、快门留页、本卷分析/应用/撤销，实屏docs/ui-mock/auto-adjust-20261110。Duo签名build/strict codesign、安装启动成功；用户对提示/应用撤销/方向/拍摄问题回复“ok了”。未共享手机屏幕。
  - Duo iPhone19,4/iOS27.2(24B91020)采样105窗：主预览平均27.89、最低11.7、8窗<24，末30窗最低24.9；分析均1.41Hz、平均310ms。辅助目标15fps/1.5Hz，未降级。新配方候选健康耗时门槛可能未达，不能声称本轮已观察到候选提示；长时发热/黑屏与所有条件未验收。
  - 收到MyRecipes包：92文件SHA全过，旧4 LUT逐字节相同；三新款含空间处理，不能直接换算为13项或只套LUT。用户指出手机看不到新项后明确推进实际接入；独立版本保留旧4、原图和历史快照，详见docs/colorstyle/my-recipes-20261110.md。
- **最后更新**：2026-11-10 原图入口完成并上机，快门真机通过
  - 用户追加原图入口、询问RAW/sRGB；已说明当前系统已显影视频/JPEG→编码sRGB LUT/参数→成片，沙盒原图不是RAW。JSON前置original_srgb_v1，原四款与bc52650逐项全等；默认与清空偏好仍回理光负片，保存原图选择则可恢复该选择。
  - 新原图路径跳过配方阶段，沿用独立crop/beauty/tweaks；保留ICC及视频颜色附件，统一转sRGB；旧neutral/历史快照解码基线不变。原图面板隐藏无效强度控件，保留手动调色；未加新源码或bundle资源，工程无需重生成。
  - 54核心/70模拟器全过（/tmp/okmoment-original-core.log、/tmp/okmoment-original-ios.log）；原图像素中性、P3→sRGB JPEG/HEIF/review、旧解码兼容和五缩略图回归实际执行。签名build/strict codesign、安装、无诊断参数正常启动成功（/tmp/okmoment-original-device.log、-install.json、-launch.json）。模拟器08–09实屏检查原图/四款及面板，原图实景观感未获用户反馈。
  - 用户对快门版明确确认“中心点击正常，照片已保存”，BUG-007关闭。13项已由用户确认实时生效；未回答黑屏是否再次发生，BUG-006仍开放。旧四款555窗报告不充当新增原图后的性能验证。
  - Basic Memory的ok-moment已写typed decision：codex/decisions/2026-11-10-original-four-recommendation-boundary；最终验证追加进度笔记。源包RAW边界已复制到docs/colorstyle作为依据。
- **最后更新**：2026-11-10 调色真机生效、修复快门中心漏点
  - 用户确认恢复的调色入口“生效”，同时报告快门无响应，未对黑屏是否复发作结论。
  - 模拟器坐标复现：按钮中心无响应，白色环缘可存片；plain按钮的两个Circle.stroke没有填充中心命中区。加contentShape(Circle())，新版同坐标中心立即存片。未改采集、方向、存储与参数。
  - 模拟器/签名真机构建及strict codesign通过，最新修复版已安装启动18Pro（/tmp/okmoment-shutter-*）；手机指尖中心触摸待用户。52/68是本轮此前完整回归，单行修复另用构建+实际坐标验证。
- **最后更新**：2026-11-10 恢复原四款、居中快门、调色入口与验收澄清
  - 用户核对源包后确认只使用富士NC/CC、理光负片/正片。恢复原ID/LUT/默认浮点值，保留旧资源供历史快照重算；快门严格居中。此前五项近似映射停止使用。
  - 用户指出参数减少：恢复快门左侧胶囊内强度、色温/颗粒/褪色和13项调色，直接沿用已有FrameStore setter；瘦脸折叠且仅存值。原图、capturedStack、recipeSnapshot和本卷查看/导出/删除范围不变。
  - 推荐按固定类别映射四款；明确人像优先NC，不按光向/色温在人像滤镜间比较；文案从“人像光线”改为“人像场景”。亮度/饱和度只用于部分类别门槛，接受前不会切换。
  - 对RGB/RAW解释追加纠正：通用RGB参数可以恢复；源包RAW_MIGRATION明确NC残差/高光保护、理光逐图tone和动态菜单不在手机LUT内，不能把两种缺失都称为UI问题。未新增RAW。
  - 52核心/68模拟器测试通过（/tmp/okmoment-four-core.log、/tmp/okmoment-four-ios.log）；最新控件布局和标签追加后模拟器/签名真机构建、strict codesign成功，已安装启动到18Pro（/tmp/okmoment-controls-{sim,device,install,console}.*）。模拟器实屏05–07已检查，不把AX控件出现当作真机拖动验证。
  - 18Pro/iOS27.2(24B119)此前用户确认“方向和操作都正常”，随后只取景黑且系统相机同黑。停止App测试及手机屏幕共享后用户确认系统相机恢复；两动作同时发生，根因未确定。新增会话启动/停止/中断/错误同步、保留可重试状态，无错误重启循环，不改方向。
  - 不共享手机屏幕下555窗口约9分23秒采样：平均28.15fps，35窗口低于24；末60窗26.1–30.0fps，但辅助预算主要降为3fps/暂停识别，不能声称全负载性能通过。详见docs/validation/2026-11-10-18pro-four.md。发热和黑屏复验待用户，BUG-006保留开放。
  - GitHub本轮访问仍Repository not found，未推送；本机个人签名工程保留且不纳入提交。Basic Memory使用ok-moment同步必要事实，不存聊天/凭证。
- **最后更新**：2026-11-08 取景实时强度确认、折叠内屏方向问题重新打开
  - 用户确认持续拖动强度时“能连续变化，效果正常”；这是取景实时交互的实际反馈，不扩展为fps/发热或所有回看功能通过。
  - 随后明确手机展开使用内屏时，竖持仍倒，四方向仅一个横屏正常。原方向验收不覆盖展开场景；已确认代码仍固定90°且没有实际显示层方向观察。
  - 已补：视频connection固定0°且不镜像；MTKView进入window后绑定RotationCoordinator并观察preview/capture各自角度，layout/重挂载时刷新。FrameStore等待有效preview角；CI先旋转再裁切/滤镜，保留已有Metal行序。快门冻结两个角，photo EXIF用capture角，角差为90°/270°时capture stack的cropAspect取倒数；原模型/目录/已拍记录不改。
  - macOS核心31项、iOS Simulator35项全过，包含非方图四色角4方向Metal/CG对照和比例转换；最终签名构建与严格签名校验成功，已安装到同一手机。日志 `/tmp/okmoment-fold-rotation-core.log`、`/tmp/okmoment-fold-rotation-ios.log`、`/tmp/okmoment-fold-rotation-device.log`、`/tmp/okmoment-fold-rotation-install.json`。
  - 自动诊断启动被系统拒绝（设备Locked），见 `/tmp/okmoment-fold-rotation-console.log`。已请用户解锁打开并测试内屏4方向；本轮尚未观察到新版本真实预览或角度日志，不能称已实机修好。没有绕过锁屏。
- **最后更新**：2026-11-08 ColorStyle 四款与实时调节接入、安装成功
  - 用户提供 ColorStyleKit ZIP 并要求实时流也可调强度。经全部来源 SHA 校验，新增版本化 65³ 富士 NC / CC、理光负片 / 正片，原三款、原图与参数快照不变。默认强度 1，额外数值和 beauty 默认 0。
  - 新风格使用独立 Metal compute 四面体核，经 CIImageProcessorKernel 接入；只读 Float32 LUT buffer 缓存，CI 管理各帧纹理与 command buffer，输入输出 RGBAf。保留新输入 profile/相机附件做真实 sRGB 转换；旧配方和已验证的显示方向边界保持原路径。
  - 取景新增四项参数选择+一条实时滑杆，setter 当场同步 FrameStore，快门记录当前 stack。回看移除取消式 65ms debounce，改单任务持续渲染最新值，删除/flush 继续排空在途任务。
  - 最终 macOS 29项、iOS Simulator 33项全部通过；四款 96×64 黄金 PNG 误差均0；生产 Metal核10276个独立Float黄金点最大误差约6.86e-7。包含编码域半强度、P3、缺失/损坏LUT、非零裁剪、持续拖动、删除/flush回归。Float核验算与CI完整8bit图像验算分开，不声称iOS浮点图像导入逐值相同。
  - 真机签名构建、严格 codesign 校验、安装及空参数启动成功。日志 `/tmp/okmoment-colorstyle-final-core.log`、`/tmp/okmoment-colorstyle-ios-tests.log`、`/tmp/okmoment-colorstyle-final-device.log`、`/tmp/okmoment-colorstyle-install.json`、`/tmp/okmoment-colorstyle-launch.json`。
  - 新增源码/资源后已重新生成工程，提交通用工程引用；本机 Xcode 个人 Team、Bundle ID、原 scheme 参数通过备份合并保留，不提交个人签名。来源 LUT 约17.6MB，加入测试夹具与说明。
  - Mac 锁屏阻止 CUA 检查新版布局；未绕过锁屏。已向用户询问手机上持续拖动的实际反馈；不把自动测试或启动成功当作真机 fps/发热/新滤镜审美验收。
- **最后更新**：2026-11-08 Metal 显示边界修复已上机，方向实测通过
  - 用户确认 CG 对照版方向正常，同一视频帧已将问题缩小到 Metal 显示路径。保持后摄采集 90°、照片 EXIF/导出和存储不变。
  - `ImagePipeline.imageFittedForPreview` 只做归零、居中和 aspect-fill；新增 `renderPreview`，显式 `CIRenderDestination.isFlipped = true`。移除原有图像 Y 翻转，生产和两项纹理回归共用同一 render 方法；编码失败释放在途槽位。
  - macOS 核心 21 项、iOS Simulator 23 项全部通过；签名真机构建、严格签名检查、安装与启动成功。证据 `/tmp/okmoment-explicit-preview-core.log`、`/tmp/okmoment-explicit-preview-ios-tests.log`、`/tmp/okmoment-explicit-preview-device.log`、`/tmp/okmoment-explicit-preview-launch.json`。
  - 启动 arguments 已核实为空，手机恢复正常 Metal 管线，不再运行 CG 对照分支。用户随后回复“取景、回看和成片方向都正常”，确认恢复 Metal 后的方向链路通过。此证据来自用户真机反馈；fps、发热及剩余清单仍未验收。
- **最后更新**：2026-11-08 新 UI 与删除已接入并无线安装
  - 用户在看过示意后要求先接入 App，已实现全屏取景、胶囊配方、大快门、最近照片/偏好入口、四滑杆回看、折叠美颜，以及有取消选项的删除确认。轻点缩略图回看最近，长按进入全部照片。
  - 删除仅移除指定 App 内 UUID 原图及参数目录；等待旧编辑任务链结束，终止已删编辑器并刷新列表/缩略图，不碰系统相册、其他记录或偏好。模型和目录格式不变。
  - macOS 核心 20 项通过（`/tmp/okmoment-ui-integration-core.log`）；iOS 27.2 Simulator XCTest 22 项通过（`/tmp/okmoment-ui-ios-tests.log`），含 rapid edit → delete / flush 回归；最终模拟器与签名真机构建成功。
  - Simulator 手动检查了取景页、偏好展开/返回、演示拍摄、拒绝相册后回看保留、删除提示及取消。未删除手机上的用户照片。
  - `devicectl` 确认手机经 localNetwork 配对连接；最终版已安装并成功启动，证据 `/tmp/okmoment-ui-install.json`、`/tmp/okmoment-ui-launch.json`。临时日志可能被清理。
  - 用户仍反馈真实预览反向，并明确“竖着拿，取景是 180 度旋转”。本次 UI 提交未改 Camera/Pipeline，方向问题继续独立修复，未声称真机方向或 fps 达标。
  - UI 提交 `096dfcd` 后加临时 Debug 方向诊断：真机推荐竖屏角度为 90°，视频/照片连接未镜像。手机当前运行 `--compare-cg-preview`，把同一视频帧经 CGImage 显示以定位采集与 Metal 边界；等待用户反馈是否转正。这不是正式方向修复。
  - 新增真实 BGRA CVPixelBuffer 四角非对称回归（红/绿/蓝/黄），覆盖 Metal 纹理读回与 CGImage 对照。最新 macOS 21 项、iOS Simulator 23 项全部通过，日志 `/tmp/okmoment-four-corner-core.log`、`/tmp/okmoment-direction-ios-tests.log`。仍不替代真实相机及 drawable 显示验收。
- **最后更新**：2026-11-08 交付静态取景/回看/偏好示意与删除确认
  - 用户反馈已可真机拍摄，但取景倒置、成片正确，且回看缺少删除按钮。按后续明确的“先出示意、方向 bug 另任务”要求，本轮交付静态设计，不改业务代码。
  - `docs/ui-mock/` 包含独立 SwiftUI 渲染脚本、四张 1170×2532 PNG、总览、离线 HTML 图册和逐页说明；插画为固定占位，不访问相机或记录。README 已加索引和带文字/四色角标的真机方向清单。
  - 删除入口位于回看左上角，确认文案说明删除 App 内原图及参数、保留系统相册副本；仅设计，尚未实现存储删除操作。数据模型和存储目录未变。
  - 独立示意脚本编译、渲染成功并逐图检查；`bash scripts/test_core.sh` 18 项通过，日志 `/tmp/okmoment-ui-mock-core-tests.log`。本轮未重新构建/安装 App，未做两张真机方向对比或 fps 验收。
  - pipeline 子 agent 只读排查：视频/照片连接 90°、实时 Y 翻转与 EXIF 解码为待分段验证边界；无证据确认根因，不盲改旋转角度。详见本日 handoff。
  - 既有个人签名 `project.pbxproj` 修改保留，不纳入静态示意提交。
  - 本地静态稿提交 `94daf0f`；推送返回 Repository not found，GitHub 尚未同步。旧临时 gh 已丢失，恢复下载受 403/404 阻碍；未变更凭证。详见本日 handoff。
- **最后更新**：2026-11-07 真机签名、安装与启动成功
  - 使用 Xcode 27.2（27B52）和已有 Personal Team，完成 iOS 27.2 真机 Debug 签名构建；日志 `/tmp/okmoment-phone-build.log` 显示 BUILD SUCCEEDED。
  - 用户已开启开发者模式，并在手机信任自己的开发者签名；`devicectl` 安装及启动 `com.khyronlu.okmoment` 均返回 success，启动结果见 `/tmp/okmoment-phone-launch.json`。
  - Documents 工作区构建产物附有 FinderInfo 等扩展属性。用 `ditto --norsrc --noextattr` 制作 `/tmp/okmoment-device-install/OKMoment.app` 后，严格 codesign 验证通过，再安装该副本；不将此现象直接归因为此前的未信任启动拒绝。
  - Xcode 已选择连接的手机作为运行目标。用户的本地 Team 配置保留在 project.pbxproj，尚未提交。
  - Device Hub 当前显示设备模型，未获得可判断相机权限弹窗或取景页的画面。以上只证明签名、安装与启动请求成功；相机权限恢复、真实预览、拍摄、帧率、方向、回改和重启持久化仍待逐项实测。
- **最后更新**：2026-11-07 完成最终集成与验证
  - 六步功能全部实现；偏好以独立 recipe / beauty JSON 持久化，回改保护原图和拍摄快照。详见 README.md。
  - 共享核心测试 18 项全部通过，包含真实 Metal GPU 方向、像素还原、配方校验与持久化验证。对应脚本 `bash scripts/test_core.sh`。
  - 最终 generic iOS Release 无签名构建成功（`/tmp/okmoment-final-device.log`）；generic iOS Simulator Debug `build-for-testing` 成功（`/tmp/okmoment-final-tests.log`）。临时日志仅供本机核查，可能被系统清理。
  - 已修复 Metal drawable 上下方向；回看/设置/后台暂停 MTKView，过期渲染任务会取消；快门繁忙期间禁用其他 sheet 入口。
  - `xcrun devicectl list devices` 返回无设备，Simulator runtime 为空。未执行 iOS UI 与真机权限/帧率验收，不把构建结果当作设备验收。
  - `origin` 已核实为用户指定的 `KhyronLu/ok-moment` 私有仓库；提交与远端内容以 Git 历史为准。
- **最后更新**：2026-11-07 完成 V0 基础实现，保留真机验收边界
  - 主 agent 已验证核心测试全通过、iOS Simulator Debug 和 generic iPhone Release 无签名构建通过；正在构建 simulator XCTest 测试产物，尚未运行 iOS 测试。当前环境缺少可运行的 iOS 模拟器 Runtime。
- **下一步**：方向本次已确认；其余README性能、发热、持久化与后台恢复清单按实际证据继续，不重复已通过的方向诊断。
- **本阶段禁止**：Agent UI、云端、账号、社区、重度美颜、Android、RAW、Live Photo

### ColorStyle 提交与同步状态（2026-11-08）

实现提交 `2c60e32` 已保存在本地。安装/启动 JSON 均为 success，launch arguments为空。再次推送 `origin HEAD` 返回 `Repository not found`，GitHub尚未同步；不更改凭证，不将本地提交描述为已推送。工作区仅保留个人签名工程差异。Basic Memory项目 `ok-moment` 已记录接入决策与验证。

## 2026-11-08 追加：后摄倍率上机，方向未关闭

用户反馈上一方向版只有竖屏正确，不能把31/35自动化通过写成四方向修好。随后明确追加1×、2×、广角入口，覆盖原V0不做多镜切换的这一项限制。

CameraController选择后置虚拟双广角/三摄，按系统显示乘数与硬件界限建立选项；缺少虚拟设备或不可解析倍率时回退wide。倍率写入与快门互斥在sessionQueue；拍摄互斥保持到didFinishCapture。CameraScreen加入胶囊按钮与失败提示，捕获期间禁用。FilteredCameraPreview仅增加Debug renderAngle/rawextent/有效界面方向/layer变换日志，旋转算法保持5b9e3db；LiveAdjustmentTests增加倍率映射和非法/越界回归。没有新增源码、资源或改变模型/原始记录。

验证：核心31项、iOS Simulator37项全通过，签名build、严格codesign、install通过；日志前缀 `/tmp/okmoment-zoom-`。真机日志确认DualWide、display multiplier=0.5，默认1×raw2，0.5×raw1/2×raw4选项；收到0.5×→1×实际切换。仅证明配置与采集倍率赋值，尚不代表三档成片构图/稳定性/性能通过。

手机初次Locked，随后诊断启动成功。初始内屏bounds466×678、原始帧1864×1398、interface=portrait、preview/capture/render均90°、MTK自身transform恒等；未取得四方向完整日志/反馈。当前以 `--orientation-diagnostics` 运行，仍为真实Metal预览，不是CG对照。GitHub此前Repository not found未解除，个人签名pbxproj保留，不纳入提交。

## 2026-11-08 追加：方向兼容候选与35/50mm已上机

用户已转完四方向。旧日志确认preview90→0后不恢复，capture180/270/0继续更新、renderer准确传0。TN3192/论坛850056与当前portrait+UIRequiresFullScreen离散窗口模式相符；不是Metal翻转根因确认。现在iOS27+该模式按实际windowScene方向向系统查询静态sensor角；旧iOS和照片gravity不改。新日志 `/tmp/okmoment-window-angle-console.log` 读到preview90/horizonPreview0/capture0，真实界面变化时preview也更新。41项模拟器测试通过，签名build/校验/install/启动成功（日志同前缀），已询问用户再次四方向确认，未获验收。

用户追加1×→35mm→50mm→1×循环及0.5去“广角”字样已实现/上机；物理主摄nominal26mm，raw2/2.6923/3.8462，2×仍raw4；旧系统缺nominal不伪造焦距。13项ZIP已安全检查SHA并开始完整Metal移植，尚未接入该安装包。pipeline负责参数/GPU，storage负责golden测试，basic_memory负责回看/共享控件，我负责取景/工程/验证，避免文件冲突。

## 2026-11-08 最新追加：Portrait阶段1已安装，等待用户方向确认

用户明确停止四方向、iOS版本和Duo内外屏特例。默认只运行NativeCameraPreview，session启动与window挂载完成后才创建coordinator；直接设置previewLayer.connection原始preview角，不镜像。Stage1不添加VideoDataOutput，滤镜/快门暂禁用，旧照片回看保留。Info仅Portrait且删除UIRequiresFullScreen；未启用横屏布局。旧动态CI路径仍在未启用分支，用户确认阶段1后才做阶段2彻底删除并固定connection90。

13项Metal移植、共享UI/模型与原生zoom ramp已完成。核心38项、iOS模拟器52项通过（/tmp/okmoment-paji13-final-core.log、/tmp/okmoment-portrait-native-ios.log）；最新Stage1隔离/标题变更另经签名构建、严格codesign、安装成功（/tmp/okmoment-portrait-stage1-device.log、install.json）。自动启动被Locked拒绝（同前缀console.log），已请用户解锁手动打开确认竖持文字正常。没有把安装或自动测试描述为真机验收。

13项跨GPU精度限制与三方审计见docs/color13/README.md。焦距循环已获用户确认，ramp手感、13项实时性能、大图导出尚待手机验证。个人签名工程保留本地，通用工程精确暂存；GitHub之前Repository not found，未宣称远端同步。

## 2026-11-08 最新追加：阶段2滤镜已恢复并启动

用户反馈“恢复滤镜，方向应该是正常了”，据此继续阶段2。默认Metal、实时强度/13项调色和快门已恢复，video/photo connection固定90°不镜像。删除CameraController动态coordinator/KVO、MTK layer回调、FrameStore角度、CI预览旋转、captureAngles及角差裁切；原图/快照/目录、zoom ramp和界面布局不变。系统原生对照仅Debug显式--native-preview可启用。

验证：37核心/51模拟器全过，新JPEG EXIF一次解码、导出/再导出/回看方向回归通过，竖向四色buffer Metal/CG仍通过。签名构建、严格codesign、安装及诊断启动成功，日志前缀/tmp/okmoment-portrait-stage2-（core.log、ios.log、device.log、install.json、console.log）。实机native=false，video/photo angle90 mirrorfalse，视频1398×1864；已请用户检查当前屏竖持文字、切滤镜/拖强度、两张照片回看及相册。未收到阶段2画面验收，未测fps/发热，BUG-005保持开放。个人签名pbxproj不提交，GitHub访问此前失败未恢复。

### 阶段2后续反馈：滤镜版方向仍错，转CG对照（2026-11-08）

本地阶段2提交9ae1511。用户随即反馈“方向又不正常了，刚才是正常的”，因此阶段2真机验收失败，37/51测试不能证明实显正确。未改90°或isFlipped，使用同一安装包的--compare-cg-preview绕过Metal，仅对同一视频buffer和滤镜结果经CG显示；已启动并询问当前屏竖持方向。日志/tmp/okmoment-portrait-stage2-cg-console.log，两路仍90/不镜像，原生对照未开启。等待反馈后只查重复旋转和输出行序，不新增coordinator或版本特例。

### 后续：CG也倒，恢复系统对照读竖持角度（2026-11-08）

用户反馈同帧CG也倒、竖持不正常，仅横持正常，故不能只归因Metal。代码无残留CI预览旋转，未猜角度或改flip。已用--orientation-diagnostics --native-preview启动同一build，暂恢复系统预览（滤镜/快门诊断性停用）；最新日志只记录横向尺寸951×669时90°，随后会话暂停。正在等待用户当前屏竖持、前台系统预览的反馈和对应日志。此时尚未证明固定90错误或获得新根因。

### 原生竖持确认与方案约束待调整（2026-11-08）

用户已确认当前原生预览竖持正常。新日志在669×951布局使用0/180，在951×669使用90/270，说明不能把固定90作为所有当前屏竖持状态的正确值。已提出只在connection使用系统实际角度、CI/Metal不旋转、无Duo/iOS特例的方案。此方案与用户先前固定90/禁coordinator冲突，已明确说明并请求调整约束，待回复；尚未改实现或恢复滤镜。手机继续--native-preview。

## 2026-11-08 最新：用户授权系统角connection版，已安装

用户明确选择“按系统角度修复滤镜”，废止固定90/禁coordinator要求，仍只Portrait、后置、当前取景屏、CI/Metal零旋转。代码在session运行且MTK layer完整挂到window后获取系统preview角，仅写入采集connection；照片快门冻结同一已应用video角。FrameStore无角度、无CI.oriented、无设备/iOS特例，滤镜/13项/变焦和存储不改。

补充独立只读审查后增加：videoQueue清旧缓存并等当前revision首帧才ready；main检查revision/isRunning拒绝迟到ready；previewSourceID隔离旧view的解绑nil。后台重启清角请求并重新应用，未发现同步队列死锁或卡住路径。硬件在途帧实际方向仍不能用队列检查代替实测。

验证：37核心、51 iOS Simulator全过，EXIF一次解码回归扩展1/3/6/8（导出/再导出/回看）。最终签名build、strict codesign、install成功；自动launch再次被Locked拒绝。日志/tmp/okmoment-system-connection-{core.log,ios.log,device.log,install.json,console.log}。已请用户解锁打开，竖持切滤镜/拖强度并拍两张核对回看/相册；尚未收到这一版实际方向反馈，无fps/发热验收。个人签名pbxproj仍仅本地，远端此前访问失败未恢复。

## 2026-11-08 最新验收：滤镜版方向通过

用户对已安装提交70a8b7e明确回复“预览、回看、相册都正常”。本次系统角只写connection的滤镜方向修复获得真实用户确认，BUG-005按当前取景屏竖持范围关闭。保留系统角→connection、CI/Metal不旋转的实现，不再改角度策略。37核心/51模拟器为独立回归证据；fps、发热、全部内外屏组合与后台恢复没有额外验收证据。本轮仅更新文档和记忆，不改代码、不重新安装、不重复跑测试。

## 2026-11-10：普通竖屏首页与本地取景推荐

用户再次确认保留系统角→connection、CI/Metal不旋转，覆盖附件固定90旧段落；瘦脸仅存数值且标待开放。验收设备改为iPhone18Pro，参考JPG缺失时按文字布局。

已实现安全区顶栏、中央滤镜预览、Portra/CCD/GR/Chrome/Mono五格同景小图、独立快门/状态/灵感行、拍照/修图双底栏。缩略图128px目标15fps；独立256px Vision初始1.5Hz，规则优先级、稳定/dismiss、持久化开关与辅助负载降级。保留焦距循环并增加触点对焦/EV。快门先保存原图及栈后留首页，后台串行导出；临时本卷只读大图、JPEG/HEIF、确认删除，保留旧LUT与不可变拍摄快照。

并行归属：pipeline负责推荐/辅助队列与规则测试；storage负责本卷/Photos/格式/编码回归；basic_memory负责对焦几何/Camera接口与只读复核；主agent负责首页、CaptureModel、帧计数、资源、工程和验证。整合时修正新记录被旧加载覆盖/重复插入、在途自动导出与删除互斥、旧定时器清除新对焦手势，以及整个AVFoundation捕获完成后才释放快门UI。未改方向算法。

验证：50项macOS核心通过（`bash scripts/test_core.sh --build-system native`，/tmp/okmoment-home-core.log）；最终66项iPhone18Pro模拟器XCTest通过（/tmp/okmoment-home-ios-final.log）；模拟器和签名generic iOS构建、strict codesign通过（/tmp/okmoment-home-{sim,device}-build.log）。两格式EXIF1/3/6/8一次解码/重复导出、推荐稳定与关闭、触点/EV、beauty跨配方与重载、历史存储均有回归。不是相机采集或性能验收。

CUA检查模拟器五格、Mono灰阶、拍完不跳转、本卷新旧记录、大图及拒相册后本地保留/设置恢复。截图见docs/ui-mock/home-20261110。AX slider赋值未触发实际拖动，不计触摸验收；未伪造推荐展示或fps。

用户连接iPhone18Pro，实读iOS27.2(24B119)、wired。初次安装因开发者模式关闭被系统拒绝；用户开启后已读到Enabled，正在按该设备签名/安装。尚未声明新版真机验收或帧率通过。个人Team保留工作区，暂存生成器通用工程。Basic Memory已写本轮决策，最终安装/验证状态待补；GitHub此前Repository not found未解除。

### 本轮安装结果

实现已提交 `0406503`。用户完成Xcode账号登录，为新18Pro生成profile；clean build后strict codesign通过，安装成功。用户确认信任开发者，首次启动因Locked拒绝；解锁后诊断启动成功（/tmp/okmoment-home-18pro-launch.json与console.log），使用真实滤镜而非demo/native模式。CUA两次实读手机仍停在中文相机权限弹窗；已请用户允许并竖持切配方/拖强度/对焦EV/拍两张后反馈，尚未收到。没有视频帧或fps日志，不能声称本轮方向、成片、对焦、推荐质量或性能通过。

本机日志前缀/tmp/okmoment-home-18pro-；设备iPhone18Pro、iOS27.2(24B119)。GitHub本轮只读重试仍Repository not found，代码仅本地提交；工作区保留个人签名。只读独立复核三处并发修复及最终capture回调后未发现剩余问题，不等于真机验收。
