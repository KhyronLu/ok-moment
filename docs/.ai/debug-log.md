---
title: Debug Log
type: debug-log
project: OK Moment
updated: 2026-11-14
description: >
  反复调试的 bug 追加记录，优先级与实现事实对齐。只追加，不删除或改写历史。
  AI 在本文件新增或修改任何条目后，必须同步更新 frontmatter 的 updated 字段为当日日期（YYYY-MM-DD）。
---

# Debug Log

## BUG-014：滤镜小窗低帧率及合批颜色验证

- **日期**：2026-11-14
- **现象**：V4 美颜小窗目标为 3 fps，并逐张同步回读。前摄诊断小窗单批渲染中位 13.2 ms。V5 把各滤镜合成到一张 Core Image 中降低等待，但像素对照检出两款个人配方最大分别差 58 和 131 个 8-bit 级，定位到带全帧 ROI 的空间滤镜共用合成图时被错误取样。
- **修复**：V6 在一个 Metal command buffer 中独立渲染各目标纹理，统一等待后读取，保持每个空间滤镜的局部坐标。环境分析和缩略图按各自依赖更新，瘦脸与磨皮拖动不废弃在途缩略图。

## BUG-015：人脸靠近镜头时画面拉条及帧间跳动

- **日期**：2026-11-14
- **现象**：用户确认 V5 侧脸收窄方向暂时正确，报告取景闪烁、下颌突跳及靠近镜头再次出现拉条。
- **处置**：V6 预览将相邻检测与提亮预测在约 180 ms 内平滑连接，短时丢脸保留一次、随后衰减。几何绝对尺寸与边缘覆盖不可靠时逐步关闭局部效果，取样靠近画面边缘时降到原位。加了裁出画面的近脸像素回归及预览过渡单测，视觉复现用同一台手机复验。

## BUG-013：个人配方叠加人脸磨皮时背景拉成条纹

- **日期**：2026-11-14
- **复现**：用户在 iPhone 18 Pro 用前摄和「我的富士 NC」拍照，仅开启磨皮。读取本卷保存的原始 JPEG 和快照，在 Mac 用同一渲染代码重算。磨皮为零时背景正常，原强度和满强度均出现脸部边缘像素向画面四周延伸。原始 JPEG 的 EXIF 方向为 6，解码后为竖幅。
- **修复**：把 V3 局部磨皮和下颌变形放到个人配方的全图处理之前。Touliang 全局提亮继续在调色后应用。用同一张原图和原强度重新生成 JPEG，背景条纹消失。合成侧脸测试还覆盖裁切后的个人配方、脸部变化和远处背景保护。
- **验收**：原图与快照保持原样。已经导出的相册副本可由本卷重新导出。记录中不包含用户照片，实屏与新拍成片由用户复核。

## BUG-012：目标手机系统相机和 App 均黑屏（待恢复设备复验）

- **日期**：2026-11-14
- **现象与证据**：用户报告 OK Moment 取景黑屏；Debug 系统原生 `AVCaptureVideoPreviewLayer` 对照也黑屏。用户确认系统自带相机前、后镜头均黑屏。App 会话启动且持续收到帧，但诊断采样的亮度均为 16（最小/最大均为 16），在美颜与显示处理之前已是均匀暗帧。
- **后续对照**：用户报告重启后系统相机恢复，但 App 仍黑；切到物理主摄、只保留主摄输入与系统 PreviewLayer 的最简会话仍黑。用户称在 Xcode 点停止调试后系统相机恢复；脱离 Xcode 调试器及控制台直接启动 App、Release 构建和美颜接入前 `c9bbff7` Release 基线仍黑。用户后来确认其他第三方相机也黑，尚不能归因于调试器。Debug `--frame-diagnostics` 仅打印采样亮度统计，不保存画面；`--camera-physical-wide`、`--camera-minimal` 仅供隔离，后者需配合 `--native-preview`，不代表可拍照。
- **补充**：用户确认 OK Moment 和其他受影响 App 的相机权限均已开启。macOS 控制台在该设备黑屏期间可见 cameracaptured 频繁报告 `VTPixelTransferSession` `err=-12902`；本机 SDK 的 `VTErrors.h` 将其定义为 `kVTParameterErr`。这只说明同期有参数错误，不证明该日志就是黑屏根因。临时改用 BGRA 视频输出或将采集旋转置零，用户反馈均仍黑，改动已撤回。
- **边界**：目前未查明根因，不能断言设备硬件故障或 App 已修复。需要进一步检查系统权限、设备限制及设备侧的相机服务；恢复后重测原生、滤镜取景、拍照和美颜。

