---
title: Paji 1.3.1 人脸前端、ROI 与稳定性静态核对
updated: 2026-11-15
status: static-frontend-investigated
---

# 调查范围与结论

用户要求以 REA 查看 Paji 1.3.1 原版的人脸检测／关键点链，排查高强度时颈部抖动是否与点位框或取景 Liquid Glass 有关。本轮只读原 IPA 和当前 OK Moment 源码，不启动 App／SDK／helper、不附加手机、不修改生产代码。

**原版存在独立的有状态 Template→ROI→Align 前端；当前 OK Moment 的检测框单次 Align 与其不同。可选的 SDK 点平滑被原相机预览明确关闭，不能把该开关和 ROI 跟踪稳定性混为一谈。静态资料不能确认本次用户画面的实际根因，Liquid Glass 与取景／成片的像素现象由主任务分开核验。**

## 确切目标与方法

- 原 IPA：`/Users/khyronlu/Downloads/com.benqu.paji-1.3.1-Decrypted.ipa`，SHA256 `a22cdbcd63d457b4aaf6f77901b1932ce6fec24665ce1c22e7b1bb055b0e67cc`。
- `Payload/Runner.app/Info.plist`：版本 `1.3.1`、build `45`。
- 原 Runner：37,811,664 字节，SHA256 `7c3bace5ea29b4498719b736a53cbe9cf34d646670fe4b1287ff1ce7472e37c2`。提取只保存在 `/tmp/okmoment-head-frame-native-20261115/paji-1.3.1-original-Runner`，不入仓库。
- 旧 Build45 上游专篇使用 PlayCover Runner `26d2156f9bd97319d2c16bd0941984586bc8f314bf3a5e8ccd798d20a453e9fa`；整文件身份不与原 IPA 混同。本轮对关键入口重新提取原 IPA 的机器码，而非借旧 SHA 假定一致。
- 全 Runner 先前遇到 Ghidra 330 秒自动分析启动上限。本轮按原 Mach-O `LC_SEGMENT_64` 和 `LC_FUNCTION_STARTS` 精确提取单函数，REA/Ghidra 12.1.4 以 ARM64 raw target、原 VM 入口分析。原始 file offset／长度／SHA 在 `/tmp/okmoment-paji-face-frontend-20261115/source-manifest.json`；每个目标结束保存 `*.rea.json` 并关闭。
- 单函数缺少外部函数／数据映射，部分伪码有 bad-data/PIC/CFG 警告。伪码仅作定位，字段赋值、虚表、关键调用顺序和常量用原字节与限定 LLVM 反汇编复核；不把伪码当原 C++ 或完整状态机。

## 三类事实必须分开

