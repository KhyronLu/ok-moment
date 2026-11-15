# lumaq_perception_pose_advanced_b_v2_c212h1w1 · w001

## 发布信息

| 字段 | 本次内容 |
|---|---|
| LumaQ 模型名 / 原 model_id | `lumaq_perception_pose_advanced_b_v2_c212h1w1` / `advanced-pose` |
| 权重修订 / 当前状态 | `w001` / **staged（阶段版，尚未正式验收）** |
| 发布时间 | 2026-11-11T22:38:52-08:00（洛杉矶）；2026-11-12T14:38:52+08:00（上海） |
| 模型负责人 model_owner | lukailong（来自 model-status.json） |
| 发布人 / 贡献者 | lukailong / lukailong 的 Pose 实验、转换与交付；Agent 执行；无独立复核签名 |
| 效果摘要 / 限制 | Q1 seed43 last EMA，历史 r01 完整验证 2,736 次调用，MAE 0.0017104681179194745 rad；仅 prepared tensor 网络交付；不代表正式 Benchmark 或 App 整链通过 |
| 训练源码 | `7f8f2d1a83a427a58fca6b298d866c7c390ac3b2`（Q1 数学继承冻结 5c7df7f） |
| 交付推理源码 | `4db697f012a25d846c77d20f16553fc6e2ffd4c9`；从最新 main 8be964e 建独立分支，移入逐字节相同的 Q1 实现并加三后端入口 |
| 运行 / 轮次 / 权重选择 | `pose-struct-seeds-run01-q1-s43`；第 1,585 轮，110,915 次更新；`last.pt` 的 `ema`，不是 raw/model |
| 选择依据 | 只用已有完整验证结果，Q1 的 42/43/44 中 seed43 平均误差最低；本次未读固定测试集、未重新训练、未改基线或 v2 |

原训练 checkpoint：`oss://ppu-train/users/khyronlu/beauty-model-training/experiments/lukailong/advanced-pose/pose-struct-seeds-run01-q1-s43/last.pt`，SHA256 `5736acce92fb473daf3f171f3bfdddea6d8effaa53d82468514c766022d12614`。本次 `.pt` 提取纯 EMA state_dict，文件 SHA 与完整训练 checkpoint 不同，全部 tensor 逐项相同，包含 204 个固定标准化 buffer 元素。

本次使用 v2 名称，因为既有 `...b_v1...` 登记的是 hidden128/blocks3 的 PoseStudent，不能把 Q1 四层 GELU 网络冒名覆盖该架构。这里的结构命名 v2 **不是**验收标准 v2。保留 v1 原状态与原数据历史，新增独立阶段候选，不修改生产选择。

## 固定交付文件

交付根：`oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/`

PPU 同目录：`/data/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/`。

