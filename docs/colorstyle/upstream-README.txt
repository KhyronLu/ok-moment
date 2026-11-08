ColorStyleKit：iPhone 实时预览 + 相册风格接入包
版本：2026.11.08-trial.1；核对日期：2026-11-08 America/Los_Angeles

交给 App 开发方后，先把此目录作为本地 Swift Package 加入 Xcode。
不需要 Python 后端、联网服务或原项目目录。运行时只有 Apple 系统框架和包内资源。
支持 iOS 16+；附带 macOS 13+ 的核心库验证入口。

一、这次接入的具体内容

风格 ID          名称                          资源
fuji_nc          富士 NC / Classic Neg.         65³ 3D LUT
fuji_cc          富士 CC / Classic Chrome       65³ 3D LUT
ricoh_neg        理光 Negative Film / 负片       65³ 3D LUT
ricoh_posi       理光 Positive Film / 正片       65³ 3D LUT

四种风格均来自现有网页的“普通照片”路径：
outputs/style_release/srgb_input_v2_20261021_provisional
每张原表先通过原有合同和 model_card SHA 校验，再转成 Float32 RGBA 二进制。
未重新拟合、未换 LUT、未把 RAW LUT 错接到 iPhone 预览上。

重要范围：原模型仍是 provisional 试用候选，未完成正式风格发布验收。
本包通过的是移植工程数值验证，不会将原模型升级为“正式验收通过”。
在 iPhone 的已显影 RGB 上属于近似风格，不能声称恢复出富士/理光原厂成片。
当前 RAW 路径的 Fuji NC 新残差、高光保护、逐照片 Ricoh tone、相机菜单、镜头校正等，
并没有包含在这些普通照片 LUT 中。完整区别和后续迁移入口见 RAW_MIGRATION.txt。

二、几个容易混淆的名词

1. 3D LUT / 65³：红、绿、蓝三个坐标轴，每轴 65 个节点，总计 274625 个节点。
2. 四面体插值：输入落在节点之间时，用所在四面体的四个顶点计算结果。
3. 三线性插值：同样可用在 3D LUT 上，但使用小立方体的八个顶点。
4. 三次多项式：拟合函数的次数，与 LUT 的维数和插值方式是不同的概念。

当前网页普通照片的四款风格：65³ 表 + 四面体插值。
Fuji NC/CC 的原模型卡分别记录 poly3_sqrt_smooth1 / poly3_sqrt_smooth3，之后导出成表。
当前网页 RAW 的 F-Log2 表查找使用 fast_trilinear，不能混称两条路径都使用四面体。
本包延续普通照片路径，不新增“三次插值”或硬件默认三线性替代。

三、文件入口

Package.swift                         本地 Swift Package；向 iOS App 只添加 ColorStyleKit library
Sources/ColorStyleKit/StyleLUT.swift   风格枚举、合同/SHA 检查、CPU 四面体参考实现
Sources/ColorStyleKit/MetalStyleEngine.swift
                                      Metal LUT 缓存、色彩转换、可复用帧纹理
Sources/ColorStyleKit/PhotoProcessor.swift
                                      JPEG/HEIC/PNG/TIFF 解码、EXIF、缩略图、JPEG 导出
Sources/ColorStyleKit/Resources/       4 个 LUT 二进制、styles.json、Metal shader
Examples/CameraPreviewController.swift
                                      后置相机、竖屏、720p/30fps 目标的实时预览示例
Examples/ColorStyleDemoApp.swift       SwiftUI 两页示例：实时 + 相册选择/预览/全尺寸保存
Tests/ColorStyleKitTests/              给 Xcode 运行的 XCTest 和合成对照图
Validation/main.swift                 不依赖 XCTest 的 macOS 验证程序
validation-macos.json                 本次实际 Mac GPU / CPU 验证结果
Reference/python_reference.py         可独立运行的 NumPy/Pillow 数值参考
Reference/OriginalLUTs/               原始 .cube 和 model_card，保留候选状态与来源
Reference/SourceSnapshot/             原项目只读源码快照，用于解释当前路径；不是独立 RAW SDK
Reference/source_manifest.json        本次读取源文件的 SHA256
MANIFEST.sha256                       整个交接包的内容校验清单（不包含该清单本身）

四、最快启动示例

1. 用完整 Xcode 新建 iOS / App / SwiftUI 工程，Deployment Target 设 iOS 16+，Swift Language
   Version 设 Swift 5。添加本目录为 Local Package，链接 ColorStyleKit library。