| 问题 | 本轮原 1.3.1(45) 观察 | 1.3.0／历史候选及仍未知之处 |
|---|---|---|
| 是否每帧直接 Detect→Align | `TrackerSimple` 的 `0x100a0db84` 先查已有结果数及计数条件，才选择是否额外进入 `0x100a0cf04` 检测；共同先后调用子对象 vtable `+0x40`／`+0x50`。存在持久 tracker 和条件重检，非每帧孤立单图处理。 | 不从 ctor 的计数默认值推导 App 固定检测 Hz；`TrackerTwoThread` 的全部排队／丢失状态未穷尽。 |
| 模型家族 | Build45 loader 的 TrackPose 分支进入 `0x100a07970`／factory；本轮 `0x100a0a988` 创建 AlignerOcclusion 和 Template 两个对象，再交给 TrackerTemplateFacial。RTTI 和 vptr 在原文件读回核对。 | 不能把该分支和另一 backend 简化为「首检／跟踪」两个固定角色。具体页面全部 flags／动态选择未运行观测。 |
| ROI 历史 | TrackerTemplateFacial `0x100a51c98` 在 Template 回归后，用当前与保存矩形比较交并比；条件满足可复用历史 ROI，另一路更新缓存。再调用 Align，质量条件满足时以关键点推导 ROI／roll，并更新 Template。 | 旧候选的 `.97/.85/.9`、固定 4 帧框滤波不能未经版本核对一律当作该页面实配。当前只闭合字段来源和原代码分支，未测运行时取值及全部 reset。 |
| ROI 和 roll 的来源 | `0x100a518bc` 从 aligner 的 mean pose 及输入点记录提取对应 xy，调用 `0x100a533ac` 拟合，`0x100a534ec` 生成旋转后的点，再分别取 min/max＋0.5 截断和调用 `0x100a536d8` 映射矩形；不是只用双眼连线求角。 | 拟合器全部数值内核、退化处理及所有点选取配置未逐一复现；不把 NumPy SVD 候选称为原 Eigen 逐位实现。 |
| crop 参数 | `0x100a58dec` 明确从 `crop_ratio` 写入 aligner `+0x1c`；该字段继续传给 crop。独立的 `align_threshold`／`quality_threshold`／`roll_smooth_threshold` 写入 `+0x68/+0x6c/+0x70`，ctor 对这三项分别给 `.1f/9.5f/.5f`，配置可覆盖。**ctor 的 `.1f` 不当作 crop ratio 的证据。** | 恢复训练前端中的 `crop=.1/align=2.5/quality=6` 是另一层模型参数。原 ctor 默认值与真实模型配置不同，不可互换；本轮未重解完整模型容器中每一参数。 |
| 实际 crop 和回映射 | 原 Align `0x100a62098` 为每脸建立 72 字节矩阵记录，按输入 format 分派；GRAY 路径进入 `0x1009f3a80`，再进入 `0x1009f5bd8`；模型执行后调用 vtable `+0x78` 的回映射阶段。保存了双向矩阵的分配／传递边。 | 源坐标、完整仿射构造和采样、z-score、完整回映射 leaf 未全部重新恢复到纯 Swift；暂不把旧版同地址函数冒充本版实现。 |
| SDK 可选点平滑 | `CamPreviewMgr` 的 `0x10142b738` 对 DetectOptions 对应 `+0x28` 写 0；backend `0x1007c93e4–93f0` 读该字段并设置 paramID 2；setter `0x10103d6b0` 实际为 `tracker[0x3a]=(value>0.5)`。该预览路径关闭该段可选点平滑。 | 不等于 Template 的 ROI 稳定、backend 内部跟踪、可选 `face_align_post.model` 或角度保留均关闭；录像／导出所有路径未穷尽。 |
| 三轮单图处理 | 既有 Build45 专篇已经闭合 imageMode 两次中间 backend 处理＋最后一次进入 producer，imageMode 绕过可选点历史处理。 | 不能由三次调用证明每一轮都等于训练库三轮 AdvancedAlign 的框／模型／状态，也不能将其当成持续视频跟踪。 |
| neck 与玻璃 | 本轮代码证据只说明前端稳定机制有缺口；没有观察用户当前帧或 GPU 中间图。 | 不能宣布「一定是点位框」或「一定是 Liquid Glass」。原头包脸自身还有背景位移传播，完美点位也不等于颈部不被形变。 |

## 已闭合的真实 45 调用链

```text
App DetectOptions
 → FaceDetectBackend::detect 0x1007c91e8
 → SDK 分派 / TrackPose loader（历史 Build45 专篇，见下）
 → TrackerTemplateFacialFactory 0x100a0a988
    ├─ AlignerOcclusion ctor 0x100a588a4
    ├─ Template ctor 0x100a1f460
    └─ TrackerTemplateFacial ctor 0x100a50514
 → 持久 TrackerSimple 0x100a0db84 / 条件 detect 0x100a0cf04
 → TrackerTemplateFacial 每帧处理 0x100a51c98
    → Template wrapper 0x100a277fc（按内部 batch flag 分 0x100a25328/0x100a265e8）
    → 比较历史 ROI；按字段条件复用或更新
    → AlignerOcclusion vtable+0x20 = 0x100a62098
       → gray crop 0x1009f3a80 → crop leaf 0x1009f5bd8
       → network / vtable+0x78 回映射
    → 全点 ROI/roll 0x100a518bc
    → 按质量、roll 差阈值更新框／姿态并重建 template
 → 可选 post / producer / Pose（既有 Build45 专篇）
```

原文件 vptr `0x102135920` 的 typeinfo 名为 `N5stsdk21TrackerTemplateFacialE`；`+0x40=0x100a51c98`。vptr `0x102135a40` 的 typeinfo 名为 `N5stsdk16AlignerOcclusionE`；`+0x20=0x100a62098`、`+0x38/+0x40/+0x48` 分别读 aligner `+0x68/+0x6c/+0x70` 的阈值。不是仅因地址邻近给函数命名。

ROI 的几个独立量不能合并：检测框、Template 的搜索／返回框、Align crop ROI、关键点包围框和渲染支持域各有消费者。当前只取检测框最大边×1.2，并不等于这套稳定 ROI 的来源。

## 版本陷阱及模型资产边界