| 文件用途 | 完整 OSS URI | SHA256 | 字节数 |
|---|---|---|---|
| PyTorch FP32，EMA state_dict（含 μ/σ） | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/lumaq_perception_pose_advanced_b_v2_c212h1w1__w001__ema__fp32.pt` | `f812290a22e8f90e25177d8cb9941c7b108c6d794fd0d1305f6f5ae9800c9405` | 73253 |
| ONNX FP32，opset 17 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/lumaq_perception_pose_advanced_b_v2_c212h1w1__w001__ema__fp32.onnx` | `ea4c091152bc9dafac4fe5169fd7714025d73cb09ddba43622d69831b19dfc23` | 74113 |
| CoreML FP32 包的 ZIP；解压后使用 .mlpackage | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/lumaq_perception_pose_advanced_b_v2_c212h1w1__w001__ema__fp32.mlpackage.zip` | `d5ee27ecffe0e2c1e3909db20df5a05bcd4eb5e390a973c1ce665f72db82b8e3` | 67628 |
| 冻结训练配置（与原 JSON 语义一致） | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/resolved-config.yaml` | `b10f2c39d6b91c2803664d61fdf9748215dd34660b16a8c2254f09abc810dd91` | 2971 |
| 原解析配置的原字节 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/resolved-config.json` | `0ec4f0321b98133a8ed2326f643be2605e8ef7881be427587de49c017f083761` | 3738 |
| 可运行三格式推理配置，模型使用相对路径 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/inference-config.yaml` | `68b8f3058cbfbbaee7d66ebb747fa4a6f9f203126df9c6b34c3f11b0faaa8c6b` | 1922 |
| 原训练集 μ/σ 来源；推理无需读取此文件 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/train-statistics.json` | `46c56269ec6865e19b64753bfffa557415d8da4f409dae9e0afbaf18225ba52e` | 8235 |
| 已验证推理环境直接依赖 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/requirements-inference.txt` | `c2a10c3cdf47be78382d2e25557c565393211b4bec7b5edd00aba431f9f54217` | 91 |
| 真实验证输入，只有 data | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/smoke-input.npz` | `0081b0fcb8f51ec7d40649079dca77029a258b37c7492221dc8231deb6d91163` | 1110 |
| 来源、输入、权重、教师、图和数据摘要 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/provenance.json` | `1d640376984c28e7a0596c0bc5d315259316e9ee61647e253913da27c9da939e` | 3462 |
| 原训练/验证指标和分支诊断 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/training-summary.json` | `8268f50b3e588335c9304d002aeb048e9b76f1e4006812fdd68228194bc2c014` | 15697 |
| 本次三后端完整验证 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/delivery-validation.json` | `92faf30c0d95450ba134efb63290365af970c2743b6eea13bd388aed94186a3a` | 1654 |
| 原 FP32/FP16 转换诊断，保留失败信息 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/original-coreml-export-report.json` | `63b0f5e4fae046c9da4051b03731322a1374e30d99f5218ea83dbfc8634010dc` | 10557 |
| 与冻结 Q1 forward 一致的既有架构图 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/q1-architecture.svg` | `0ca3af27135575a3c8399867205a961e9ea929cd4f5ad027d45826a996f77a60` | 9082 |
| 逐文件 SHA256/字节数清单 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/artifacts-manifest.json` | `ad89658a94e4481cb2343ce31af5fd48dfcd7c26147143df6685985e4747422a` | 4763 |
| 30 个文件实际 GET 回读记录 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/oss-readback.json` | `c8e81683df04a1982ff49efc8baf21f23c3162a62b285ac59295386e033bc50e` | 5958 |
| CoreML 包成员 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/lumaq_perception_pose_advanced_b_v2_c212h1w1__w001__ema__fp32.mlpackage/Data/com.apple.CoreML/model.mlmodel` | `fdafd724dbd4ec3d38c3e82dfc811c0d11cdf358fcfb61a3bb743cfae0b0af7b` | 7342 |
| CoreML 包成员 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/lumaq_perception_pose_advanced_b_v2_c212h1w1__w001__ema__fp32.mlpackage/Data/com.apple.CoreML/weights/weight.bin` | `8eaa119bbeed3985d6009eaa0e49cf3be5b6667dea0fff86d2e11ed961e4112f` | 68504 |
| CoreML 包成员 | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/lumaq_perception_pose_advanced_b_v2_c212h1w1__w001__ema__fp32.mlpackage/Manifest.json` | `5efae2398f5cc2ac848e78ae13b121684d5510fae676a1d8fbb30262c99dfed1` | 617 |

CoreML `.mlpackage` 是目录包，不是单个 `.coreml` 文件；同时提供相同内容的 ZIP 便于下载。目录摘要为 `9623b0af22ad5b19bf04c1a73a9a6fe2526ffe0e1b8174043e9396a97455e033`，算法是对相对文件名→SHA256 映射按 key 排序、紧凑 JSON 编码后再 SHA256。三个包成员在上表逐项列出。

OSS 上传后于 2026-11-12T06:36:30.369554+00:00 实际 GET 回读 30 个模型/配置/证据文件，SHA256 与字节数全部一致。`oss-readback.json` 与本文快照随后单独上传并 GET 核对。同文快照：`oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/model-card.md`。自身 SHA 不写入正文；本地最终回执保留快照摘要。

## 网络、输入输出与来源

实现：`src/beauty_training/archs/students/pose_structure.py`，`PoseStructureStudent(model_id='advanced-pose', candidate='Q1')`。该文件 SHA256 `8ed226026f583f92c0f368997293caaa68e1ef0c88807b5aeb41ee5fc0f81778`，与训练版相同。网络内部对输入 `[66:168]` 的 102 维做固定 train-only z-score，然后 `Linear 102→80 → GELU → Linear 80→80 → GELU → Linear 80→24 → GELU → Linear 24→3`；GELU 为 exact/erf。μ/σ 已嵌入三种模型，**外部不能再标准化一次**。

输入是已经过 Pose 前处理的 106 点 xy 坐标，共 212 个 FP32 数，NCHW `[1,212,1,1]`；不是 RGB 图，也不是直接传入原图像素坐标。模型源码可以 N≥1，本次三个交付格式统一验证固定 N=1；ONNX/CoreML 不声明动态 batch。PyTorch/ONNX 输入名 `data`，CoreML 输入名 `input_0`。

| 输出 | PyTorch/ONNX | CoreML | Shape / dtype | 含义 |
|---|---|---|---|---|
| data1 | data1 | output_0 | `[1,66,1,1]` FP32 | 原输入 `[0:66]` 逐字节透传 |
| data3 | data3 | output_1 | `[1,44,1,1]` FP32 | 原输入 `[168:212]` 逐字节透传 |
| ip3 | ip3 | output_2 | `[1,3,1,1]` FP32 | 网络原始顺序的三个角度，rad；不是最终 App 角度字段 |

维持现有三头接口，没有采用此前讨论的“网络外移 data1/data3”。原生角度重排、符号和 fit_roll 补偿属于后处理，必须携带相同输入的拟合信息，不能直接把 ip3 三个元素按 yaw/pitch/roll 名字对外接线。

**前后处理范围：**本交付只验证 prepared tensor→全部三头，不包含检测、关键点提取、原图到 Pose 输入、原图绘制或时序。真实验证输入来自历史 `pose-atlas-ppr-rgb16-rne-v1`。现行整图入口仍必须使用统一 Advanced Detect/Advanced Align 来源和 `atlas-python-advanced-roi-v2` 检查；本阶段没有把旧 r01 数据改名为新 ROI v2，也没有证明该 checkpoint 已适配当前整图链。完整前后处理见仓库 `inference/` 和 `docs/inference-guide.md`，本次不声称 App 等价。

教师：`advanced-pose`，权重 SHA256 `92ac4ceddf57c8f2aee58076fddf0c826c836aa92943ba272ffe6ba84c87ce01`；图 SHA256 `e810166041312b116f4eb2ece484b8a594c1b33c26bde3aa78aa671f4d6d4759`；原教师 recovered forward SHA256 `0f91013f8de55a0308aa6c25f115e18f5d13825484ec40272393a2874cd85fa5`。teacher 为固定 CPU FP32 参考，不包含在这三个学生文件中。

训练和验证数据：`oss://ppu-train/users/lsy/beauty-model-training/datasets/pose-atlas-ppr-20261107-v1/`。训练原调用 8,866；验证 2,736；训练 manifest `manifests/advanced-pose/train.jsonl` SHA256 `296986d32d061d33bc4a236d2dc70996bb3c88fcf499d7903eba80625b533b5d`，验证 manifest `manifests/advanced-pose/val.jsonl` SHA256 `7415c1b62a387af93250f1acdfec84913fb44b5cf8f64a098ba31b5489b0a428`。train/val 内容指纹及增强缓存摘要见 `training-summary.json`；使用 A3 σ=2 px、K=16 的冻结 seed42 增强缓存，seed43 只改变模型初始化/打乱顺序，原始与增强各占一半。标准化只用 8,866 次原训练调用计算。

