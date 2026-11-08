# ColorStyle 试用滤镜接入

日期：2026-11-08。来源：用户提供的 `ColorStyleKit-iPhone-20261108.zip`，包版本 `2026.11.08-trial.1`。只接入普通照片显示风格，不接 RAW、示例 App、云端或额外相机功能。原包说明保存在 [upstream-README.txt](upstream-README.txt)，作为来源合同参考。

## 资源与基线

- 四款：富士 NC / CC、理光负片 / 正片；每款 65³ little-endian Float32 RGBA，red fastest，alpha 为 1。
- `OKMoment/Resources/colorstyle_20261108.json` 保留源合同与 SHA；四个二进制与源包逐字节一致，只有文件名加版本前缀。包内 MANIFEST 的全部 46 个文件条目已验证。
- `cameras.json` 的新四款 defaultStrength=1，额外 warmth/contrast/fade/grain/vignette 与 beauty 默认全 0；个人 beauty 覆盖仍独立生效。旧三款值不改。
- 不覆盖这些资源。后续更新要新增版本文件名和配方 ID，保留旧资源供 recipeSnapshot 重算。CaptureRecord、EditStack、存储结构不变。

## 调色路径

`ImagePipeline` 保持现有 encoded sRGB 工作空间；新风格保留原图 profile 和视频颜色附件，由 CI 转换后进入 `ColorStyleProcessor`。这一步用 `CIImageProcessorKernel` 在 CI 提供的 command buffer 编码独立 Metal 四面体查表，原始 LUT 为不可变 MTLBuffer，输入和输出请求 RGBAf；不创建可变复用成片纹理，不自行 commit / wait。后续原有强度混合、个人 beauty 和 tweaks 继续独立应用。裁剪时处理 input/output region 偏移，不增加旋转或镜像。

旧配方仍走原解码/调色路径，保留旧照片重算基线。新资源在 picker 加载与历史照片回看/导出时严格校验；缺失或损坏不能静默导出原色。

与原包的边界：原包 GPU 先将输入量化为 RGBA8；本接入在色彩转换后保留浮点到强度混合，最终再量化导出。因此对 P3/视频连续色值不承诺与原包逐码值一致。当前 iOS 普通照片路径的 8bit sRGB 黄金 PNG 已逐像素一致；既不是原厂相机色差验收，也不是 RAW/HDR 管线。

## 验证证据

- `bash scripts/test_core.sh`：29 项通过。
- iOS 27.2 Simulator XCTest：33 项通过。
- 四款 96×64 黄金 PNG：macOS / iOS Simulator 最大 8bit 分量误差均为 0。
- 生产 Metal compute 核直接测试 2569×4 个独立黄金 Float RGB 点：最大误差约 6.86e-7，阈值 2e-6。直接核测试区别于 CI 图像导入路径；iOS 对浮点图像的中间精度会有差别。
- 8bit 黄金点的半强度按未量化 oracle 求 `(input + look)/2`，最终像素误差不超过 1 码值；另测强度零、P3 真正转色、原图参数回改还原、非零裁剪、资源损坏、持续拖动更新及删除/flush 竞态。
- 日志：`/tmp/okmoment-colorstyle-final-core.log`、`/tmp/okmoment-colorstyle-ios-tests.log`、`/tmp/okmoment-colorstyle-final-device.log`；临时日志可能被清理。
- 实机待确认：七款切换和连续拖动的实际 fps/发热，取景/回看/成片视觉、拍照即保存滑杆值。此前的方向修复已由用户确认，但新滤镜上机仍需现场看效果。

## 文件入口

- `Pipeline/ColorStyleLUT.swift`：校验、只读 LUT 缓存、Metal 四面体核与 CI 接入。
- `Pipeline/ImagePipeline.swift`、`FilteredCameraPreview.swift`：选择对应颜色输入路径，保留共同显示边界。
- `UI/CameraScreen.swift`、`CaptureModel.swift`：拍摄前实时参数。
- `UI/ReviewModel.swift`、`ReviewScreen.swift`：持续拖动时只处理最新参数。
- `Tests/ColorStyleTests.swift`、`LiveAdjustmentTests.swift`、`Tests/Fixtures/ColorStyle/`：实际资源与交互回归。
