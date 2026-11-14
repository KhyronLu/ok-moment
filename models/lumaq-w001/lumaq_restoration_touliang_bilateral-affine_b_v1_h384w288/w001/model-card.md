# lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288 · w001

## 发布信息

| 字段 | 本次内容 |
|---|---|
| LumaQ 模型名 / 原 model_id | `lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288` / `touliang` |
| 权重修订 / 当前状态 | w001 / **staged 阶段版，独立新结构候选，尚未验收** |
| 发布时间 | 2026-11-12T05:24:52-08:00（洛杉矶）；2026-11-12 21:24:52 +0800（上海，版本表口径） |
| 模型负责人 model_owner | zhangwenli，沿用原模型分工，不因协助训练或发布而变更 |
| 发布人 publisher / 贡献者 contributors | lukailong / lukailong（独立结构实现、实验、验证与本次发布）；zhangwenli（原Touliang分支及前期学生工程） |
| 效果摘要 / 使用限制 | 完整2,286张验证：ΔE2000=0.99265594、PSNR=40.36324842 dB；比R0平均ΔE降低8.27%，PSNR提高0.36336 dB。PSNR仍低于45，不能登记整体达标或accepted。 |
| 训练源码 / 交付推理源码 | 均为 `5001b721a57efdb875eede703935a9262c31bdda`；PT保存原训练字节，推理没有改网络forward或权重。 |
| 来源运行 / 轮次 / 权重选择 | `bilateral-affine-grid48-d8-lr3e3-150ep`，150轮全部完成；按完整val raw L1最低选第137轮（epoch136），raw `model`，EMA为空。原运行根 `oss://ppu-train/users/khyronlu/beauty-model-training/experiments/zhangwenli/touliang/bilateral-affine-grid48-d8-lr3e3-150ep/`。 |

本版是独立双边仿射学生，不是R0原结构参照。冻结实验名为 `lumaq_restoration_touliang_bilateral_affine_b_v1_h384w288`；发布名按命名规范将variant内部复合词写作 `bilateral-affine`。这是明确的交付身份映射，不改写训练配置、checkpoint中的原名或默认通用学生登记。本规范名不是现有CLI的model_id别名。

## 固定交付文件

交付根：`oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/`，对应PPU `/data/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/`。