配方：batch256，AdamW lr 3e-3→1e-5，按更新数余弦、前500步线性热身，EMA0.99、clip1、weight_decay0、FP32；完整配置保留原值。`resolved-config.*` 中历史来源路径只用于追溯；推理使用 `inference-config.yaml` 的相对交付路径，不需要发布人的 PPU checkout、私人实验目录或教师权重。

## 如何使用与已执行验证

交付入口为 `tools/infer_published_pose.py`，不是把 LumaQ 名称传给既有教师 CLI。`.pt` 是 state_dict，需配合此精确源码；ONNX/CoreML 包内包含网络和参数，可在对应运行时单独使用。CoreML 按 `.ALL` 让系统选择设备，不代表已经证实运行在 GPU 或 ANE。

环境：macOS 27.2.1 Apple M4，Python 3.13.15，PyTorch2.12.0、NumPy2.2.6、PyYAML6.0.3、ONNX1.23.2、ONNX Runtime1.31.1、coremltools9.0。CoreML 最低部署目标 macOS14，未做 iPhone 实机检查。CoreML 运行要求 macOS；其他平台只安装 PyTorch/ONNX 所需依赖。训练原环境 PyTorch2.10.0，导出/加载为2.12.0，本次与既有 Mac 回放逐位一致。

独立获取源码示例（在新目录运行，依赖下载需要已有权限）：

