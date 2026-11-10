---
title: Decision Log
type: decision-log
project: OK Moment
updated: 2026-11-10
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
