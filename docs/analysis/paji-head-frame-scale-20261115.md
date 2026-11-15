---
title: Paji 头包脸尺度与控制位移阶段
updated: 2026-11-15
status: implemented-math-stage
---

# 头包脸尺度与控制位移阶段

本阶段由独立子任务新增 `PajiHeadFrameScale.swift`，主几何、GPU 采样和 App 集成由主任务继续处理。原始参考为本机 `Face beauty training/analysis/pose-downstream-render-20261109/head/native_head_reference.py`；它明确是 Build45 记录的浮点数学参考，不是完整 App 像素等价证明。

常量来自 `pose-native-20261108/followup-20261109/effects/geometry-constants.json`，本次核对 SHA256 `d526f348949432993fd1ad89983c004f201d7f64d2787a465e8562ca2263503a`。122 点 canonical 原始 Float32 字节摘要为 `971e69eca985cce05b1882fe2d330ccdcdf6711debfa4440b21ffb23d0cf85bf`；218 个三角形的索引摘要为 `85d4b79b4acb109e96c18e06688da2a8e105e8c7a22f3f5f8e4a1df37cfef9c3`；24 个 XY 位移摘要为 `20550f022d17374887c093b60adab99da6ca83bfcca6b630343de2b440ae799c`。scale 邻接与 draw 三角形两块静态数据在此记录中逐字节相同，暴露两个清楚命名的入口。

## 输入输出

- `rotation(rollDegrees:)` 返回 `(cos(theta), sin(theta))`，`theta=-roll*Float32(pi)/180`；这里使用常量 `0x40490FDB`，与 Pose SDK 解包阶段的 `0x40490FDA` 不混用。
- `compute(mesh122:rollDegrees:)` 接受当前 onDraw 坐标域的 122 个有限 XY，返回 122 个 XY scale。它不做 EXIF、镜像、尺寸或归一化转换，也不替调用方生成 122 点。
- `control24Displacements(scales24:rollDegrees:nativeIntensity:)` 接受实际前 24 个 scale、实际转角和显式强度，返回 24 个 delta。主几何仍须执行 `Q=X+delta`。

实现先将 canonical 围绕 `(1000,1000)` 旋转。218 个三角形各自计算当前与旋转参考的轴对齐包围盒宽高比，退化轴按原 Float32 `1e-6`、`5e-7` 常量扩展与保底。每个顶点按其邻接三角形累加，取均值并限制在 `[0,5]`；没有邻接时保留单位 scale。实际拓扑每点有 2～9 个邻接三角形，122 点全部覆盖。控制点位移为 `intensity * scale * (R * originalDelta)`，按每轴乘尺度，不能把 S 与 R 交换次序。

内部使用 Double 对齐现有参考，输出存为 Float。没有把 Ghidra 未正确建模的临时寄存器视作算法常量，也没有声称 ARM 单精度/FMA 逐位一致。

## 验证

独立 macOS Swift Package 4 项通过：完整原拓扑及中性尺度、非刚性 122 点与 24 位移的恢复参考对照、旋转/零强度/尺度上限，以及非法输入拒绝。非刚性 fixture 使用原 canonical 常量构造，覆盖 27.5° 转角、0.73 显式强度；不包含真实照片或个人点位。尺度误差界为 `2e-6`，24 位移误差界为 `1e-5`，这仅是已恢复数学参考的数值验证。

测试文件为 `Tests/PajiHeadFrameScaleTests.swift`；fixture 为 `Tests/Fixtures/PajiHeadFrameScale/paji_head_frame_scale_nonrigid.json`。本机日志 `/tmp/okmoment-head-scale-validation/unit-tests.log`。未改变主工程、签名或设备状态，未执行 IPA、SDK 或下载的 helper。

尾部 74 点另由主几何接入：已读 `mesh-tail-coefficients.json` 的 SHA256 `0f314a89508c11d23885f11259b6e309e96b90aad17bb89e0690e154ba6f7f82`，现有 `native_head_reference.py` 明确以原始输入 points106 线性求和，不使用前缀中的 yaw-corrected q。该来源范围内未出现另一套 yaw tail 分支；与 Paji 1.3.1 IPA 身份及完整渲染的交叉核对由主逆向任务独立记录。
