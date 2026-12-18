---
title: ColorfulCam 1.9.54 的相机实现与 OK Moment 适配评估
type: validation
project: OK Moment
updated: 2026-12-12
---

# ColorfulCam 的相机是怎样工作的

最值得给 OK Moment 做的第一项实验是**让 Duo 的外屏复用主取景已经调好色的画面**。当前两个屏幕各自跑一次调色。在画质允许的情况下，共用结果可以省下外屏那一次重复处理。第二项是把滑动倍率和跨镜过渡分开处理。第三项是给每款胶片独立记住用户偏好的强度和微调。

本次依据 Antigravity 里关于 Duo、长焦和轮盘的讨论，核对了用户提供的 ColorfulCam 1.9.54（110）和 OK Moment 工作区。两张图对应不同产品。展开取景、左边照片和右侧竖排滤镜来自 ColorfulCam，弧形轮盘来自苹果相机。没有取得苹果相机的内部实现。

## 从相机到屏幕和照片

下图按数据流归纳主程序里能相互印证的路径。箭头表示数据关系，部分步骤跨队列或通过回调衔接。可选分支随模式变化。

```mermaid
flowchart TD
    A["CameraManager 管理设备和采集会话"]
    A --> B["AVCaptureVideoDataOutput 视频帧"]
    A --> C["AVCapturePhotoOutput 拍照"]
    A --> D["AVCaptureVideoPreviewLayer 系统预览层"]
    B --> E["CameraFrameFilter 判断时间、负载和显示需求"]
    E --> F["按需统计亮度"]
    E --> G["缩放、色表和质感处理"]
    G --> H["最近一张已调色画面"]
    H --> I["主屏滤镜图层"]
    D --> I
    H --> J["外屏或腰平取景按各自节奏读图"]
    C --> K["PhotoCaptureProcessor 接收照片和元数据"]
    K --> L["成片渲染，部分效果可延后处理"]
    L --> M["PhotoStore 照片记录"]
    M --> N["展开态左侧回看和底片重调"]
```

### 1. 主取景、外屏和左侧回看分别显示什么

**主取景**有系统预览层和滤镜图层。视频回调读取像素缓冲，对预览任务限频，忙时可跳过本次处理。预览渲染分支使用像素缓冲池和 VideoToolbox 缩放，经过 Core Image 后，将图像写到带锁的 `latestFilteredImage`。另一个标记 `previewFlushScheduled` 防止重复安排显示更新。系统层、滤镜层和只缓存不显示都有对应控制。不能据此断定所有模式始终绘制两层。