### BUG-012 后续：停止屏幕共享后恢复取景（2026-11-14）

用户澄清先前所说停止调试是停止 OK Moment 的屏幕共享，并确认停止共享后 OK Moment 能看到实景。模拟器已关闭但共享未停止时仍黑；停止共享后，不使用截图/镜像、仅连接设备控制台，帧亮度不再固定，Video Align 检出有效人脸，Touliang 纹理可用。此对照证明停止共享是当前设备的有效恢复方法，但尚未隔离屏幕共享的具体实现及系统层根因，也不能说代码已修复。用户正在检查滑杆、拍摄、本卷和相册。正常实景一次约 206 秒窗口的均值 28.61fps、最低 13.8、9 窗低于 24；不是全程性能验收。

## BUG-011：Touliang 预览纹理采样与参考不一致（已修复）

- **日期**：2026-11-14
- **现象与根因**：合成高频图在 GPU 预览与 CPU 参考间出现最大 29 个 8-bit 值的差异；内核对缩放纹理的隐式采样坐标不匹配目标坐标。
- **修复与验证**：以显式 sampler 变换采样纹理并声明 ROI；对应合成测试中逐分量最大差为 0。仍需真实相机画面和不同机型验收。

## BUG-010：共享测试错误递归编译 Core ML 包（已修复）

- **日期**：2026-11-14
- **现象与根因**：将 `.mlpackage` 放入 App 资源后，共享测试脚本复制整个 Resources，SwiftPM 将包内部 `.mlmodel` 当独立资源编译，触发 coremlcompiler 沙箱写入错误。
- **修复与验证**：临时 SwiftPM 核心测试副本排除 `Resources/Models`；Xcode App 工程将 `.mlpackage` 作为单个资源编译。修复后 71 项共享测试通过，iOS Simulator 无签名构建成功并生成 `.mlmodelc`。独立模型通过 macOS 真正加载与推理；不代表 iOS 真机通过。

## BUG-007：快门圆心没有响应（已关闭）

- **日期**：2026-11-10
- **现象**：恢复13项后用户确认实时调节生效，但按快门没反应；手机日志仍有连续帧、方向ready，没有shutterPhotoAngle事件。
- **根因证据**：模拟器同一运行实例，坐标点击快门圆心无状态变化，点击左侧白色描边立即出现“已存本卷”。标签只有两个Circle.stroke并使用plain按钮，空心区域未被触摸命中；此前AX按钮激活绕过该缺口。
- **修复**：在82×82快门标签上显式设置contentShape(Circle())，保持外观、采集和存储不变。
- **验证**：编译与同坐标中心复验进行中；不能把旧AX拍照成功或其他采集测试当成中心触摸通过。最终上机反馈追加下方。
- **教训**：空心图标的主要触摸目标要显式定义；坐标点中心、边缘和AX激活是不同验证，至少检查真实指针中心触摸。

### BUG-007 修复后验证

模拟器和签名真机构建通过，strict codesign通过。新版模拟器同位置圆心坐标点击立刻出现“已存本卷”，修复前同坐标无响应、只点环缘成功；此次不是AX激活。已安装并启动18Pro，日志/tmp/okmoment-shutter-{sim,device,install,console}.*；手机指尖中心点击仍待用户确认。原52核心/68模拟器回归覆盖其余代码，此单行触摸形状修复用实际坐标回归和构建验证，不冒称重跑全套。

用户随后明确确认“中心点击正常，照片已保存”，按快门触摸与保存范围关闭BUG-007；不外推为BUG-006黑屏或全程性能验收。

## BUG-006：18 Pro 取景黑屏，系统相机同时受影响（排查中）

