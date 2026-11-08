# OK Moment · iOS 原生 V0

选择一台「相机」，实时查看风格，快门保存完整工作原图与参数栈，再将成片写入系统相册。回看时始终从原图重算，可以恢复拍摄时参数。

Swift / SwiftUI · AVFoundation · Core Image + Metal · iOS 17+ · iPhone 后置相机、竖屏。本地运行，无账号、云端出片、社区或商业美颜 SDK。

## 新界面示意（2026-11-08）

给 Odile 的 [四张静态界面与预览方法](docs/ui-mock/README.md) 已放入 `docs/ui-mock/`；双击其中 `index.html` 可并排查看原设计稿。按后续“先接入 App 看一下”的要求，真实取景页现已采用全屏预览、底部相机胶囊与大快门、左缩略图/右设置；回看为大图、四项滑杆、恢复/导出/完成，偏好默认折叠美颜。

轻点左侧缩略图回看最近一张；长按可进入「全部照片」。回看左上垃圾桶会弹出删除确认：仅删除 App 内这一条原图及参数，已导出到系统相册的照片保留。保存/导出期间禁止重复操作，删除后刷新缩略图与列表，最后一张删除后显示空态。数据模型与存储目录结构不变。

### 方向修复：滤镜版真机确认（2026-11-08）

提交`70a8b7e`安装后，用户明确确认“预览、回看、相册都正常”。本次方向问题按当前屏竖持范围关闭；这是真机用户反馈，不是构建推断。不扩展为横屏、所有内外屏组合、后台恢复或帧率/发热已验收。

最新用户约束：只支持Portrait、只后置、仅保证当前取景屏竖持时的取景/实景/成片方向。此前四方向及窗口兼容尝试未通过用户验收，已停止；`Info.plist`只声明Portrait，不含`UIRequiresFullScreen`，不再使用iOS27/`effectiveGeometry`旋转特例，也不做横屏布局。

用户已确认系统预览竖持正常，但固定90°的Metal及CG对照均错误。实际系统角在竖向布局为0°/180°，用户已明确授权改用系统计算角度。默认启动恢复Metal实时滤镜、强度/13项调色与快门；仅在视频/照片connection应用角度，后摄不镜像。

**方向路径**：会话启动且真实MTK layer挂到window后，RotationCoordinator只提供系统preview角给CameraController。sessionQueue将该角写入VideoDataOutput connection；快门冻结同一已应用角写入PhotoOutput connection。未绑定或角度尚未应用时暂停渲染/禁拍，重新启动后重新应用。FrameStore不携带角度；`orientedPreviewSource`/`CIImage.oriented`和角差裁切保持删除。CI/Metal仅缩放、滤镜及aspect-fill，`isFlipped=true`仅定义行序。原图仍是相机原始JPEG，回看/导出只按EXIF解码一次。原图、快照和存储格式不变。

**阶段2验收**：在iPhone Duo当前取景屏竖持，对准“上↑ / 左←”；文字可读、“上”朝天花板、左右不镜像。冷启动与后台返回各检查一次，切滤镜/拖强度并拍两张，检查回看、修改参数重烘焙与系统相册同向。失败时比对系统提供角、连接实际角、原始帧与显示；不加设备/版本特例，不恢复CI旋转。自动化包含竖向非对称四色buffer的Metal/CG对照及EXIF 1/3/6/8的JPEG导出/再导出/回看一次解码，不能替代本项真机验收。

仅Debug可用`--native-preview`回到阶段1系统PreviewLayer对照（停用滤镜/快门）。正常模式同样等待真实显示层与会话就绪，但系统角只控制connection，不进入滤镜算法。`--orientation-diagnostics`只打印日志，不改变画面路径。

### 后摄倍率（2026-11-08）

按用户追加要求，取景页在滤镜列表上方增加 **0.5× / 1× / 2×** 小按钮（具体广角倍率与入口按设备能力显示）。点选即切换采集倍率，选中态高亮；默认1×。主摄按钮重复轻点按 **1× → 35mm → 50mm → 1×** 循环，0.5×/2×独立保留；0.5×按钮不带“广角”文字。35/50mm使用iOS26+物理主摄的系统nominal等效焦距换算数字裁切；缺少此元数据的旧系统不伪造毫米档位，仍可选1×/2×。此处“广角”指超广角镜头，1×仍为主摄；2×可能是数字裁切，不宣称独立光学镜头。没有超广角的设备不显示虚假的0.5×。

