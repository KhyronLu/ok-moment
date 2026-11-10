# OK Moment · iOS 原生 V0

选择一台「相机」，实时查看风格，快门保存完整工作原图与参数栈，再将成片写入系统相册。成片从原图与参数重算，保留拍摄时快照；当前临时本卷只查看和导出。

Swift / SwiftUI · AVFoundation · Core Image + Metal · iOS 17+ · iPhone 后置相机、竖屏。本地运行，无账号、云端出片、社区或商业美颜 SDK。

## 拍照首页（2026-11-10）

[当前模拟器实屏与预览方法](docs/ui-mock/home-20261110/README.md)包含首页、强度、本卷与大图截图。

按本轮文字设计说明实现普通竖屏布局（未收到 `01-home-camera-iphone.jpg`）：安全区内小标题、中央滤镜取景、取景下沿五格同景缩略图；下方独立黑色快门行，左侧快门、中间状态胶囊、右侧 Inspiration；底栏只保留「拍照 / 修图」。旧版静态稿保存在 [历史 UI 示意](docs/ui-mock/README.md)，不再代表当前首页。

- 五个配方固定为 **Portra / CCD / GR / Chrome / Mono**，默认 GR；白框和小圆点表示当前选择。它们是 App 风格名，并非相机或胶片的原厂复刻。Portra/GR/Chrome 复用已接入 LUT，CCD 使用参数近似，Mono 使用新增 32³ 灰阶 LUT；旧 LUT 资源保留，历史照片继续按 recipeSnapshot 重算。
- 状态胶囊可调实时配方强度和瘦脸偏好。按用户确认，**瘦脸仅保存数值，明确标为「待开放」**。已有 smooth/brighten 个人值仍同用于取景和成片，切配方不覆盖 beauty。
- 点击取景对焦/测光，上下拖动调硬件曝光补偿（EV）；按设备能力开放，不改变照片方向策略。保留 0.5×、主摄焦距循环及 2×。
- 快门先保存原图与参数，留在拍照页继续拍摄；成片按顺序后台导出相册。拒绝相册权限仍保留本卷记录。
- 「修图」目前进入临时本卷：网格、大图、导出 JPEG/HEIF、确认删除。当前不显示正式调节面板或修改记录。删除只影响该 App 内原图及参数，系统相册副本保留；正在导出的记录须导出结束后才能删除。
- 两处灵感入口共用「即将开放」。菜单仅含本卷与取景推荐开关，没有偏好完整页、灵感库或 Agent。

### 本地取景推荐

默认开启，开关用 UserDefaults 持久化。Vision 人脸/分类及亮度、饱和度、对比度统计使用最长边 256px 图像，初始 1.5Hz；分类标识核对过系统支持清单。保守规则依次映射人像→Portra、鲜明自然/食物→Chrome、街景建筑→GR、低饱和光影→Mono、明确日常场景→CCD。不确定时不推荐，实际场景命中质量仍需真机评估。

稳定约一秒且与当前配方不同，才显示短胶囊与小星标。接受只切配方；关闭/侧滑后，同类别不再提示，直到另一类别稳定出现。关闭总开关会停止提交识别任务，已经执行的旧结果不会发布。推荐不自动选配方、不写参数栈、不参与快门流程，全部本地执行。

五张缩略图共用一帧、最长边 128px、初始目标 15fps，独立低优先级队列且仅一个批次在途；识别用另一条低优先级队列。主预览连续两个窗口低于 24fps 时，辅助预算逐级降至缩略图 10/6/3fps、96px与识别 1Hz/暂停；稳定恢复后逐级恢复。这个降级是临时性能折中，不能写成真机验收已达标。滤镜和轻美颜不会被静默移除。

Debug 启动参数 `--viewfinder-diagnostics` 每秒记录主预览 fps（成功 GPU 完成且去除重复相机帧）、五图批次刷新率、实际识别 Hz、耗时及目标预算。`--demo` 仅用固定合成样片显示五个风格，不伪造推荐或实时性能。

### 方向修复：滤镜版真机确认（2026-11-08）

提交`70a8b7e`安装后，用户明确确认“预览、回看、相册都正常”。本次方向问题按当前屏竖持范围关闭；这是真机用户反馈，不是构建推断。不扩展为横屏、所有内外屏组合、后台恢复或帧率/发热已验收。

最新用户约束：只支持Portrait、只后置、仅保证当前取景屏竖持时的取景/实景/成片方向。此前四方向及窗口兼容尝试未通过用户验收，已停止；`Info.plist`只声明Portrait，不含`UIRequiresFullScreen`，不再使用iOS27/`effectiveGeometry`旋转特例，也不做横屏布局。

