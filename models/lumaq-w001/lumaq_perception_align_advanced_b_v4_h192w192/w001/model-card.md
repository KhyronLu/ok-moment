# lumaq_perception_align_advanced_b_v4_h192w192 · w001

## 发布信息

| 字段 | 本次内容 |
|---|---|
| LumaQ 模型名 / 发布角色 | `lumaq_perception_align_advanced_b_v4_h192w192` / `advanced-align` |
| 训练 model_id | `advanced-align` |
| 权重修订 / 当前状态 | w001 / 阶段版 `staged` |
| 发布时间（上海） | 2026-11-13T15:55:13+08:00 |
| 模型负责人 / 发布人 / 贡献者 | longshaoyi / longshaoyi / longshaoyi（训练、评测与交付） |
| 权重选择 | 平台项目 17 实验 274，实验 UUID `d37c0e93-b2cd-4833-8a38-647d4aa0a6ba`，第 200 轮 `last.pt` 的 `ema`，源 checkpoint SHA256 `3572cdf2a940d769f28f213aa00b0f20663019957d9774a75454a3bf7e8769a7` |
| 源码 | 冻结训练 Git SHA `442eb4c27249a70419894f2cd6d3973d9196b41c`；共用整图前端 Git SHA `4f7287a97147e59e0608a39b98143d2652739bb3`；网络和交付入口随包冻结 |
| 效果摘要 | 第 200 轮 EMA，公共 106 点五集 P95 7.12 / 9.25 / 7.19 / 41.14 / 171.31 px。 |

## 固定交付文件

交付根为 `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_advanced_b_v4_h192w192/w001/`。

| 用途 | 完整 OSS URI | SHA256 | 字节数 |
|---|---|---|---|
| PyTorch FP32 EMA state_dict | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_advanced_b_v4_h192w192/w001/lumaq_perception_align_advanced_b_v4_h192w192__w001__ema__fp32.pt` | `c5192f8abfe275a28c16b34b1d33af3c4f2a5dbdfc0443579fb1bca9a35ded98` | 5914183 |
| ONNX FP32 单文件（opset 18） | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_advanced_b_v4_h192w192/w001/lumaq_perception_align_advanced_b_v4_h192w192__w001__ema__fp32.onnx` | `a8f7b94cae24ffe295c0334939ce4a6b3611b6f5baad5605229aa6e03fad54fd` | 5789354 |
| PyTorch 网络和 EMA 加载 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_advanced_b_v4_h192w192/w001/align_model.py` | `dfbe29a2f19dc7f38c44173718d7046c263ff23f36bb42b0ffeb1eaab87945be` | 2302 |
| 共用前后处理和整图推理 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_advanced_b_v4_h192w192/w001/infer_align.py` | `dda43a6036a16d09ea0c2eecc1d11611d07a6db7bb106467ea5a9adcc25b1529` | 4679 |
| 推理配置 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_advanced_b_v4_h192w192/w001/inference-config.yaml` | `6a82b043cb8dc1c72c0531c4116024014946b293f071f4da4d7d55e5bdf638ba` | 694 |
| 发布用训练配置摘要 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_advanced_b_v4_h192w192/w001/training-config-summary.yaml` | `7e26dda6710d7082ac55ee7928e3aa8397a3d766fd0ca29e7fe6c945a3750d0d` | 2272 |
| 复验入口 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_advanced_b_v4_h192w192/w001/verify_align.py` | `9daaa1bdc5a2471872bb3cda55982fd6a147c9cabbcbf946c69e9be3324525a6` | 5205 |
| 真实原图及裁片清单 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_advanced_b_v4_h192w192/w001/verification-inputs.json` | `157386b6806388752f5f1fd8aa0817a935093e8f8d26a71d0c20721314ed17c9` | 2992 |
| 全头数值对照 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_advanced_b_v4_h192w192/w001/verification.json` | `048e92361e451a597cd936bb6654c7a0eabe83610203141bfda093c0657b6cc4` | 2354 |
| 同裁片的全头输出及回映射坐标 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_advanced_b_v4_h192w192/w001/verification-outputs.npz` | `c744fb264f0582977972c60d1d4a581862187bea61183a5bdbcd8ae45b7c2c2c` | 27509 |
| 整图回映射与调用记录 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_advanced_b_v4_h192w192/w001/image-verification.json` | `6ecd4104eaf13c7065bc701c8d8e956314334788271343be929b1161d477acc1` | 171751 |

上述文件于 2026-11-13T15:53:23+08:00 经 OSS GET 回读，字节数及 SHA256 全部一致。本文同文快照为 `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_advanced_b_v4_h192w192/w001/model-card.md`。训练原始解析配置与运行绑定按项目 17 的实验身份查阅。解析配置原件 SHA256 为 `87e61de4647c5aaf9cc2edc0a79a8762ba3bdf0cda70c87d74542f76523824b8`，`run.json` SHA256 为 `f7b2c2024480f1cab2c656edd593a693791a3c260fe2e71cac7c9f52a612c218`；包内附发布用训练配置摘要。

## 网络、前后处理与使用范围

- 单 FC 四头网络，FP32 NCHW 输入 `input [N,1,192,192]`，动态批次。将 192×192 灰度裁片做 z-score 后直接作为网络输入。
- 输出 `result [N,564,1,1]` 为 192 裁片坐标下的 282 对 XY，前 106 对为公共点；`face_score [N,1,1,1]`、`eye_score [N,4,1,1]`、`mouth_score [N,2,1,1]` 保留网络输出。
- 两种后端共用 `infer_align.py`。整图路径使用冻结 Advanced Detect 框、Advanced Template 的方向与修框逻辑，以及冻结 Advanced Align 三轮前端；学生推理使用末轮裁片。坐标通过该 192 裁片的逆变换回映射原图。学生张量和原图关键点分别保存在 `student-outputs.npz` 和 `result.json` 的 `student` 字段。
- 发布角色为 Advanced Align。整图输出提供 `points106`、`points282` 和人脸分数。网络输出契约为下列四头，接入时使用这些实际输出。
- 训练与验证使用 `native-align-png-online-20261109-v2` 的 PPR10K 分组清单，OSS 根 `oss://ppu-train/users/lsy/beauty-model-training/datasets/native-align-png-online-20261109-v2/`。教师在 CPU FP32 单线程生成在线目标。Advanced Align 教师权重 SHA256 `8fbab4e937c9e03a9f5b22a96dad08ba2b14208554703ae0beca1af169ab47e2`，图 SHA256 `3f8424297d319c288856c9d7f3d05da7e63a03fe7b8f04d7478ce14fbdf2ef39`。已认可参考见[教师基线](../../docs/teacher-baselines.md)。