优先使用后置虚拟双广角/三摄，让AVFoundation协调镜头；按系统显示倍率换算 `videoZoomFactor`，不把虚拟设备原生1误标为主摄1×。35/50mm及其他倍率点选用AVFoundation原生ramp连续过渡（本App目标约0.25秒，非Apple私有动画参数）；变焦期间禁快门，停止/中断会取消并同步状态。快门处理期间禁止切换倍率。原图保存当前镜头/倍率实际采集到的完整图像；倍率是拍摄设置，不是可在旧原图上恢复视野的EditStack参数，原模型与存储目录不变。

目标手机实读为DualWide，显示倍率乘数0.5：0.5×/1×/2×分别对应原生因子1/2/4；用户已确认焦距循环正常。连续变焦手感、三档成片构图、切镜稳定性及fps仍待验收；BUG-005已按当前屏竖持的用户反馈关闭。

## 新滤镜与实时调节（2026-11-08）

相机列表新增 **富士 NC、富士 CC、理光负片、理光正片**，原来的日杂/冷青/暖胶片仍保留。左右滑动底部胶囊选择；四款新滤镜默认强度 100%，直接呈现交付包的风格。它们是用户提供的试用近似风格，不代表富士/理光原厂成片复现。

取景底栏选择「强度 / 色温 / 颗粒 / 褪色」，拖动下方滑杆即可实时更新视频流；快门保存当时的参数。返回同一相机的偏好页不会清掉本次调节，切换相机恢复该相机默认参数。回看同样边拖边刷新，不再等待停止滑动；只保持一个渲染任务在途，避免旧画面排队。

新增 LUT 来自 `ColorStyleKit-iPhone-20261108.zip`，保留 65³、red-fastest Float32 RGBA 和四面体插值，文件名含版本 `colorstyle_20261108_`。完整 SHA 校验通过后加载；新配方通过 JSON 配置，旧配方/原图/拍摄快照和 Metal 显示方向边界不变。详见 [接入合同与验证](docs/colorstyle/README.md)。

## 13 项调色（2026-11-08）

取景与回看增加「风格 / 调色」切换，调色提供13项选择与单滑杆；重置只清除这13项。参数写入现有tweaks命名空间，原图与拍摄快照不变。阶段2已恢复取景调色，回看与演示仍可用。来源、实现与跨GPU精度界限见 [13项接入说明](docs/color13/README.md)。自动化通过不代表真机实时性能与大图导出已验收，最新结果见项目进度。

## 用 Xcode 跑真机

1. 用支持目标 iOS 版本的 Xcode 打开 `OKMoment.xcodeproj`，选择 `OKMoment` scheme。
2. 在 App target 的 **Signing & Capabilities** 选择自己的 Team，并把 Bundle Identifier 改成自己的唯一标识。测试 target 的标识也应保持唯一。工程不包含开发团队或签名凭证。
3. 连接运行 iOS 17+ 的 iPhone，信任电脑并开启系统要求的开发者模式，在 Xcode 选择该设备后运行。
4. 首次进入会说明相机用途；授权后显示实时取景。第一次导出成片时申请相册「仅添加」权限。
5. 拍摄后进入回看，调整「相机强度」「色温」「额外颗粒」「额外褪色」，参数自动保存在本机；点「完成」会等待参数保存。用「恢复拍摄时参数」还原，用「导出当前成片到相册」另存成片。

工程已经生成，无须安装第三方包或 XcodeGen。新增 Swift 文件或 bundle 资源后，可执行：

```sh
python3 scripts/generate_project.py
```

生成器会重写工程和共享 scheme。重新生成后检查个人 Team、Bundle Identifier 和启动参数；生成器中的默认标识不会自动继承 Xcode 的手动修改。

无相机时可在 **Edit Scheme → Run → Arguments Passed On Launch** 添加 `--demo`。它使用固定合成静物插画，支持切换配方、模拟试拍、回看和参数持久化。模拟器仍需在 Xcode 安装相应 iOS Runtime；演示模式不能验证 AVFoundation 采集、相机权限或真机帧率。

