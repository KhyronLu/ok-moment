---
title: TrackPose / Template 已发布模型与 iOS 准备核对
updated: 2026-11-15
status: prepared-network-verified-not-live-integrated
---

# 核对结果

原 Detect/Align 发布根 `oss://ppu-train/users/lsy/beauty-model-training/published-models/` 有自训练跟踪模型，发布名称为 **lumaq_perception_template_video_b_v3_i0h63w63-i1h95w95 / w001**，原 model_id 为 `video-template`。不是 Pose 三角度模型，也不能仅凭 TrackPose 字符串认作 Pose。2026-11-15 实时只读列举根目录 25 项、该家族 12 对象，均未截断；此根仅发现这一 Template 家族和 w001，未发现独立 Track、TrackPose、SiamRPN 命名家族或 Advanced Template 学生发布版。

原卡状态 **staged**，上海发布时间 2026-11-12 14:47:06，尚待独立验收。源码/推理提交 `5c1b44ba57fb8c6b4f3aa2c36c0b68697d8d09b8`；网络 `VideoTemplateRegressionAblation(model_id="video-template", regression_variant="spatial_head")`；第 5 轮 EMA FP32。源码从已有训练 Git 的精确提交对象读取，没有改训练工作树或云端资源。

本子任务只准备网络和合同。未修改 Analyzer、worker、工程生成或主测试脚本，未附加设备、未运行 IPA、未接连续相机跟踪；不宣称已解决真人颈部抖动或验证 60 fps。

# 新鲜发布证据

精确交付根为上述家族的 `w001/`，本次仅下载指定小文件、PT 和 ONNX，没有下载整库。回读到 `/tmp/okmoment-tracking-readback-20261115/`，项目快照在 `models/template-w001/`。

| 对象 | SHA256 | 字节 |
|---|---|---:|
| model-card.md | `a0bbd521eed86c12baa2b492e0cbbba9556d6d75f8adbbb63d4c58104b307e87` | 8968 |
| EMA FP32 PT | `6fb8b87875d63c5f8cd1355c1dffb495e7735bf11afc829ba5c821ee8fccab48` | 191462 |
| EMA FP32 ONNX | `fee908e7226aed32491b33b6882d9c87ce8dad937f9ee52443d5f749dc49fbee` | 53263 |
| inference-config.yaml | `133863e4fdeaf6725f6ef46e7dec337be554a58ceb1dc775cb732551f7bd00f3` | 2104 |
| resolved-config.yaml | `a3136933f4191f9feebf2c5002d6309294f153234e0dccef4ba0b85b8d3ab4af` | 2277 |
| training-source.json | `6ad3d710e1fa873af13505fad3bf5c3506a78523a823fe52a4433959ab020074` | 1616 |
| verification.json | `65a5af22a403c7c9e0e046aec13d7299f94a7f78221ae501e388abae38ba8c72` | 3813 |

除卡自身以外，所有上述回读文件 SHA 都与卡内清单一致。目录另外含架构图、效率、公测记录、真实 prepared fixture 和验证脚本；没有发布 CoreML 包。本次 CoreML 是下述独立转换产物，不能当作原发布者已验收的 iOS 部署包。

原发布卡报告 300-VW 64 段/123405 帧，成功 122261（99.07%），成功定义为 Align 接受且 IoU≥0.5，**人工标注参与评测目标关联**；卡明确真实 pipeline 闭环、原 SDK 等价、五套指定必测集待验。本次没有重跑或升级这条评价。原 `verification.json` 只证明真实 prepared 网络输入上的 PyTorch/ONNX 七头对照最大差约 5.01e-6；卡中 M4 CoreML 效率数据也不证明手机连续跟踪。

# 网络合同与 Swift 接口

输入均是 NCHW FP32：`data_0=[1,1,63,63]` exemplar，`data_1=[1,1,95,95]` search。值为 **[0,255] GRAY8 直接转 Float**，没有调用侧 z-score 或 /255；/255 已在模型内部。

| 原输出名 | NCHW | Swift Prediction 字段 |
|---|---|---|
| convolution16 | 1×20×9×9 | boxDeltasCHW |
| convolution18 | 1×10×9×9 | anchorLogitsCHW |
| innerproduct2 | 1×20×1×1 | directionLogits |
| slice0_0 | 1×8×2×12 | searchTop |
| slice0_2 | 1×8×1×12 | searchBottom |
| slice1_0 | 1×8×9×2 | searchLeft |
| slice1_2 | 1×8×9×1 | searchRight |

`FaceTemplateModel.prepare(exemplarGray:searchGray:)` 只校验长度并转 dtype，不代替 source-bound 灰度采样。`predict(prepared:)` 校验两路长度、有限性及范围，并验证全部输出原名/形状/FP32/有限性；按 MLMultiArray 标量索引读取，遵守输出 strides。`Prediction.rawHeads` 保留全部七原名，方向头没有强行解释成 Pose 三角度。构造支持 `init(bundle:)` 或 `init(compiledModelURL:)`。

