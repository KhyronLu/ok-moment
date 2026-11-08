---
title: UI、方向修复及滤镜实时调节交接
type: handoff
project: OK Moment
updated: 2026-11-08
---

## 最新进展：显式 Metal 行序修复已安装，方向用户实测通过

用户已经确认 CG 对照版“现在方向正常”。问题定位到 Metal 显示边界，采集/照片保持原样。当前 `ImagePipeline.renderPreview` 统一显式 `CIRenderDestination.isFlipped = true`，helper 重命名 `imageFittedForPreview` 并移除手动 Y 翻转；生产和两项 Metal 纹理测试共用 renderPreview。

macOS 21 项、iOS Simulator 23 项通过；签名真机构建及安装成功，`/tmp/okmoment-explicit-preview-launch.json` 的 arguments 为 []，当前手机已经恢复正式 Metal 路径。用户随后回复“取景、回看和成片方向都正常”，BUG-002 已按真机反馈关闭。下一步只做剩余帧率/发热、权限恢复、持久化/删除验收，不要重做已确认的方向修复。下面为当日历史。

## UI 已接入，方向分段诊断记录

用户在静态稿后追加“先接入 app 看一下”，已覆盖下文原先的实施顺序。UI 和实际删除已在本地提交 `096dfcd`，macOS 核心 20 项、iOS Simulator 22 项测试通过；签名真机构建、无线安装及启动成功。设备连接为 localNetwork。最近缩略图轻点直接回看、长按打开全部照片；删除等待旧任务链并在成功后阻止编辑器复活记录。

用户安装后仍反馈“竖着拿，取景是 180 度旋转”。读取真机调试输出：RotationCoordinator 的 portraitRecommended=90.0；视频连接配置前 angle=0/mirror=false/autoMirror=false，照片连接配置前 angle=90/mirror=false/autoMirror=false；随后原有代码统一设 90。不能据此直接改为 270。

当前手机已安装并启动 Debug `--compare-cg-preview`，用同一份视频 filtered CIImage 经 createCGImage → UIImageView 显示，绕过 Metal drawable。已向用户询问是否转正，尚待反馈。`CameraController.swift` 有 `--orientation-diagnostics` 的 Debug 日志；`FilteredCameraPreview.swift` 有 Debug CG 对照分支。两者作为开发诊断单独提交，均不进入 Release；不带参数仍走原有 MTK 管线。未确认方向修复，不要误称真机验收通过；正式交付应切回不带诊断参数的启动。

随后新增 `PipelineTests.testBGRAPixelBufferPreservesAllFourCornersInMetalAndCGImage`：真实 CVPixelBuffer、BGRA GPU纹理四角非对称回归。最新 macOS 21 项 / iOS Simulator 23 项通过，仍未覆盖真机捕获与 CAMetalDrawable present。下一步依赖用户报告 CG 对照版是否正常，不能依据测试结果直接删 Y 翻转或改连接270°。

下方为前一阶段历史状态，GitHub 推送访问问题仍待处理。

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

## 同日追加：ColorStyle 与实时调节已上机

- 本次用户提供ZIP已接入4款65³试用LUT（富士NC/CC、理光负片/正片），加在原3款后，横向滑动可选；每款默认100%。原三款、模型/存储和已修复方向边界不改。
- 取景新增强度/色温/颗粒/褪色的单滑杆切换，拖动直接更新FrameStore。回看改为单在途任务连续刷新，保持删除/flush不回写旧值。
- 先读 `docs/colorstyle/README.md`、DEC-006/007、BUG-003/004。LUT用immutable Float32 MTLBuffer + CIImageProcessorKernel/Metal compute，不是CIColorCube，不要降精度或静默换表。
- 最终macOS29项、iOS Simulator33项通过；四款PNG差0、10276个生产核黄金Float点最大约6.86e-7；真机签名构建/安装/无参数启动成功。日志前缀 `/tmp/okmoment-colorstyle-`，资源校验、实际CI图像链与数学核验证分开。
- Mac锁屏阻止CUA视觉检查，未绕过。已询问用户在手机持续拖强度是否边拖边变；新滤镜fps/热度、视觉与新布局真机反馈仍待补，不要把启动成功写成验收通过。
- 重新生成工程后，Git暂存是无个人Team的通用工程；工作区pbxproj合并保留个人签名/Bundle ID，scheme与先前一致。不要直接git add该文件覆盖当前精确暂存内容。原始个人工程备份 `/tmp/okmoment-before-colorstyle-project.pbxproj`。

### ColorStyle 提交与同步状态（2026-11-08）

实现提交 `2c60e32` 已保存在本地。安装/启动 JSON 均为 success，launch arguments为空。再次推送 `origin HEAD` 返回 `Repository not found`，GitHub尚未同步；不更改凭证，不将本地提交描述为已推送。工作区仅保留个人签名工程差异。Basic Memory项目 `ok-moment` 已记录接入决策与验证。