- **日期**：2026-11-10
- **现象**：用户先确认新版方向/操作正常，随后反馈只取景变黑、控件仍在；苹果原生相机也黑。不是整机自动熄屏。用户认可停止测试进程+停止DeviceHub屏幕共享后原生相机恢复，无需重启。
- **证据**：/tmp/okmoment-home-18pro-console.log仅5个指标窗口，首窗9.7fps后25.9/26.9/29.9/29.9fps，缩略图11.0–11.9fps，识别0.97–1.99Hz；随后exit code0。无当时的会话中断或runtime错误记录，不能认定滤镜、角度、过热或屏幕共享为根因。
- **处理**：结束OKMoment并断开屏幕共享，原生已恢复。代码审查另发现未同步会话自主停止、启动结束无条件清除message可能覆盖错误；准备补可重试状态与生命周期日志。自动锁屏防护属于取景体验改进，不作为本次仅预览黑屏的解释。
- **验收门槛**：新包不使用DeviceHub手机屏幕共享，保持前台至少30秒，切配方、拍照、本卷往返、原生相机切换；记录会话与实际fps。尚不能关闭BUG-006。

### BUG-006 追加：状态修复与无屏幕共享采样

已实现上述会话状态同步、启动失败保留、意外停止重试入口和DEBUG日志。正常切页/后台停止不报错，中断结束只恢复既有前台请求；runtime错误不会自动重启循环，系统角路径未改。取景前台禁自动锁屏，离开恢复，但这不是黑屏根因。

52核心/68模拟器测试通过，真机签名安装和启动成功。不共享手机屏幕下555个约1秒窗口持续产生不同相机帧GPU完成，平均28.15fps、35窗低于24，末60窗26.1–30.0；后段辅助预算多降至3fps且暂停识别，不能记全负载通过。日志快照未见runtime错误或中断事件，但有帧不等于能证明可见图像不黑，仍待用户复验。数字与边界见docs/validation/2026-11-10-18pro-four.md。最新调色UI版另已安装启动，不把旧采样冒充新控件性能测试。

## 2026-11-08 对 BUG-005 的反馈补充（仍未解决）

用户对5b9e3db回复“只有竖屏是对的”。最新倍率版未再改旋转算法，只增加显示端诊断。已成功读到内屏初始preview90/capture90/render90、界面portrait、MTK自身transform恒等；仅初值不能解释四方向失败。应继续记录旋转后的系统角与渲染角，再决定同帧CG/Metal/原生预览对照，禁止在证据不足时反号、叠加Y翻转或互换preview/capture角。

## BUG-005: 折叠内屏展开后竖屏倒置（补修已安装，待真机验收）

- **日期**：2026-11-08
- **现象**：用户明确“手机展开，使用内屏”，此时竖持取景仍倒，四方向只有一个横屏正常。不得将此前BUG-002的实测反馈外推为本场景已通过。
- **定位**：确定性代码缺口为视频/照片连接固定90°，未绑定实际显示层或观察设备旋转；是否完全解释当前机型行为须靠补修后实测。没有盲改已确认的CIRenderDestination.isFlipped行序。
- **补修**：视频连接0°、MTK真实layer绑定RotationCoordinator、CI按preview angle做一次四方向旋转；照片在快门按capture angle设置EXIF，裁切比例按两角差变换。首次和重新挂载未就绪时禁拍/暂停，避免旧角首帧。
- **验证边界**：31项核心/35项iOS模拟器测试通过，真实签名安装成功；启动因手机锁屏被拒绝，新方向仍待用户展开/合拢四方向及两张照片检查。已确认的实时强度反馈只代表交互正常。

## BUG-004: 默认精度 CI LUT 路径在饱和色出现数值偏差（接入阶段已修复）

- **日期**：2026-11-08
- **现象**：四面体CI核浮点黄金点正确，但RGBA8参考图中理光负片最大差36码值、正片19；全局RGBAf在macOS可消除差异，但不应改变旧配方且该全局配置不是iOS兼容方案。
- **根因边界**：误差与CI默认中间精度/融合路径有关；未把内部转换机制臆测为已证实。独立Metal Float32缓冲查表并通过processor指定RGBAf输入输出后，四款参考PNG在macOS及iOS Simulator均逐像素一致。
- **修复**：采用CIImageProcessorKernel调度独立Metal compute，immutable LUT buffer、不复用在途可变纹理、不提交/等待CI的command buffer；保留原输出方向。
- **验证限制**：生产Metal核2569×4独立Float黄金点误差≤2e-6（实际最大约6.86e-7），完整PNG误差0。iOS CI对Float源图导入有中间精度差别，故不将Float源图完整CI链伪称为精确oracle；使用直接生产核检验连续Float数学，实际RGBA8完整链另测PNG及8bit半强度。真机帧率和视觉待反馈。

