# 20 模型完整图片推理与复刻入口

**强制前置：** 所有依赖人脸框的推理、前后处理、制数、蒸馏和评测统一使用冻结 `advanced-detect`，关键点消费者共用 `advanced-align`。来源metadata和执行门槛见[人脸前置规范](face-roi-policy.md)；禁止按目标模型类别选择Video检测或只改契约名绕过。

更新：2026-11-09。当前契约 `atlas-python-advanced-roi-v2`，按用户要求统一Advanced检测框；旧 `atlas-python-v1` 保留历史。详见[共享ROI协议](shared-roi-benchmark.md)。这是历史已认可真实照片参考链的 Python 移植：从原图准备实际网络输入，调用当前原权重 PyTorch 教师，保存全部原始输出，再做解码/几何回映射/最终合成。执行证据见 [inference-validation.json](inference-validation.json)，来源与摘要见 [inference-source-manifest.json](inference-source-manifest.json)。

全量两份 Benchmark 的执行与数据移交见 [20 模型 GT](benchmark-gt.md)，模型进度台账见 [model-progress.md](model-progress.md)。

## 移植时的历史验证结果

- 3张历史原图共60个模型检查项：13感知完整链各3次，7修复前处理各3次。
- 7修复模型的8个效果（Tila含flat/lift）在2张原尺寸照片上做完整输出对比，共16项；其中一张4284×5712。全部PSNR≥45、平均ΔE2000<1：最低50.98 dB，最大平均ΔE2000为0.143。
- Advanced三轮关键点对历史结果最大偏差分别为0.00330、0.03223、0.42334原图像素。Iris前两图输入逐元素一致，第三图存在浮点采样边界差异。Attribute三图对齐图最大差1个uint8等级；完整输入与逐头输出差异保留于JSON。
- 另保存384个感知历史全头对比。Detect/Segment三图网络结果一致；迭代Template受上游ROI/采样差异影响，Advanced模板最大头差0.557、Video模板0.0922；这类浮点/迭代差异未自动按MAE≤1e-4/max≤0.004判为通过。固定同一输入的教师身份/网络迁移已另验；逐头严格门槛与整链几何容差不可混用。
- PPU已从Codeup拉取实现提交，7项新测试通过；Benchmark原图JL-BM-V1-001的20条自动完整链全部执行成功（CPU FP32），包含实际自动人脸前置。结果目录为 `/data/users/lsy/beauty-model-training/experiments/longshaoyi/<model>/inference-smoke-e696c2a/`，汇总见[inference-ppu-validation.json](inference-ppu-validation.json)。这是一张图的部署验证，不是完整Benchmark验收。
- 这些是已认可参考链的移植回归，未扩大为全部Benchmark、长视频、任意强度或所有图像解码器的一致性验收。7个无外部资产单测覆盖头遗漏、顺序、缓存、采样、重复结果与比较前置。

## 同事从哪里开始

仓库根：`beauty-model-training`；PPU：`/data/users/lsy/beauty-model-training/repository`。先阅读本页、[教师基线](teacher-baselines.md)、[分工](team-allocation.md)、[协作流程](collaboration-workflow.md)。`pip install -e .` 安装项目；教师权重在 `assets/pretrained/<id>.pt`，脚本会验证权重和图摘要。

每模型独立入口是 `scripts/infer/<id>.py`，对应配置是 `configs/inference/<id>.yaml`。这些入口只负责参数解析；共享实现位于 `src/beauty_training/inference/`，禁止复制 20 套算子。模型网络仍在 `archs/teachers/recovered.py`，学生在 `archs/students/`，不能把网络 forward 与图片推理混为一层。