| 文件 | 完整 OSS URI | SHA256 | 字节数 |
|---|---|---|---:|
| `core-operations.json` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/core-operations.json` | `417248828d585089b8af239cbdbbe5f2676db7318b1351a3a7ddd9270ae91315` | 1724 |
| `evaluation-freeze.json` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/evaluation-freeze.json` | `e009036fedbdef45e9d1e3c3c12e30c966826a2b229ac2295aed2d5124cd6c09` | 575 |
| `execution-record.json` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/execution-record.json` | `6bcd190480edf7d35a4cf511329b576730d5bb30c7a24b208b736288fc6fecb6` | 1776 |
| `export-attempt-01.log` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/export-attempt-01.log` | `ade7f977329bf6a78b7615d3c8d60138e686cf28dd4c23be2c9d6dbf38cdcf2a` | 57080 |
| `export-attempt-02.log` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/export-attempt-02.log` | `f60663f98dd6dd15fcf69a1efca34e17897869b91410e13a22a0429edd0f44c4` | 1361 |
| `inference-config.yaml` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/inference-config.yaml` | `4a140cf1fba48327e504c83b9be8fcad7500695db3a1729068202738e30f723a` | 1966 |
| `input-1.npz` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/input-1.npz` | `9d6a64d2966d4caf4e01f1ce48ae9f1403f69181444e4eae34e22f6571e37a3b` | 293628 |
| `input-2.npz` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/input-2.npz` | `06c6dbb60c72b9e627bf25308691c973baffd24c576f7ded0cd7a94da91f57c6` | 281826 |
| `input-3.npz` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/input-3.npz` | `6ffa7545db0d8d168efcc09031a378f30fc9a915295ee1913f97ff304fc50e99` | 362409 |
| `lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288__w001__raw__fp32.onnx` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288__w001__raw__fp32.onnx` | `eebba4de0591a19759c93fdbcc2a1eb0aba3e891a5a9eaf90944bf2cf124374c` | 1020786 |
| `lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288__w001__raw__fp32.pt` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288__w001__raw__fp32.pt` | `fbc2b64ad181419ab9ef42fa2f15ea41fc847ee0f09b03cf762a91a74f7b9a2e` | 249461 |
| `resolved-config.json` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/resolved-config.json` | `e31d809377e634b7459b6f4ee05f9532d336d8b82662e3f61d1d468320a26f82` | 3719 |
| `resolved-config.yaml` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/resolved-config.yaml` | `d2482b5697bb72fe9d9c0aa5a877c129598bc408e5185e006d8e6170b3036a52` | 2943 |
| `source-evidence.json` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/source-evidence.json` | `721d29df34c31d7bae569ba33da3a85aa5b2a637ab326e50c36e185bee05b097` | 7629 |
| `training-result.json` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/training-result.json` | `4f679fb2948c8c23710566d7aae8abaf98a5caf70ce3d5a07693a0c973e67017` | 156 |
| `validation-completion.json` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/validation-completion.json` | `4b8123a82927107ac8e085d15f5caf15b7c7965293142ffb732e6be18ef46905` | 256 |
| `validation-diagnostics-binding.json` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/validation-diagnostics-binding.json` | `db10cd6b0581e6ee137bfe60e2a2de4e9bc0f7270b6ff18e9f294972c9d4c816` | 559 |
| `validation-diagnostics-summary.json` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/validation-diagnostics-summary.json` | `cbdeb004b47657ea229a26527877e82fe62bbdbfbc2e367dee8b53330ca8a648` | 939 |
| `verification-inputs.json` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/verification-inputs.json` | `95fca45aa06e798d78fbc90f3931ff8a97553d08fa8dc8aff47ebc55d9cbfbb1` | 4851 |
| `verification.json` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/verification.json` | `6975487feee0bb0195b805e58abd2479047c3d2e00137ec52598f98087c0fb7f` | 2334 |
| `verification.npz` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/verification.npz` | `577900fdf48ad4b6488536d042ec23027e54d6595b349b25345bc29e144f4350` | 17594653 |
| `verify-attempt-01.py` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/verify-attempt-01.py` | `200b551b126a6b8798aaeb99cb3a2135f6bb8abbb84d4c2bd002f0ab4ef1421b` | 6043 |
| `verify-touliang.py` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/verify-touliang.py` | `25ac8b543089e7cd9aabe427318251d7382fb0b105bcb5b3ef9efe0f69d10f8f` | 6115 |
| `upload-readback.json` | `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/upload-readback.json` | `539e48a437e47b4daaba786126f36ccb0e455afa195d76424a03b16488e641e6` | 9158 |

以上23项资产于 `2026-11-12T13:22:10.365421+00:00` 完成上传与实际GET逐字节核对；另上传并GET核对 `upload-readback.json`。本文同文快照为 `oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/model-card.md`，单独GET核验，不记录自身SHA。Git只存本文及索引，模型、配置、NPZ和执行日志都在OSS；本版本没有覆盖旧R0目录或原训练产物。

PT为原始best checkpoint完整字节（包含训练状态，部署加载`model`键），SHA256 `fbc2b64ad181419ab9ef42fa2f15ea41fc847ee0f09b03cf762a91a74f7b9a2e`。ONNX为FP32、opset20，内含权重、无外置data文件，SHA256 `eebba4de0591a19759c93fdbcc2a1eb0aba3e891a5a9eaf90944bf2cf124374c`。`resolved-config.json`是原解析配置原字节，YAML是同内容转写；`inference-config.yaml`使用相对交付文件名，可随整个bundle搬迁，不依赖发布人的私人目录来运行网络。

## 网络、输入输出与来源

- 实现：冻结SHA的 `src/beauty_training/archs/students/touliang_bilateral.py:TouliangBilateralAffineStudent`。内部先插值至96×72，3→12→20→24编码、ReLU、48×36局部特征；2×2池化→FC 96→32→24并相加；1×1头输出12×8系数，reshape为N×12×8×48×36；RGB均值guide执行三线性双边切片，再按3×4仿射系数作用于原网络输入。无教师硬sigmoid门控或逐级concat反卷积解码。
- 输入：prepared `input`，FP32 RGB NCHW `[N,3,384,288]`、[0,1]；H/W固定。ONNX仅N动态，实际对拍N=1/2/3，不据此宣称N=64或动态H/W已经检查。
- 全部输出：仅 `t102`，FP32 `[N,3,384,288]`、未经clip的soft-light纹理，**不是成片RGB**，可能超出[0,1]。
- 前处理：冻结 `inference/restoration.py:preprocess`，RGBA8整图→H768×W576→blur→H384×W288→`native_packed4_upload`；PPR16bit输入按 `data/video_preparation.py:decode_source` 转RGB8。不得用普通一次resize替代。Touliang整图运行，无人脸ROI依赖。
- 后处理：`touliang-shared-no-lookup-rgba8-v1`，strength=1，教师与学生统一无lookup RGBA8流程。前后处理在ONNX图外；本次转换检查的是prepared tensor到完整t102，ONNX整图成片Benchmark未测。完整PyTorch验证独立引用已完成结果。
- 教师：原ID `touliang`，权重SHA256 `89b236abec23d16062b779a1be56c1d3bb20b50dbd34230b2fdd042bb69309f2`、图SHA256 `d223f9e4f2da13c073d00831576cae5cbda3502b53981ca117844eca57c23427`，已认可照片参考，CPU FP32单线程生成GT；forward SHA在 `verification-inputs.json`。本学生随机初始化，没有载入教师权重训练。
- 数据：`touliang-ppr10k-20261109-v2`，train8,738/val2,286。训练清单 `oss://ppu-train/users/lsy/beauty-model-training/datasets/touliang-ppr10k-20261109-v2/gt/touliang/train/manifest.jsonl`，SHA256 `ba719b2a8b2167344938440645d84e260b8b7bb2c03963cd96331d305b86a02b`；验证清单 `oss://ppu-train/users/lsy/beauty-model-training/datasets/touliang-ppr10k-20261109-v2/gt/touliang/val/manifest.jsonl`，SHA256 `e6c425e5224ad78817807aa7b786e3d3a9055a269d94cef1f8499db0501d9c6b`。完整GT与分组保持不变，五套固定测试未参与选权重。
- 结构图沿用[已冻结的Touliang图集](../../docs/touliang-architecture/index.html)，网络源和参数以本文完整SHA及 `core-operations.json` 为准。本次没有重绘结构或继承旧图的在线UI验收状态。