## BUG-003: 连续滑动导致回看一直等待（已修复）

- **日期**：2026-11-08
- **现象**：每次滑动取消前任务并重置65ms sleep，持续拖动时难以看到中间效果。
- **根因**：用停止输入式debounce驱动交互图像刷新。
- **修复**：单任务循环，显示已完成帧并处理最新stack；中途参数不入队。flush/delete保留取消并等待在途任务的保护。
- **验证限制**：iOS自动化持续以10ms间隔拖动1.2秒，在停止前确认至少2种新图；删除/flush并发测试通过。手机已安装，尚待用户确认真实交互手感。

## BUG-002: 真实 Metal 预览倒置但同帧 CG 显示正确（已修复）

- **日期**：2026-11-08
- **现象**：用户报告竖屏实时取景旋转180°而导出正确；把同一 filtered CIImage 经 CGImage/UIImageView 显示后用户确认正常。
- **根因定位**：已隔离到 Metal 显示边界；采集推荐竖屏角度90°、镜像关闭。原有 helper 的手动 Y 翻转与旧 render-to-texture 路径未显式约定目标行序；具体平台内部行为不作未经验证的断言。
- **修复**：去掉 helper 手动 Y 翻转，只保留居中 aspect-fill；用共享 renderPreview 和明确 flipped 的 CIRenderDestination 渲染。错误分支立即释放 semaphore，成功分支保留帧直到 GPU 完成。采集、静态导出不改。
- **验证限制**：21项 macOS / 23项 iOS Simulator 测试通过，真实签名构建、安装、空启动参数确认成功。随后用户在恢复 Metal 后回复“取景、回看和成片方向都正常”，此问题按该真机反馈关闭；fps/发热不在此次通过范围。
- **教训**：合成图与纹理内存行序测试只覆盖管线的一部分；方向问题必须用同一视频帧分段对照，并在最终显示路径实测。

## 2026-11-08 对 BUG-001 的真机反馈补充（未关闭）

当日后续实测信息：UI安装完成后用户明确反向类型为竖屏旋转180°。真机Debug读取推荐portrait角度90°，视频/照片连接未镜像；已用Debug CGImage/UIImageView路径对照同一视频帧，等待用户反馈。新增四角非对称CVPixelBuffer回归，macOS 21项和iOS Simulator 23项通过；尚不能确认根因或修复。

用户实测“预览倒、成片正”，原 BUG-001 的 macOS 测试结论不能扩展为真机修复成功。根因待查：CameraController 对视频/照片连接都设 90°；实时 CVPixelBuffer 路径另做 imageForMetalDrawable Y 翻转，照片解码则应用 EXIF。现有红上蓝下两行测试横向对称，无法区分 Y 反射与 180° 旋转，且未覆盖真实 YUV 输入和 iOS drawable present。

本轮只读诊断，无代码修复。下一步用带 UP/LEFT 文字和四色角标的目标，分段对照视频 buffer 经 CGImage、MTK 实显、JPEG 解码；记录安装版本后确定根因。若只在 MTK 显示倒置，修显示边界；若视频 buffer 已倒置，再查视频连接。不要同时盲改照片与视频方向。

> 反复调试的 bug 记录。只追加，不删除历史。
> 格式：`## BUG-NNN: 标题` + 日期/现象/根因/修复/验证限制/教训。NNN 三位递增。
> 字段：`- **日期**：` / `- **现象**：` / `- **根因**：` / `- **修复**：` / `- **验证限制**：` / `- **教训**：`

***

（尚无。遇阻塞级或反复复现的 bug 时按上格式追加。）

## BUG-001: Metal 实时预览与静态成片上下方向不一致

