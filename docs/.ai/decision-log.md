---
title: Decision Log
type: decision-log
project: OK Moment
updated: 2026-12-14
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

> 2026-12-14 会话范围说明：Magpie 配置仅用于本机工具，保留 Codex 原有设置。HappyWan 仅核对接入条件。未新增 iOS 产品决策，DEC-032 仍为最新项目决策。

## DEC-032：同位复拍、胶片试印与实况慢门

- **日期**：2026-12-13
- **背景**：用户希望承接反重力最新实现，研究主流摄影产品并加入有用的新能力。现有实时同景缩略图已能预览胶片，摆姿已支持骨骼样片，实况已支持优选封面。本轮补足全画面复拍、拍后换胶片比较和多帧合成。[公开依据与模拟器验证](../validation/2026-12-13-film-proof.md)。
- **决策**：
  1. 主取景器仅按需叠加一次解码的静态参考。来源为本卷任意记录或系统单张选图器，按当前取景框居中铺满，不复制相纸边框，不跟随快门替换。图像仅驻内存，不写入 FrameStore、外屏、智能分析或导出。
  2. 在本卷新增全屏试印台。首格锁定历史配方，其余候选使用当前版本及默认强度。所有候选沿用本卷调整。独立静态导出复用串行队列与原有写入恢复语义，仅在 export.json 增加可选 proof，冻结候选配方、效果和参数。capture.json、实况封面、原件和偏好都不因试印而改动。
  3. 仅实况开放丝绢与光轨。原 MOV 解码后只应用一次轨道方向，局部小位移校正、裁共同区域后用线性光均值或逐通道最大值，最后走既有胶片与相框渲染。最多采样 96 帧，慢门预览和导出最长边分别限制在 1280 和 1920 像素。无效短片明确失败，避免把快门静照当慢门导出。
- **验证**：macOS 核心 93 项，iPhone 18 Pro 与 Duo 模拟器各 134 项全过。Duo 展开横屏复测左右拖动、切胶片与复拍，串行化合成后该流程未报运行时警告。签名与真机范围见验证记录。

## DEC-031：顶栏「…」升级为全屏暗房相机与取景设置界面（取消临时弹出菜单）

- **日期**：2026-12-13
- **背景**：用户实机体验后指出右上角「…」内的多项开关点进去应当是一个独立的设置界面，而不应以系统临时弹出菜单（点击一项即收起、无真实拨杆开关与分组说明）的形式呈现。
- **决策**：
  1. **全屏独立暗房设置页（`CameraSettingsScreen.swift`）**：将 `CameraScreen.swift` 顶栏右侧「…」由 SwiftUI `Menu` 改为零延迟触感 `Button`（`TactileControlButtonStyle`），通过 `.fullScreenCover(isPresented: $showingSettings)` 进入独立全屏「相机与取景设置（`OK · DARKROOM SETTINGS`）」界面；进入设置页时自动暂停取景采集与后台计算（省电降热），点击右上角暖金「完成」瞬时恢复取景。
  2. **四大分组卡片与持久化拨杆开关**：采用曜石黑底色、阳极氧化微高光卡片与暖香槟金拨杆（`Toggle`），支持同页连续开关多项功能不跳出：（1）**智能拍摄与实况**（AI 摆姿与抓拍引导，开启后平滑展开「后置自拍离线语音引导」与「神态停稳自动抓拍」两个子开关；智能实况优选封面）；（2）**取景器与构图辅助**（4:3 / 3:2 / 1:1 / 16:9 画幅胶囊切换、九宫格构图线、电子水平仪、实时直方图与高光归因、环境自动调整建议）；（3）**暗房面板与设备联动**（胶片面板同景实时预览持久化至 `@AppStorage("okmoment.showFilmThumbnails")`、Duo 折叠外屏实时镜像双显、半折自动进入腰平取景）；（4）**拍摄助手与暗房样片**（Gemini 密钥状态与快捷入口、本卷暗房样片夹张数与入口）。
- **验证**：重新生成 Xcode 工程（57 App 源码 / 16 测试文件）；macOS 核心 **88/88** 全过；iPhone 18 Pro 与 iPhone Duo 模拟器各 **126/126** 全过；模拟器全屏设置页截图 `12-camera-settings-18pro.png` 与 `13-camera-settings-duo.png` 复核通过（完整兼容 Duo 右侧原生系统竖栏）；真机 Debug 签名与 strict `codesign` 通过，已成功安装并自动拉起 **iPhone 18 Pro** 与 **iPhone Duo**。真机触控切换手感待用户实测确认。

## DEC-030：全机型可选 AI 摆姿与抓拍引导（样片复刻轮廓、离线语音引导、神态停稳自动抓拍与 Duo 外屏镜像）

- **日期**：2026-12-13
- **背景**：用户询问 iPhone 18 Pro 能否同样支持摆姿引导，并明确授权「做个开关」，要求在保持默认极简无干扰、关闭时零功耗的前提下，让普通单屏旗舰（18 Pro）与折叠双屏（Duo）共享一套端侧 AI 摆姿引导能力。
- **决策**：
  1. **显式双入口开关与零常驻开销**：`@AppStorage("okmoment.poseDirectorEnabled")` 默认关闭；在顶栏阳极氧化胶囊提供快捷双人轮廓按钮，并在「…」菜单提供「AI 摆姿与抓拍引导」开关。`PoseDirectorMonitor` 置于无 `@Published` 的 `CameraScreenRuntime` 容器内（继承 BUG-013 根视图零高频重绘架构）；关闭时 `submitVideoFrame` 原子锁立即返回，零额外 CPU/GPU/电量消耗。
  2. **内置四大人像模板 + 零权限端侧样片姿态复刻**：`PoseDirectorGuide.swift` 与 `PoseDirectorOverlay.swift` 内置「半身人像 / 街拍三分 / 松弛坐姿 / 全身显高」极简双色光学虚线轮廓，并支持通过系统 `PhotosPicker`（无需申请完整相册读取权限）导入任意参考样片，在端侧用 `VNDetectFaceRectanglesRequest` + `VNDetectHumanBodyPoseRequest` 提取头部与骨骼比例即时转化为取景引导线。
  3. **6Hz 低功耗端侧对齐 + 全身俯拍倾角纠偏 + 18 Pro 离线语音教练 + 神态停稳自动抓拍**：
     - 后台单飞 6Hz Vision 检测结合 `HorizonLevelMonitor.currentDownwardPitchDegrees`（无锁安全暴露重力俯角），在「全身显高」模式下若手机下压俯拍 > 11° 优先提示立正压低机位防显腿短。
     - **离线普通话语音教练（`语音`）**：使用端侧 `AVSpeechSynthesizer`（`zh-CN`，带冷却防抖），按被摄者左右视角播报（如「往你右手边移半步」「位置正好，看镜头」），解决 iPhone 18 Pro 后置三脚架自拍看不到屏幕的痛点。
     - **决定性瞬间自动抓拍（`自动拍`）**：结合会话内 85 分位自适应睁眼基准、手腕未挡脸与主体运动速度平息判定，连续 2 拍锁定且 3.6 秒防连拍冷却后自动触发快门。
  4. **iPhone Duo 外屏镜像联动**：`OuterDisplayPreview.swift` 在开启外屏双显与摆姿引导时叠加 `DuoOuterPoseDirectorOverlay`，自动水平镜像轮廓线与左右移步提示，对齐就绪时外屏点亮暖金边框。