```sh
git clone git@codeup.aliyun.com:6951f2cbb28d0aba0f5dff5b/beauty-model-training.git beauty-q1
cd beauty-q1
git checkout 4db697f012a25d846c77d20f16553fc6e2ffd4c9
# 下载到本机任意新目录后，按其中 requirements-inference.txt 安装。
# 已有 ossutil 凭据的机器：ossutil cp -r 'oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/' /absolute/download/w001/
python -m pip install -r /absolute/download/w001/requirements-inference.txt
python tools/infer_published_pose.py --config /absolute/download/w001/inference-config.yaml --input /absolute/download/w001/smoke-input.npz --backend pytorch --output /absolute/output/pt.npz
python tools/infer_published_pose.py --config /absolute/download/w001/inference-config.yaml --input /absolute/download/w001/smoke-input.npz --backend onnx --output /absolute/output/onnx.npz
python tools/infer_published_pose.py --config /absolute/download/w001/inference-config.yaml --input /absolute/download/w001/smoke-input.npz --backend coreml --output /absolute/output/coreml.npz
```

本机实际执行并成功的下载后 ONNX 命令（其余两个后端在相同交付配置上也成功，原命令执行结果见 `verification/*-smoke.log` 与 JSON 回执）：

```sh
cd '/Users/khyronlu/Documents/Codex/Face beauty training'
python3 /Users/khyronlu/.codex/skills/ppu-connect/scripts/run_ossutil.py cp -r 'oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_perception_pose_advanced_b_v2_c212h1w1/w001/' analysis/pose-q1-publication-20261111/readback/ --region cn-wulanchabu
analysis/pose-q1-publication-20261111/.venv/bin/python beauty-model-training-pose-q1-publication/tools/infer_published_pose.py --config analysis/pose-q1-publication-20261111/readback/inference-config.yaml --input analysis/pose-q1-publication-20261111/readback/smoke-input.npz --backend onnx --output analysis/pose-q1-publication-20261111/get-onnx-output.npz
```

