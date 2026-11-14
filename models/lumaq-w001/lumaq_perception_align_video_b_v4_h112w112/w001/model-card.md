# lumaq_perception_align_video_b_v4_h112w112 · w001

## 发布信息

| 字段 | 本次内容 |
|---|---|
| LumaQ 模型名 / 发布角色 | `lumaq_perception_align_video_b_v4_h112w112` / `video-align` |
| 训练 model_id | `advanced-align` |
| 权重修订 / 当前状态 | w001 / 阶段版 `staged` |
| 发布时间（上海） | 2026-11-13T15:55:13+08:00 |
| 模型负责人 / 发布人 / 贡献者 | longshaoyi / longshaoyi / longshaoyi（训练、评测与交付） |
| 权重选择 | 平台项目 17 实验 452，实验 UUID `f9d68402-9b34-4874-9b42-83c22366aa86`，第 200 轮 `last.pt` 的 `ema`，源 checkpoint SHA256 `a03d899c3e08a2cf521a424481cd342b3b6ae38500c173c577d4398225b15e87` |
| 源码 | 冻结训练 Git SHA `5e5f63248800a0aedd8a0c49ec36999b6542ac9c`；共用整图前端 Git SHA `4f7287a97147e59e0608a39b98143d2652739bb3`；网络和交付入口随包冻结 |
| 效果摘要 | 第 200 轮 EMA，公共 106 点五集 P95 7.38 / 9.61 / 8.91 / 49.10 / 172.65 px。 |

## 固定交付文件

交付根为 `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_video_b_v4_h112w112/w001/`。

| 用途 | 完整 OSS URI | SHA256 | 字节数 |
|---|---|---|---|
| PyTorch FP32 EMA state_dict | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_video_b_v4_h112w112/w001/lumaq_perception_align_video_b_v4_h112w112__w001__ema__fp32.pt` | `7e6428de9702a543fc527b08ca68e609ff64ebbd962af99efbffde82cf1ad860` | 5912675 |
| ONNX FP32 单文件（opset 18） | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_video_b_v4_h112w112/w001/lumaq_perception_align_video_b_v4_h112w112__w001__ema__fp32.onnx` | `7c1e1fc901edfb6b05ce6ca2b17d0478b27b9d5798a994ca11e01c936aa7271d` | 5790164 |
| PyTorch 网络和 EMA 加载 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_video_b_v4_h112w112/w001/align_model.py` | `dfbe29a2f19dc7f38c44173718d7046c263ff23f36bb42b0ffeb1eaab87945be` | 2302 |
| 共用前后处理和整图推理 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_video_b_v4_h112w112/w001/infer_align.py` | `dda43a6036a16d09ea0c2eecc1d11611d07a6db7bb106467ea5a9adcc25b1529` | 4679 |
| 推理配置 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_video_b_v4_h112w112/w001/inference-config.yaml` | `a38c4184d9e3efef7d9d7554fe3ed62643a616fb783c34e37025d89c62562d1d` | 691 |
| 发布用训练配置摘要 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_video_b_v4_h112w112/w001/training-config-summary.yaml` | `fa91d6318ff0960e40cbf49663ecd67ced61895622ee01c9eaf7e41e4bf42676` | 2269 |
| 复验入口 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_video_b_v4_h112w112/w001/verify_align.py` | `9daaa1bdc5a2471872bb3cda55982fd6a147c9cabbcbf946c69e9be3324525a6` | 5205 |
| 真实原图及裁片清单 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_video_b_v4_h112w112/w001/verification-inputs.json` | `157386b6806388752f5f1fd8aa0817a935093e8f8d26a71d0c20721314ed17c9` | 2992 |
| 全头数值对照 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_video_b_v4_h112w112/w001/verification.json` | `848f91a9bd47351c41225c54eb2405227bdbcf235f68c8fb6475aeba0677d077` | 2382 |
| 同裁片的全头输出及回映射坐标 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_video_b_v4_h112w112/w001/verification-outputs.npz` | `bfc5f859e7f2da19eac73ad80d0c292a51e09683ecb37e177a8f707f7fa38d73` | 27482 |
| 整图回映射与调用记录 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_video_b_v4_h112w112/w001/image-verification.json` | `f8e3c921f04725588b3c0be8448016fb88eb1474e2e8b2b5d22a54fe5b10d510` | 171770 |

上述文件于 2026-11-13T15:53:23+08:00 经 OSS GET 回读，字节数及 SHA256 全部一致。本文同文快照为 `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_video_b_v4_h112w112/w001/model-card.md`。训练原始解析配置与运行绑定按项目 17 的实验身份查阅。解析配置原件 SHA256 为 `9fd1b3d8ae47a7eaf3ed2bde7ab521bda30cda234c51d7db56c58e0c38a5c341`，`run.json` SHA256 为 `7551d8ef3c8781abf122131314f8f6f70fd143fabfd91ae8d0093505b23f8dac`；包内附发布用训练配置摘要。

## 网络、前后处理与使用范围

- 单 FC 四头网络，FP32 NCHW 输入 `input [N,1,112,112]`，动态批次。先将 192×192 灰度裁片做 z-score，再用 Area 缩采样为 112×112 网络输入。骨干末端的 2×2 特征在网络内双线性插值至 3×3。
- 输出 `result [N,564,1,1]` 为 192 裁片坐标下的 282 对 XY，前 106 对为公共点；`face_score [N,1,1,1]`、`eye_score [N,4,1,1]`、`mouth_score [N,2,1,1]` 保留网络输出。
- 两种后端共用 `infer_align.py`。整图路径使用冻结 Advanced Detect 框、Advanced Template 的方向与修框逻辑，以及冻结 Advanced Align 三轮前端；学生推理使用末轮裁片。坐标通过该 192 裁片的逆变换回映射原图。学生张量和原图关键点分别保存在 `student-outputs.npz` 和 `result.json` 的 `student` 字段。
- 发布角色为 Video Align。业务接入可从 `points106` 取 106 个原图关键点，从 `face_score` 取人脸分数。网络还提供完整 282 点与眼、嘴分数。原 Video 网络的独立辅助张量 `reshape_ip3` 需要该头的调用方继续走原接口；本包保留四个真实网络输出，未派生该张量。五集定量的参考教师是 Advanced Align。
- 训练与验证使用 `native-align-png-online-20261109-v2` 的 PPR10K 分组清单，OSS 根 `oss://ppu-train/users/lsy/beauty-model-training/datasets/native-align-png-online-20261109-v2/`。教师在 CPU FP32 单线程生成在线目标。Advanced Align 教师权重 SHA256 `8fbab4e937c9e03a9f5b22a96dad08ba2b14208554703ae0beca1af169ab47e2`，图 SHA256 `3f8424297d319c288856c9d7f3d05da7e63a03fe7b8f04d7478ce14fbdf2ef39`。已认可参考见[教师基线](../../docs/teacher-baselines.md)。