- **验证**：macOS 核心 **88/88** 全过；iPhone 18 Pro 与 iPhone Duo 模拟器各 **126/126** 全过（新增姿态对齐、全身俯拍纠偏、被摄者视角语音防抖、闭眼/挡脸拦截与连续两拍停稳自动抓拍单测）；模拟器双机型截图 `10-pose-director-18pro.png` 与 `11-pose-director-duo.png` 复核双排胶囊单行居中零裁切；真机 Debug 签名与 strict `codesign` 通过，已成功安装并自动拉起 **iPhone 18 Pro** 与 **iPhone Duo**。真机实拍骨骼识别准度、外放语音清晰度、自动抓拍时机、帧率与发热待用户实测验收。

## DEC-029：实况照片 V2 眼神+姿态动作定格优选算法，以及 REA 双域高光诊断与非破坏暗房相框

- **日期**：2026-12-13
- **背景**：用户真机体验后反馈实况照片定格封面仍容易遇到「闭眼、动作奇怪」，要求深入研究并接入更优的实况定格选帧算法，同时盘点 Codex REA 逆向 ColorfulCam 1.9.54 报告中的未落地信息并补齐新功能。
- **决策**：
  1. **实况 V2 多目标定格选帧引擎（`LiveKeyFrameSelector.swift`）**：
     - **同图等比像素特征点 + 单片内自适应眼裂比标定**：改用 `pointsInImage(imageSize:)` 消除非方人脸框纵横拉伸，并采用中央 60% 眼睑弦高；以同一条 3 秒实况内的 88 分位睁眼度作为该被摄者个人基准（`< 75%` 个人基准即判定闭眼重罚 `-0.65` 并取消 12MP 加分），适配不同眼型与拍摄距离。
     - **人体骨骼姿态与手部挡脸检测（`VNDetectHumanBodyPoseRequest`）**：与人脸特征点同批次运行，识别手腕侵入面部防区（擦头发、摸鼻、挥手挡脸重罚 `-0.42`）、耸肩歪斜与肘部乱摆。
     - **24 帧稠密光流+关节速度谷值「动作定格点（Action Apex）」与平稳窗口中心优选**：计算主体区域加权帧间亮度速度 + 手腕/手肘/头部骨骼速度，重罚摆动过渡帧，奖励速度局部谷值（动作自然定格瞬间），并将快门帧一并纳入完整时间轴邻帧检查，优先选择左右邻帧均不眨眼、不乱动的平稳窗口正中；12MP 原帧仅在睁眼度 ≥88% 个人基准、无挡脸、无动作抖动且清晰时保留微弱 `+0.048` 决胜分。
     - **胶片条遥测可视化**：`LiveKeyFramePickerSheet.swift` 新增逐帧「眼神 / 神态 / 定格点·姿态稳」或「检测到闭眼 / 手部遮挡 / 动作摆动中」实时胶囊与右上角「重新优选」按钮。
  2. **补齐 Codex REA 未落地的两项核心体验**：
     - **双域高光溢出归因（REA §5）**：`AutoAdjustment.swift`、`ViewfinderServices.swift` 与 `CameraScreen.swift` 对比未套滤镜源环境与调色后成片的高光截断率，自动区分「现场过曝 · 减 EV」与「胶片致白 · 降高光」。
     - **非破坏暗房冲印相框（REA §3）**：在 `EditStack.swift`、`ImagePipeline.swift` 与 `ColorAdjustmentControls.swift` 新增 `frame.v1.style`（`无框 / 留白相纸 / 暗房黑边`，取值 `0 / 0.5 / 1.0` 兼容按胶片记忆），在画布尺寸不变的前提下内嵌档案棉纸白边或曜石黑边与内衬细线，取景、本卷、静态导出与实况 `.mov` 尺寸严格一致，`original.img` 与 `original.mov` 保持不可变。
- **验证**：macOS 核心 **87/87** 全过；iPhone 18 Pro 与 iPhone Duo 模拟器各 **125/125** 全过（新增自适应闭眼、手部挡脸、Action Apex 速度谷值、暗房相框与双域高光归因单测）；模拟器实屏 `09-v2-tuning-frames-18pro.png` 复核通过；真机签名与 strict `codesign` 通过，已安装至 iPhone 18 Pro 与 iPhone Duo（两机锁屏未自动拉起）。真机实拍防闭眼与姿态定格主观表现待用户解锁验收。

## DEC-028：智能实况优选封面、消除顶栏延迟、顶栏重组与暗房高级感升级

