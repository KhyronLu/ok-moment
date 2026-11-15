---
title: Paji 头包脸 v2.1.0 几何移植核对
updated: 2026-11-15
status: geometry-ported-and-numerically-tested
---

# 头包脸的可移植边界

用户于 2026-11-15 指定 Photo FaaS 的「头包脸（Paji）」和「削脸（Paji）」。本文只记录头包脸几何恢复；不是功能完成或真机验收记录。

## 固定输入

- 函数：`a7ff666d221e4f89a91b95c31853b16b`，版本 `2.1.0`。
- 下载 ZIP SHA256：`0d576d525e15be6f74fd90654b18590ddf47e34fa9080a5d1ff961e296e797c0`。
- 包中 `geometry.py` 并非完整算法源码，调用 `qemu-aarch64-static` 和 `head-frame-geometry`。
- 几何 helper：865,600 字节、stripped AArch64 ELF、静态链接；SHA256 `90d7cd93c3b9cc3ac5a7de2d4059ca0489dc3e93b2d64b37ceb24b506a1acf42`，Build ID `85685d8985667f5454519bda5b3439b666cf475a`。
- 位移 atlas `TBLOffsetMap.png`：76,150 字节，SHA256 `3913520a7a301329902540c6c4abb6163adadab153411d25e6b4aef6a9db3f6a`。
- atlas 拓扑：218×3 个 int32 索引，2,616 字节，SHA256 `85d4b79b4acb109e96c18e06688da2a8e105e8c7a22f3f5f8e4a1df37cfef9c3`。

上述包和静态数据只读取／提取到 `/tmp` 作核对，未运行 Linux helper，也未把它们加入 App 或上传 GitHub。

## 真实接口和 GPU 流程

`Geometry.compute(points106, width, height, yaw, roll, strength)` 接收 106×2 个源像素坐标，图像尺寸和姿态／强度。输入写为 little-endian float32。返回 6,572 个 float，分组长度为 `(0,1308,244,244,48,48,1152,1152,1584,792)`，之后有两个旋转 float。`head_frame.py` 和 GLSL 确定各组消费者：

| 组 | float 数 | 消费者 |
|---|---:|---|
| 1 | 1308 | 218 个三角形的 atlas UV |
| 2 | 244 | 122 个源像素顶点，经尺寸归一化和 atlas 索引展开 |
| 3 | 244 | 对应 122 个顶点的二维位移尺度 |
| 4、5 | 各 48 | 后续背景网格构造使用的轮廓控制点 |
| 6、7 | 各 1152 | 背景 `position` 与 `uv` |
| 8 | 1584 | 权重三角形 `position` |
| 9 | 792 | 对应权重 |

偏移图在 `height//4 × width//4` 分辨率计算。`offset_gen` 从固定 atlas 取值，解码后乘 `(1000,1000)`，再按 roll 旋转、逐顶点的二维尺度和强度计算像素位移。经过背景传播、按人脸通道合并和空间平滑后，转入既有查找图编码及原尺寸采样。强度小于 `0.01` 时不用激活几何。现成 FaaS 还包含同一照片强度历史重放，不是摄像头追踪或手机性能证据。

因此仅拿 Pose 模型加一个椭圆／膨胀位移无法复现这个功能，缺失的 122 点构造与背景网格不能用猜值填充。

## 静态恢复进展

REA/Ghidra 12.1.4 导入精确 helper，image base `0x400000`，1,319 个已分析过程。原 ELF 不修改，不启动目标进程。

- 入口 `0x4006f0` 的 `mesh` 分支调用 `0x40a790`；组长检查与 Python 的长度一致。证据 `ev_0ea372a342db3b4add76097adb9e1af4a9d3466fa54b66dd003dc479ef767f4d`、`ev_c3d2bb4d86bebefb57ffe37da76ee344aad145f3cc40cdfb7b38dc078fa45518`。
- `0x401d40` 依次调用 `0x401db0`、`0x405944`、`0x405ccc`、`0x4076d4`。第一阶段构造 122 点源网格，第二阶段从每个三角形的几何包围盒计算位移尺度并平均至顶点、限制到 `0…5`，后两阶段构造背景及权重网格。伪码含大量内联 vector 分配，不能直接作为可编译源码。
- 对应核心伪码证据依次为 `ev_429f78816135be8ed85232488a303b713340b66a74025dd5279938c4f559c81b`、`ev_e10ac1213aba25069acfae741117ca8d3cfce9f5f468e109d267d9b59083f10c`、`ev_a58c1a43d6be8cb0ff586746f5828c2903bb5e12fd4e667681b939cf0f983e00`、`ev_b986500446ffb6f8d0f9bc845989c2bf06e52e5aca24c55046bcea29fe3d6b3a`。
- 已定位两个前端辅助块：`0x40927c` 对像素点作归一化并按 yaw 对一侧轮廓补偿，`0x4095b0` 从眼眉鼻和轮廓构造头部控制点。证据 `ev_31b88e36f7ead5845d288c5773f5da1143dc8b39d80831274e06ff03bcf8fa06`、`ev_dd75935fde34f3d60c37b74847217071d27a37e57d67a6c4e380b148a30a7840`。
- `0x40a910` 输出 roll 的旋转；uniform 声明为 `(cos,sin)`，角度为 `-roll×π/180`。证据 `ev_83c9a2fb6a3b726dc0af03b60cbf1898a91ed122c20e18f64d68e75bb037c221`，结合包中 shader 接口。

