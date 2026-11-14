# lumaq_perception_detect_video_t_v1_h640w640 · w001

## 发布信息

| 字段 | 本次内容 |
|---|---|
| 模型 / 部署目标 | YOLOv7-lite-t-pad 灰度 · best / `video-detect` |
| LumaQ 名称 | `lumaq_perception_detect_video_t_v1_h640w640` |
| 版本 / 状态 | `w001` / 阶段版 `staged` |
| 发布时间（上海） | 2026-11-13T12:11:06+08:00 |
| 模型负责人 / 发布人 / 贡献者 | longshaoyi / longshaoyi / longshaoyi（微调、评测、交付） |
| 训练及推理源码 | `3be5c0ec1622a3c39c62e71f9a8c6bc43ad9026c` |
| 训练来源 | 实验 282，运行 UUID `72338635-f86b-4ca1-9de1-14e3baac57fb`，200 轮完成。PPR10K 验证 loss 最低的第 25 轮，raw `model`，FP32。来源 `oss://ppu-train/users/lsy/beauty-model-training/experiments/longshaoyi/advanced-detect/yolov7-lite-t-pad-gray640-ppr10k-b32-g64-200-ppu1-r01/best.pt` |
| 训练 checkpoint ID / 教师 | `advanced-detect` / 动态 Advanced Detect |

本版与 Advanced 发布的两种模型文件各自逐字节相同。共用实拍全输出归档 `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_detect_advanced_t_v1_h640w640/w001/verification-tensors.npz`，SHA256 `0ff6717f0c365320fe4e29e8a95ad065da109ef110b25d000d701b77ed359438`，23762643 字节。加载本 PyTorch 文件时，checkpoint 原始 ID 为 `advanced-detect`。Video 教师一致性待测。

## 固定交付文件

交付根 `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_detect_video_t_v1_h640w640/w001/`。下列路径相对于此目录。表内文件于 2026-11-13T12:11:06+08:00 经 OSS GET 回读，SHA256 和字节数相符。OSS 同文说明为 `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_detect_video_t_v1_h640w640/w001/model-card.md`。

| 文件用途 | 文件名 | SHA256 | 字节数 |
|---|---|---|---|
| PyTorch FP32 原始 checkpoint | `lumaq_perception_detect_video_t_v1_h640w640__w001__raw__fp32.pt` | `9297704f4e12b228bb8fe2a84423f2f2183db5d562f294e8f9784323391afbc6` | 3313301 |
| ONNX FP32，opset 17 | `lumaq_perception_detect_video_t_v1_h640w640__w001__raw__fp32.onnx` | `4b9720629eee312af269850819291348e2614c7a19bcb6d2bc095889ba61e6e4` | 1164273 |
| 训练解析配置 | `resolved-config.yaml` | `245252be6da52f82469a6f3defa6f16b6ec7ef82ed76e58f677e95efec4c3f2b` | 2060 |
| 推理配置 | `inference-config.yaml` | `f7a6b49dd2caa323046b521e1484f208acc9be7edc24ad97b901fbe2ed9c56bf` | 615 |
| 双后端推理及 ONNX 导出入口 | `infer-yolov7-gray.py` | `c1be6e47b98c20dad665d9de25a8cf65934e9e1ba19bbb6da66ca87703a51ecc` | 7014 |
| 冻结架构图 | `architecture.svg` | `d914fe9355656cc6db799da88c64f80ab5467176cecc295908d1a85faa08bb63` | 5886 |
| 三张实拍输入清单 | `verification-inputs.json` | `22f1a50e386f80b53a7e115cfc1686db8381b6a8549aae15bbf8b58a7dd564b6` | 843 |
| 全输出及框验证记录 | `verification.json` | `e0392a293e5e7a75abcbe925c11fab1a78a9f87ad7d1635ed4672b671f859406` | 9580 |

训练 YAML 由 `oss://ppu-train/users/lsy/beauty-model-training/experiments/longshaoyi/advanced-detect/yolov7-lite-t-pad-gray640-ppr10k-b32-g64-200-ppu1-r01/resolved-config.json` 等值转换，原件 SHA256 `da05f4e3b1346a5284903d3f45432aa1b2e2a3f38d20f334a4306a3a5e76d952`。

## 前处理、网络和后处理