- **日期**：2026-12-12
- **背景**：在 DEC-027 实况与 Duo 双屏基础上，用户提出四项明确迭代：（1）实况照片展现封面需优于苹果默认（避开闭眼、奇怪表情或快门抖动）；（2）修复真机右上角按键按下延迟；（3）将实况开关放到顶栏与闪光灯/Gemini 同排，将九宫格收入「…」菜单；（4）整体 UI 进一步提升高级感。
- **决策**：
  1. **端侧智能实况优选封面（非破坏）**：新增 `LiveKeyFrameSelector.swift` 与 `LiveKeyFramePickerSheet.swift`，使用 Apple Vision（`VNDetectFaceLandmarksRequest` 旋转无关眼部纵横比 EAR 防闭眼/半眨眼、嘴部自然度与微笑评分、`VNDetectFaceCaptureQualityRequest`）叠加人脸区域加权 Sobel 清晰度评分；仅在原快门帧闭眼/表情失真/抖动时自动替换，原帧已睁眼清晰时保留完整 12MP `original.img`。所选时间戳以 `live.v1.keyTime` 存入 `EditStack.tweaks`，`original.img`、`original.mov`、`capturedStack` 与 `recipeSnapshot` 始终不可变。`LivePhotoRenderer.swift` 在存在 `live.v1.keyTime` 时提取对应直立帧直出配对 JPEG，并将导出 `.mov` 的 `com.apple.quicktime.still-image-time` 定时元数据重定时至该时间点，确保系统相册平滑过渡；本卷同步提供可拖选 35mm 胶片条「智能选封面」面板及一键恢复 12MP 原快门帧。
  2. **零延迟顶栏与布局重组**：`CameraScreen.swift` 将 20Hz `HorizonLevelMonitor`（并加 `0.003 rad` 静置死区）与 `ViewfinderServices` 隔离至无 `@Published` 的 `CameraScreenRuntime` 与独立叶子视图（`HorizonLevelOverlay`、`LiveHistogramOverlay`、`AdjustmentPromptOverlay`、`FilmSelectorSheetContent`），根视图与顶栏静态零高频重绘；`CameraController.setLiveEnabled` 改为即时乐观高亮 + 已授权跳过 async 查询；顶栏右侧收纳为阳极氧化暗房控制胶囊，全机型直出「实况 / 闪光灯 / 倒计时 / Gemini / …」，九宫格构图线与「智能实况优选封面」开关移入「…」菜单。
  3. **高级感视觉升级**：保留 DEC-027 Duo 系统竖栏/横竖屏/腰平、DEC-014 方向、DEC-016 严格居中快门、BUG-007 快门中心命中与 BUG-008 无遮罩面板；升级曜石黑与暖香槟金配色、顶部阳极氧化高光描边、12pt 光学倒角取景框、机械拉丝金属快门、精修直方图与 35mm 乳剂条胶片卡片。
- **验证**：macOS 核心 84/84 全过；iPhone 18 Pro 与 iPhone Duo 模拟器各 122/122 全过（新增闭眼/表情/模糊与 12MP 保留单测，及自定义封面提取、`still-image-time` 重定时与原生 `PHLivePhoto` 加载回归）；18 Pro/Duo 模拟器实屏截图 `06/07/08` 复核通过；真机 Debug 签名与 strict `codesign` 通过，已安装并拉起 iPhone 18 Pro，已安装 iPhone Duo（锁屏未自动拉起）。真机实拍人像优选命中率、按键手感、实况相册回放与帧率待用户实测验收。

## DEC-027：Duo 系统栏与方向、共享预览、胶片记忆和实况导出

- **日期** 2026-12-12
- **背景** 用户授权在反重力现有版本上实施 DEC-026 评估的优先项，随后明确追加 Live Photo，提供 Duo 系统竖栏参考并要求横竖屏分别布局、强度从左点亮。
- **界面** 竖栏由系统托管，移除自绘右栏。仅 Duo 开放横屏，普通 iPhone 保持竖屏。横向空间充足才常驻左侧调参，竖屏底部按需展开，半折单独布局。强度从零点填充，默认值只管重置。保留 DEC-014 的采集连接单一方向路径。
- **渲染** 启用外屏时共享已完成的调色纹理，换镜过渡与热降级只影响预览。新增胶片质感使用独立版本键，显式「记住」按配方与 LUT 版本保存参数。支持通用 33³ LUT。未移入第三方二进制、色表或视觉资产。
- **实况** 用户此次授权取代旧版排除 Live Photo 的范围。默认关闭，按需启用麦克风。原始 JPEG、配对 MOV、capturedStack 与 recipeSnapshot 不可改写。导出用同一个参数快照，保留音频与定时元数据，仍只申请相册添加权限。仅自动恢复 queued，writing 需核对，retry 手动重试。
- **验证** macOS 82 项、两款 iOS 模拟器各 120 项通过，已签名安装两台设备。真机方向、声画同步和持续性能独立验收。见 [验证记录](../validation/2026-12-12-duo-live.md)。

## DEC-026：ColorfulCam 实现评估与后续实验边界

- **日期** 2026-12-12
- **背景** 用户要求从 Antigravity 恢复相关功能，用 REA 核对 ColorfulCam 1.9.54 的界面和内部实现，评估 OK Moment 的适用方案。
- **处置** 本次仅做研究，保留 DEC-014 的方向路径、虚拟三摄与原图和拍摄快照不可变的约束。优先评估双显共用已调色画面，将倍率回弹和跨镜画面间断分开验收。分胶片偏好、待处理任务恢复、33³ 通用 LUT 支持属于候选建议，未改变产品范围或写入产品代码。
- **验证** [静态调用与 Mac 色表实验](../validation/2026-12-12-colorfulcam-1.9.54.md)记录版本、地址和数值。只用自生成恒等表做兼容实验，未导入对方资源。外屏刷新、4× 切换、发热、异常恢复均无本轮真机结论。

## DEC-010: 离散窗口预览角兼容与主摄名义焦距循环