- **日期**：2026-11-07
- **现象**：Core Image 输出直接写入 drawable 纹理时，预览上下颠倒，但 CGImage/JPEG 方向正常。
- **根因**：Core Image 笛卡尔坐标与显示纹理的行方向不同；真实 GPU 红上蓝下测试复现。
- **修复**：ImagePipeline.imageForMetalDrawable 统一非零裁切原点归零、aspect-fill 和 Y 翻转；FilteredCameraPreview 使用同一 helper。
- **验证限制**：真实 macOS Metal GPU 回归与全部 18 项核心测试通过；iOS 相机实际方向仍需真机验证。
- **教训**：静态像素测试不能替代 drawable 纹理方向测试；不同输出目标必须分别验证。

## 2026-11-08 BUG-005 四方向日志与兼容候选

用户已转完四方向。旧日志确认preview90→0后不恢复，capture180/270/0继续更新、renderer准确传0。TN3192/论坛850056与当前portrait+UIRequiresFullScreen离散窗口模式相符；不是Metal翻转根因确认。现在iOS27+该模式按实际windowScene方向向系统查询静态sensor角；旧iOS和照片gravity不改。新日志 `/tmp/okmoment-window-angle-console.log` 读到preview90/horizonPreview0/capture0，真实界面变化时preview也更新。41项模拟器测试通过，签名build/校验/install/启动成功（日志同前缀），已询问用户再次四方向确认，未获验收。

用户追加1×→35mm→50mm→1×循环及0.5去“广角”字样已实现/上机；物理主摄nominal26mm，raw2/2.6923/3.8462，2×仍raw4；旧系统缺nominal不伪造焦距。13项ZIP已安全检查SHA并开始完整Metal移植，尚未接入该安装包。pipeline负责参数/GPU，storage负责golden测试，basic_memory负责回看/共享控件，我负责取景/工程/验证，避免文件冲突。

## 2026-11-08 BUG-005：停止四方向策略，重新隔离阶段1

静态窗口角和旧原生PreviewLayer仍被用户报告方向错误，不能把问题全部归因为Metal。最新约束仅Portrait；默认系统PreviewLayer，session运行且layer确实挂到window才绑定coordinator；不添加VideoDataOutput，不执行CI/Metal预览。生命周期修改尚未得到真机结果，不能称为已证实根因。最新签名安装成功，但自动启动被Locked拒绝，日志/tmp/okmoment-portrait-stage1-console.log。

13项移植发现shader生成误把ifdef当define，造成局部pass误用nearest；已修成仅实际define选择采样。iOS首次失败来自fixture读取器拒绝不透明noneSkipLast；已接受该布局且仍逐字节检查alpha255。38核心/52模拟器通过；跨GPU差异边界见docs/color13，未修改golden。

## 2026-11-08 BUG-005：阶段2单一connection方向已上机

阶段1后用户要求恢复滤镜并说方向应该正常。已删除滤镜路径的动态角计算/注入、CI旋转及快门角差裁切；视频和照片固定90°且不镜像，isFlipped沿用已约定的行序true。真实日志读到两路90°及1398×1864视频buffer，说明连接转正生效，不代表屏幕画面已验收。新EXIF JPEG回归覆盖导出/再导出/回看无二次旋转；竖向四色buffer覆盖上下左右，37核心/51模拟器通过。已询问用户竖持预览、两张成片/回看/相册；若仍错仅查重复旋转/isFlipped，不恢复动态特例。

### BUG-005 阶段2真实反馈失败（2026-11-08）

用户确认刚才原生预览正常、恢复滤镜后又错。连接90/不镜像及合成测试不能替代真实显示。当前已用同一安装包--compare-cg-preview将同一filtered CIImage交给CG/UIImageView，保持video/photo90和Metal的isFlipped代码不变；等待用户报告方向。没有依据失败就试角度或盲改flip。日志另观察到view bounds在横/竖尺寸间切换，但这不是已证实根因，不据此引入方向特例。

### BUG-005 CG对照也失败，未证明是Metal（2026-11-08）

用户明确CG对照仍与Metal相同：竖持不正常，只有横着正常。该证据排除“仅Metal输出isFlipped错误”的定位，不能盲改flip。源码检索未见CI预览二次旋转；当前SDK CIImage.h明确applyOrientationProperty缺省false，preview未开启该选项。已启动同一build的--native-preview恢复系统对照，日志/tmp/okmoment-native-connection-compare.log。初次只读到preview/applied/capture90、bounds951×669，随后running=false；尚无当前竖持正常时的角度证据。已请用户保持当前屏竖持且App前台确认系统预览。固定90与实际显示是否冲突仍是假说，未改方向策略、代码或flip。