## 修改 JSON 调色

编辑 `OKMoment/Resources/cameras.json`，重新构建并运行即可更新。V0 从 bundle 加载配置，没有在线下载或运行中监视文件。

```json
{
  "id": "nichi_magazine",
  "name": "日杂",
  "lutName": null,
  "warmth": 0.25,
  "contrast": -0.1,
  "fade": 0.15,
  "grain": 0.08,
  "vignette": 0.1,
  "defaultStrength": 0.65,
  "beauty": { "smooth": 0.15, "slimFace": 0, "brighten": 0 }
}
```

| 参数 | 范围与含义 |
| --- | --- |
| `id` / `name` | 非空；`id` 必须唯一且应保持稳定 |
| `warmth` / `contrast` | -1…1；暖冷倾向 / 对比偏移 |
| `fade` / `grain` / `vignette` | 0…1；褪色 / 颗粒 / 暗角 |
| `defaultStrength` | 0…1；创建拍摄参数栈时的配方强度 |
| `beauty` | 各项 0…1；配方默认值，个人覆盖另存 |
| `lutName` | `null`、通用 `.cube`，或本次有版本与校验清单的 `.rgba32f` 文件名 |

首批日杂、冷青、暖胶片均使用 `lutName: null`，继续保留参数近似风格；新接入的四款另用实际 65³ LUT。复制 JSON 对象并修改唯一 ID、名称和数值即可增加第四、第五台相机，无须改 Swift。缩略图会用同一幅合成样片按配方烘焙。

LUT 解析器支持 **32³ / 64³、输入 domain 为 0…1 的 `.cube`**，目前不支持 PNG LUT。将文件放入 `OKMoment/Resources/` 并重新生成工程，设置例如 `"lutName": "my-film-v1.cube"`。通用 `.cube` 无效、缺失或不支持时回退到参数效果。本次 ColorStyle 资源另走严格校验：已知资源丢失或 SHA 不符时提示错误，历史记录的回看/导出同样校验。旧拍摄记录保存配方数值快照，快照不会复制 LUT 字节；更新 LUT 时使用新版本文件名并保留旧文件，避免旧照片重算时风格改变。

`recipeStrength` 只混合配方效果；个人 beauty 与额外 tweaks 独立应用。将强度归零不会同时清除个人 beauty 或 tweaks。

## 非破坏存储

App 沙盒内的 `Library/Application Support/OKMoment/`：

```text
Captures/<UUID>/original.img
Captures/<UUID>/capture.json
Preferences/recipe-preference.json
Preferences/beauty-preference.json
```

`original.img` 保留 AVFoundation 返回的未应用配方图像数据；当前采集为 JPEG，不是 RAW 或线性传感器数据。`capture.json` 包含当前 `stack`、拍摄快照 `capturedStack`、配方快照 `recipeSnapshot` 和创建时间。回改只更新当前参数，原图和拍摄快照保持不变。

取景画面按屏幕比例填满，拍摄时将比例记入 `stack.tweaks.cropAspect`，导出按相同构图居中裁切；沙盒原图仍完整保留。实时视频与高分辨率照片共用调色算法，但曝光时刻、采集分辨率与图像处理可能造成差异，需要真机对比。

快门先提交本地原图与参数，再请求相册权限及导出。拒绝相册添加权限不会丢失本地记录，可在回看中重试导出。清空偏好不删除照片。系统相册中的每次导出是一张新成片，本地记录保留可编辑参数；卸载 App 会移除其沙盒。

## 实现边界

- Core Image 使用 Metal 支持的 `CIContext`，取景渲染到 `MTKView`；当前是多滤镜链，尚未合并成单 pass 着色器。
- 目标 30 fps、验收下限 24 fps；尚无真机帧率、发热或功耗测量结果。
- `smooth` 是全图轻量降噪，不做皮肤识别；`brighten` 为轻微整体提亮；`slimFace` 仅保存数值，V0 不改变脸型。
- 按用户追加要求，仅开放后摄主摄/超广角与1×/2×倍率选择；不实现前置、其他手动多镜控制、Live Photo、RAW、专业手动模式、Agent 或灵感推荐。只保留 `Intent → EditStack.delta` 注释接口。