- **日期**：2026-11-08
- **依据**：四方向日志中capture持续更新而preview长期0，render准确传0；TN3192说明iOS27+UIRequiresFullScreen离散resize，论坛850056提供相似现象但无Apple回复，不能宣称已证实OS根因。
- **决策**：仅iOS27+该兼容模式，使用真实windowScene界面方向查询系统静态sensor安装角，保留照片gravity角与旧系统coordinator。层绑定校验完整链到当前window；不硬编码90或改变Metal行序。
- **焦距**：用户明确主摄按钮循环1×/35mm/50mm，独立0.5/2保留且0.5不加文字。iOS26+physical wide nominal换算raw裁切倍率；虚拟设备nominal=0不可用，旧系统缺数据不伪造mm。保留requestedZoomID以区分50mm恰好等于2×时的语义选中。
- **验证**：41项iOS测试通过，签名build/codesign/install与diagnostic启动成功。目标机nominal26mm、35/50为raw2.6923/3.8462。新preview90而horizonPreview0，说明新路径生效；四方向和焦距实际画面等待用户。

## DEC-009: 按用户追加要求开放后摄倍率，不改变参数存储

- **日期**：2026-11-08
- **背景**：用户在方向问题仍未解决时追加1×、2×和广角入口，明确覆盖原先不做多镜切换的该项范围。
- **决策**：后置虚拟dualWide优先、其次triple、再wide，设备提供超广角才显示；iOS18+使用displayVideoZoomFactorMultiplier，iOS17依据constituent与switch-over因子换算主摄1×。2×仅称倍率。切换使用sessionQueue配置并与完整快门生命周期互斥；UI为滤镜上方紧凑胶囊。不新增前摄/变焦滑杆或持久化字段，照片保存当前采集原图。
- **验证**：核心31、iOS模拟器37项通过，签名构建/校验/安装及诊断启动成功；目标机实读0.5×/1×/2×，收到0.5×与1×切换。画面构图/切镜稳定性需用户验收，方向仍仅正竖屏获确认。
- **边界**：当前fallback覆盖虚拟设备不存在/倍率不可解析，未覆盖存在但session不可配置的罕见虚拟设备失败；目标手机虚拟设备已配置成功。倍率赋值完成不等于曝光/镜头过渡完全稳定，不凭空添加固定等待时间。

## DEC-008: 将固定采集方向改为真实预览层与照片各自的系统角度

- **日期**：2026-11-08
- **背景**：用户确认取景强度实时更新，但进一步报告折叠手机展开内屏后竖屏倒置。固定video/photo90°没有覆盖显示几何变化。
- **决策**：视频原始buffer固定0°且不镜像，避免每次角度变化重配采集管线；真实MTK layer进入window后创建系统RotationCoordinator，主队列保持KVO/layer生命周期。preview angle经FrameStore送CI，先旋转后裁切/风格，现有renderPreview行序不变。capture angle在快门冻结，由sessionQueue设置照片EXIF；preview/capture角差为奇数quarter-turn时反转照片cropAspect。V0只四方向，不新增地平线防抖或前摄。方向未就绪禁拍并暂停预览。
- **验证**：核心31/iOS Simulator35项通过；签名版已安装，但手机Locked拒绝自动启动，真实展开/合拢四方向验收待用户。原图、capturedStack、recipeSnapshot与存储结构不变。

## DEC-007: 取景直接更新参数，回看持续处理最新值

- **日期**：2026-11-08
- **背景**：用户要求拍摄前实时调整，实时视频流支持强度；回看原取消式 debounce 会等手指停下才出新图。
- **决策**：取景用四项紧凑选择与单滑杆，直接更新现有 EditStack 与 FrameStore；快门保存当前 stack。不增加美颜面板或存储字段。回看/演示改单一在途任务，显示最新完成帧并继续处理最新参数；保留删除/flush 的取消、等待与终态保护。同配方打开设置后保留本次调节。
- **验证**：iOS持续拖动期间至少产生两幅不同新图、同步frame参数、设置保留和原有删除/flush测试全部通过；已装机，真实手感/fps待用户反馈。

## DEC-006: 版本化接入 ColorStyle 普通照片 LUT

- **日期**：2026-11-08
- **背景**：用户提供含4款65³ LUT的试用包，要求接到现有 App 看效果。合同是显示编码sRGB、四面体插值，不是RAW或原厂相机重现。
- **决策**：保留原3配方，新4配方默认强度1且无额外色调叠加；以版本化文件名和manifest SHA保护历史recipeSnapshot。独立Metal Float32 buffer查表由CIImageProcessorKernel调度，CI输入输出指定RGBAf；不改全局CIContext以免改变旧照片。新风格保留输入profile/附件，统一转到sRGB后处理；取景、回看、导出共用。历史导出也强制校验，禁止缺LUT时悄悄导出原色。
- **验证**：macOS29/iOS Simulator33项通过。独立Metal核对10276个黄金RGB点误差约6.86e-7；完整8bit PNG对照每款误差0。P3、半强度、非零裁剪等有回归。当前保留浮点至混合，与原包GPU先RGBA8量化的P3/视频不承诺逐码值相同。新滤镜上机视觉和fps待实测。

## DEC-005: 把显示坐标转换集中到显式 Metal 输出目标

- **日期**：2026-11-08
- **背景**：用户确认同一视频 filtered CIImage 经 CGImage/UIImageView 显示方向正常，旧 Metal 实显倒置。原有纹理读回测试通过并不能覆盖真实 drawable 展示。
- **决策**：采集 90°与照片路径保持不变，移除图像手动 Y 翻转，在共享 `renderPreview` 内使用 `CIRenderDestination.isFlipped = true` 指定行序；生产与纹理回归走同一路径。后摄不镜像，未来前摄的横向镜像必须作为独立显示策略，不得复用 Y 行序转换。
- **验证**：21 项 macOS 核心与 23 项 iOS 模拟器测试通过，签名版本已安装并无参数启动；随后用户回复“取景、回看和成片方向都正常”，确认恢复 Metal 后方向通过；fps 等其他验收未完成。

## DEC-004: 按最新要求先接入 UI 与本地删除

- **日期**：2026-11-08
- **背景**：静态稿交付后，用户明确要求“先接入 app 看一下”，覆盖 DEC-003 先等方向真机通过再接 UI 的顺序。
- **决策**：先接入暗色取景、回看和折叠偏好，并实现本机记录删除；Camera/Pipeline 本次不动，方向问题保持未关闭。删除前取消并等待整个旧渲染/保存任务链，成功后终止该编辑器的后续读写；flush 同样等待旧任务链，避免旧参数回写。仅删除目标 UUID 目录，不改存储格式或 Photos 权限。
- **验证**：以本次 project-progress 的实际构建、测试与安装结果为准；UI 更新不代表方向、帧率或真机全部清单通过。

