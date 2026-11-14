# LumaQ 模型源资产（w001）

2026-11-14 从各模型卡中的 OSS 发布目录下载，`manifest.json` 记录相对路径、大小和 SHA-256。十个 PT/ONNX 文件均与各自发布模型卡的 SHA-256 一致；验证样本和训练数据不在此目录。执行 `python3 scripts/verify_lumaq_models.py` 检查文件完整性。

这五组是源资产，不是 iOS 运行时包，尚未接入相机或成片：

- Advanced / Video Detect 的 w001 权重逐字节相同，保留两个用户指定的发布身份。
- Advanced / Video Align v4 的模型卡说明整图前端依赖 Advanced Detect、Template 和三轮对齐；学生模型使用最后一轮裁片。其手机近景集误差较大，不能仅根据模型加载成功宣称可用于瘦脸。
- Touliang 选用当前已发布的双边仿射 w001；它为 staged，验证集 PSNR 40.36 dB，未达到 45 dB 目标。网络输出是纹理，不是成片 RGB，须执行模型卡规定的前后处理。

上述模型均为阶段版；源文件、模型卡和已记录的离线对拍不代表 Core ML 转换、整链效果、取景帧率或真机验收通过。历史照片的原图、`capturedStack`、`recipeSnapshot` 与既有参数解释不能因后续接入而被静默改变。

## Detect Core ML 运行时基础

`OKMoment/Resources/Models/LumaQDetectRawV1.mlpackage` 是同一 Detect w001 的 FP32 三原始头转换，尚未接到相机或成片。转换源提交、权重摘要与操作见 `scripts/convert_face_detect_coreml.py`；包内 `model.mlmodel` SHA-256 为 `691a63f5ead91deecc35f3f2bcff86e749e2ee5596afd92fe6688f819a557b21`，`weights/weight.bin` 为 `27e4def5b77a0214589d1af4a4883460288cf3083729e499d9b59556b0069452`。实图张量对照及预处理误差范围见 `docs/handoff/handoff-2026-11-14-face-runtime-foundation.md`。

`OKMoment/Resources/Models/LumaQTouliangV1.mlpackage` 是既有双边仿射 w001 FP32 Core ML 测速转换包，尚未接到相机或成片。模型、权重哈希和三份真实张量转换检查见上述交接；它的 t102 输出必须经过纹理合成，不能直接当成片。

`LumaQAlignVideoV4.mlpackage` 和 `LumaQAlignAdvancedV4.mlpackage` 是 Align w001 FP32 Core ML 转换，转换脚本为 `scripts/convert_face_align_coreml.py`，使用本目录中发布的网络源码与 EMA 权重。它们只接受已裁切并归一化的输入；真实检测框到最终裁片的前端及追踪尚未接入。