**学生缓存合同**：完整双输入图每次输入已保存的 63² exemplar 像素与当前 95² search；禁止把教师的 `convolution4` 特征缓存塞入学生。精确源 `archs/students/template.py:150–165` 显式重算两支，`inference/perception.py:55–84` 的 `TemplateSession` 是教师分阶段图缓存协议，二者不能混用；公开 `docs/inference-guide.md:74` 也明确该边界。四个 slice 头是网络搜索特征的边缘输出，不是像素裁片，也不是现成 landmark/光流。

# 可移植前后处理：精确源与边界

下列相对路径均指 `models/template-w001/source/src/beauty_training/`，字节来自精确训练提交，完整 SHA 见 `source-manifest.json`。这些是已有 source-bound 数学候选，不是本次独立 REA 对 Paji 1.3.1 的逐指令证据。注释中的历史地址不可自动升级成当前 IPA 的默认阈值或完整状态机。

| 阶段 | 文件与行 | 可移植内容 |
|---|---|---|
| 框与 context | data/frontends/template.py:21–33 | 整数 ltrb 框、中心、奇数 exemplar/search 采样边长和 scale_z |
| 旋转裁片 | 同上:36–74 | source→crop 仿射、逆变换、63/95 最近邻 GRAY8、越界填 127 |
| roll 分类 | data/frontends/tracking.py:21–29 | 20 logits softmax、置信门槛、离散角增量 |
| anchor/window | 同上:32–43 | 5 anchor 比例、stride 4、9² 网格、Hann 窗及排列 |
| 框解码 | 同上:46–83 | 405 anchor logits/deltas、惩罚、窗评分、宽高插值、roll 回映射 |
| Align 框 | 同上:86–98 | 保留 tracker 搜索 roi 与给 Align 的角相关框两种状态 |
| 框稳定 | 同上:130–161 | 四帧原框、三帧过滤框、IoU 条件及双边数值候选 |
| 冷启动/跟踪 | 同上:172–262 | 方向判定、Align gate、按关键点刷新 ROI/roll/exemplar |
| Align 采样及回映射 | data/frontends/alignment.py | 灰度双线性、z-score、106/282 点回源图、仿射 roll 拟合 |

前端 template/tracking/alignment SHA 分别是 `8299969264217812a23d2853847a2a73cc7aa13c698dc9fb38585a2f6e28f2a5` / `8e732fb9296146cd647e9377e4adb70a1f2f5feb1c6f3b486de842c77b48c842` / `2fa2116af9fb605cf301e54efdd923cb22a0e9557311499a1320e39e7d0fd22b`。历史前端原来源记录为 `research/sensetime-five/video/source/native/facesdk-continuation-2026-10-31/trackpose.py` SHA `679c107322afe4bb969cd92a3258af1da4d06fbbd1535d2143ed418602b6cf76`；这条 provenance 不证明当前 IPA 版本绑定。

## 裁片中心与比例

框 `(l,t,r,b)` 使用实际 source 灰度像素坐标。`w=r-l,h=b-t,c=(l+w/2,t+h/2)`，`pad=.5(w+h)`。`z=round(sqrt((w+pad)(h+pad)))` 后向上调为奇数；`scale_z=63/z`；`margin=16/scale_z`；`searchSide=round(z+2*margin)` 后向上调为奇数。两图块共用当前框中心，各自原图采样边长映到 63/95 像素目标，目标中心是整数 `size//2`。roll 在仿射内执行一次；不额外转置/镜像 source。最近邻使用截断 `Float32(mapped+.5)`、越界填 127，不能直接替换成普通 UIKit resize。原候选保留 NEON reciprocal / scalar tail 边界，不宣称宿主与原 SDK 位精确。

## 405 anchors、通道与解码

5 比例顺序为 `[.5,.75,1,1.33,2]`。每个 anchor 有 9×9 格，位置 `[-16,-12,…,16]`，stride=4；外层先 anchor 比例，再 row(y)，再 column(x)。`K=405`。分类 CHW 按 `[2,K]` 读取，**全部背景5 anchor在前、全部前景5 anchor在后**；回归 CHW 按 `[4,K]`，依次 tx、ty、tw、th。禁止将输出 reshape 为逐位置 interleaved xywh。

原候选 anchor 尺度来自 `int(round(63/(1+2*.5)))//4`，对每个 ratio 先 `baseW=int(sqrt(16/ratio)+.5)`，`baseH=int(Float32(ratio*baseW))`，再乘尺度；保留该整数运算次序。decoded cx/cy 为 anchor center 加偏移×anchor宽高，decoded w/h 为 exp(delta)×anchor宽高。

前景概率由两类 logits softmax。size/ratio change 取 `max(v,1/v)`，`penalty=exp(-.5*(sizeChange*ratioChange-1))`；ranking=`.5*penalty*foregroundProb + .5*HannWindow`；argmax 选择 anchor；宽高更新率 `.6*penalty*foregroundProb`。中心按 scale_z 映回图像，宽高与旧框插值，坐标遵守候选原舍入；随后绕旧中心按 −roll 回转中心、保留宽高。此 decoder **没有额外 foregroundProb 接受门槛**，不能发明一个分数 gate 并称原版行为。

