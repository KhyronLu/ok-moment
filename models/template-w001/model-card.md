# lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95 · w001

## 发布信息

| 字段 | 本次内容 |
|---|---|
| LumaQ 模型名 / 原 model_id | `lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95` / `video-template` |
| 权重修订 / 当前状态 | `w001` / `staged` |
| 发布时间（上海） | 2026-11-12 14:47:06 +0800 |
| 模型负责人 model_owner | guozeshi |
| 发布人 publisher / 贡献者 contributors | guozeshi / guozeshi（训练、评测、导出） |
| 效果摘要 / 使用限制 | 300-VW 64 段、123,405 帧，成功 122,261 帧（99.07%），跟踪 Align 拒绝 238 帧、初始化 Align 拒绝 604 帧。 按 Align 接受且 IoU ≥ 0.5 计成功；人工标注参与评测目标关联。真实 pipeline 闭环与原 SDK 等价待验。 |
| 训练源码 / 交付推理源码 | `5c1b44ba57fb8c6b4f3aa2c36c0b68697d8d09b8` / `5c1b44ba57fb8c6b4f3aa2c36c0b68697d8d09b8` |
| 来源运行 / 轮次 / 权重选择 | `/data/users/lsy/beauty-model-training/experiments/guozeshi/video-template/student3-spatial-late-warm-no-shift-300vw-r01` · 第 5 轮 · `ema`，FP32 |

## 固定交付文件

交付根 `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95/w001/`。

| 文件用途 | 完整 OSS URI | SHA256 | 字节数 |
|---|---|---|---:|
| architecture.svg | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95/w001/architecture.svg` | `0bb6bffa8a93f82aec5749bb3da51fcd386c262a18cf162e8408432e7f127bf9` | 4397 |
| efficiency.json | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95/w001/efficiency.json` | `15ec9457f169fe9350d8f986caba59b9549b83080627ac9117cf991ad9392f89` | 34010 |
| inference-config.yaml | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95/w001/inference-config.yaml` | `133863e4fdeaf6725f6ef46e7dec337be554a58ceb1dc775cb732551f7bd00f3` | 2104 |
| lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95__w001__ema__fp32.onnx | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95/w001/lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95__w001__ema__fp32.onnx` | `fee908e7226aed32491b33b6882d9c87ce8dad937f9ee52443d5f749dc49fbee` | 53263 |
| lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95__w001__ema__fp32.pt | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95/w001/lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95__w001__ema__fp32.pt` | `6fb8b87875d63c5f8cd1355c1dffb495e7735bf11afc829ba5c821ee8fccab48` | 191462 |
| public-benchmark.json | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95/w001/public-benchmark.json` | `c0cbe3e3f3f7bb2a2157e0c11cb5a44b1f29d8b9bfec8367f324a605c79ec502` | 292026 |
| real-input.npz | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95/w001/real-input.npz` | `732d76c57225c9d183d7568bb0307de4754399fe7bce6a5721520fddc0fd0661` | 9869 |
| resolved-config.yaml | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95/w001/resolved-config.yaml` | `a3136933f4191f9feebf2c5002d6309294f153234e0dccef4ba0b85b8d3ab4af` | 2277 |
| training-source.json | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95/w001/training-source.json` | `6ad3d710e1fa873af13505fad3bf5c3506a78523a823fe52a4433959ab020074` | 1616 |
| verification.json | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95/w001/verification.json` | `65a5af22a403c7c9e0e046aec13d7299f94a7f78221ae501e388abae38ba8c72` | 3813 |
| verify-release.py | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95/w001/verify-release.py` | `16413f82a8c6b4585e63db3a7855cbbfa6b552129b40faaed8fe633bd34d1ad4` | 3998 |

OSS 对象逐个执行 GET，并与本次快照核对字节和 SHA256，通过时间 2026-11-12T14:44:18+08:00。同文快照位于 `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95/w001/model-card.md`。

## 网络、输入输出与来源

- 网络实现 `src/beauty_training/archs/students/template.py`，`VideoTemplateRegressionAblation`，构造参数 `{"model_id": "video-template", "regression_variant": "spatial_head"}`。架构图与源码摘要随版本冻结。
- 输入是已准备的 FP32 NCHW 张量。`data_0` 1×1×63×63；`data_1` 1×1×95×95。
- 前后处理。上游 Advanced Detect/Align；模板与搜索区是 [0,255] GRAY8 裁片转 FP32，学生内部 /255；双输入缓存模板图块，使用原网格解码和 Align 闭环。
- 教师为冻结 `video-template`，原资产 `models/video-template/model.pncr`。权重 SHA256 `3a0c0d8c263b072c5630662c546e520222827e6fb608d086b4263f398ccabcb2`，图 SHA256 `43abbd10b56ef81dace3fbe2449c7ffe430517f14e386a5d8c9f299787cb474a`。
- 数据与 GT。oss://ppu-train/users/lsy/beauty-model-training/datasets/guozeshi-300vw-template-50k-no-shift-v1/train.jsonl；人工框混合续训，去掉人工平移。训练、验证和测试 manifest 摘要见训练来源记录。

### 全部输出头

- `convolution16` · 1×20×9×9 · 框回归
- `convolution18` · 1×10×9×9 · 锚点分类
- `innerproduct2` · 1×20×1×1 · 模板方向
- `slice0_0` · 1×8×2×12 · 搜索边界上缘
- `slice0_2` · 1×8×1×12 · 搜索边界下缘
- `slice1_0` · 1×8×9×2 · 搜索边界左缘
- `slice1_2` · 1×8×9×1 · 搜索边界右缘

## 如何使用与已执行验证

需要有项目 OSS 读取权限及 Codeup 仓库访问权限。已验证环境为 Python 3.13、PyTorch 2.12.0、NumPy 2.2.6、ONNX Runtime 1.31.1，依赖另含 PyYAML。在已克隆的仓库根目录执行以下命令。

```sh
git fetch origin 5c1b44ba57fb8c6b4f3aa2c36c0b68697d8d09b8
git worktree add --detach ./lumaq-source-video-template 5c1b44ba57fb8c6b4f3aa2c36c0b68697d8d09b8
mkdir -p ./lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95-w001
for f in lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95__w001__ema__fp32.pt lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95__w001__ema__fp32.onnx inference-config.yaml verify-release.py real-input.npz; do
  ossutil cp "oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95/w001/$f" "./lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95-w001/$f" --region cn-wulanchabu