## 如何使用与已执行验证

本次实际执行在Mac CPU、单线程FP32：Python 3.13.15、PyTorch 2.15.0、ONNX 1.23.2、ONNX Runtime 1.31.1、NumPy 2.2.6。与PPU训练的厂商Torch2.9不同；以下是同输入PT/ONNX对拍，不替代目标PPU/CoreML或整链验收。

源代码通过 `git archive 5001b721a57efdb875eede703935a9262c31bdda src pyproject.toml configs/inference/touliang.yaml` 提取，真实命令、工作目录、两次退出码及日志见 `execution-record.json`。可移植的下载和回放命令：

```sh
git clone git@codeup.aliyun.com:6951f2cbb28d0aba0f5dff5b/beauty-model-training.git touliang-bilateral-affine-w001-source
cd touliang-bilateral-affine-w001-source
git checkout --detach 5001b721a57efdb875eede703935a9262c31bdda
export PYTHONPATH="$PWD/src"
bundle="$PWD/.touliang-bilateral-affine-w001"
mkdir -p "$bundle"
ossutil cp -r 'oss://ppu-train/users/lsy/beauty-model-training/published-models/lumaq_restoration_touliang_bilateral-affine_b_v1_h384w288/w001/' "$bundle/" --region cn-wulanchabu
OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 uv run --with torch==2.15.0 --with onnx==1.23.2 --with onnxruntime==1.31.1 --with onnxscript --with numpy==2.2.6 --with pyyaml --with pillow python "$bundle/verify-touliang.py" --package "$bundle" --output "$bundle/local-replay.json"
```