当前训练库 `src/beauty_training/data/frontends/alignment.py`、`tracking.py` 的 native 地址注释实际来自 **Paji 1.3.0(44)**，其 `docs/perception-contract-audit.md` 明确写明旧原 Runner SHA `31e25659e39d99c52a355219ff5e3076910269eea43af370e79aa0c1dcdfee1b`。本轮在原 1.3.1 验证旧 crop 地址 `0x1009a15d4`、旧框平滑所在区域 `0x1009d2ff4` 时，分别得到转置拷贝与 GIF 解码代码，证明地址不可跨版本复用。这两个排除结果不是新版本 face frontend 的证据。

同时静态比较模型包，1.3.1 IPA 的两份 `sensetime` Face 包与本机 1.3.0(44) 对照包逐字节一致：

| 原 1.3.1 IPA 成员 | 字节数 | SHA256 |
|---|---:|---|
| `M_SenseME_Face_Extra_Advanced_Template_p_2.12.3.model` | 8550672 | `83925b18ebedd85868c8eef67f132991d46b291d6802aa82ccfbe079c2789fb8` |
| `M_SenseME_Face_Video_Template_p_4.0.1.model` | 2713872 | `d11fa4796184eb9fa9aaeee8bccc905e0c1a6a55260cf00602af8a40ea462997` |

对照包路径为 `/Users/khyronlu/Documents/Codex/Paji Reverse Engineering/.runtime/all-filters-validation/native-131/cross130/Paji-isolated.app/sensetime/`，其 plist=1.3.0(44)，Runner SHA `e9d352fe7a534166ad8940cec860539db62d81717f215cee2f8bd1f7af3b097d`。这里仅对模型成员字节作同一性判断，不能把这份研究 Runner 当成 1.3.0 原 IPA 或据此断言两版 C++ 流程相同。63/95 Template、112/192 Align 等历史模型规格可以作为同包解析线索；本轮未以它们替代新版本机器码验证。

## 与当前 OK Moment 比较及建议

只读时 `ModelBeautyAnalyzer.analyze` 每次将工作图最长边缩至 640，调用 detector；逐框生成单次 crop，并在 V3 以后按眼中心连线角在限定区间补一次重裁。没有 Template 模型、每脸 exemplar／search 缓存或持久 ROI 控制器。`FaceAlignmentInput` 注释也明确它是 conservative single-pass，并非 Template 多轮前端。

后续 `stabilizingLiveGeometry` 在已回原图的轮廓／全点与姿态上做自适应 EMA，按最近中心和脸宽匹配历史；这个阶段不能恢复首次 crop 已经丢失的上下文，也不能等价替代原版模型看到的稳定 ROI。强度越大，既有几何噪声对下游位移越显著是合理工程推断，本轮没有测量当前手机噪声幅度。

**不要直接把 Video V4 输入改成原生 112 crop。** 已发布 LumaQ Video V4 实际是 Advanced 教师的学生：模型卡明确 192² 灰度先 z-score，再 Area 至 112²；输出仍为 192 裁片坐标的 282 点，使用 Advanced Template／三轮前端的末轮输入。当前 `FaceAlignmentModel.area112` 和 192 域逆映射符合这项学生合同。问题在 crop 来源与收敛流程，不能仅因原 Video 网络的命名而改掉已训练学生的尺寸语义。

可操作顺序：

1. 先完成主任务的 V9 去除取景区玻璃折射与颈部支持域修正对照；同帧导出若也含异常，UI 叠层不可能单独解释该导出像素。此项由主任务负责，本轮没有读用户照片。
2. 采样诊断必须保留 frame timestamp／camera generation、检测框、实际 crop ROI、双向矩阵、原图 106 点、roll／yaw 和 trackID（若实现），分别量化框抖、点相对框的抖和最后的形变支持域。不能仅看画出来的「人脸框」就归因。
3. 下一步前端应优先建立每脸持久 ROI／roll 状态、失配／丢失／切镜 reset 和统一矩阵回映射，并实现与 **当前学生合同**匹配的多轮末轮 crop。仅基于预测点再构框可以作为明示候选，不能称为原 Template 原版等价。
4. 要忠实实现原版稳态，需继续接 Template exemplar／search 与状态控制，或使用已验证的替代前端并独立验收。`.97/.85/.9`、2.5／6 等值仅在本版具体配置闭环后才能照抄；不能把旧 Python 默认值一次性搬入生产。
5. 不以更强 EMA 掩盖 ROI／矩阵错误；也不因 ID2=0 删除本 App 的所有稳定措施。原版该可选点滤波关闭和本 App 需要稳定是两件可分别验证的事实。成片使用独立图片状态，不沿用上一相机帧的历史矩阵。