## 同日追加：折叠内屏方向补修待验收

用户确认取景强度连续变化、效果正常，但明确折叠手机展开内屏竖屏仍倒、四方向仅一个横屏正常。方向问题重新打开，见BUG-005与DEC-008，不要再把此前单场景方向确认写成内外屏全通过。

本轮代码：CameraController绑定真实MTK layer的RotationCoordinator，video0°不镜像；FrameStore增加非持久化previewAngle，CI旋转一次再crop/style；快门冻结captureAngle并调整cropAspect。原图/记录模型和Metal输出行序不变。核心31、iOS Simulator35项通过；最终签名构建、签名校验、安装成功。设备锁屏拒绝自动启动，未读取到新版本实际角度或画面，等待用户解锁打开后内屏4方向反馈。日志前缀 `/tmp/okmoment-fold-rotation-`。

本轮没有新增源文件，无须重生成工程；个人签名pbxproj差异继续保留不提交。GitHub先前Repository not found阻塞尚未解除，不重复请求授权或更改凭证。下一步先验证新安装版本，再外屏4方向与两张照片/回看/相册构图核对；强度实时手感已由用户确认，fps/热度未测。

## 同日最新追加：三档后摄倍率已上机，四方向仍未解决

用户反馈上版仅竖屏正确，并追加1×、2×、广角选项；已接入真实CameraController虚拟双广角/三摄倍率与CameraScreen胶囊按钮。目标机实读DualWide、乘数0.5，0.5/1/2对应raw1/2/4；手机已收到0.5与1切换。核心31、模拟器37、签名构建/codesign/install全过；当前以 `--orientation-diagnostics` 启动，真实Metal不变。详见DEC-009、project-progress最新追加。

BUG-005保持开放，用户“只有竖屏是对的”是最新方向结论。日志 `/tmp/okmoment-zoom-console.log` 初始内屏466×678、raw1864×1398、interfaceportrait，系统preview/capture及FrameStore render90；当前只有初始角，需用户依次旋转4方向停3秒并描述实际画面，再定位。不要再声称折叠四方向已修好。记录模型/旧照片/滤镜不改；原个人签名工程差异保留，GitHub未同步。倍率是采集设置，不能在旧原图中恢复未捕获的广角视野；2×不承诺光学。

## 同日追加：方向兼容候选、焦距循环与13项接入进行中

用户已转完四方向。旧日志确认preview90→0后不恢复，capture180/270/0继续更新、renderer准确传0。TN3192/论坛850056与当前portrait+UIRequiresFullScreen离散窗口模式相符；不是Metal翻转根因确认。现在iOS27+该模式按实际windowScene方向向系统查询静态sensor角；旧iOS和照片gravity不改。新日志 `/tmp/okmoment-window-angle-console.log` 读到preview90/horizonPreview0/capture0，真实界面变化时preview也更新。41项模拟器测试通过，签名build/校验/install/启动成功（日志同前缀），已询问用户再次四方向确认，未获验收。

用户追加1×→35mm→50mm→1×循环及0.5去“广角”字样已实现/上机；物理主摄nominal26mm，raw2/2.6923/3.8462，2×仍raw4；旧系统缺nominal不伪造焦距。13项ZIP已安全检查SHA并开始完整Metal移植，尚未接入该安装包。pipeline负责参数/GPU，storage负责golden测试，basic_memory负责回看/共享控件，我负责取景/工程/验证，避免文件冲突。

## 最新交接：Portrait阶段1已安装，旧方向策略停止（2026-11-08）

最新用户约束优先于上文历史：只Portrait/后置/当前屏幕，不再测四方向。CameraController.usesNativePreview=true，session不添加VideoDataOutput；NativeCameraPreview等isRunning且完整layer祖先链到window后创建coordinator，只写previewLayer.connection原始preview角。移除UIRequiresFullScreen、effectiveGeometry、iOS27方向分支，未启用横屏UI。Stage1实时滤镜/快门禁用，回看可用。

签名build/codesign/install成功，日志/tmp/okmoment-portrait-stage1-{device.log,install.json}。自动启动Locked，已请用户解锁打开，顶部应见“阶段 1 · 原生预览”，只确认竖持文本正向且不镜像。收到成功反馈前不得启用Stage2。Stage2须删除现有未启用FilteredCameraPreview/FrameStore/ImagePipeline动态角链，改video/photo connection90，禁止另加旋转。

13项Metal移植/UI/模型和zoom ramp已合入，38核心/52模拟器通过；详见docs/color13精度审计，不声称逐像素全等或真机性能通过。用户已确认焦距循环，ramp手感未确认。工作区pbxproj个人签名保留；暂存通用工程不能被git add覆盖。远端访问此前失败，未同步。