## 使用与复验

从项目仓库检出前端 SHA `4f7287a97147e59e0608a39b98143d2652739bb3`，保留 `assets/pretrained/` 中项目冻结的 Advanced Detect、Template 和 Align 权重。验证环境 Python 3.13、PyTorch 2.12.0、ONNX Runtime 1.22.0。以下在项目源码根目录执行，原图可用清单中的固定样本。

```sh
git switch --detach 4f7287a97147e59e0608a39b98143d2652739bb3
python -m pip install -e . 'onnxruntime==1.22.0'
export PYTHONPATH="$PWD/src"
bundle="$(mktemp -d)"
ossutil cp -r 'oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_align_video_b_v4_h112w112/w001/' "$bundle/" --region cn-wulanchabu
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

3 个真实裁片的 N=1、2、3 全头对照通过，最大绝对差 0.000107。3 张原图均完成三轮教师前端、学生末轮推理及 282 点回映射，PyTorch/ONNX 原图坐标分量最大绝对差 0.000153 px。回读交付物后复验退出码 0，全头记录及 NPZ 与上传前相同。

## 当前效果和缺口

五集各自使用冻结教师末轮同输入协议。指标为公共 106 点逐脸平均原图误差的均值、P95、R3。R3 表示距离小于 3 px 的计分脸比例。已绑定源 checkpoint 与 EMA，五集覆盖 509 张原图、592 张计分脸。ONNX 已通过上述导出对照，独立全量 Benchmark 待测。

- `oss://ppu-train/users/lsy/beauty-model-training/datasets/benchmark-atlas20-20261109-advanced-roi-v2/`，参考身份 SHA256 `dadf17d01164c468b20caed63fa7bed9196445ec4f290eef497597fb770be679`，来源清单 SHA256 `093e75ea6d1b9194063a9fbc57b14dadc8e5e962d3b7b653bfb285a20b84aa8c`。
- `oss://ppu-train/users/lsy/beauty-model-training/datasets/align-real-portrait-20261111-v2/`，参考身份 SHA256 `2d7bc7bcb04ffb701b1daa4f36e655a20620a44c3f545cd82e54379688128429`，来源清单 SHA256 `0710d6d6fd28003140c9cc0e7d70375f2ca4b5f77e540f580e83ab6931820d44`。
- `oss://ppu-train/users/lsy/beauty-model-training/datasets/align-phone-closeup32-20261113-v1/`，参考身份 SHA256 `5b6a9bcba9f2142c02e0e6706fae7458c22d710a7d8742a1d62a14f7c8668216`，来源清单 SHA256 `e28697baefb604017b56b6efb452274328d5eb54ffdd5ebe40deb075879eb113`。