## 本轮 REA 关键证据

所有下列证据都绑定原 IPA 提取的独立只读 ARM64 片段，各自 file offset／长度／SHA 存在上述 `/tmp` manifest。原包／代码片段没有写入仓库。

| 入口／用途 | Evidence ID |
|---|---|
| `0x100a0db84` TrackerSimple 条件检测与跟踪分派 | `ev_605514782884221d01ea7cad736b7fda139a5d669ccc7cdafd8e8dfc824b16c3` |
| `0x100a0cf04` 检测分支、尺寸／旋转处理 | `ev_2e6e9859572f9c5df1253e13908892ba0099268c6bf2be87267ee8df14a5362f` |
| `0x100a0a988` factory 实际创建两个子对象 | `ev_64bc588c769eb97cdfe4d7aa8d69d67bb74492ff321a7113c2cfdebda0c6e432` |
| `0x100a50514` TrackerTemplateFacial 阈值来自子对象／配置 | `ev_bc430a206818938cd24b0ce16eea9d200a8a1024db9d6f81f61e24ed0d591b97` |
| `0x100a51c98` 逐帧 Template→历史 ROI→Align→更新 | `ev_063deb69bb962d515d9932cc5696f0712d31055225987128d44c418564e58775` |
| `0x100a518bc` 从 mean pose／全点计算 ROI 和 roll | `ev_0e6c2fc0b32eb101347e47a655f99a8e89cba80650d7f61e473635c52ed95a35` |
| `0x100a588a4` AlignerOcclusion ctor | `ev_ffa8e931ec98bc310d4ca39bdce6157e5b680533200de7681bf7ecdfe4e32afc` |
| `0x100a58dec` crop／质量／roll 参数解析 | `ev_2fe76bab9fdc68e5129657e1003eacc3b79f33a8405e7712d111a6d912da65c4` |
| `0x100a1f460` Template ctor | `ev_966cb6a88cdf9c47e52dd9ff3e2a47d9c7cd4304d84697d37ec2f660c4855489` |
| `0x100a20174` Template 稳定与搜索参数解析 | `ev_cabafbb9a74be6402465368716f0496cbddfa4964abdd56e180a59b87df1ea90` |
| `0x100a62098` Align 逐脸矩阵／输入格式分派／回映射调用 | `ev_70b76755231308b2b76f5d2d72ce27d5d0560c6febcb0b50d82d65b9fd4d51db` |
| `0x1009f3a80` 灰度 crop 包装 | `ev_76a4c7a7fac22fb5d538ffef25f13b2aebe003f32c531b26b11cbe18a4df039e` |
| `0x10142a6e8` 原相机 DetectOptions | `ev_ff8dcbd5c03885b124254f8a72fae5a8aad7beade01a47a239602839808e5d03` |
| `0x1007c91e8` backend 读 `+0x28` 并设置 ID2 | `ev_f9b1a400db78777b1ed4ca7a4b1a477a66d93892cbcef045083bd50a872fe190` |
| `0x10103d6b0` value>0.5 的可选点滤波 setter | `ev_b255e8774d9ff11ec19a1160656cc0511cd8cda58f1edb13b73fe9426c40b099` |

每个 REA 目标均已保存并关闭；没有持有或暂停任何目标进程。本轮没有编译／真机／帧率验收结论。

## 参考文件

- Build45 上游：`/Users/khyronlu/Documents/Codex/Face beauty training/analysis/pose-native-20261108/followup-20261109/upstream-downstream-r2/upstream/报告_A1-A4_Pose上游输入_build45.md`。
- App ID2 配置：上述目录 `activation-followup/report.md`。
- SDK 坐标覆盖限制：上述目录 `sdk-coordinate-followup/report.md`。该报告只闭合 API caller→灰度 tracker 输入几何恒等，backend 最终点域及 App 各级工作图合同仍部分未知。
- 旧前端版本声明：`/Users/khyronlu/Documents/Codex/Face beauty training/beauty-model-training/docs/perception-contract-audit.md`。
- 当前学生合同：`models/lumaq-w001/lumaq_perception_align_video_b_v4_h112w112/w001/model-card.md`；当前实现：`OKMoment/Pipeline/ModelBeautyAnalyzer.swift`、`FaceAlignmentInput.swift`、`FaceAlignmentModel.swift`。