### BUG-005 原生竖持正常，固定90前提被实测否定（2026-11-08）

用户明确回复“现在竖持正常”。对应原生对照日志新增：bounds669×951时preview/applied/capture为0，也记录另一竖向状态180；横向951×669为90/270。系统预览的角度会变化，不能从视频buffer宽高为竖向就称内容已转正。固定90的滤镜/CG均被用户报告竖持错误，当前证据支持采集方向策略不匹配，而非仅Metal行序问题。

仍未改生产代码。已提出只将系统计算角写到video/photo connection，保留CI/Metal零旋转、无设备/版本分支的具体方案；因用户之前明确强制固定90并禁coordinator，正在等待用户调整该限制。当前手机继续正常原生对照。日志/tmp/okmoment-native-connection-compare.log，不再猜角度。

### BUG-005 系统角仅connection版已安装，待解锁验收（2026-11-08）

用户明确授权替代固定90。修改仅恢复系统角来源、写入video/photo connection，未恢复FrameStore角度或CI旋转。视频connection应用角后清旧缓存，等当前revision首帧才开放预览；旧view解绑有sourceID隔离，后台同角重启会重新应用。37核心/51模拟器通过，签名构建/安装成功，launch被Locked拒绝。BUG-005未关闭，实显方向待反馈。没有把原生已通过写成滤镜版已通过。

### BUG-005 关闭：系统角connection滤镜版真机通过（2026-11-08）

提交70a8b7e安装后，用户在本次滤镜版验收问题下明确回复“预览、回看、相册都正常”。按只Portrait、后置、当前取景屏范围关闭本次方向bug。系统角只作用于connection、CI/Metal零旋转及一次EXIF解码获得此次实测支持；不声称已覆盖横屏、所有内外屏状态、后台恢复、fps或发热。原四方向失败记录保留作为历史，不能用于恢复旧特例。


## BUG-008：强度面板使取景发灰（已关闭）

- **日期**：2026-11-10
- **现象**：个人配方上机后，用户确认可见，但点开调强度面板时画面变浅/灰、难判断。
- **根因**：SwiftUI标准sheet在可见取景上叠系统dimming层，且默认面板材质透出模糊图像。参数未改也会改变观看亮度；不是LUT/13项或方向问题。
- **修复**：CameraScreen.beautySheet加presentationBackgroundInteraction(.enabled(upThrough:.large))，面板背景纯黑；不改stack、图像算法和原本布局。系统API依据：[Apple WWDC23 Inspectors in SwiftUI](https://developer.apple.com/videos/play/wwdc2023/10161/)。
- **证据**：同模拟器固定样片/同我的理光正片/强度1，打开面板与关闭面板的900×450可见取景区域逐分量比较，旧面板平均差105.93/max122，新面板平均0/max0；脚本/tmp/okmoment-compare-panel.swift，截图docs/ui-mock/personal-recipes-20261110/04-undimmed-strength.png。构建与严格签名成功、18Pro/Duo更新并正常启动；用户回复“现在清楚了，打开面板不变灰”，按该问题关闭。


## BUG-009：GitHub私有仓库报Repository not found（已关闭）

- **日期**：2026-11-14
- **现象**：远端KhyronLu/ok-moment已有私有仓库，git fetch/push却一直报Repository not found。
- **根因**：git credential fill实际从osxkeychain拿到OdilerCai；REST /user核验同名。KhyronLu的已授权CLI登录另存于系统钥匙串，但Git未使用它，且CLI二进制不在可用PATH。单纯切浏览器或gh活动账号不会自动替换Git原helper。
- **修复**：从GitHub官方release安装CLI2.104.0并验证checksums，使用现有KhyronLu keyring登录。本项目设置GitHub username和helper至该CLI，复核git credential fill解析KhyronLu、REST身份/目标private=true/push=true，再fetch和非强制push。用户同时授权切提交身份，使用API核实账号ID的noreply邮箱，历史作者不改。
- **验证**：功能分支推送成功，main从c7ed885快进至ef09f40，无远端独有提交、无force；新克隆与最终SHA复核见最新交接。个人Team仅工作区、不入Git，未存储或输出令牌。无需重新OAuth授权或更改仓库可见性。
