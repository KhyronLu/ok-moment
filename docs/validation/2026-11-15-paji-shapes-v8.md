---
title: Paji 两项形变与 V8 颈部保护验证
updated: 2026-11-15
status: automated-passed-device-installed-visual-pending
---

# 验证范围

本轮将削脸和头包脸接入 iOS 原生本地取景、拍摄、回看和导出；默认强度为 0。原瘦脸保留独立控件，仅 V8 修正其颈部越界。真实侧脸、近脸、运动与帧率不能由编译或合成图替代验收。

| 验证 | 实际结果 | 说明 |
|---|---|---|
| macOS 共享核心 | 117 项，0 失败 | `bash scripts/test_core.sh`；真实 Core Image/Metal、参数兼容、原图与快照保存 |
| iOS 模拟器相关 XCTest | 59 项，0 失败 | Detect/Align/Touliang 原链、Pose bundled inference、新两项 CPU/Metal、V1–V8 图像重算、实时过渡 |
| 模拟器真实触摸 UI | 2 项，0 失败 | 点击削脸／头包脸，拖滑杆、取消／完成、拍摄与本卷回看；分类和快门位置固定 |
| 指定 iPhone 真机 XCTest | 20 项，0 失败 | Pose Core ML、两种 Metal、主链与存储回归；合成数据，不是真实侧脸验收 |
| 签名真机构建 | 成功 | 指定 18 Pro，Debug 以 `-O` 编译；`codesign --verify --deep --strict` 通过 |
| 真机安装／启动 | 成功 | 同 bundle 覆盖安装，保留数据；devicectl 启动，屏幕共享关闭 |
| Pose 发布资产 | 11 文件 SHA/字节数一致 | `models/pose-w001/integration-manifest.json`；运行包内部三文件仅目录重命名 |

## 数值与像素证据

- 原瘦脸三个旋转角／100% 强度的颈部回归，在旧实现产生 132 个断言失败；V8 将最后归零行收到旋转后的下巴平面后全部通过，脸内仍变形。V1–V7 保留历史分支。
- 削脸三组合成数据验证 SDK282→106+extra134→68→397 点笼和 400 个三角形。CPU 及 Metal 单开、零值、颈部保护、眼线旋转与输入拒绝回归通过。
- 头包脸三组合成几何 cage/Q 最大误差 `7.63e-6 px`，scale `5.96e-8`，背景／权重 clip `2.38e-7`，atlas UV 与权重一致。真实 122 点恢复与原始 1.3.1(45) IPA 的代码、常量区逐字节绑定，详见恢复记录。
- 头包脸完整人工网格 Metal 与 CPU shader 恢复参考：macOS、iOS 模拟器和指定 iPhone 均 `max=3/255`、平均分量误差 `0.0367838542/255`。该差值是人工图／恢复参考，不能称原 App 帧逐像素对拍。
- 头包脸额外检查取整后的裁切、非零原点与输出裁片、反向 eyeAxis：下巴保护平面以下像素不变，反向轴结果相同；整数 golden 不变。最初尝试的小数 crop 经 Core Image 实际变为整数 extent，不能声称真实小数 CI extent 已覆盖；亚像素 plane 代码是防御适配。反向轴在回退旧公式时有 21,933 个通道不同，修复后逐像素一致。
- 新两项单开与组合，用同一个合成源、分析和参数分别走 `quality=.preview/.full`，结果一致。旧 JSON 缺少新字段时缺省 0；保存和后续编辑均保持原图与 capturedStack 不变。
- SDK282 与 SDK yaw/roll 一起参与实时稳定和逐帧过渡，消失衰减和 captured tone 路径仍保留 shape。开关新增形变会令旧在途任务失效，避免磨皮已开时等待旧无 shape 的分析结果。
- Pose Swift Core ML 与发布 PyTorch：21 例（1 smoke + 20 模板相似变换），raw3 最大差 `5.22e-8 rad`，透传头一致。前处理对发布 NumPy 候选一致，不宣称 Eigen JacobiSVD 的逐位等价。

## 实际运行与待验收

新版已装至用户指定的「Odile鹅 (2)」。启动后采集和取景持续运行，没有附加调试器或共享屏幕。首次观察没有检测到人脸，因此本轮初始运行窗口不能代表削脸／头包脸的负载帧率。补跑 20 项真机 XCTest 通过后重新覆盖安装正常 App 并无参数启动，测试没有改写用户照片。已请求用户分别单开、缓慢转侧脸并拍照；尚未收到视觉结果，颈部、近脸、侧脸收缩位置、闪烁／抖动与满负载 60 fps 均保持待验收。

新项目当前作用于最大有效人脸；同时启用为削脸后头包脸顺序组合，原始几何用于两个算子，不能称原 SDK 统一 lookup 组合等价。保护颈部及保留 alpha 属于本 App 改造，FaaS 单帧／历史模拟不代表原 SDK 视频跟踪。

## 可复核证据

本机日志 `/tmp/okmoment-beauty-v8-{core,ios,device}-final-20261115.log`；UI `/tmp/okmoment-beauty-v8-ui-20261115.log`，结果附件 `/tmp/okmoment-v8-ui-attachments/`。真机专项 `/tmp/okmoment-shapes-device-tests-20261115.log`，测试文字纠正后另跑 5 项模拟器 Head renderer 测试通过 `/tmp/okmoment-head-renderer-ios-final-20261115.log`。模型额外验证 `/tmp/okmoment-pose-validation/result.json`。这些临时绝对路径用于追溯，本项目测试可独立重跑，不依赖其文件。仓库仅保留人工 fixture；不提交手机原图、IPA、完整日志或 Linux helper。