## 使用与复验

从项目仓库检出前端 SHA `4f7287a97147e59e0608a39b98143d2652739bb3`，保留 `assets/pretrained/` 中项目冻结的 Advanced Detect、Template 和 Align 权重。验证环境 Python 3.13、PyTorch 2.12.0、ONNX Runtime 1.22.0。以下在项目源码根目录执行，原图可用清单中的固定样本。

```sh
git switch --detach 4f7287a97147e59e0608a39b98143d2652739bb3
python -m pip install -e . 'onnxruntime==1.22.0'
export PYTHONPATH="$PWD/src"
bundle="$(mktemp -d)"
ossutil cp -r 'oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_advanced_b_v4_h192w192/w001/' "$bundle/" --region cn-wulanchabu
mkdir "$bundle/samples"
python - "$bundle" <<'PYINPUTS'
import json
from pathlib import Path
import subprocess
import sys

bundle = Path(sys.argv[1])
for sample in json.loads((bundle / "verification-inputs.json").read_text()):
    for kind in ("crop", "image"):
        item = sample[kind]
        subprocess.run(["ossutil", "cp", item["uri"], str(bundle / "samples" / item["file"]),
                        "--region", "cn-wulanchabu"], check=True)
PYINPUTS
python "$bundle/infer_align.py" --backend pytorch --image "$bundle/samples/JL-BM-V1-001.png"   --output "$bundle/pytorch-example" --weights-dir "$PWD/assets/pretrained"
python "$bundle/infer_align.py" --backend onnx --image "$bundle/samples/JL-BM-V1-001.png"   --output "$bundle/onnx-example" --weights-dir "$PWD/assets/pretrained"
python "$bundle/verify_align.py" --config "$bundle/inference-config.yaml"   --samples "$bundle/samples" --output "$bundle/replay" --weights-dir "$PWD/assets/pretrained"
```

3 个真实裁片的 N=1、2、3 全头对照通过，最大绝对差 9.92e-05。3 张原图均完成三轮教师前端、学生末轮推理及 282 点回映射，PyTorch/ONNX 原图坐标分量最大绝对差 0.000183 px。回读交付物后复验退出码 0，全头记录及 NPZ 与上传前相同。

## 当前效果和缺口

五集各自使用冻结教师末轮同输入协议。指标为公共 106 点逐脸平均原图误差的均值、P95、R3。R3 表示距离小于 3 px 的计分脸比例。已绑定源 checkpoint 与 EMA，五集覆盖 509 张原图、592 张计分脸。ONNX 已通过上述导出对照，独立全量 Benchmark 待测。

