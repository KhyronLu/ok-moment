---
title: 人脸检测运行时基础交接
type: handoff
project: OK Moment
updated: 2026-11-14
---

本轮用户再次要求完成取景及成片磨皮、提亮、瘦脸并上传。**尚未完成该目标**。本轮实现并验证 Detect 运行时基础，仍没有任何相机调用或照片渲染入口。

- `LumaQDetectRawV1.mlpackage` 使用发布 `advanced/video detect` 相同权重 `9297704f...` 和固定源码 `3be5c0ec...`，FP32、iOS 17。`scripts/convert_face_detect_coreml.py` 记录转换办法、输入源码和权重校验，完整 decode 的 rank-6 限制通过输出 p3/p4/p5 规避。源资产与模型卡见 `models/lumaq-w001/`。
- `FaceDetectionModel` 加载 Core ML 并使用输出 strides；`FaceDetectionDecode` 实现 raw head 解码、阈值、映射及 NMS；`FaceDetectionInput` 实现 RGB 灰度缩放与填边。输入前提是已转 sRGB、top-to-bottom、不透明 RGBA8；调用者仍需正确读取 CI 图像及处理方向。
- 运行发布归档三张真实图的**已准备张量**（归档 SHA `0ff6717f0c365320fe4e29e8a95ad065da109ef110b25d000d701b77ed359438`），本机 macOS Core ML + Swift 得到 1/1/2 脸，与发布 PyTorch 框最大分量差约 0.0002 px；未上传测试图或该张量。零输入也符合 PyTorch 无脸结果。输入准备另用 377×531 合成 RGB 图与 OpenCV 对比：最大 1 个 8-bit 灰度值、MAE 0.0518，非逐值一致；真实照片预处理与检测影响待验证。
- `bash scripts/test_core.sh`：71 项通过。iOS Simulator Debug 无签名构建成功，Xcode 编译并打包 `.mlmodelc`；个人 Team、bundle ID、scheme 与系统角方向约定未改。尚未启动模拟器执行 `FaceDetectionModelTests`；未做任何 iPhone 测试或帧率验收。
- 下一步：真实图像预处理端到端对拍；接入并验证关键点裁切、可靠性和追踪；实现 Touliang 图像前后处理及实时/成片共享；实现版本化磨皮、提亮、瘦脸并保护旧记录、原图和拍摄快照；最后模拟器和手机验收。不能把本阶段声明为美颜已实现。

## Touliang 运行时基础补充

- 使用既有转换验证包 `LumaQTouliangV1.mlpackage`，绑定双边仿射 w001 权重 SHA `fbc2b64ad181419ab9ef42fa2f15ea41fc847ee0f09b03cf762a91a74f7b9a2e`；Core ML `model.mlmodel` SHA `24ee241d84ed08aaa6e01b727bc58731d6373e27d96ca854047064c6012bc893`、`weight.bin` SHA `ef44fd8ee2aa1107d9f0fe6bbf65592fdc1453ff44d977cd56cd0d6120d32e90`。转换采用原项目 export-only 降解：二维采样加深度 gather/混合，源码/包及三真实输入的历史核验位于本机 `Face beauty training/analysis/model-coreml-efficiency-20261112/`。
- 新 `TouliangModel` 接受 NCHW 张量、输出未裁剪纹理；`TouliangRaster` 实现参考的二次缩放、3×3 blur、RGBA8 量化和 soft-light 成片。它们当前是独立工具，**尚未连接取景、导出或 UI**。
- 重新在 macOS 实测三份已准备真实验证输入，Core ML 与原 PyTorch 全纹理最大差分别为 `3.58e-7 / 5.96e-7 / 5.96e-7`。19×13 合成图 CPU 预处理与参考逐元素一致，0.7 强度合成最大差 1 个 8-bit 色阶（58 个通道不同）；未验证所有尺寸或 iPhone GPU。72 项共享核心测试及模拟器无签名构建通过。
- 用户回复模拟器已启动，但 `simctl` 和 XcodeBuildMCP 均仍显示全部 Shutdown；未执行模拟器运行测试。不要把用户回复误记为已启动或模型已运行。完整相机、成片及关键点工作仍待实现。