| Benchmark | 平台数据版本 / 清单 SHA256 | 均值 / P95 / R3 | 覆盖 | 平台和结果摘要 |
|---|---|---|---|---|
| test0729_249 | 38 / `75356bebc8076979c7fe12d21c787ab7b9412092205c250e6f31831376d8a0de` | 2.77 px / 7.38 px / 70.26% | 249 图；计分 306 脸，拒绝 43 脸，无脸 24 图，错误 0 | [Benchmark 344](https://train.lightmeta.com/experiments/reports/benchmarks/344/files/attachments/0)，评测 JSON SHA256 `5e36c52f5e12df3754ca7bd37c975de35c0e99023f077c209a4594dd14fe5306` |
| benchmark105 | 37 / `2d1cd79ae0875fcc2bdb2e72d7b15d7641b099075bc0c9d541972481f05791aa` | 3.92 px / 9.61 px / 51.82% | 105 图；计分 110 脸，拒绝 2 脸，无脸 0 图，错误 0 | [Benchmark 343](https://train.lightmeta.com/experiments/reports/benchmarks/343/files/attachments/0)，评测 JSON SHA256 `0364daf8b1bbc5f2386712c29f05fb27b3088602a4031df29b12907e996f5ac1` |
| skin-research65 | 243 / `38482f571f65a8df91c6ed9ab908d96962770fe25a971de6097b060506e78c88` | 4.64 px / 8.91 px / 23.88% | 65 图；计分 67 脸，拒绝 0 脸，无脸 0 图，错误 0 | [Benchmark 345](https://train.lightmeta.com/experiments/reports/benchmarks/345/files/attachments/0)，评测 JSON SHA256 `87dff6d8e67c8645c2566a76daef98218b4994bc9c87bb7139b4af049de6d67b` |
| sony-a7r3-office58 | 244 / `dcfeddf6509e103afcc552791c90aeb68059f1bbcdaa264a68304f1d354410d3` | 22.15 px / 49.10 px / 0.00% | 58 图；计分 81 脸，拒绝 8 脸，无脸 0 图，错误 0 | [Benchmark 346](https://train.lightmeta.com/experiments/reports/benchmarks/346/files/attachments/0)，评测 JSON SHA256 `4892c9fab6d61b35d353dad0e734751ba9880b990ecfa4ab098dec063e46676e` |
| phone-closeup32 | 245 / `1ec0032c84c51478be5603b98fdbb801792261501102abc87fb93f60cf17146d` | 90.84 px / 172.65 px / 0.00% | 32 图；计分 28 脸，拒绝 4 脸，无脸 2 图，错误 0 | [Benchmark 347](https://train.lightmeta.com/experiments/reports/benchmarks/347/files/attachments/0)，评测 JSON SHA256 `9fed5b814a7469470b8d5c6f923a02e331f16726a43206dc02b4ccc0a01635fc` |

- 1,448,347 个学习参数。既有 EMA 网络测量为 78.70M 核心 FLOPs，单线程 CPU FP32 网络 P50/P95 为 3.03/3.49 ms，使用驻留输入。正式目标设备及整链效率待验。
- 五集 P95 仍高于 3 px 复刻目标。原 SDK 等价、学生多轮反馈、生产接入与独立复核待验。

## 验收及后续记录

- 2026-11-13T15:55:13+08:00 登记 w001 阶段版，已完成 OSS 回读和真实输入复验。
- `accepted` 待验。已有五集证据见 [Align 训练阶段与结构对比](https://train.lightmeta.com/experiments/reports/benchmarks/161/files/attachments/0)。