- `oss://ppu-train/users/lsy/beauty-model-training/datasets/benchmark-atlas20-20261109-advanced-roi-v2/`，参考身份 SHA256 `dadf17d01164c468b20caed63fa7bed9196445ec4f290eef497597fb770be679`，来源清单 SHA256 `093e75ea6d1b9194063a9fbc57b14dadc8e5e962d3b7b653bfb285a20b84aa8c`。
- `oss://ppu-train/users/lsy/beauty-model-training/datasets/align-real-portrait-20261111-v2/`，参考身份 SHA256 `2d7bc7bcb04ffb701b1daa4f36e655a20620a44c3f545cd82e54379688128429`，来源清单 SHA256 `0710d6d6fd28003140c9cc0e7d70375f2ca4b5f77e540f580e83ab6931820d44`。
- `oss://ppu-train/users/lsy/beauty-model-training/datasets/align-phone-closeup32-20261113-v1/`，参考身份 SHA256 `5b6a9bcba9f2142c02e0e6706fae7458c22d710a7d8742a1d62a14f7c8668216`，来源清单 SHA256 `e28697baefb604017b56b6efb452274328d5eb54ffdd5ebe40deb075879eb113`。

| Benchmark | 平台数据版本 / 清单 SHA256 | 均值 / P95 / R3 | 覆盖 | 平台和结果摘要 |
|---|---|---|---|---|
| test0729_249 | 38 / `75356bebc8076979c7fe12d21c787ab7b9412092205c250e6f31831376d8a0de` | 2.50 px / 7.12 px / 75.16% | 249 图；计分 306 脸，拒绝 43 脸，无脸 24 图，错误 0 | [Benchmark 334](https://train.lightmeta.com/experiments/reports/benchmarks/334/files/attachments/0)，评测 JSON SHA256 `f8415aa81fe45bb6d4939908634bbddfcc3d62f3f54449cb0a599aec86a152c1` |
| benchmark105 | 37 / `2d1cd79ae0875fcc2bdb2e72d7b15d7641b099075bc0c9d541972481f05791aa` | 3.38 px / 9.25 px / 54.55% | 105 图；计分 110 脸，拒绝 2 脸，无脸 0 图，错误 0 | [Benchmark 333](https://train.lightmeta.com/experiments/reports/benchmarks/333/files/attachments/0)，评测 JSON SHA256 `b298ae8ce336bd43059854f86b1bd28fb502d8ba0b84f3358860ff818760feaf` |
| skin-research65 | 243 / `38482f571f65a8df91c6ed9ab908d96962770fe25a971de6097b060506e78c88` | 4.25 px / 7.19 px / 31.34% | 65 图；计分 67 脸，拒绝 0 脸，无脸 0 图，错误 0 | [Benchmark 335](https://train.lightmeta.com/experiments/reports/benchmarks/335/files/attachments/0)，评测 JSON SHA256 `d428cd166f017e40101c4cd80fe73a6dcb7d84eb2c772eb4d67d624a8ef810ab` |
| sony-a7r3-office58 | 244 / `dcfeddf6509e103afcc552791c90aeb68059f1bbcdaa264a68304f1d354410d3` | 19.94 px / 41.14 px / 0.00% | 58 图；计分 81 脸，拒绝 8 脸，无脸 0 图，错误 0 | [Benchmark 336](https://train.lightmeta.com/experiments/reports/benchmarks/336/files/attachments/0)，评测 JSON SHA256 `6bad0eaa0ae84d1ec26ae52920f0740798e8ccde1369c57fa34aaf934e58d34a` |
| phone-closeup32 | 245 / `1ec0032c84c51478be5603b98fdbb801792261501102abc87fb93f60cf17146d` | 83.81 px / 171.31 px / 0.00% | 32 图；计分 28 脸，拒绝 4 脸，无脸 2 图，错误 0 | [Benchmark 337](https://train.lightmeta.com/experiments/reports/benchmarks/337/files/attachments/0)，评测 JSON SHA256 `d65e1ff00a7edd1414b8cc8b1cd0f12714e55dd37bada2025427c826dc86f34b` |

- 1,448,347 个学习参数。既有 EMA 网络测量为 219.57M 核心 FLOPs，单线程 CPU FP32 网络 P50/P95 为 4.93/6.52 ms，使用驻留输入。正式目标设备及整链效率待验。
- 五集 P95 仍高于 3 px 复刻目标。原 SDK 等价、学生多轮反馈、生产接入与独立复核待验。

## 验收及后续记录

- 2026-11-13T15:55:13+08:00 登记 w001 阶段版，已完成 OSS 回读和真实输入复验。
- `accepted` 待验。已有五集证据见 [Align 训练阶段与结构对比](https://train.lightmeta.com/experiments/reports/benchmarks/161/files/attachments/0)。