用户已确认系统预览竖持正常，但固定90°的Metal及CG对照均错误。实际系统角在竖向布局为0°/180°，用户已明确授权改用系统计算角度。默认启动使用Metal实时滤镜、强度与快门（13项算法保留，当前首页不展示其面板）；仅在视频/照片connection应用角度，后摄不镜像。

**方向路径**：会话启动且真实MTK layer挂到window后，RotationCoordinator只提供系统preview角给CameraController。sessionQueue将该角写入VideoDataOutput connection；快门冻结同一已应用角写入PhotoOutput connection。未绑定或角度尚未应用时暂停渲染/禁拍，重新启动后重新应用。FrameStore不携带角度；`orientedPreviewSource`/`CIImage.oriented`和角差裁切保持删除。CI/Metal仅缩放、滤镜及aspect-fill，`isFlipped=true`仅定义行序。原图仍是相机原始JPEG，回看/导出只按EXIF解码一次。原图、快照和存储格式不变。

**阶段2验收**：在iPhone Duo当前取景屏竖持，对准“上↑ / 左←”；文字可读、“上”朝天花板、左右不镜像。冷启动与后台返回各检查一次，切滤镜/拖强度并拍两张，检查回看、修改参数重烘焙与系统相册同向。失败时比对系统提供角、连接实际角、原始帧与显示；不加设备/版本特例，不恢复CI旋转。自动化包含竖向非对称四色buffer的Metal/CG对照及EXIF 1/3/6/8的JPEG导出/再导出/回看一次解码，不能替代本项真机验收。

仅Debug可用`--native-preview`回到阶段1系统PreviewLayer对照（停用滤镜/快门）。正常模式同样等待真实显示层与会话就绪，但系统角只控制connection，不进入滤镜算法。`--orientation-diagnostics`只打印日志，不改变画面路径。

### 后摄倍率（2026-11-08）

按用户追加要求，取景页在滤镜列表上方增加 **0.5× / 1× / 2×** 小按钮（具体广角倍率与入口按设备能力显示）。点选即切换采集倍率，选中态高亮；默认1×。主摄按钮重复轻点按 **1× → 35mm → 50mm → 1×** 循环，0.5×/2×独立保留；0.5×按钮不带“广角”文字。35/50mm使用iOS26+物理主摄的系统nominal等效焦距换算数字裁切；缺少此元数据的旧系统不伪造毫米档位，仍可选1×/2×。此处“广角”指超广角镜头，1×仍为主摄；2×可能是数字裁切，不宣称独立光学镜头。没有超广角的设备不显示虚假的0.5×。

优先使用后置虚拟双广角/三摄，让AVFoundation协调镜头；按系统显示倍率换算 `videoZoomFactor`，不把虚拟设备原生1误标为主摄1×。35/50mm及其他倍率点选用AVFoundation原生ramp连续过渡（本App目标约0.25秒，非Apple私有动画参数）；变焦期间禁快门，停止/中断会取消并同步状态。快门处理期间禁止切换倍率。原图保存当前镜头/倍率实际采集到的完整图像；倍率是拍摄设置，不是可在旧原图上恢复视野的EditStack参数，原模型与存储目录不变。

目标手机实读为DualWide，显示倍率乘数0.5：0.5×/1×/2×分别对应原生因子1/2/4；用户已确认焦距循环正常。连续变焦手感、三档成片构图、切镜稳定性及fps仍待验收；BUG-005已按当前屏竖持的用户反馈关闭。

## 已有调色能力与兼容性

ColorStyleKit 65³ Float32 LUT 与四面体插值保留，来源与校验见 [滤镜接入合同](docs/colorstyle/README.md)。Paji 13 项算法与 `paji13.*` 参数兼容保留，来源及跨 GPU 精度边界见 [13 项接入说明](docs/color13/README.md)。本轮只重做拍照与临时本卷，不展示旧正式编辑器/偏好页，不改变历史记录的重算含义。

## 用 Xcode 跑真机

1. 用支持目标 iOS 版本的 Xcode 打开 `OKMoment.xcodeproj`，选择 `OKMoment` scheme。
2. 在 App target 的 **Signing & Capabilities** 选择自己的 Team，并把 Bundle Identifier 改成自己的唯一标识。测试 target 的标识也应保持唯一。工程不包含开发团队或签名凭证。
3. 连接运行 iOS 17+ 的 iPhone，信任电脑并开启系统要求的开发者模式，在 Xcode 选择该设备后运行。
4. 首次进入会说明相机用途；授权后显示实时取景。第一次导出成片时申请相册「仅添加」权限。
5. 拍摄后留在拍照页；点「修图」进入本卷查看和导出。当前临时本卷没有参数调节面板，原始文件与参数快照仍保留。