## 最新交接：阶段2恢复滤镜，已安装启动（2026-11-08）

用户在阶段1后说“恢复滤镜，方向应该是正常了”。已执行阶段2：默认Metal，video/photo connection统一90且不镜像；删除动态coordinator、MTK回调、FrameStore角度、CI预览旋转及快门角差裁切；isFlipped=true仅为行序，JPEG按EXIF解码一次。Debug --native-preview仍能回系统对照，默认不走该分支。13项调色/实时强度/快门已恢复，不改存储或变焦。

37核心/51模拟器通过，最新签名build/codesign/install/launch成功，日志/tmp/okmoment-portrait-stage2-*。当前手机启动参数仅--orientation-diagnostics（只日志），native=false，video/photo90、mirrorfalse，收到1398×1864buffer。已向用户询问仅当前屏竖持预览、两张快门后回看及相册方向；未收到新画面反馈，BUG-005开放。若出错只查重复旋转或isFlipped，不回到四方向/Duo特例。个人签名pbxproj保留本地，不纳入提交；远端此前Repository not found。

### 最后反馈覆盖上文：滤镜方向仍错（2026-11-08）

用户反馈“方向又不正常了，刚才是正常的”。Stage2提交9ae1511保留，BUG-005未解决。手机现在运行同一build，参数--orientation-diagnostics --compare-cg-preview；用同一90°视频buffer/同一滤镜经CG显示，绕过Metal。已询问当前屏竖持是否正常/180°/镜像；回复前不改90或flip。若CG正常才把问题缩至Metal输出；若CG也错继续查是否buffer被二次旋转，不凭猜测恢复coordinator。日志/tmp/okmoment-portrait-stage2-cg-console.log。37核心/51模拟器只为回归证据。

### 最新：同帧CG亦错，手机已回原生对照（2026-11-08）

用户说CG仍倒、竖持不正常、仅横持正常。未改flip/固定90，不能继续把问题称作Metal特有。源码无预览.oriented；SDK确认CIImage缺省不自动应用orientation元数据。手机现同一build以--orientation-diagnostics --native-preview启动，日志/tmp/okmoment-native-connection-compare.log；只读到bounds951×669下preview/applied/capture90，随后running=false。已问用户当前屏竖持、App前台时系统预览是否正常；必须等该结果/对应日志，不能从横向尺寸猜竖持角度，不恢复coordinator到滤镜路径。滤镜/快门此时因系统对照暂禁用。无新代码改动或新测试。

### 最新用户确认：原生竖持正常，等待放开固定90约束（2026-11-08）

用户回复原生预览竖持正常。/tmp/okmoment-native-connection-compare.log已有正常对照动态角：669×951时0/180，951×669时90/270。固定90的Metal和同帧CG竖持都失败，不能再试flip或称数据尺寸直立就等于画面正确。

已向用户提出改为系统实际角仅写video/photo connection、CI/Metal不旋转、无设备特例。因前面明确禁止coordinator且锁90，已问是否放开该限制（选项“按系统角度修复滤镜”或“保留原生预览”），待回复。不要在回复前擅自修改约束。当前手机原生对照正常，滤镜未恢复；本轮无代码改动/新构建。

## 最新交接：系统角connection版已安装（2026-11-08）

用户已批准“按系统角度修复滤镜”，覆盖此前固定90/禁coordinator；详见DEC-014。FilteredCameraPreview在session运行+真实window挂载后用coordinator提供preview角；CameraController只在connection转video，快门同角设置photo EXIF；CI/Metal和FrameStore不接收角度。无Duo/iOS特例，无新文件，个人签名pbxproj不提交。

独立审查后加入首帧revision门槛、videoQueue清旧帧、旧view sourceID隔离；后台同角恢复重新apply。37核心/51模拟器通过，最终签名build/codesign/install成功。自动启动因Locked拒绝，日志/tmp/okmoment-system-connection-console.log；用户待解锁手动打开。默认真实Metal，不需--native-preview或CG参数；--orientation-diagnostics只日志。应观察OK_DISPLAY→OK_CONNECTION(system/video/photo同角)→firstFrameReady，再请用户当前屏竖持、切滤镜/拖强度、两张拍摄回看/相册核对。没有新版实机验收，不测四方向、不盲改flip。

## 最新交接：方向真机已确认，无需继续诊断（2026-11-08）

用户对系统角connection版70a8b7e明确回复“预览、回看、相册都正常”，覆盖上文锁屏待验收状态。BUG-005按当前屏竖持范围关闭，默认真实Metal滤镜已恢复。不要再次要求相同方向对照或回退固定90/CI旋转。37核心/51模拟器已过，本轮只记验收，无新代码或构建。剩余性能、发热、后台恢复和全部内外屏状态不视为通过；个人签名pbxproj仍仅本地，远端此前访问问题未解除。
