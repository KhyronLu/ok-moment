# LumaQ 模型源资产（w001）

2026-11-14 从各模型卡中的 OSS 发布目录下载，`manifest.json` 记录相对路径、大小和 SHA-256。十个 PT/ONNX 文件均与各自发布模型卡的 SHA-256 一致；验证样本和训练数据不在此目录。执行 `python3 scripts/verify_lumaq_models.py` 检查文件完整性。

这五组是源资产，不是 iOS 运行时包，尚未接入相机或成片：

- Advanced / Video Detect 的 w001 权重逐字节相同，保留两个用户指定的发布身份。
- Advanced / Video Align v4 的模型卡说明整图前端依赖 Advanced Detect、Template 和三轮对齐；学生模型使用最后一轮裁片。其手机近景集误差较大，不能仅根据模型加载成功宣称可用于瘦脸。
- Touliang 选用当前已发布的双边仿射 w001；它为 staged，验证集 PSNR 40.36 dB，未达到 45 dB 目标。网络输出是纹理，不是成片 RGB，须执行模型卡规定的前后处理。

上述模型均为阶段版；源文件、模型卡和已记录的离线对拍不代表 Core ML 转换、整链效果、取景帧率或真机验收通过。历史照片的原图、`capturedStack`、`recipeSnapshot` 与既有参数解释不能因后续接入而被静默改变。