## DEC-003: 先交付静态 UI，明确删除范围

- **日期**：2026-11-08
- **背景**：用户同时提出方向修复、UI 重做，并进一步要求先出给 Odile 看的静态示意、方向 bug 另任务；补充回看缺少删除按钮。
- **决策**：先用独立 SwiftUI 脚本产出三张主页面与删除确认态，保持 App 业务和个人签名不动。回看垃圾桶拟删除该条 App 内原图及参数，系统相册副本保留；删除前明确不可恢复提示，实施时处理保存/导出并发和列表刷新。不改 EditStack 或存储目录结构。方向真机确认后再接入 UI。
- **验证**：四张 PNG 已渲染检查，核心测试 18 项通过；删除尚未实现，方向尚未修复验收，静态图不视为实际 UI 交付。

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

## DEC-011: Portrait两阶段验证取代旧方向策略

- **日期**：2026-11-08
- **背景**：用户确认焦距循环正常，但静态窗口角及旧原生对照仍有方向问题；最新要求只Portrait、后置、当前屏幕。本项覆盖DEC-008/010的方向策略。
- **决策**：阶段1默认NativeCameraPreview，不添加VideoDataOutput；等待session启动及layer到window完整挂载后创建RotationCoordinator，只将原始preview角写到previewLayer.connection，关闭镜像。移除UIRequiresFullScreen、effectiveGeometry及iOS27分支，不做横屏UI。实时滤镜和快门暂禁用，旧照片回看可用。
- **门槛**：用户确认竖持正确后才实施阶段2：视频/照片connection固定90，删除onPreviewRotation、FrameStore角度、orientedPreviewSource及角差裁切；CI/Metal只滤镜与aspect-fill，isFlipped仅定义行序，照片EXIF只解码一次。未通过阶段1只查session/layer，不猜角。
- **验证**：38核心/52模拟器测试通过；最新阶段1隔离与标题改动通过签名构建、严格codesign和安装。启动因Locked失败，尚未实际验收。

## DEC-012: 13项参考算法与连续变焦

- **日期**：2026-11-08
- **决策**：13项用Metal多pass接在现有recipe/beauty之后，以paji13命名空间保存，中性旁路。保留原图、capturedStack和recipeSnapshot。35/50mm等倍率用系统ramp连续过渡，目标约0.25秒，不声称Apple私有动画。
- **验证**：72组CPU系数1296项位型断言、30组GPU参考、实时参数/持久化/删除回归通过。跨GPU不是全等：29例最大差1码值，all13最大14；独立GLES重跑亦有差异，详见docs/color13。保留严格审计，不改golden。真机13项性能和ramp手感待验收。

## DEC-013: 根据用户反馈恢复滤镜，方向仅由connection处理

- **日期**：2026-11-08
- **触发**：用户在阶段1后说“恢复滤镜，方向应该是正常了”；据此执行已约定阶段2，不把这句话扩展为滤镜版完整验收。
- **决策**：默认Metal实时预览，video/photo connection均通过支持检查设置90°且关闭镜像。删除CameraController coordinator/KVO、MTK挂载回调、onPreviewRotation/FrameStore角度、orientedPreviewSource/normalizedRightAngle、captureAngles/角差cropAspect。保留isFlipped=true仅为CI/Metal行序，JPEG只用EXIF一次解码。Debug显式--native-preview仍可回系统对照，默认路径不依赖coordinator。
- **影响**：快门、实时强度及13项调色恢复；原图/capturedStack/recipeSnapshot及存储不变，倍率和UI布局不改。旧四方向helper测试改为EXIF JPEG一次解码/重复导出/回看检查，并保留竖向非对称四色buffer真实Metal验证。
- **证据**：37核心、51模拟器测试通过；签名构建/严格codesign/安装/启动成功。实机日志native=false、video/photo90、mirror=false，收到1398×1864直立buffer。实际取景/两张回看/相册及fps待用户，BUG-005暂不关闭。

## DEC-014: 用户授权以系统角驱动connection，废止固定90

- **日期**：2026-11-08
- **背景**：正常原生对照在669×951布局使用0/180，固定90的Metal和CG均竖持错误。用户明确选择“按系统角度修复滤镜”，覆盖DEC-011/013中固定90和滤镜路径禁coordinator的约束；只Portrait/后置/当前屏及禁止CI旋转仍有效。
- **决策**：FilteredCameraPreview仅在session运行、真实MTK layer完整挂到window后创建系统coordinator，将原始preview角交给CameraController；sessionQueue检查两路支持后旋转video connection，照片在快门冻结同一已应用角。FrameStore和图像渲染不接收角，CI不oriented，isFlipped仅行序，无设备/iOS分支。原生对照作为Debug开关保留。
- **生命周期**：角度尚未应用时禁拍/暂停显示，revision拒绝旧ready回调；stop/中断清空角度，重启重新应用。正在拍摄的photo connection不被后续preview角更新修改。快门按sessionQueue确认过的视频角设置EXIF，回看只解码一次。
- **验证**：EXIF回归扩展为1/3/6/8，覆盖导出/再导出/回看无二次旋转，37核心/51模拟器通过；签名build/codesign通过。实机安装/日志/画面验收见最新进度，不以测试代替实测。

### DEC-014 验收补充（2026-11-08）

用户对已安装70a8b7e回复“预览、回看、相册都正常”，确认系统角仅写connection的滤镜版方向通过。保持该方案，BUG-005按当前屏竖持范围关闭；不扩展为横屏或性能验收。

## DEC-015：普通竖屏首页、本地推荐与临时本卷