- **原图到张量。** 以 EXIF 转正，按 ICC 转换到 sRGB，要求不透明输入。使用 OpenCV `INTER_LINEAR` 等比将长边缩放至 480，宽高按 Python `round` 取整且至少为 1。缩放后的 RGB 用 `COLOR_RGB2GRAY` 转为灰度，再居中放入值为 114 的 640×640 画布。奇数补边的余量在右或底。转 FP32 除以 255，组成 `images [N,1,640,640]`。同一批次内每张图独立保留原尺寸、实际两轴缩放与偏移。
- **网络。** `src/beauty_training/archs/students/yolov7_lite.py` 的 `YOLOv7LiteT(channels=1)`，251,947 个学习参数。参考预训练首层 RGB 核求和，初始化 SHA256 `04ea1dedc42c336004a29a770da8cbc795e50b0d835366b611578fd7648a1f3a`。ONNX 接收已处理的张量，N 动态，C/H/W 固定。
- **完整输出。** 三个原始头为 `p3 [N,3,80,80,21]`、`p4 [N,3,40,40,21]`、`p5 [N,3,20,20,21]`。ONNX 同时输出 `predictions [N,25200,21]`，已按 stride 8/16/32 和冻结 anchors 解码。每个候选依次是画布中心 xy、宽高、objectness、单类 face 概率和五个关键点三元组（x、y、分数）。
- **张量到原图框。** 分数为 objectness × face，保留 ≥0.25 的候选。将中心和宽高转换为 XYXY，减去 padding 并除以实际两轴缩放，再裁到原图连续边界 [0,W] / [0,H]，剔除退化框。在原图坐标用 OpenCV NMS，IoU 0.45，返回零基连续 `[x1,y1,x2,y2,score]`。五点逆映射后保留为诊断，未接受关键点监督或验收。
- **来源。** 契约 `yolov7-lite-t-pad-gray640-v1`。输入为整张图片，无需上游 ROI。离线框监督来自动态 Advanced Detect CPU FP32 单线程，教师契约 `atlas-python-advanced-roi-v2`，权重 SHA256 `acdd816436e6295f47d29d99ef2048d715cecc60030b6cc05a5fcdfb80817dac`，教师图 SHA256 `e386026b3d443503e6a8da82c586798a8fb2d23c6f4790571f33928f6da03cae`。
- **训练及验证数据。** 冻结 PPR10K 伪框监督，train 8,738 张、val 2,286 张。完整数据根 `oss://ppu-train/users/lsy/beauty-model-training/datasets/ppr10k-advanced-native-yolov7-gray-20261112-v1/`，train manifest SHA256 `acd41d2e2b5bc49556915c4e62103b82e00276986038426e6350f3643f57026d`，val manifest SHA256 `263fd9bc7e0f3ce9755d96c4fd8b9e31cfcd65c75ca926ee2f34a674e3ef3f25`。来源和教师调用记录见该目录的 `summary.json`，SHA256 `02f04311bada8c6b73f169e15cc7316949282acc9d09fffc878aeaa682688da1`。

## 下载与复验

在本项目检出 `3be5c0ec1622a3c39c62e71f9a8c6bc43ad9026c`，安装项目依赖和 `opencv-python-headless==4.11.0.86`、`onnxruntime==1.22.0`。本次使用 Python 3.13、PyTorch 2.12.0、ONNX 1.20.1、ONNX Runtime 1.22.0、OpenCV 4.11.0。下列命令使用具备项目读取权限的 OSS 客户端。

```sh
git checkout --detach 3be5c0ec1622a3c39c62e71f9a8c6bc43ad9026c
export PYTHONPATH="$PWD/src"
bundle="$PWD/.video-detect-yolov7-w001"
mkdir -p "$bundle"
ossutil cp -r 'oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_detect_video_t_v1_h640w640/w001/' "$bundle/" --region cn-wulanchabu
python - "$bundle" <<'PYINPUTS'
import json, pathlib, subprocess, sys
folder = pathlib.Path(sys.argv[1])
for row in json.loads((folder / "verification-inputs.json").read_text()):
    subprocess.run(["ossutil", "cp", row["oss_uri"], str(folder / row["file"]),
                    "--region", "cn-wulanchabu"], check=True)
PYINPUTS
python "$bundle/infer-yolov7-gray.py" "$bundle"/JL-BM-V1-001.png \
  "$bundle"/JL-BM-V1-006.png "$bundle"/JL-BM-V1-007.png \
  --config "$bundle/inference-config.yaml" --checkpoint "$bundle/lumaq_perception_detect_video_t_v1_h640w640__w001__raw__fp32.pt" \
  --onnx "$bundle/lumaq_perception_detect_video_t_v1_h640w640__w001__raw__fp32.onnx" --output "$bundle/replay"
```