已有ONNX不加`--export`，脚本拒绝覆盖。导出使用官方dynamo exporter，保留动态N和固定3×384×288。模型使用5D `GridSample`，按[ONNX opset20的体积采样定义](https://onnx.ai/onnx/operators/onnx__GridSample.html)导出；部署后端需要支持该算子，不能仅按ONNX文件存在推断端侧可用。

真实输入为原val manifest前3条 `val--ppr-1356_0`、`val--ppr-1356_1`、`val--ppr-1356_2`，其NPZ及源SHA随包保留。共5次前向：3次单图、batch2、batch3；完整t102最大绝对差 **5.96046447754e-07**，全部满足atol=2e-5/rtol=1e-4；批内样本映射一致，exit0，完整输出见 `verification.npz`。这3张仅用于格式转换检查，不重新参与选型。

失败如实保留：第一次legacy TorchScript exporter在 `adaptive_avg_pool2d` 无法获取Resize后静态空间尺寸处exit1；`export-attempt-01.log`及当时脚本完整保留。第二次使用官方dynamo exporter直导原网络，exit0，见 `export-attempt-02.log`。没有替换层、改变forward、训练或重启run来绕过问题。

## 当前效果和缺口

| 完整2,286验证指标 | 本模型实际值 |
|---|---:|
| raw / clipped纹理MAE | 0.03388983 / 0.03112440 |
| 逐图均值斜率（接近1） | 0.85965379 |
| 去逐图通道偏移MAE | 0.02125623 |
| 高通σ=8 MAE | 0.01180442 |
| 成片PSNR均值 | 40.36324842 dB |
| 成片ΔE2000均值 | 0.99265594 |
| 平均绝对ΔL* / 色度ΔE2000 | 0.77672764 / 0.67155285 |

与同一验证集的R0原结构参照相比，raw MAE降低4.86%、clipped MAE降低4.37%、平均ΔE降低8.27%，去偏移MAE反而增加2.40%。完整验证按图等权，PSNR是逐图PSNR均值。259/2,286张（11.33%）同时满足逐图PSNR≥45 dB且ΔE<1，不能把全数据平均ΔE<1写成逐图全过线或总体复刻完成度。R0训练50轮/峰值lr0.006，本模型150轮/0.003，非严格单变量结构消融。

| Benchmark | 本精确权重状态 | 覆盖 / 原因 |
|---|---|---|
| test0729_249 | 未测 / 待验 | 本轮用户要求完整val及阶段模型交付，没有启动固定test |
| benchmark105 | 未测 / 待验 | 同上，不继承旧R0/G结果 |
| skin-research65 | 未测 / 待验 | 历史诊断不作为本权重正式结果 |
| sony-a7r3-office58 | 未测 / 待验 | 本权重尚无该集正式结果 |
| phone-closeup32 | 未测 / 待验 | 本权重尚无该集正式结果 |

效率：本checkpoint完整384×288实际前向计数为18,364学习参数、26,380,032 MACs、0.052760064核心GFLOPs（1 MAC=2 FLOPs），证据 `core-operations.json`。该计数不含双边切片、插值、逐像素仿射、激活等全部算子，不能换算实际加速倍数。最新CoreML规范要求的FP32/FP16 mlpackage、ComputeUnit.ALL正式时延，以及目标PPU与完整链时延，此卡片封存时仍待补；父任务另行测量，不用旧架构计时冒充本权重效率验收。

## 改动说明卡片

| 项 | 内容 |
|---|---|
| 0 为什么做 | 用户要求子Agent将150轮完成后的最新最优独立Touliang模型交付到Codeup。 |
| 1 所在环节 | 已完成训练→固定PT→ONNX导出对拍→OSS可追溯交付与Git索引。 |
| 2 数据和域 | 原权重只读；3张真实val的prepared RGB用于PT/ONNX网络对拍；完整成片指标引用同权重2,286验证。 |
| 3 改了什么、不改什么 | 新增规范名映射、ONNX和发布文档；模型forward、参数、训练配方、教师GT、历史checkpoint与Benchmark不变。 |
| 4 公式和变量 | 对拍逐元素abs(PT−ONNX)≤2e-5+1e-4×abs(ONNX)。原训练纯L1、AdamW wd0、峰值lr0.003、warmup3轮、150轮、seed42、batch64、EMA0、clip1；导出opset20、FP32、N动态、H384/W288固定。 |
| 5 数据、方法、验证 | 全val raw L1选择第137轮；冻结字节及teacher/source身份；3真实输入、5批、完整t102检查；对象上传禁止覆盖并实际GET逐字节核对。 |
| 6 来源性质 | 双边网格来源为既有HDRNet公开文献及训练集表示拟合；本次只作格式转换与实测数值验证，无新增教师结构逆向或拟合校正。 |
| 7 前后指标、数据集、局限 | PT/ONNX最大差5.96e-07，没有重新训练，不能说导出提高质量。完整val略优于R0但未达逐图整体门槛；五套test、目标后端/整链效率、独立复核仍待。 |
| 8 原厂意图：证据与推测 | 本次没有逆向教师结构或修改其算法，不新增原厂设计动机结论。R0为另一个原结构参照，不能与本独立网络混报。 |

## 验收及后续记录

- 训练成功：是，150轮；完整验证完成：是，2,286张；整体质量门槛：未通过；独立验收：未完成。
- `staged`：本次交付供可追溯测试与接入，不进入 `releases/selection.json`，不替换已验收生产选择。
- `accepted`：不适用，没有独立复核签名，不能继承其他模型的验收。
- 状态历史：2026-11-12 21:24:52 +0800，首次w001阶段交付。新增权重/部署契约/导出格式按规范建立后续修订；原权重和配置不覆盖。
- FFHQ继续用户hold；本任务不使用PPU-1、没有新训练或固定测试运行。