`alignment_box` 的角相关宽高使用 cos(2r) 而非通用旋转包围框；下一次 search 继续持有 `roi_ltrb`，不可把这两种框混为一个。

## 方向、模板刷新与 gate

历史候选 roll 分类最大 softmax **>.8174** 时，增量是 `index*360/20−180`，否则0；相加后按源规则收回角域。不要把 20-way 方向头当连续 Pose yaw/roll。

冷启动：选定检测框 → 方向分类 init → 按所选 roll 再 init exemplar → search/RPN → Align → 从 shared 点拟合 roll 与新 ROI → 重建 exemplar。连续跟踪：当前框/roll 采 search → RPN（可选框稳定）→ Align，先保留回归框；质量达到刷新 gate 才用点拟合新框与 roll、刷新 exemplar；roll 变化绝对值至少 .5° 才替换已存 crop roll。完整双输入学生应在相同步骤保存新的 63² **图块**，没有学生 convolution4 缓存。

**训练前端的 Video 参数为** `resources/frontends/video-align.json`：crop_ratio=.1、Align 接受门槛 3.0、质量刷新门槛 7.0。`Face106Controller` 构造默认 2.5/6.0 是 Advanced 默认；`inference/perception.py:111–113` 会显式传入所选配置，不能给 Video 抄默认值。源实现 Align 在 face_score<gate 时拒绝、质量刷新在 face_score>gate 时触发，等号行为不同。

历史框稳定候选启用时使用 4 帧权重与三框重叠率，IoU>.97 保留上一过滤框，IoU<.85 直接当前框，中间双边平滑并在 <.9 混当前框。未启用双边时另有 IoU 冻结分支。它不是现有 OK Moment 的全 282 点指数稳定，也不是 Pose 后处理。上述默认值仅是该训练提交的前端合同；Paji 1.3.1 当前 App 开关、首次检测/丢失重检/多脸身份关联还需主任务 REA 或实际视频证据，不能由这些源码注释代替。

## 当前 Align v4 的配对限制

当前 App 使用的 `models/lumaq-w001/lumaq_perception_align_video_b_v4_h112w112/w001/model-card.md:38–42` 明确：先对 192² 灰度片 z-score，再 Area 到112²；输出是 **192裁片域的282点**；整图使用冻结 Advanced Detect、**Advanced Template** 方向/修框和 Advanced Align 三轮前端，训练教师是 Advanced Align。不能仅看学生名中 Video 就无条件拼成历史 Video Template→原 Video Align 的同一闭环。上面的 Video 3/7 gate 是精确训练提交中**原 Video 前端**的参数，不是现用 Align v4 卡要求的默认配对。接入该 Template 学生前仍需固定当前 Align v4 的 ROI/roll/分数合同，在实际连续帧上验收；本轮明确没有把它替换到 live。

主任务另行 REA 的 1.3.1 证据见 `docs/analysis/paji-face-frontend-20261115.md`；旧源 `1009fc070/1009d05bc` 等地址不能直接套新二进制。本文件只负责学生发布资产、精确训练源与 prepared 网络对照，不把另一任务的发现当本子任务新做的动态验证。

# CoreML 与 Swift 实际验证

冻结网络实现 SHA `320ec614250c69e7e94408942ae38af171004c0eef449da1b0124f32848d5606` 与发布配置一致。导出脚本校验源码和 EMA SHA，`torch.load(weights_only=True)` 严格加载；仅用全双输入→七输出 tuple wrapper，不改动态互相关或任何层，不换近似结构。PyTorch 2.12.0 / coremltools 9.0 / NumPy 2.2.6，固定 batch1、iOS17、ML Program FP32。

8 组合成 prepared GRAY8 对：全0/127/255、`(3x+5y)%256` 梯度、4px棋盘、种子42/43/44均匀 UInt8。全部七头对 eager 的 trace 差为0；CoreML 最大绝对差 **1.71661377e-5**（checker分类头），各头平均差都在1e-4以内，所有形状/FP32/有限值检查通过。转换后包已通过 `coremlcompiler`；独立 Swift `MLModel`＋实际 wrapper 对同8×7全量数组得到相同误差上限，验证了实际输出读取顺序和 dtype。

四项独立 XCTest 通过：raw灰度范围/顺序、非法输入拒绝、七头 EMA 固定梯度 golden、方向依赖 exemplar 且框回归依赖两输入。模型测试在 iOS 默认执行；隔离 macOS SwiftPackage 用 `OKMOMENT_TEMPLATE_MODEL_TESTING` 显式启用，并通过 `OKMOMENT_TEMPLATE_MODEL_TEST_PATH` 指定编译模型。常规 macOS core suite 可只执行两项准备测试，未调用缺失的 App 主 bundle 模型。

证据：`models/template-w001/coreml-validation.json`、`swift-validation.json`、`coreml-package-files.json`。本机完整合成数组与日志在 `/tmp/okmoment-template-validation-20261115/`；输出包在 `OKMoment/Resources/Models/OKMomentTemplateVideoV3.mlpackage`。网络一致不等于视频闭环、量产模型 accepted、真人颈部稳定或手机帧率验收。