## 工程与验证

`Camera/` 管采集和权限，`Pipeline/` 管共用调色与渲染，`Recipe/` 管 Codable 模型和 JSON 校验，`Storage/` 管本地持久化与 Photos，`UI/` 管中文 SwiftUI 页面。

```sh
# macOS 上实际执行共享模型、Core Image、LUT 与持久化测试
bash scripts/test_core.sh

# 无签名编译；不能替代真机运行
xcodebuild -project OKMoment.xcodeproj -scheme OKMoment \
  -configuration Debug -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

2026-11-07 共享核心测试 18 项全部通过（包含真实 Metal GPU 方向回归）；iOS Simulator Debug、generic iPhone Release 无签名构建及 Simulator XCTest `build-for-testing` 均通过。构建环境尚无可运行的模拟器 Runtime，也未连接 iPhone；尚未运行 iOS 测试或验证 UI、真机采集和实际帧率。其余构建记录见 `docs/.ai/project-progress.md`。

2026-11-08 新增滤镜与实时调节：macOS 核心 29 项、iOS Simulator 33 项通过，包含四款参考 PNG、实际 Metal 核 Float32 黄金点、sRGB 半强度、P3、非零裁剪和连续拖动更新；签名构建通过。以上自动化检查不代表真机 fps 或滤镜审美已验收。

### 真机验收清单

- [ ] 倍率：0.5×广角/1×/2×的视野依次收窄，选中态与画面一致；每档拍照比较取景、回看和相册构图，连续切换后立即拍摄也要核对。无超广角设备不显示广角入口。

- [ ] 首装中文权限说明；相机允许后预览正常，拒绝后有可恢复入口。
- [ ] 在原三款与新四款间连续切换，并连续拖动强度/色温/颗粒/褪色时检查画面更新；记录设备、系统、稳定 fps、发热和卡顿；达到至少 24 fps。
- [ ] 对照快门前构图与导出图，确认方向、裁切与风格近似一致。
- [x] 当前屏竖持方向：70a8b7e滤镜版安装后，用户确认预览、回看、相册均正常。
- [ ] 方向扩展回归：带「UP ↑ / LEFT ←」及不同颜色四角目标，分别记录冷启动、后台返回、修改参数重烘焙后的方向结果；这些细分步骤尚无逐项反馈，不从上述确认外推。
- [ ] 拒绝相册权限后仍能回看本地照片；授权后可重新导出。
- [ ] 同一原图调整强度、暖度、颗粒和褪色得到不同成片；恢复按钮回到拍摄参数。
- [ ] 杀进程重开后，记录、修改参数、上次配方与个人 beauty 仍在。
- [ ] 进入后台再回前台后，相机恢复；重复快门及页面切换无崩溃。
- [ ] 清空偏好后回到默认值，既有照片与拍摄快照不受影响。
- [ ] 删除：回看点垃圾桶再取消，记录仍在；快速改参后确认删除，列表和最近缩略图刷新，重启不复活；最后一张删除后为空态；其他记录、偏好和系统相册副本不受影响。

代码仓库：[KhyronLu/ok-moment](https://github.com/KhyronLu/ok-moment)（私有，访问需要相应权限）。


## 新增 13 项调色（阶段1原生预览暂不显示效果）

取景/回看增加“风格 / 调色”切换；调色横向选择曝光、鲜明、高光、阴影、对比度、亮度、黑点、饱和度、自然饱和度、色温、色调、锐度、清晰度，再拖同一滑杆。“清空调色”只清13项；“恢复拍摄时参数”恢复整个capturedStack。阶段1只显示原生相机，所以取景调色入口暂禁用；回看和演示模式可以验证这套算法，待方向通过再开实时Metal。

参数用原EditStack.tweaks里的`paji13.*`保存，11颜色项p=0.5中性、锐度/清晰度p=0，原键与旧记录含义不变。共用Metal多pass在recipe/个人beauty/旧tweaks之后执行，从固定原图或当前帧重算。实现、来源、跨GPU精度边界见[13项调色接入说明](docs/color13/README.md)。不宣称与原厂Paji逐像素全等，未新增RAW或云处理。