单后端推理时只传 `--checkpoint` 或 `--onnx`。复验输出 `result.json` 与 `tensors.npz`。两种格式在三张 benchmark105 实拍上验证，覆盖 N=1 和 N=3、横竖图和所有输出。三张图的 prepared tensor 与历史评测归档逐字节相同，PyTorch 框与历史 best 框在数值容差内一致。ONNX 与 PyTorch 的原始头最大绝对误差 0.000341，完整解码张量 0.00153，最终框及五点按同一后处理通过数值对照。执行记录为 2026-11-13T12:09:19+08:00，退出码 0。

## 五集结果与验收状态

共 509 张。结果绑定本版 PyTorch 权重，比较动态 Advanced Detect 教师框，IoU ≥0.50 一对一匹配。分数衡量教师框一致性。ONNX 的本次对照范围为上述三张实拍。冻结身份和来源清单摘要见 `oss://ppu-train/users/lsy/beauty-model-training/reports/detect-comparison/20261111-v1/yolov7-gray-20261113-v2/identity.json`，SHA256 `9c5642bb855aa037e29c60d5d018af09e7523a89fa3c1a5a7c704e775ac31c98`。

| Benchmark | 数据版本 ID | F1 | Precision / Recall | 覆盖及 TP / FP / FN | 既有平台记录与 OSS 摘要 |
|---|---|---|---|---|---|
| test0729_249 | 38 | 88.80% | 84.86% / 93.12% | 249 张，325 / 58 / 24 | [332](https://train.lightmeta.com/experiments/reports/benchmarks/332/files/attachments/0)，`oss://ppu-train/users/lsy/beauty-model-training/experiments/longshaoyi/advanced-detect/yolov7-lite-t-pad-gray640-ppr10k-b32-g64-200-ppu1-r01/tests/test0729_249/evaluation.json`，SHA256 `4d459278c9d92bbdef28f4bf8f64c9ed435512d08bc3d5878a7412f402a26d7c` |
| benchmark105 | 37 | 97.80% | 96.52% / 99.11% | 105 张，111 / 4 / 1 | [328](https://train.lightmeta.com/experiments/reports/benchmarks/328/files/attachments/0)，`oss://ppu-train/users/lsy/beauty-model-training/experiments/longshaoyi/advanced-detect/yolov7-lite-t-pad-gray640-ppr10k-b32-g64-200-ppu1-r01/tests/benchmark105/evaluation.json`，SHA256 `a45a67319775fe90dd4cb6b337dc9d90f6f385557cb2dc589f4df207191d55b0` |
| skin-research65 | 243 | 98.53% | 97.10% / 100.00% | 65 张，67 / 2 / 0 | [330](https://train.lightmeta.com/experiments/reports/benchmarks/330/files/attachments/0)，`oss://ppu-train/users/lsy/beauty-model-training/experiments/longshaoyi/advanced-detect/yolov7-lite-t-pad-gray640-ppr10k-b32-g64-200-ppu1-r01/tests/skin-research65/evaluation.json`，SHA256 `d91500fe099e2ac9fa1b2b4a370516a65fa4fdc57aeec56f420d52994cd16a76` |
| sony-a7r3-office58 | 244 | 87.57% | 84.38% / 91.01% | 58 张，81 / 15 / 8 | [331](https://train.lightmeta.com/experiments/reports/benchmarks/331/files/attachments/0)，`oss://ppu-train/users/lsy/beauty-model-training/experiments/longshaoyi/advanced-detect/yolov7-lite-t-pad-gray640-ppr10k-b32-g64-200-ppu1-r01/tests/sony-a7r3-office58/evaluation.json`，SHA256 `dc98a84864ff5c5151da4d6a6fbf975007033202dcb8c1d6e007cc6fcf946b2a` |
| phone-closeup32 | 245 | 90.62% | 90.62% / 90.62% | 32 张，29 / 3 / 3 | [329](https://train.lightmeta.com/experiments/reports/benchmarks/329/files/attachments/0)，`oss://ppu-train/users/lsy/beauty-model-training/experiments/longshaoyi/advanced-detect/yolov7-lite-t-pad-gray640-ppr10k-b32-g64-200-ppu1-r01/tests/phone-closeup32/evaluation.json`，SHA256 `321c60ada883dbd2640812ac18ec4862996321d9bdddd647b79571d035bd95dc` |

索尼集有 8 个漏框、15 个多框。卷积计数为 337,043,200 MACs，按 1 MAC = 2 FLOPs 得到 674,086,400 核心 FLOPs，未计 BN、SiLU、池化、重排与解码。本 checkpoint 的同设备 FP32 教师对照 P50/P95 和独立验收待完成。当前登记为阶段版 `staged`，已验收版暂无。