完整反编译记录位于 `/tmp/okmoment-head-frame-native-20261115/0x*.cpp`。这些是 Ghidra 伪码而非原始源，不能据此称 Swift 移植已正确。

## 已查找范围与缺口

当前 `Paji Reverse Engineering` 目录（含 ignored 文件，排除 `.git`、`node_modules`、Eigen 依赖）的 C/C++/Objective-C++/Python 文件中，按 `TBLOffsetMap`、`ATLAS_INDEX_COUNT`、`VECTOR_LENGTHS`、`head-frame`、`头包脸` 等内容检索未找到核心可移植源码。旧交接中的 `/Users/wulin/dev/rea/.../头包脸-预发跨帧状态` 在本机不存在。ELF 内的构建路径字符串指向 `/Users/zqy/lightmeta/projectCodes/paji/research/photo-beauty/e2e/exact_face_package/...`；这是历史构建线索，不证明该位置当前可读。

上述是最初限定在 Paji 工程检索时的缺口，后续已在自训练模型分析目录找到完整数值恢复，见下一节。仍不使用固定人脸坐标或离线预录网格冒充实时算法。Pose 学生模型由另一独立工作项核对，不能替代几何恢复和真机验收。

## 补充：原始 Paji 1.3.1 IPA 与恢复来源绑定

按用户随后明确要求，核对 `/Users/khyronlu/Downloads/com.benqu.paji-1.3.1-Decrypted.ipa`，只静态提取 `Payload/Runner.app/Info.plist` 和 `Runner`：

- IPA SHA256 `a22cdbcd63d457b4aaf6f77901b1932ce6fec24665ce1c22e7b1bb055b0e67cc`。
- `CFBundleShortVersionString=1.3.1`、`CFBundleVersion=45`。
- 原 IPA Runner 为 37,811,664 字节，SHA256 `7c3bace5ea29b4498719b736a53cbe9cf34d646670fe4b1287ff1ce7472e37c2`。
- 同机「研究副本」Runner 为 `0d0193caf6c304575f630ec39ce6b96a14c42918f0d240d6eb25697fc48504dd`，历史恢复使用的 PlayCover Runner 为 `26d2156f9bd97319d2c16bd0941984586bc8f314bf3a5e8ccd798d20a453e9fa`。三者全文件不同，不能混称同一 artifact。

按照各自 Mach-O `LC_SEGMENT_64` 的 VM→file 映射读原始文件字节，三者下列代码区间 SHA256 全部相等。这里是精确区间比对，没有把整文件不同解释成算法变化：

| VM 起始 | 字节数 | SHA256 |
|---|---:|---|
| `0x1007906b8` | 15252 | `ccbd1d816f5216e66666c3632cecbc6644b7f5c6931671bae6fba0d6e53adc04` |
| `0x10079424c` | 904 | `945d7caa3e56d869b32e0416f17cb150bf6eba713bd3b2ca56fa989b5c5b364f` |
| `0x1007945d4` | 6664 | `aec7ce94e084bd62b3d5d11131379c91982220d75aa7a84feed26dacdab761a7` |
| `0x100795fdc` | 7124 | `ff4ba934f7874fd4acf7a651d163299cc8c36053e72c0a3ec787dfd3bb386021` |
| `0x100797bb0`（辅助块截段） | 712 | `e05d8b1c52e559434cbc143dc4757cdc8735c9ce011b83f2c0902c49076c2f11` |

原 IPA 的 `0x101c20910` triangles、`0x101c21348` canonical122、`0x101c21718` control24 indices、`0x101c21778` control24 displacements、`0x101c2185c` draw triangles、`0x101bc0f20` scale fill pattern 六个静态常量区也逐字节匹配历史记录的 SHA256。draw 和 scale triangles 均为 `85d4b79b4acb109e96c18e06688da2a8e105e8c7a22f3f5f8e4a1df37cfef9c3`。因此本次可重用已恢复的同一段 Build45 数学，不靠版本名称推定。

REA 对全 Runner 的初次 Ghidra 分析达到 330 秒启动上限。随后从原文件 offset `7931576`、VM `0x1007906b8` 提取连续 `36864` 字节（SHA256 `5f3d9074fa17a8181604587097638712d8a2e7066cea128193dc32c539bdd1ea`），使用明确的 ARM64 raw target 入口重新静态分析。`binary_overview` 证据 `ev_1ae8e2e10e5449614b22ebe0154922b84d44a98e6ce0397a1627bd1bf7b54b44`；122 cage 入口伪码 `ev_042b6aae226ac64b45e2322a3263e54d1a38832cd788ae271d09d352e9cb421b`。该小目标未包含外部 allocator/trig 函数和全部常量映射，伪码保留 PIC/control-flow 警告，不能单独视为完整可编译源。恢复数学的版本绑定主要由上面的原文件精确代码／常量区间比对支撑。静态会话已保存 `/tmp/okmoment-head-frame-native-20261115/original-ipa-head-raw-static.rea.json` 并关闭；全程未启动 IPA、helper 或附加手机。