2. 删除新工程自动生成的 @main App 文件，将 Examples 下两个 Swift 文件加入 App target。
   不要把 Reference / Validation / Tests 手动加进 App target；资源由 Swift Package 自动打包。
3. 在 App Info 增加：
   NSCameraUsageDescription = 使用相机预览所选色彩风格
   NSPhotoLibraryAddUsageDescription = 将处理后的照片保存到相册
   PhotosPicker 选图不需要请求整个图库读取权限。此示例不采集音频。
4. 此示例只实现后置广角、竖屏。将 iPhone Supported Interface Orientations 设为 Portrait。
   前置镜像、横屏与多摄切换由 App 在相机连接层扩展，不改 LUT 坐标/颜色算法。
5. 选择物理 iPhone 运行。模拟器可以做相册 UI；不能代替真实相机性能验收。

已有 App 的核心用法：

  let engine = try MetalStyleEngine()  // 在后台预热一次，包含 shader 编译和 LUT 校验
  let processor = PhotoProcessor(engine: engine) // 在独立串行后台队列/actor 内持有
  let cg = try processor.render(originalData, style: .fujiNC, intensity: 1)
  let jpeg = try PhotoProcessor.jpeg(cg)

照片预览用 maxDimension: 1600；导出重新传原始文件，maxDimension: nil。
不要将 1600px 预览当原图再次导出。不要在主线程执行整张照片处理。

实时已有 AVCaptureVideoDataOutput 接口：

  let image = CIImage(cvPixelBuffer: pixelBuffer) // 保留 YUV 范围/矩阵/transfer 附件
  let cb = engine.queue.makeCommandBuffer()!
  let output = try renderer.encode(image, style: .ricohNegative, commandBuffer: cb)
  // 同一个 cb 内将 output 用 engine.context.render 绘制到 MTKView drawable，然后 present/commit。

详见 CameraPreviewController。不要用 AVCaptureVideoPreviewLayer 显示原画面后只给拍照结果加滤镜。

五、必须保留的输入与计算合同

输入：经过系统解码和正确色彩管理的、显示编码 sRGB，范围 0..1。
输出：显示编码 sRGB，范围 0..1；图像纹理为 rgba8Unorm，不是 rgba8Unorm_sRGB。
Core Image 在写输入纹理时转换 ICC/P3/相机附件；shader 读到的是编码值，不能再次做 gamma。
不可把线性 RGB、F-Log2、ACEScct、Apple Log 或原始 YUV 数字直接送进这个 LUT。

网格下标 index = (b*65 + g)*65 + r，red fastest；每节点 4 个 little-endian Float32。
RGB 为风格值，节点 alpha 恒 1。shader 在查表前解除像素 alpha 预乘，查表后重新预乘。
图像 RGB 输出取 floor(clamp(value,0,1)*255+0.5)；强度 0..1 在显示 sRGB 域混合：
out = (1-amount)*input + amount*look(input)。强度是本接入层新增控件，网页原路径对应 amount=1。

不要直接把这些编码域表塞入一个默认线性工作空间的 CIColorCube；那会改变输入语义。
本包使用显式 Metal 四面体计算，避免依赖系统滤镜的隐式色域/插值约定。

相册方向：ImageIO 缩略图已经应用 EXIF，不再旋转一次；全尺寸路径应用 EXIF 1..8 一次。
图片坐标变换后原点归零；相机示例由 video connection 产生竖屏像素，不再按 EXIF 旋转。

相册色彩：有嵌入 profile 时以 ImageIO 解码的 profile 为准；没有可用声明时默认报错，
允许用户勾选 assumeSRGB 后处理。此 profile 优先策略与网页“ICC/EXIF 冲突先询问”的
严格策略不同，因此针对有冲突的素材不承诺和网页逐像素相同。
不按 profile 名字判断它是不是 sRGB；名称只作“有声明”的证据，转换由实际 profile 决定。

HDR：iOS 17+ / macOS 14+ 显式请求 ImageIO DecodeToSDR；旧系统不请求 HDR 扩展。
不保留 HDR Gain Map、EDR 输出或 HDR 视频。HDR 文件的系统 SDR 映射不是本项目 RAW 影调。
相机示例关闭视频 HDR 并选择 sRGB。没有伪造 YUV 色彩附件；由 Core Image 按附件转换。
JPEG 导出为已应用方向的 sRGB 图像，不复制源 GPS/拍摄 EXIF。透明 PNG 若保存 JPEG，
App 应先明确选择背景合成；本次颜色逐像素验收使用不透明照片。