工程已经生成，无须安装第三方包或 XcodeGen。新增 Swift 文件或 bundle 资源后，可执行：

```sh
python3 scripts/generate_project.py
```

生成器会重写工程和共享 scheme。重新生成后检查个人 Team、Bundle Identifier 和启动参数；生成器中的默认标识不会自动继承 Xcode 的手动修改。

无相机时可在 **Edit Scheme → Run → Arguments Passed On Launch** 添加 `--demo`。它使用固定合成静物插画，支持五配方、模拟试拍、本卷和偏好数值持久化。模拟器仍需在 Xcode 安装相应 iOS Runtime；演示模式不能验证 AVFoundation 采集、相机权限或真机帧率。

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

上面的日杂 JSON 仅演示参数格式。当前产品固定五项及其 ID；调整 JSON 可改色感，不能新增第六项或改掉推荐映射所用 ID。主画面实时缩略图使用同一取景；演示模式使用同一合成样片。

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

快门先提交本地原图与参数，再请求相册权限及导出。拒绝相册添加权限不会丢失本地记录，可在本卷中重试导出；拒权提示提供设置入口。系统相册中的每次导出是一张新成片，本地记录保留可编辑参数；卸载 App 会移除其沙盒。

## 实现边界

- Core Image 使用 Metal 支持的 `CIContext`，取景渲染到 `MTKView`；当前是多滤镜链，尚未合并成单 pass 着色器。
- 目标 30 fps、验收下限 24 fps；尚无真机帧率、发热或功耗测量结果。
- `smooth` 是全图轻量降噪，不做皮肤识别；`brighten` 为轻微整体提亮；`slimFace` 仅保存数值，V0 不改变脸型。
- 按用户追加要求，仅开放后摄主摄/超广角与1×/2×倍率选择；不实现前置、其他手动多镜控制、Live Photo、RAW、专业手动模式、Agent 或灵感库；只增加本轮明确要求的本地取景配方推荐。只保留 `Intent → EditStack.delta` 注释接口。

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

### 本轮真机验收清单（iPhone 18 Pro）

用户指定本轮使用 iPhone 18 Pro；此前 Duo 的方向反馈不替代新设备验收。需要连接时由开发会话通知，勿把模拟器当作实体手机。

- [ ] 记录设备型号、系统版本、测试时长及发热；普通竖屏安全区、五缩略图、独立快门行和双底栏均不重叠。
- [ ] 冷启动/后台返回/本卷返回，竖持对准「上↑ / 左←」，预览正向且不镜像；连续拍两张核对本卷与相册方向、裁切、风格。保持系统角只写 connection，禁止增加 CI 旋转或设备特例。
- [ ] 连续切五配方、拖胶囊中的强度，取景即时变化；瘦脸只存数值且标待开放，换配方不覆盖个人 beauty。
- [ ] 主预览 ≥24fps；同时记录 Viewfinder 日志中的主预览 fps、缩略图 fps、识别 Hz 与耗时。分别开启/关闭推荐各测至少 30 秒，标明是否触发降级；未达标先记录真实数字再调整辅助负载。
- [ ] 人像/彩色食物或风景/街景/暗光/室内日常：稳定后才出现推荐、推荐非当前项、不自动切换、接受保留 beauty、关闭当前类别不复现、明显换类可恢复；关闭总开关后无识别/星标/胶囊。
- [ ] 对焦点对应实际主体，拖动 EV 明暗连续变化；不支持的设备能力有明确提示。连续点按后立刻长拖，提示不会被旧定时器清除。
- [ ] 0.5×/1×/35mm/50mm/2×构图与连续变焦正常，变焦结束后可立即拍照。
- [ ] 快门后留首页，可继续拍；拍摄中切本卷或回来不丢记录、不重复记录；推荐未就绪也能拍。
- [ ] 首次中文权限；拒相机可到设置恢复；拒相册不丢本卷，授权后从本卷重新导出。分别导出 JPEG/HEIF 并核对方向与实际格式。
- [ ] 删除先取消再确认：只影响目标本地记录，其他照片、偏好及相册副本保留；导出中禁止删除，删除不会触发迟到的自动导出。
- [ ] 杀进程重开：本卷、上次配方、个人 beauty、推荐开关仍在。灵感入口仅显示即将开放。

代码仓库：[KhyronLu/ok-moment](https://github.com/KhyronLu/ok-moment)（私有，访问需要相应权限）。构建、测试与实际安装状态见 `docs/.ai/project-progress.md`，不得把编译成功描述为真机性能通过。