**给被拍者看的外屏**通过 SwiftUI `sceneAccessory`、`CameraCaptureAccessory(isEnabled:content:)` 和可用性回调接入。开关会影响 `coverDualDisplayNeedsCIMonitor`。外屏视图的定时器间隔是 1/24 秒，回调从现有预览视图取图。取图函数能访问最近滤镜图、当前显示图和视图绘制备用路径。这里看到了共用预览结果的实现，无法推算每帧实际复制次数或 GPU 耗时。系统控制是否展示附件，见 [Apple 的 CameraCaptureAccessory 说明](https://developer.apple.com/documentation/swiftui/cameracaptureaccessory)。

**半折腰平取景**有独立状态。程序读取铰链的部分展开和完全展开状态，也读取重力分量。腰平模式有自己的快门、焦段、滤镜和短暂回看状态，画面按 1/30 秒取图。全展开时存在退出逻辑。没有证据表明单个固定角度足以触发所有设备上的切换。两个定时器都是申请更新的节奏，实际显示可能重复旧帧。

**展开态左侧**有 `DuoMainLatestPlaybackPane(store, currentID, …)` 和 `DuoMainPlaybackAspectCard(photo, store, isCurrent, isSurfaceActive, …)`。从这些字段和视图引用可判断它具备最近照片回看、选择与缩放状态。无法仅凭截图确定松果照片的来源。右侧 `FilterBarView` 同时支持横排、竖排、选中定位和滚动停靠，另有收藏与可见列表。滤镜库保留试看的滤镜和进入前的滤镜，适合做可取消的临时试色。

**OK Moment 可以这样用**

- [主屏](../../OKMoment/Pipeline/FilteredCameraPreview.swift)和[外屏](../../OKMoment/Pipeline/OuterDisplayPreview.swift)共用 [FrameStore](../../OKMoment/Pipeline/FrameStore.swift) 的输入，各自调用 `pipeline.process`。主屏请求 30 Hz、长边上限 1440，个人配方还会限到 1280。外屏请求 24 Hz、长边上限 960。先在双显时试用一份已调色、尚未适配屏幕宽高比的 Metal 纹理，两边各做裁切和显示。外屏镜像只影响显示。保留现有成片和方向路径。
- 只有帧号、配方、参数版本、裁切与色彩配置都匹配时才复用。外屏取最近已完成的纹理，落后就跳帧，主屏不等待它。纹理仍被读取时禁止覆盖。外屏关闭就停止额外工作。若中间纹理的内存带宽抵消收益，保留现有分开渲染，优先限制外屏负载。
- [CameraScreen](../../OKMoment/UI/CameraScreen.swift) 目前用宽度 ≥ 560 pt 决定分栏。宽度继续管排版，支持铰链的设备再用 [DeviceHinge](https://developer.apple.com/documentation/swiftui/devicehinge) 管姿态。半折时可让上半屏取景、下半屏放快门和胶片。完全展开恢复上次工作台。保留旧系统回退与 DEC-014 的单一旋转边界。
- [DuoSplitStudio](../../OKMoment/UI/DuoSplitStudio.swift) 已有即拍即检和原图对比。建议增加“跟随最新／固定当前照片”，放大检查时保留选片。大图加载任务现在只按记录 ID 触发，可改用已有的 [ThumbnailCacheKey](../../OKMoment/Storage/ThumbnailCache.swift) 摘要，并在发布前核对版本，避免同一照片改色后仍显示旧图。

### 2. 焦段怎样切换，卡顿怎样处理

程序通过设备发现与虚拟相机的换镜因子建立焦段信息。`CameraLensOption` 同时存镜头类型、位置、短标签和变焦倍率。主程序里可找到两类操作。

| 路径 | 在二进制里看到的动作 | 对我们的意义 |
| --- | --- | --- |
| 同一输入变焦 | 锁定设备配置，检查格式和倍率上限，写入 `videoZoomFactor` 再解锁 | 连续拖动可合并中间值，松手保留最后一次有效请求 |
| 切换物理输入 | 开始会话配置，移除旧输入，尝试加入新输入，提交配置并恢复视频回调 | 这条路径存在画面中断的可能，适合单独处理视觉过渡 |
| 过渡画面 | 截取预览并叠加，使用令牌识别旧遮罩，换镜请求带代次校验 | 快速往返时，旧请求不能盖住或提前释放最新画面 |
| 恢复画面 | 多个分支设置释放标记和计数 2，视频回调前两次递减计数，下一次进入释放分支 | 这是延迟撤掉覆盖层。不能推出丢弃了两张照片，也无法保证曝光此时已稳定 |

OK Moment 的 [CameraController](../../OKMoment/Camera/CameraController.swift) 已优先使用虚拟三摄。保留点按时的系统渐变和滑动时的连续写入。4× 表示构图倍率，[系统给出的换镜点](https://developer.apple.com/documentation/avfoundation/avcapturedevice/virtualdeviceswitchovervideozoomfactors?language=objc)只表示可以切换。曝光和对焦也会影响[实际工作的镜头](https://developer.apple.com/documentation/avfoundation/avcapturedevice/activeprimaryconstituent?language=objc)。

**松手回到 1× 和切镜时画面顿一下要分开验收。** [BUG-010](../.ai/debug-log.md) 已记录旧版松手误触与布局漂移，[当前轮盘](../../OKMoment/UI/ZoomDialControl.swift) 已有固定手势区域、防误触和末值提交，仍待真机复验。先记录手势结束倍率、设备回读倍率、实际镜头、连续新帧间隔。若倍率正确但画面中断，再试短暂保持最后一张已完成的滤镜帧，遇到有效新帧或超时即退出。不要让停留画面进入快门、曝光测量或 AI 输入，也不建议每过一个刻度就重建相机会话。

### 3. 胶片颜色和质感来自哪些计算

**颜色**由查找表和可调参数共同决定。包内的 36 个 `.cube` 文件均声明 `LUT_3D_SIZE 33`，逐个统计均有 35,937 行有限 RGB 三元组，数值都在 0 到 1 内。这里统计的是文件数，不能换算成用户能选的胶片数。主程序有独立的加载、预览、上采样队列名。实际滤镜函数有色彩空间匹配、`CIColorCubeWithColorSpace`、维度、色表数据与结果混合路径。上采样的目标尺寸、每款胶片的完整参数和运算顺序还无法确认。

**质感**另有专门处理。预览和照片路径都调用了相同的色表、扩散合成、颗粒和高光阴影处理函数。可以看到高亮区域提取相关的分量限制、模糊类半径参数、滤色合成、随机噪声、柔光混合，以及自定义 Core Image 颜色核。对颗粒的处理区分亮度与色度，并随画面亮度改变强弱。函数之间有条件分支，不宜给所有胶片套用一个固定顺序。

**调色记忆**可从 `filterGradeByID`、`FilterGradePreset` 的编码字段和偏好读写交叉确认。每个滤镜能关联强度、饱和、高光、阴影、曝光。另有用户编辑预设模型，可包含滤镜、雾化、光晕、颗粒、其他调整和相框。

**对 OK Moment 的建议**是先补“记住这款胶片”。目前 [CaptureModel.select](../../OKMoment/UI/CaptureModel.swift) 切换时重新取默认强度，[PreferenceStore](../../OKMoment/Storage/PreferenceStore.swift) 保存上次配方 ID。可以让用户显式保存一份按配方 ID 和版本区分的强度与手动微调。试色使用临时参数，确认才提交，取消还原。画幅、硬件 EV、自动建议、临时 AI 输出都不应自动变成下一张的默认值。已有照片仍按原快照重算。

对胶片质感，可在新版本配方上试验“按亮度控制颗粒”和“只让亮部向外扩散”。使用自己生成的固定种子噪声，确保同一照片重开和重复导出稳定。保留已有 ColorStyle、个人配方和 13 项调节的旧版重算分支。

#### 独立验证了 33³ 兼容性

在 Mac 的 Apple M1 Max 上，用自生成的恒等色表、sRGB 和 Metal 支持的 Core Image 做了两轮实验。原始 [CubeLUTCache.parse](../../OKMoment/Pipeline/CubeLUTCache.swift) 只接受 32 或 64。第一轮用 8 个色块确认 33³ 被解析器拒绝，直接送入 Core Image 可以渲染。第二轮只在临时副本中把允许尺寸扩到 32、33、64，再让解析器输出参与渲染。

| 维度 | 项目当前解析器 | 临时副本 | Float32 RGBA 字节数 | 4,096 色块最大绝对分量误差 |
| --- | --- | --- | ---: | ---: |
| 32³ | 接受 | 接受 | 524,288 | 0.001569 |
| 33³ | 拒绝 | 接受 | 574,992 | 0.001961 |
| 64³ | 接受 | 接受 | 4,194,304 | 0.001716 |

第二轮采样为每通道 16 级的 RGB 组合，与同一上下文无 LUT 的渲染比较。三组均小于本次实验阈值 0.005。额外行、错误尺寸声明、非单位输入范围、含非有限数值的短表、缺行短表 5 组均被拒绝。实验只支持“通用解析器扩展到 33³ 可行”。尚未改 App、导入第三方色表或验证真机色差。若正式接入，使用新资源名及版本，避免历史上回退到参数效果的照片被重新解释。

### 4. 为什么能边拍边处理

照片回调读取文件数据与元数据。部分效果走 `PhotoStillLooksBake` 和 `PhotoLooksBakeJournal.Job`，可记录照片 ID、效果、拍摄信息和预览匹配等参数。写入路径会创建 `PendingPhotoLooks` 目录、编码 JSON 并写数据，另一条路径列出目录、解码、重建任务或清理。另有底片重调、进行中照片集合和批量选择状态。静态证据支持存在可恢复的本地处理设计，无法保证所有异常退出场景都能恢复。

[CaptureStore](../../OKMoment/Storage/CaptureStore.swift) 已先把原图和参数写入暂存目录，再整体移到正式位置。[CaptureModel](../../OKMoment/UI/CaptureModel.swift) 的 `pendingExports` 是内存数组。若在原图落盘后、相册导出前退出，本卷仍有原件，但待办可能丢失。

建议只增加小型待办记录，保存照片 ID、导出所用快照版本、格式和处理阶段。重开后可恢复本地渲染。若系统相册可能已写入但没有确认结果，就向用户提供“检查／重试”，避免重复写入。删除和取消仍应阻止旧任务重新出现。任何恢复操作都不得改写 `original.img`、`capturedStack` 和 `recipeSnapshot`。

### 5. 热量、场景分析和 AI

低热模式中存在明确的 20 秒空闲判定。启用后，活动期目标上限为 48，闲置分支把目标设为 24，再用于预览时间间隔计算。另一个非录制分支在允许降级、热状态较高且预览繁忙时累计未接纳的请求，计数达到 10 就尝试推进一级。成功接纳新任务会清空计数。阶段最高为 3，后续升级有时间间隔限制。结合字段存取与关闭值，对应依次省去预览颗粒、光晕、黑柔。这些都是调度策略，不能据此声称真机帧率达标。

OK Moment 的 [ViewfinderBudget](../../OKMoment/Recipe/ViewfinderMetrics.swift) 已会降低同景小图和分析频率。建议把外屏也纳入，先降辅助显示分辨率和频率，再考虑减少纯预览质感。主屏继续以 30 fps 为目标，低于 24 fps 的窗口单独记录。不要让降级后的参数进入拍摄快照。

ColorfulCam 有独立的场景统计队列、忙标记和亮度直方图回调。包内可识别的 `SketchCollage` 模型输入为 384×384 RGB 图，输出为名叫 `sketch` 的张量。未找到足以证明它使用 Gemini、自动审美选片或大模型调色的证据。

我们已有 [EnvironmentAnalysis](../../OKMoment/Pipeline/EnvironmentAnalysis.swift) 和 [EnvironmentStatistics](../../OKMoment/Recipe/AutoAdjustment.swift)。现有逻辑会分别统计原始取景和套用配方后的画面，已经计算 64 桶亮度分布及黑白截断比例。在 [ViewfinderServices](../../OKMoment/Pipeline/ViewfinderServices.swift) 只发布所需数据，就能在左屏区分“现场高光已溢出”和“这款胶片让亮部变白”。建议显示为提示并保留用户确认，避免把显示域统计当成传感器测光。Gemini 继续按需调用。

## 复核依据

样本 SHA-256 为 `92036efde64e59ab9e48175f648c818f32e9f37e102460a8d27007df7e443f98`。主程序 arm64，SHA-256 为 `beecf133535cc141a9bb544c173b467a90c6b8e817ac86e67598b791d5f0cc82`。REA 7.1.0 的 `inspect-artifact` 和 `project-apple-application-graph` 识别到原生 iOS 主程序、相机捕获扩展和 Widget 扩展。实现分析针对主程序。

使用 `inspect-macho`、`inspect-native-dispatch-metadata` 和分页的 `inspect-macho-function-starts` 取得构建信息、类型记录和 16,813 个函数起点。结合 Xcode 的 `otool`、`nm`、`swift-demangle`、`llvm-objdump` 核对 Swift 字段、ObjC 选择器、调用和常量。部分 Swift 动态派发及异步边界无法完整解析。下列为本版未做 ASLR 偏移的虚拟地址，记录可复核位置，未保存对方程序或资源。

| 观察点 | 证据位置 |
| --- | --- |
| 铰链与运动 | `0x1000d14e8` 注册铰链变化，`0x1000d17a8`、`0x1000d1a5c` 读取两类状态，`0x1000c013c` 启动运动更新 |
| 外屏、腰平 | `0x1000d2604`、`0x1000d28a4`、`0x1000d2904` 创建附件并监听可用性。两个定时器在 `0x1000d2db4`、`0x1000d3838`，两组回调都调用 `0x10007df84` 取图 |
| 展开态与调色 | 左屏与照片卡片的类型描述符为 `0x100495714`、`0x1004958b0`。滤镜栏为 `0x100491934`，`0x10020b44c` 访问分滤镜参数、帧处理器及偏好 |
| 换镜 | `0x1002e97dc` 读取虚拟设备换镜点。`0x100239e78` 分别调用倍率写入 `0x10023adac` 和会话重配 `0x100236344`，后者调用 `0x1002454f8` 加入输入 |
| 画面过渡 | `0x100081d18` 预览快照，`0x10023aa98` 与 `0x10023ab74` 检查请求代次，`0x10023ab8c` 至 `0x10023abb0` 写入标志与计数，`0x1002a2ea4` 至 `0x1002a2f48` 执行倒计数和释放 |
| 视频帧 | `0x1002883b0` 回调进入 `0x1002a2dd4`。预览队列通过 `0x1002a7f1c` 进入 `0x1002868c8`，使用 `0x100283b08` 缩放，`0x1002880e4` 交给 `0x10007e630` 暂存图像 |
| 共同渲染函数 | `0x1002868c8` 和照片处理分支 `0x100120fb0` 均引用 `0x1002cd200` 色表、`0x1002cdef0` 与 `0x1002d0050` 滤色合成、`0x1002d1fdc` 颗粒及 `0x1002d568c` 高光阴影 |
| 负载 | `0x1002a2d40` 计算目标频率，`0x1002a3f00` 消费该值。`0x1002a4028` 至 `0x1002a4090` 检查预览繁忙、累计和请求降级，`0x100282a34` 限制降级速度，`0x1002a3454` 至 `0x1002a3484` 按级别屏蔽效果 |
| 照片和待办 | 拍照调用在 `0x100261bb8`，照片处理回调在 `0x100120e68`。任务写入在 `0x10013ea90`，`0x100253d50` 串联枚举、读取和清理 |

## 如何判断值得上线

1. 在同一台 Duo 上对比单屏、当前双屏、共享调色结果三组，使用原图、经典和多步个人配方。分别记录不同采集帧的 GPU 完成率、最长新帧间隔、发热和内存。检查外屏镜像、取景边界与导出方向。
2. 在 18 Pro 的日光、暗光和近摄下分别慢拖、快速跨越 4×、反向滑动并松手，复查目标值、实际倍率、实际镜头与首张有效新帧。单独记录 BUG-010 是否复现。
3. 同一照片多次修改、重开和导出，模拟任务中断、权限拒绝、删除与重启，检查原图摘要及两个拍摄快照不变、相册不重复写入。

本轮仅做静态检查和隔离实验，未运行 ColorfulCam，未更改 OK Moment 产品代码，未新增真机或整套回归验收。