真实输入 `smoke-input.npz` 来自验证集第0条 `ppr-1356_1-face000`，不是合成样本；其 SHA256 为 `0081b0fcb8f51ec7d40649079dca77029a258b37c7492221dc8231deb6d91163`。本轮不读取原图和固定测试数据。三个 CLI 均退出码0；所有输出头形状、FP32、有限值及透传字节验证通过。全部2,736调用也验证通过，覆盖 data1/data3/ip3，转换差异如下（不是学生对教师误差）：

| 相对同机 PyTorch FP32 | ip3 MAE / rad | ip3 最大绝对差 / rad | data1/data3 |
|---|---:|---:|---|
| ONNX Runtime CPU | 5.07629805083e-08 | 7.15255737305e-07 | 全部逐字节一致 |
| CoreML FP32 .ALL | 4.31183176424e-08 | 5.96046447754e-07 | 全部逐字节一致 |

新 PyTorch 加载器相对原 Mac eager 回放、此次 CoreML 相对原 FP32 CoreML 回放均逐位一致。ONNX full checker 通过；验证记录时间 2026-11-12T06:34:26.859780+00:00。完整 unittest 242项执行，239通过、3项因可选 TensorBoard/MediaPipe 环境跳过，0失败；含5项本次接口/篡改/标准化/输入检查。日志见 `verification/unittest.log`。

## 当前效果和缺口

原冻结 seed43 EMA 验证结果：平均误差 **0.0017104681179194745 rad（约0.0980°）**；逐调用三轴最大误差的P95/P99/最大分别 **0.381344° / 0.652527° / 1.658445°**。下颌线区间、yaw正负、|yaw|25°分支不一致为 **29 / 5 / 4** 次（各分母2,736）。原张量开发门槛通过 **0/2,736**，并非零误差或全部达标。训练误差、每轴误差和摘要定义见 `training-summary.json`；本次Mac新回放MAE为0.0017104680712 rad，环境微差单列，不改写原冻结结果。

| Benchmark | 数据/GT版本及摘要引用 | 指标、单位、目标和实际值 | 覆盖/拒绝/错误情况 | 未测原因 |
|---|---|---|---|---|
| test0729_249 | 当前要求见 configs/data/real-portrait-benchmarks.json；本权重未绑定测试GT | 未测 | 未执行，非0错误/0拒绝 | 用户限定本轮只用验证集 |
| benchmark105 | 同上 | 未测 | 未执行 | 同上 |
| skin-research65 | 同上 | 未测 | 未执行 | 同上 |
| sony-a7r3-office58 | 同上 | 未测 | 未执行 | 同上 |
| phone-closeup32 | 同上 | 未测 | 未执行 | 同上 |

- 效率：此Q1 checkpoint学习参数 **16,739**，另有204个固定标准化buffer；核心 **16,552 MAC / 33,104 FLOPs**，1 MAC=2 FLOPs，分别为教师参数/FLOPs的1.02750/1.02629倍；不计逐元素、拷贝、GELU等为零，详细计数见 provenance。**FP32教师/学生同设备P50/P95、整链速度及目标机速度未测**，不宣称更快。
- FP16：原CoreML导出可运行但转换MAE约0.0003333 rad，超过原0.0001 rad转换诊断线，原完整验证分支有变化；本次只交付已验证的FP32版本。FP32转换成功不等于教师复刻目标达标。
- 独立正式验收、当前AdvancedROI v2整图接入、五份必测集与规范效率测量尚缺。静态图和prepared tensor检查不代表App运行、视频稳定性或最终渲染验收。
- 历史seed42按原规则“不合格”保留，本阶段发布不改写种子复核结论或自动启用任何新门槛。

## 验收及后续记录

- `staged`：已有真实可加载权重，三格式完整验证通过；正式模型尚未验收。
- `accepted`：不适用；没有独立验收记录、复核人或生产选用。未修改 releases/selection.json。
- 状态历史：2026-11-11T22:38:52-08:00，未登记→staged（用户明确要求交付Q1三格式）；权重和配置不可原地覆盖，后续新权重/配置使用新修订。