| 模型 | 独立推理脚本 | 前处理 → 网络输入 → 后处理 |
|---|---|---|
| advanced-detect | `scripts/infer/advanced-detect.py` | 原图灰度、原动态尺寸/均衡化 → C1 → 全层 RPN、回归、NMS、原图整数框 |
| video-detect | `scripts/infer/video-detect.py` | 同族参数独立读取 → C1 动态输入 → 全头 RPN、NMS、原图框 |
| advanced-align | `scripts/infer/advanced-align.py` | Detect→方向判别→Template修框→192²灰度对齐，三轮 → 全部282点及106公共点回映射、原始face_score |
| video-align | `scripts/infer/video-align.py` | Advanced Detect 初始框、Video Template、多轮112²对齐 → 全部106点/分数、ROI及旋转历史 |
| advanced-template | `scripts/infer/advanced-template.py` | 原图灰度63² exemplar＋95² search → 全部7头 → 方向分数、SiamRPN框解码 |
| video-template | `scripts/infer/video-template.py` | 同上；可指定不同参考帧/搜索帧和原图框 → 全部7头及跟踪解码 |
| advanced-pose | `scripts/infer/advanced-pose.py` | Advanced106→四参数拟合→212坐标向量 → ip3重排、roll补偿、度数 |
| video-pose | `scripts/infer/video-pose.py` | 历史atlas同样用Advanced106前置；212向量 → 原三值角度计算，不擅自命名轴 |
| advanced-blink | `scripts/infer/advanced-blink.py` | 已认可研究眼区：Iris64²归一化→32×48，每眼独立 → 两个原始FC头 |
| video-blink | `scripts/infer/video-blink.py` | 同一研究眼区规则 → 两眼各双头；类别含义未确认，不猜“睁眼概率” |
| iris | `scripts/infer/iris.py` | 106点算双眼ROI，第二眼矩阵镜像一次，原图灰度采样＋z-score → 2×1×64² → 每眼19点回原图、全部分数及有效标志 |
| attribute | `scripts/infer/attribute.py` | 106点三点约束的**四参数相似变换**→178×218→整数128 ROI→RGB96²，mean/std → 全138分数按原6组bypass，非人物事实 |
| segment | `scripts/infer/segment.py` | 历史atlas固定257²、BGR均值/缩放 → 全头 → low=0/high=2 alpha、回原图分辨率 |
| touliang | `scripts/infer/touliang.py` | 全图RGB、2倍准备/3×3 blur/384×288 → RGBA8编码、softlight、强度、整图lookup输出 |
| yuanfu-e55 | `scripts/infer/yuanfu-e55.py` | 106点旋转ROI、原图采样/blur、RGB384×288 → 输出编码、局部softlight/边缘融合、整图lookup |
| yuanfu-43ef | `scripts/infer/yuanfu-43ef.py` | 同族原图ROI/blur、RGB1024² → 保留C4原始输出、编码与合成 |
| tila | `scripts/infer/tila.py` | 原图ROI/blur、YCrCb256×192 → color＋flow；flat平整、lift提拉、both顺序组合；位移编码/lookup/重采样 |
| quwen | `scripts/infer/quwen.py` | 原图ROI、YCrCb448²、不做准备blur → 编码、first blend、crop、两次5tap、Sobel/Laplacian混合、整图lookup |
| deage-17ef | `scripts/infer/deage-17ef.py` | 原图ROI、RGB512² → color＋flow独立编码、位移采样、softlight、RGBA8阶段边界、最终合成 |
| deage-d27f | `scripts/infer/deage-d27f.py` | 同族处理，独立教师权重/全部头；不与17ef合并身份 |

表中尺寸均为 **H×W**。Detect 的动态输入是历史实际流程，不能静默改成旧960×540画布；Segment固定257²是本次历史atlas契约，不能改称原SDK动态fit/padding。网络训练的冻结输入契约不因这份图片入口而自动变更。

## 运行示例

在 PPU 项目仓库执行；使用真实 Benchmark 的 `original` 字段。每次输出新目录，不覆盖历史结果。

```sh
python scripts/infer/video-align.py \
  --image /data/path/to/original.png \
  --output /data/users/lsy/beauty-model-training/experiments/longshaoyi/video-align/inference-001

python scripts/infer/tila.py \
  --image /data/path/to/original.png --effect lift --strength 1 \
  --output /data/users/lsy/beauty-model-training/experiments/xupei/tila/inference-001

python scripts/infer/video-template.py \
  --reference-image /data/path/to/frame0.png \
  --image /data/path/to/frame1.png --face-index 0 --roll 0 \
  --output /data/users/lsy/beauty-model-training/experiments/guozeshi/video-template/inference-001
```