done
python "./lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95-w001/verify-release.py" --repo "./lumaq-source-video-template" --out "./lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95-w001/verification-local.json"
```

实测使用配置内真实样本 **007-000196-000241**（300-VW 真实模板/搜索裁片，既有固定裁片评测）。按精确源码加载 PyTorch 和 ONNX，CPU FP32 运行，7 个输出头全部通过数值对照，最大绝对差 5.01e-06，退出码 0。验证范围为网络输入张量到输出张量。执行记录见上表 `verification.json`。

## 当前效果和缺口

公开标注评测见 `public-benchmark.json`。300-VW 64 段、123,405 帧，成功 122,261 帧（99.07%），跟踪 Align 拒绝 238 帧、初始化 Align 拒绝 604 帧。 按 Align 接受且 IoU ≥ 0.5 计成功；人工标注参与评测目标关联。真实 pipeline 闭环与原 SDK 等价待验。

| Benchmark | 数据 manifest SHA256 | 指标及覆盖 | 报告 OSS URI/SHA 或原因 |
|---|---|---|---|
| test0729_249 | — | 待验 | 尚无本次精确权重的该集评测记录 |
| benchmark105 | — | 待验 | 尚无本次精确权重的该集评测记录 |
| skin-research65 | — | 待验 | 尚无本次精确权重的该集评测记录 |
| sony-a7r3-office58 | — | 待验 | 尚无本次精确权重的该集评测记录 |
| phone-closeup32 | — | 待验 | 尚无本次精确权重的该集评测记录 |

- 效率。8,028 参数，974,744 核心 MACs、1,949,488 核心 FLOPs，核心计算仅计卷积和线性层。Apple M4 Core ML `.all`、固定合成输入、网络调用 P50/P95 为 FP32 0.157/0.172 ms、FP16 0.168/0.181 ms。见 `efficiency.json`，其中保留逐头转换数值诊断。正式同机真实输入 FP32 教师/学生时延待验。
- 尚缺。完整部署流水线验证、适用必测集评测与独立验收，按现行 policy 补齐。

## 验收及后续记录

- `staged`。2026-11-12 14:47:06 +0800 首次阶段发布，固定权重已回读验证。
- `accepted`。待独立验收。
