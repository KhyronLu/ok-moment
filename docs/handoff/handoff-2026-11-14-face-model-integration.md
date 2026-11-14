---
title: 人脸模型接入准备交接
type: handoff
project: OK Moment
updated: 2026-11-14
---

# 当前状态

用户要求在取景和成片使用人脸检测、关键点与自行训练的 Touliang，实现磨皮、提亮、瘦脸，并上传代码和模型到私有 GitHub。Xcode 工程已打开。本次已准备源模型资产和校验脚本，**尚未完成 App 接入**，不得称美颜、真机性能或效果已验收。

## 已核实

- 2026-11-14 从 `oss://ppu-train/users/lsy/beauty-model-training/published-models/` 获取用户指定的两种 detect、两种 align 的 w001 及 Touliang 双边仿射 w001；十个 PT/ONNX 文件的 SHA-256 均匹配随目录下载的模型卡。两种 detect 权重完全相同。各目录当时只有 w001；结果不代表未来状态。
- `models/lumaq-w001/` 保存权重、模型卡、推理配置和校验清单，不含训练样本；`python3 scripts/verify_lumaq_models.py` 校验 20 项。模型均为 staged；未集成到 App bundle。
- Align v4 模型卡的整图验证前端需 Advanced Detect、Template 和三轮 Advanced Align，学生使用末轮裁片。Advanced / Video 在 phone-closeup32 的均值误差分别为 83.81 / 90.84 px（按模型卡的教师参考协议），不能当可直接驱动瘦脸的准确性保证。
- 本机 coremltools 9.0 / PyTorch 2.12.0，iOS 17 目标、FP32，随机输入 N=1：Video / Advanced Align 四头 Core ML 对同权重 PyTorch 的关键点最大绝对差分别为 4.58e-5 / 8.39e-5；只验证转换的单次合成张量。
- 检测完整 decode 转换失败，原因 Core ML 不支持中间 rank-6 张量；同冻结源码 `3be5c0ec1622a3c39c62e71f9a8c6bc43ad9026c` 导出三个 raw heads 后成功，单个随机输入三头最大绝对差依次为 4.39e-5、3.72e-5、4.96e-5。Swift 解码、阈值、NMS 与坐标还未实现验证。上述探索产物在 `/tmp/okmoment-coreml-20261114/`，为临时文件，未作为发布包提交。
- Touliang 的发布模型输出是未经 clip 的 `t102` 纹理，前处理和 soft-light 成片处理在模型外；双边仿射验证 PSNR 40.36 dB，尚未达到 45 dB 的目标。不能直接把网络输出当照片。

## 后续工作

1. 复现并验证 Detect 预处理、raw head 解码/NMS 与坐标映射；评估 Template/多轮 Align 的可用替代和手机近景可靠性，制定失效保护，不能使用无验证的关键点驱动脸型变形。
2. 固定版本的 Touliang 全部前后处理和渲染次序，建立真实输入的端到端对拍；实现磨皮/提亮/瘦脸的取景和成片路径，以版本化参数保护旧记录重算含义、原图、`capturedStack` 与 `recipeSnapshot`。
3. 处理预览异步任务、过期结果、多人脸、性能降级与高分辨率成片；运行合适的自动化、模拟器与真实手机画面和 fps/发热验收，再如实更新状态。

## 工作区

会话开始时 `docs/.ai/project-progress.md` 已有用户工作区的独立改动，必须保留。仓库本机无个人 Team；重新生成工程时要检查 scheme、签名和标识。
