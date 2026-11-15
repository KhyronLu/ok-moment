# OK Moment Pose v2 / w001

核对日期：2026-11-15（America/Los_Angeles）。模型来自既有训练项目的发布目录：

`oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/`

本次按 Pose 名称前缀只读列举 OSS，返回 37 个对象，仅有上述 `advanced v2 / w001` 发布身份。重新 GET 的模型卡 SHA256 为 `6f16fd424ef86cc0c625a287bc93e5c5d46c07ac74628351b8fd3ecd3c63ae0d`，与此前本机下载副本一致。重新 GET 的 Core ML ZIP SHA256 为 `d5ee27ecffe0e2c1e3909db20df5a05bcd4eb5e390a973c1ce665f72db82b8e3`，与发布卡一致。

运行时包位于 `OKMoment/Resources/Models/OKMomentPoseV2.mlpackage`，只重命名目录，三个内部文件字节不变。目录摘要、PT/ONNX 摘要见本目录的原始模型卡与清单。包内 `model.mlmodel` SHA256 为 `fdafd724dbd4ec3d38c3e82dfc811c0d11cdf358fcfb61a3bb743cfae0b0af7b`，权重为 `8eaa119bbeed3985d6009eaa0e49cf3be5b6667dea0fff86d2e11ed961e4112f`。该模型仍为 staged，未获得原版 SDK、手机近景或整链效果验收。

本目录只保留接入所需的源资产与发布说明。`artifacts-manifest.json` 是原发布目录的完整清单，不表示其中所有训练/验证附件均复制进 App 项目；本项目实际交付文件与改名后的运行时包成员由 `integration-manifest.json` 单独记录。

## Swift 接口与坐标

`FacePoseModel.predict(points:)` 接受公共点序的 106 个源图像素点。不能将 x/width、y/height 分别归一化后的点直接送入，否则会改变脸部纵横比。包装先把点集以四参数相似变换拟合到 `mean-pose.json`，输出交错 xy 的 212 个 FP32；拟合系数和每一步 Float 运算规则随输入保留。模型内已包含 train-only z-score，外部不做第二次标准化。

`predict(prepared:)` 也接受已准备的 212 个 Float 和对应的 `[a,b,tx,ty]`。Core ML 输入名 `input_0`，形状 `[1,212,1,1]`。输出 `output_0` 为前 66 个数的透传，`output_1` 为后 44 个数的透传，`output_2` 为原顺序的三个弧度值。

包装保留 `rawRadians`，并按恢复的后处理顺序返回 `sdkYawDegrees`（record50c）、`sdkPitchDegrees`（record510）、`sdkRollDegrees`（record514）：`[ip3[1], ip3[0], ip3[2]+fitRoll] * -180 / pi`。其中拟合转角由相似变换系数的 Float `acos` 与符号恢复；pi 使用原字段的 `0x40490FDA`。这些字段用于既有形变几何约定，不能把 raw 三个元素直接按名字接线。

## 已执行验证及边界

- `coremlcompiler` 实际编译新命名的包成功。
- 三项独立 macOS Swift 单元测试通过，覆盖变换前处理、SDK 轴顺序及拟合转角补偿、异常与退化输入。iOS bundle 加载和模板推理测试已提供，由主集成工程继续运行。
- macOS Swift 包装实际加载并推理 21 例：1 个发布的真实 prepared smoke 输入、20 个模板点的不同尺度和转角输入。Swift 前处理相对既有发布源码的 NumPy 最小二乘 candidate，全部准备张量逐元素一致；拟合系数最大差 `1.07e-14`。Swift Core ML 网络输出相对同输入 PyTorch FP32 最大差 `5.22e-8 rad`，两个透传头全部精确一致。
- 真实 smoke 只用于本机验证，未复制真实人脸坐标或原图到仓库。iOS 测试使用模板点和冻结的 PyTorch 输出。
- Swift 使用解析的 Double 最小二乘，随后按原输入转换为 Float；这验证了已发布便携前端，**不代表 Eigen JacobiSVD 逐位一致**。原模型卡只交付 prepared tensor 网络，原图 Detect/Align 几何质量、实时跟踪、帧率和头包脸最终像素仍需单独检查。
- 本轮本机证据：`/tmp/okmoment-pose-validation/{cases.json,result.json,reference.py,main.swift}`，以及 `/tmp/okmoment-pose-{family-oss-list,oss-list}.log`。这些临时文件不是运行时依赖。

来源为原始模型卡、发布源码 `src/beauty_training/data/video_preparation.py:pose_input` 与 `inference/perception.py:pose_post`。`mean-pose.json` SHA256 为 `bf17dad98e8eaef2c8674ec0490e0c43debd2b53e66bb7908a4767a76823c96d`，与算法包的模板数据一致。