- **日期**：2026-11-10
- **用户确认**：保留 DEC-014 系统角仅写 connection，覆盖附件过期固定90要求；slimFace仅保存并明确待开放；验收设备为iPhone18Pro。参考JPG缺失，按获授权文字布局实现。
- **范围**：五固定配方同景缩略图、主预览/快门/双底栏；灵感占位，菜单只本卷/推荐开关。取景推荐是用户本轮新增的本地规则轻提示，覆盖原不做拍前推荐的限制；不扩展成Agent、云或推荐卡片页。临时本卷只查看、导出、删除，旧13项和编辑器算法保留但不在当前UI显示。
- **数据**：接受推荐只选recipe，不覆盖个人beauty或写额外栈信息。快门先落盘再后台导出，保存后不跳页；原图/capturedStack/recipeSnapshot不变，旧LUT保留。删除协调自动导出，禁止删完后迟到导出。
- **性能**：主预览GPU完成按唯一相机帧计数，重复绘制同帧不冒充实时fps。128px五图初始15fps，256px识别初始1.5Hz，独立低优先级且单任务在途。低fps时降辅助预算，记录折中，不静默移除主预览滤镜或beauty。
- **依据/验证**：Vision标识实读supportedIdentifiers核验；对焦先写point再模式，EV用硬件补偿。50核心/66模拟器回归通过；实机安装、场景质量、性能以项目进度和用户反馈为准。

## DEC-016：恢复用户原四款、快门居中

- **日期**：2026-11-10
- **纠正**：用户指出自己的配方被替换、快门不在中间。此前把新稿五个名字映射到已有LUT和参数近似未核对用户真实意图；核验原ZIP仅有四款后，用户明确“那就先这四款”。覆盖DEC-015的五项与左侧快门布局。
- **决策**：只显示富士NC、富士CC、理光负片、理光正片，恢复2026-11-08原ID/LUT/浮点参数，不重新命名或补占位。快门在屏幕正中，状态胶囊左、Inspiration右；beauty独立保存和待开放标注不变。旧Mono等资源保留，仅为已拍历史记录重算。
- **推荐**：仅在可用四款中手动推荐；人像NC、鲜明正片、街景负片、明确日常CC。没有真实黑白配方的场景保持安静，不映射虚构Mono。
- **黑屏边界**：用户明确按钮仍在只有取景黑，且苹果原生相机也黑。结束OKMoment进程并停止DeviceHub屏幕共享后原生恢复；两动作一起做，不能断定哪一个触发。下一轮不启用手机屏幕共享；修复会话意外停止的UI状态/错误保留、记录中断日志，不改方向或盲目重启循环。

## DEC-017：恢复既有取景调节，明确场景推荐与RAW边界

- **日期**：2026-11-10
- **触发**：用户指出四款可调参数减少，并询问是否由RGB/RAW差异造成；继续追问人像按光线推荐的实际实现。
- **决策**：恢复既有实时强度、warmth/grain/fade及全部paji13控件到快门左胶囊，分“风格/13项调色”。沿用已有setter及数据格式，不新增RAW、动态菜单或新修图页；保留瘦脸待开放。
- **准确性**：早先将参数缺失全归为UI不够准确。源包RAW_MIGRATION说明RAW NC残差/高光保护、理光逐照片tone等没有烘入手机显示域LUT；恢复RGB控件不代表完成RAW算法迁移。来源副本保存在docs/colorstyle/RAW_MIGRATION.txt。
- **推荐范围**：现状为人像NC、鲜明正片、街景负片、明确日常CC的固定规则；明确人像优先，不比较逆光/侧光/室内暖光下四款表现。将“人像光线”改为“人像场景”；用户问题不是授权实现新的光线分析模型。
- **验证**：52核心/68模拟器回归通过；最新控件/标签构建及严格签名通过，模拟器面板已检查并安装18Pro。实时手指拖动、黑屏复验及推荐质量不能由构建推断。

## DEC-018：原图作为无滤镜入口，保持SDR采集范围

- **日期**：2026-11-10
- **用户要求**：滤镜之外增加原图；另询问拍照是否RAW。回答当前为系统已显影视频/JPEG、非线性sRGB显示域调色，原图是未套App滤镜JPEG而非传感器RAW。
- **决策**：列表前置“原图”original_srgb_v1，nil LUT和全零配方参数，后四款原值不改。选原图不显示无意义的滤镜强度滑杆；已有个人beauty和手动tweaks独立生效，不清偏好，界面说明无滤镜可继续调色。与其他配方一样，切换会重置该次手动tweaks并保留个人beauty。
- **色彩合同**：新原图入口沿用新显示域配方的ICC/视频附件色彩转换，不误将P3标为sRGB；旧neutral/历史配方的解码基线保持不变。未新增RAW或改变原图、快照、存储格式；推荐仍只建议四款滤镜，不强制切换。
- **验证**：最终测试与上机状态见进度；不将此前四缩略图性能采样记成新五项通过。

## DEC-019：测量环境、确认后整组调整，保持已选风格

- **日期**：2026-11-10
- **用户确认**：继续DEC-014系统角只写connection；配方建议结合现有原包滤镜，禁止恢复占位五款。
- **决策**：源环境与当前成片分别缩小测统计，保守纠正只取双方同方向缺陷交集；不把滤镜刻意暖调、反差当环境偏差。稳定至少1秒才提示，接受前不写栈、不阻塞快门；13项沿用paji13命名空间，一笔delta/一次undo，不改beauty。原始环境指纹抑制忽略后的重复提示。
- **配方**：健康预算下实际渲染同图四LUT比较缺陷代价，源环境本身无明显不足时不因滤镜风格推荐替换；明显领先才出现可选入口，普通应用不切换，明确“配方一起应用”才切并使用候选自己的delta。本卷保持recipeSnapshot，只提供13项建议。
- **边界**：颜色/模糊是显示域保守推测，不是测光仪、真实白点或语义人脸识别；肤色比例仅压低细节调整。关闭、后台、改参数均拒绝迟到结果；照片写成功才发布新状态，自动导出在途禁改。
- **验证**：62核心/91模拟器通过，Duo用户回复ok；实际105窗仍8窗低于24，具体统计见进度与validation，不声明全程性能通过。

## 2026-11-10 VSCO 式配方推荐评估（待确认）