六、并发、帧率与内存

MetalStyleEngine 可共享；只在初始化读表和编译 shader。不要每帧建 context / LUT / pipeline。
StyleFrameRenderer 含会复用的输入/输出纹理：同一实例只能串行、一个 command buffer 在途。
返回的 CIImage 指向复用纹理，必须在下一次 encode 前渲染完，不可当不可变照片长期缓存。
实时示例只存最新一帧，并在 GPU 忙时丢帧，不积压 CVPixelBuffer；通过 completion handler 解锁。
相册使用单独 renderer 和 actor；预览与相册不会覆盖同一纹理。

4 个常驻 LUT 共 17,576,000 字节。实时的两张 720p RGBA 纹理约 7.0 MiB；另外有系统相机/
Core Image/drawable 内存。全尺寸相册两张纹理占 width*height*8 字节，48MP 仅此就约 366MiB，
还需解码和导出内存。本例未实现大图分块；低内存机型需让用户选择较小输出或由 App 实现分块。
16384 是单边软件上限，超过即报错。不得用缩略图偷偷替代用户选择的全尺寸导出。
30fps 是示例配置目标，本次没有 iPhone 真机帧率、能耗、发热或 48MP 内存通过结论。

七、复验方法和结果

macOS 命令行（在本包目录）：
  swift run ColorStyleValidate Tests/ColorStyleKitTests/Fixtures
完整 Xcode 环境：
  swift test
或 Xcode 打开 Package.swift 运行 ColorStyleKitTests。

本次机器：Apple M4；Swift 6.3.3 / Swift 5 模式。
核心库和 macOS 验证程序编译通过；真实 Metal shader 编译和执行通过。
每风格 2569 个原 Python/CUBE 参考点，共 10276 个；CPU 最大误差 <= 6.86e-7（0..1）。
每风格合成图 6144 像素；GPU RGB 最大 8bit 分量差：NC 1、CC 0、理光负片 0、理光正片 0。
P3 转 sRGB 后查表、强度零、EXIF 8 方向均最大 0 码值差；HEIC 解码、JPEG 导出、缩略图通过。
这不包含 JPEG 有损编码的字节相等，也不是相机色差/真实场景泛化验证。
更详细结果见 validation-macos.json；网格、灰轴、随机、8bit输入、节点输入都覆盖。

本机没有完整 Xcode / iOS SDK / XCTest 模块；swift test 曾因缺 XCTest 终止，
随后使用独立 ColorStyleValidate 完成上述实际验证。XCTest 文件与 iOS 示例交付给开发方，
示例做过 Swift 语法解析，但未做 iOS SDK 类型检查、签名、安装或真机 UI 验收。

开发方最后需要在目标 iPhone 上核对：
- Xcode 编译两个示例；首次授权、拒绝、离开页面/返回、后台恢复、系统相机中断。
- 用 Fixtures 的 PNG 检查每风格 <=1 码值；P3/HEIC/横竖方向及 HDR 的 SDR 结果。
- 实际相机在 720p 的持续帧率、峰值内存、发热、滤镜切换和强度调整。
- 全尺寸保存像素数；不同机型 12/24/48MP 的内存策略。
- 同场景实时流与系统照片存在 AE/AWB、降噪、Smart HDR 等输入差别；共享滤镜不等于
  两种输入必然成片一致。如需拍照功能，应将 AVCapturePhotoOutput 成片再次走相册入口，
  不应截屏放大预览帧。本示例未添加拍照按钮或视频录制。

八、Apple 接口参考（2026-11-08 核对）

同一 Metal command buffer 组合 Core Image 与 Metal：
https://developer.apple.com/documentation/coreimage/cicontext/render(_:to:commandbuffer:bounds:colorspace:)
相机原生 YUV 格式与 BGRA 转换成本：
https://developer.apple.com/documentation/technotes/tn3121-selecting-a-pixel-format-for-an-avcapturevideodataoutput
相机广色域自动配置：
https://developer.apple.com/documentation/avfoundation/avcapturesession/automaticallyconfigurescapturedeviceforwidecolor
CIColorCube 的 RGBA 表格式语义：
https://developer.apple.com/documentation/coreimage/cicolorcubewithcolorspace/cubedata

这些文档解释 API；本包正确性结论来自本包保存的实际数值验证。