`--image` 单张只处理 `--face-index` 指定的人脸，默认第0个；Detect返回全部框。需要多脸时逐脸显式调用、分别保存，不能把单脸渲染称为全脸合成。自动定位只缩放检测输入；其后脸、眼、模板均从完整原图采样。

公开CLI默认走Advanced自动链。`--box`、`--landmarks points106.npy`、`--geometry geometry.json`、`--reference-box`只有配合`--diagnostic-roi`才允许手工注入，输出另标诊断契约，不可用于训练/正式GT。标准隔离对比使用已核验的批处理Advanced前置及冻结调用，见face-roi-policy.md；不能仅凭传入一组坐标就宣称来源正确。拒绝分数保留为failure，不伪造关键点或回退中心框。

配置默认读取对应 YAML，可用 `--config` 指定同模型同契约配置。CLI显式参数优先，未知字段/错模型/错契约直接报错。通用入口：`python -m beauty_training.inference.cli <id> ...`，安装后也可用 `beauty-image <id> ...`。

`--checkpoint /data/.../best.pt` 只替换目标模型，读取checkpoint里的架构、优先EMA、strict加载；上游仍用教师。**当前固定尺寸的新Detect学生不能自动接受动态教师输入**，必须按分辨率规范扩展并验证支持后使用，不暗中resize。Template全图独立入口使用双输入全部头；Align前置的分阶段Template缓存由原教师执行。学生/教师不同架构不要求其内部cache可互换。

## 输出与比较

- `result.json`：模型/契约、原图文件和解码摘要、代码摘要、教师图/权重/前端参数摘要、环境、调用顺序、解码结果、上游证据；CLI另写推理配置及学生checkpoint身份。
- `context.json`：实际强度、原图关键点/几何、框、参考帧像素摘要等显式上下文。
- `calls/<index>-<model>-inputs.npz` 和 `outputs.npz`：每次调用的全部实际输入/输出，shape/dtype/SHA保存于result；Template部分图按实际头保留，独立双输入入口保留全部7头。
- `postprocess.npz`：准备图、编码纹理/位移/lookup、最终图或alpha、关键点等实际阶段数据；`image.png`为修复最终完整RGBA图，`mask.png`仅供展示，精确alpha在NPZ。
- `failure.json`：拒绝/异常及此前已完成调用。没有人脸不伪造成功。显示图不作为反生成GT的源。

```sh
python tools/compare_image_inference.py \
  --reference /data/.../teacher-run --candidate /data/.../student-run \
  --output /data/.../comparison.json
```

比较器检查源图/模型/契约和调用对应关系，保留逐头MAE/max/MSE/不同元素数、全部后处理数组；最终RGB覆盖完整图的PSNR/ΔE2000，不裁差异区域。网络输入相同时标`same_network_inputs`，上游或输入变化时标整链比较，不能混称隔离网络误差。指标通过不自动设置模型accepted；按协作规范独立验收。

## 实现分层与变更规范

- `runner.py`：唯一编排/模型调用/证据保存层；`cli.py`：配置、路径、checkpoint适配。
- `perception.py`：13感知模型组合及专有前后处理；复用 `data/frontends/{detector,rpn,alignment,template,tracking}.py` 已有源绑定算子。
- `restoration.py`：7修复模型尺寸、编码、效果分支；`raster.py`：Python纹理采样、RGBA8量化、颜色与混合；`face_geometry.py`/`tensor_io.py`保留来源实现。
- `comparison.py`：标准比较；`tools/verify_image_inference.py`：历史捕获资产回归；`tests/test_image_inference.py`：可在干净仓库运行的直接相关测试。

新增/修改链必须同时更新来源摘要、模型配置、回归证据、进度表和本页。行为变化新建contract_id/数据版本，禁止重写历史GT。先本地修改→检查→commit→push→PPU pull，正式数据/训练/结果都在项目/data。私人历史照片只在本地做回归；仓库只收指标与摘要。

CPU NumPy采样、host libm及NumPy SVD替换历史GPU/Eigen，不声称逐字节驱动模拟。保留已认可历史GT；本次衡量的是移植差异。Blink仍是明确命名的研究眼区，Template三轮静态回归不等于长视频时序验收。旧`video-source-crops-v1`继续停用，需用本链重制版本并通过正式Benchmark；本次不启动训练。