VSCO 的「For This Photo」在编辑单张照片时做端侧分类，由影像团队按类别用样片筛出配方。OK Moment 当前按同帧真实效果的曝光、亮暗截断和色偏等缺陷选择纠偏候选。当前门槛会跳过曝光和色彩均衡的源画面，即使用户仍可能想试另一种风格。 [VSCO 工程团队原文](https://medium.com/tensorflow/suggesting-presets-for-images-building-for-this-photo-at-vsco-9b94041c4ba4)

建议先用一批本人实拍的照片对照原图和七款真实效果，盲选喜欢的配方或保留原图，并按拍摄场景留样。候选可由相似样片的选择给出，实际小图结果用于排除明显新增的高光截断等问题。风格建议独立于十三项纠偏，取景端若接入则只在稳定且性能充足时给一到两款，由用户确认。静态样片能先验证审美排序，取景侧还须单独测延迟、帧率和发热。该方案处于评估阶段。

## DEC-020：个人三套采用独立完整渲染版本，保持旧照片

- **日期**：2026-11-10
- **触发**：用户提供MyRecipes-iPhone-20261110，评估后明确期待手机能看到，追加普通竖屏iPhone也上机。
- **决策**：新三款单独ID/LUT/manifest，保留旧四默认风格和原图；不覆盖旧recipeSnapshot引用。颜色表已含菜单值，不映射成paji13或先套旧LUT再叠。明暗/清晰度/细节完整执行，再整体强度混合，beauty及13项仍独立。绑定版本化文件名冻结空间算法；后续改算法须新前缀。
- **取舍**：preview显式1280显示预算/full完整导出，源包两种细节系数保留；任务内纹理回收降低峰值，超过14MP透明失败保留本地数据，不偷偷降导出分辨率。缩略图初始6fps优先主预览。保留既有系统角connection。
- **验证**：68/97测试通过、六空间goldenmax1；两机安装，用户确认可见。性能和内存边界见validation，Mac结果不当手机验收。

## DEC-021：调色面板不得改变取景的显示明暗

- **日期**：2026-11-10
- **决策**：参数sheet使用系统背景交互API取消所有已有detent的背景遮罩，面板本身为纯黑，不模糊透出照片；不改配方数值、图像颜色或方向。保留当前布局与实时调节入口。
- **验证**：修复前后模拟器同图同强度，可见区域关闭/打开面板像素对比修复后max0；两机修复版安装正常启动，用户明确确认打开面板不变灰。见BUG-008。


## 2026-11-14 多Mac开发操作建议（未执行迁移）

用户询问跨MacBook开发。说明Git私有远端同步源码/资源/交接，各Mac独立Xcode和自动签名，保持同Team/Bundle ID；不同开发者账号须有该Team权限。换机前推送、开工前拉取，同步开发使用不同分支。不复制构建缓存或把签名私钥放Git，不把App沙盒/聊天/Memory误称随源码自动同步。

本机实际git ls-remote返回Repository not found，当前功能分支codex/environment-adjustments-20261110尚不能证明已在远端；新机clone前需先修复访问并推送。本次未改签名策略、仓库权限或工程，仅给出建议。依据：GitHub克隆/推送官方文档、Apple自动签名官方文档。


## DEC-022：项目Git使用KhyronLu认证并同步可快进的最新版

- **日期**：2026-11-14
- **用户授权**：恢复KhyronLu/ok-moment私有仓库访问、推送最新代码，并“git换成Khyronlu”。
- **决策**：复用已授权KhyronLu的系统钥匙串登录，本仓库单独指定GitHub CLI helper和用户名，避免Git沿用OdilerCai。后续本项目提交使用KhyronLu及由REST确认账号ID构成的noreply邮箱；不改写已有历史。官方CLI校验SHA，不把令牌写入仓库或日志。
- **远端**：确认目标private=true且可push；fetch后main为本地HEAD祖先，可安全快进。保留功能分支并将同一最新版快进到main，便于新Mac默认clone。无force push、不删除分支、不更改仓库可见性。
- **边界**：只提交源码/资源/过程文档，个人Xcode Team差异留本机；此认证及同步操作不产生新App性能/真机验收结论。最终远端SHA与clone验证见进度/交接。

## DEC-023：下架美颜 UI、补齐相机操控、暗房美学重构与本卷编辑打通

- **日期**：2026-12-12
- **触发**：用户确认先下架美颜聚焦相机体验，按方案实施相机基础操控补齐、缩略图与缓存性能优化、胶片暗房 UI 重构及本卷非破坏编辑打通，并要求挂载 Basic Memory。
- **决策**：
  - **美颜安全下架**：彻底移除首页状态胶囊与调色面板中的瘦脸/美颜入口，并在首次启动时一次性清空旧美颜偏好覆盖（`okmoment.beautyRemovedResetV1`）；保留 `EditStack.beauty` 模型与 `ImagePipeline` 渲染兼容，确保历史照片 `capturedStack` 与 `recipeSnapshot` 重算不受影响。
  - **相机基础操控**：新增 4:3 / 3:2 / 1:1 / 16:9 画幅切换（直接映射 `cropAspect` 与取景框几何，所见即所得）、闪光灯（关/自动/开，按硬件能力开放）、倒计时（关/3s/10s，可取消）、三分构图网格与 20Hz CoreMotion 水平仪、长按 AE/AF 锁定、双指捏合连续变焦、触觉反馈与微快门闪动效。严格保留 DEC-014 系统角仅写 connection 的方向策略与 BUG-007 快门 `contentShape(Circle())`。
  - **性能优化**：`ViewfinderServices` 新增 `setThumbnailsEnabled(_:)`，默认收起 8 路同景缩略图为紧凑胶片胶囊条（零常驻缩略图 GPU 开销），点击「同景」按需开启；本卷新增按 `(recordID, recipe, stack, maxDimension)` SHA-256 哈希索引的 `ThumbnailCache`（内存+磁盘缓存，删除时清理）。
  - **暗房 UI 与本卷打通**：采用深石墨暖黑 `#0B0B0C` + 暖胶片琥珀金 `#E8D4A2` + 等宽数字；去除顶部 56pt 厚重黑条、底部 54pt 双标签栏和重复 ✨ 图标，改为单行实体快门区（左下最近成片直达本卷、居中机械快门、右侧调色与单入口灵感）；自研 `PrecisionRulerSlider` 刻度尺（双击归零、零点磁吸震动），保留 BUG-008 无遮罩黑底调色面板；本卷升级为 Contact Sheet 网格，大图页支持长按对比原图与 inline 非破坏手动调色（强度/风格/13项/还原拍摄快照），仍保护 `original.img`、`capturedStack`、`recipeSnapshot` 与待导出互斥。
  - **范围边界**：本轮仍严格保持本地原生相机，未接入云端或 Gemini API（等待用户进一步确认密钥与 AI 细项后再进入下一阶段）。
- **验证**：macOS 核心 71 项、iOS 27.2 Simulator 104 项全部通过（含新增画幅/闪光/倒计时/缓存键/捏合变焦/按需缩略图/去美颜/本卷非破坏编辑测试）；真机签名构建与 strict `codesign` 通过；模拟器 `--demo` 实屏视觉自检通过（`docs/ui-mock/redesign-20261212/01-camera.png`）。因配对的 iPhone Duo 处于锁屏状态，尚未完成真机安装与实测，不宣称真机帧率、手感、发热或 BUG-006 已验收。

## DEC-024：本卷多选批量删除、独立胶片选择面板与快门严格居中

- **日期**：2026-12-12
- **触发**：用户反馈本卷无法多选批量删除照片、取景页滤镜挤成一排不够清爽，并确认双机（18 Pro 与 Duo）联机实测。
- **决策**：
  - **本卷多选删除**：`CaptureModel` 新增 `deleteRecords(_:)`，严格跳过正在 Photos 导出事务中的记录，取消排队导出后再删本地目录并清理 `ThumbnailCache`、刷新首页最新缩略图；`CameraRollScreen` 增加选择/全选/取消全选与底部批量删除确认栏，不触碰系统相册副本。
  - **独立胶片选择面板**：移除取景器下方横向 8 格滤镜栏以释放取景高度；快门右侧放置当前胶片胶囊，点击弹出无遮罩纯黑分组胶片面板（原图 / 我的 3 套个人配方 / 经典 4 款），同景实时缩略图仅在面板打开且开启「同景预览」时运行，关闭即停。
  - **快门严格居中**：快门行改用 `ZStack` 数学居中（严格满足 DEC-016 与 BUG-007 `contentShape(Circle())`），避免右侧按钮组把快门推偏，兼容普通屏与 Duo 较窄外屏。
- **验证**：iOS 27.2 Simulator 105 项全过（含多选删除与剩余记录/缩略图回归），macOS 核心 71 项保持通过；18 Pro 与 Duo 模拟器实屏截图复核居中与间距通过；真机签名构建、strict `codesign` 及 **iPhone 18 Pro + iPhone Duo 双机安装**均成功。真机实际手感、帧率、发热与 BUG-006 待实机验收。

## DEC-025：Pro 三摄长焦与对数变焦轮盘、Duo 折叠双屏工作台、可选 Gemini AI 拍摄助手

- **日期**：2026-12-12
- **用户授权**：用户明确选择路线 C（先做 Duo 折叠双屏适配，再接 Gemini 拍前构图教练与 AI 胶片调色师），并追加调用 iPhone 18 Pro 4× 长焦与滑动变焦刻度轮盘。
- **决策**：
  - **Pro 物理长焦与对数变焦轮盘**：`CameraController.rearDevice()` 调整优先序为 `.builtInTripleCamera` → `.builtInDualWideCamera` → `.builtInWideAngleCamera`，解锁 iPhone 18 Pro 物理 4× 光学长焦（按设备 `switchOverVideoZoomFactors` 动态换算，不硬编码倍率）；新增 `ZoomDialControl`（轻点焦段原生 ramp、横向拖动展开对数刻度轮盘），在光学切换点做 `±0.045 log2` 磁吸防抖并在 `sessionQueue` 合并高频变焦写入，同时通过 `activePrimaryConstituent` 诚实标注实际工作镜头（超广角/主摄/光学长焦）。
  - **iPhone Duo 折叠双屏与展开暗房工作台**：使用 iOS 27.1+ 原生 SwiftUI `CameraCaptureAccessory(isEnabled:content:)` 与 `.onAvailabilityChange` 接入 Duo 外屏实时镜像预览（复用共享 `FrameStore`，不注册 `RotationCoordinator`，零改动 DEC-014 主取景方向路径）；当窗口宽度 ≥ 560pt（Duo 展开态）时自动切换为三栏暗房分屏：左屏三模式工作台（胶片与调色台 / 即拍即检台 / AI 副屏）+ 中右取景器与快门 + 右侧边缘拇指浮动条（`DuoRightThumbRail`）。
  - **可选 Gemini 多模态助手（`Intent → EditStack`）**：API Key 仅存于本机 iOS Keychain（`GeminiKeychainStore`，绝不写入仓库、文件或记忆）；端侧使用轻量 `URLSession` 将参考图缩至 ≤640px JPEG 发送，严格解析并裁剪输出 JSON 参数（默认极速 `gemini-flash-lite-latest`，可选 3.1 Lite / Flash）；取景页提供单次按需「拍前构图与光线教练」与「AI 胶片调色」（支持一键撤销），本卷大图页提供「AI 胶片调色师」（严格锁定 `recipeSnapshot`、`capturedStack` 与 `original.img` 不可变），全部像素仍由本地 Metal/Core Image 管线零失真渲染。
- **验证**：macOS 共享核心 **72 项**全过（`/tmp/okmoment-routeC-core-final.log`），iOS 27.2 Simulator **108 项**全过（`/tmp/okmoment-routeC-ios-tests.log`，新增 4× 长焦、对数轮盘磁吸、Gemini JSON 裁剪解析与 `CaptureModel.applyAILook/undoAILook` 回归）；真机签名构建与 strict `codesign` 通过，已成功安装至 **iPhone 18 Pro**（已拉起启动）与 **iPhone Duo**（待解锁手点启动）。真机实际 4× 长焦画质、轮盘跨镜手感、Duo 展开分屏与外屏实时预览、帧率/发热与 BUG-006 待实机验收。