## 已恢复的纯 Swift 几何

发现的完整数值来源在 `/Users/khyronlu/Documents/Codex/Face beauty training/analysis/`：

- `pose-propagation-20261109/head_numeric.py`：yaw 修正、24 内轮廓和 24 外轮廓。
- `pose-downstream-render-20261109/head/mesh-tail-coefficients.json`：其余 74 点的精确线性组合；SHA256 `0f314a89508c11d23885f11259b6e309e96b90aad17bb89e0690e154ba6f7f82`。表达式使用原始输入点，不使用临时 yaw 修正点。
- 同目录 `native_head_reference.py`：尺度、atlas UV、roll 和控制点 Q。
- 同目录 `render-u1/head_geometry.py`：5 环背景网格、射线边界及原生退化分支。
- 同目录 `render-followup/weight_mesh.py`：中心三角扇、6 环权重，最低权重 `0.07` 经 `native-init-weight.asm` 对照。
- `pose-native-20261108/followup-20261109/effects/geometry-constants.json`：原始 float32 常量，SHA256 `d526f348949432993fd1ad89983c004f201d7f64d2787a465e8562ca2263503a`。

新增 `PajiHeadFrameGeometry.swift` 与独立 `PajiHeadFrameScale.swift` 实现完整的 10 槽向量契约。背景和权重 position 是 GL clip 坐标；atlas cage / X / Q 是输入图像像素；background UV 为归一化源采样坐标。方向、镜像和裁剪只由调用方统一处理，几何不会再次翻转坐标。

实现包含真实 122 点构造、218 三角形尺度平均、原始 atlas UV、24 点位移、576 顶点背景网格、792 顶点／权重；未用椭圆或自造膨胀替代原算法。顶点前缀使用恢复参考的 Double 数学并转 Float；背景／权重按 Float 计算。不能据此宣称 ARM/GPU 逐位一致。

## 验证证据与限制

在 `/tmp/okmoment-head-frame-native-20261115/swift-tests` 建立只含两份新几何源码的独立 SwiftPM 包，`swift test --disable-sandbox` 共 7 项通过、0 失败：3 项完整几何、4 项尺度。另 `swiftc -typecheck` 通过。

`Tests/Fixtures/PajiHeadFrameGeometry/paji_head_frame_geometry_synthetic.json` 包含 3 组合成人脸拓扑（96×128/yaw0/roll0，160×120/yaw−40/roll12，120×160/yaw45/roll−17），每组原始 106 点都由数学程序生成，无用户照片或用户人脸。与已有 Python 数值恢复逐项比对最大误差：

- cage / Q 像素 `7.63e-6`；scale `5.96e-8`。
- background / weight clip `2.38e-7`；UV `1.19e-7`。
- atlas UV 和权重数值完全相同。
- 零强度 X=Q、背景采样不变；退化有限点保持有限输出；缺点、非有限姿态／坐标、空尺寸会拒绝。

同目录 `synthetic_grid_input.png`、`synthetic_grid_head_expected.png`、`synthetic_grid_head_lookup.rgba8`、`synthetic_grid_head_render.json` 是人工彩色网格通过既有纯 Python shader/raster 恢复生成的 GPU 对拍基准。输入 96×128，lookup 360×480 RGBA8，fresh history，intensity=1、minimumWeight=.07。原生 sampler 状态在该参考中明确建模为 LINEAR/CLAMP，CPU 浮点和栅格边界不是手机 GPU 逐位证据。

尚需主工程 GPU 对拍、实时姿态／点位坐标接线，以及真机效果和性能验证；本节不把数学或编译测试作为真机帧率验收。

## 主工程接线补充（2026-11-15）

后续已把恢复数学和 Metal 流程接入主工程：App 新增实际 atlas RGBA8 与 topology JSON（原始 Linux helper、qemu 和 IPA 未入仓），自训练 Pose 由源像素 106 点推理；完整 SDK282 与 SDK yaw/roll 随实时过滤和过渡保留。此前“尚未加入 App”的段落描述最初评估阶段，当前以此补充和验证记录为准。

Metal 对人工彩格的完整头包脸参考最大差 `3/255`、平均分量差 `0.0367838542/255`。新颈部保护、反向眼线、取整后的 crop、非零 extent 及输出裁片均有像素回归；整数参考保持不变。小数 crop 会被此次 Core Image runtime 对外取整，未构造出实际小数 CI extent；保留了实际 plane 与 integral canvas 分离的防御适配，但不称小数 CI 运行覆盖。颈部保护与保留 alpha 是 OK Moment 的适配，不声称原 SDK 行为。新项默认 0，最大有效人脸执行，取景与成片走同一渲染算子；合用削脸时顺序采样原始几何，不能声称原 SDK 多形变统一 lookup 的组合等价。完整状态见 `docs/validation/2026-11-15-paji-shapes-v8.md`，真机侧脸和帧率另行验收。
