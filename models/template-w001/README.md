# OK Moment Video Template v3 / w001

2026-11-15 从此前 Detect/Align 的同一 OSS `published-models` 根只读核对并回读。原发布卡状态 **staged**。本目录含精确 EMA FP32 PT、ONNX、卡、配置、来源、验证记录，以及源码提交 `5c1b44ba57fb8c6b4f3aa2c36c0b68697d8d09b8` 的有限依赖。未携带真实照片 fixture，也未修改训练或云端数据。

对应运行包 `../../OKMoment/Resources/Models/OKMomentTemplateVideoV3.mlpackage` 是本次由精确学生全双输入图独立转换的 iOS17 ML Program FP32，原 OSS 未发布 CoreML 包。每路 prepared 输入为 [0,255] GRAY8 Float32，内部 /255；63² exemplar 和95² search必须同时提供。全7输出与原训练头同名同NCHW。缓存 exemplar 像素，不使用教师 convolution4 特征缓存。

`FaceTemplateModel.swift` 只负责准备dtype、网络推理和全7头读取，不提供裁片、方向、SiamRPN解码或视频状态。精确前后处理、行号、anchors、阈值与未确认版本绑定见 [核对说明](../../docs/analysis/ok-moment-tracking-model-availability-20261115.md)。`source-manifest.json` 区分精确源文件和隔离导出所需空包标记；不要把历史原生地址自动视为本次 Paji1.3.1 证据。

复现转换（Python环境需PyTorch2.12、coremltools9.0、NumPy2.2.6）：

```sh
python models/template-w001/convert_coreml.py \
  --output /tmp/OKMomentTemplateVideoV3-rebuilt.mlpackage \
  --validation /tmp/okmoment-template-rebuilt/conversion.json
```

转换器拒绝覆盖输出，先校验源码和权重SHA，再全双输入trace，八组合成prepared数据全7头校验，最后落盘。数值门槛为trace max≤1e-6、CoreML max≤.004/mean≤1e-4；本次trace差0，CoreML和独立Swift wrapper最大差均1.71661377e-5。四项隔离XCTest通过；这不等于真实iOS视频闭环/真人效果验收。
