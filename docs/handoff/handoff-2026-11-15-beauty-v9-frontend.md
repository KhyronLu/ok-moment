---
title: V9 颈部过渡、取景控件及原版前端核对
updated: 2026-11-15T10:13:16-08:00
status: installed-awaiting-device-feedback
---

# 本轮追加

V8上传后用户继续报告点击参数栏或转头时下巴／脖子整体跳动，提供刚拍的照片，要求 REA 核对原版检测／关键点；另要求修前摄缺少倍率后的空位。已在本地读取最新原图、不可变拍摄参数，生成同参数V8/V9对照；照片、点位与完整日志不入仓。

V9 两种新形变使用自适应 C2 颈部过渡，按最终位移限制淡出新增梯度，避免极短带宽内急收；下巴以下原像素不动。可选API默认legacy保留V8历史。取景上的参数按钮／选项改无折射半透明描边，黑色分类区仍Liquid Glass；前摄用居中「前置＋切镜」控件，36pt固定行高，后摄倍率不变，预览／快门不跳。

# 前端调查结论

REA核对原1.3.1(45)新地址证明Template→稳定ROI→Align→全点拟合更新ROI/roll，当前检测框单次裁片并不具备完整跟踪状态。ID2点平滑在原相机被关，不能据此删除ROI稳定。旧1.3.0地址与配置不能直接当新App默认。见 `docs/analysis/paji-face-frontend-20261115.md`；静态目标都已保存关闭，无运行IPA／附加手机。

自训练Template Video v3/w001已找到、PT/ONNX核SHA、完整双输入FP32 CoreML转换及Swift包装，七头8例prepared输入差≤1.7166e-5。独立模型基础**未接live**。当前Align Video V4实际按Advanced192→Area112／192点域合同，不能将原Video模板与3/7门槛当正式兼容闭环。后续优先每脸ROI/roll、矩阵与失配/reset，再验证兼容多轮前端；不能靠加强EMA冒充原版稳定。资产及边界见 `models/template-w001/README.md` 与相应analysis报告。

# 验证与状态

最终结果：核心123、模拟器相关67、真机渲染／主链20、真机Template网络4、UI真实触摸2全过。Template独立模型已入主target，未接live。最终数值与日志以 `docs/validation/2026-11-15-beauty-v9.md` 为准。V9已在指定18 Pro覆盖安装、无诊断参数启动；模型专项结束后已装回正常App，严格签名验证通过、无诊断参数启动。已请求用户复验参数栏按钮、转头与前摄空位，尚未收到结果。没有据自动化或静态分析关闭真实抖动，也不称全负载60fps通过。

继续保留开发分支，不提前合main。用户预存project-progress双机开发5行保持工作区，不混入本轮提交。

# 交付同步

功能、模型基础和静态报告提交 `def730fdce6d52bbdfb887b5a3c9368ea38cd583` 已推送开发分支，用 `git ls-remote` 核对完整SHA一致。模型专项结束后正常App已严格签名、覆盖安装并无参数启动，未共享屏幕。关键结果已写入并读回 Basic Memory `projects/ok-moment/ok-moment-v9-颈部过渡与原版人脸前端-2026-11-15`。主分支未动；V9真人观感仍待用户回复。
