# 调色 13 项：iPhone 开发交接包

版本 `1.0.0-handoff` · 2026-11-08（America/Los_Angeles）

本包用于将 Paji 1.3.1 build 45 的 **editing 静态照片调色算法**接入自己的 iPhone App。完整计算源码与着色器已提供，另有可直接使用的 Swift 参数层、Mac 参考程序和像素测试数据。**这是源码与实现依据交接包；iPhone Metal 渲染器、照片导入导出和界面仍由接收方实现。没有提供已编译 iOS SDK、IPA 或已验证的 Metal shader。**

建议先把 `交给开发方.txt` 发给实现同事，再阅读 `docs/接入说明.md`。

## 文件入口

| 文件 / 目录 | 用途 |
| --- | --- |
| `reference/color_adjust/__init__.py` | 完整 13 项计算、尺寸调度、pass 次序，直接从当前工程冻结 |
| `reference/color_adjust/shaders/` | 可执行 GLSL 模型：颜色、统计、局部光照、锐度、清晰度，共 20 个文件 |
| `ios/` | Swift Package：参数命名、范围校验、UI 映射、CPU 系数；**不含渲染器** |
| `docs/parameters.json` | 13 项字段、默认值、UI 范围和历史桥接名 |
| `reference/api.py` | 单次调色与历史 Paji 采样兼容边界，提供逐阶段调试导出 |
| `reference/prewarp/` | 可选的历史编辑 / 保存前重采样 GLSL |
| `reference/color_adjust/helper/` | Mac 参考 GPU 运行器源码；**不加入 iOS target** |
| `tools/` | 参考运行、CPU 调度导出、像素比较、回归、完整性校验 |
| `fixtures/` | 11 个历史对拍预测案例和 30 个新模型回归案例，均为合成图 |
| `evidence/` | 本次检查、历史匿名结果及提取 shader；不是新的 iPhone 验收证明 |
| `SOURCE_SNAPSHOT.json` | 原文件相对路径与逐文件 SHA-256，来源为当前工作区内容 |
| `SHA256SUMS` | 交接包文件完整性清单 |

## 先运行参考结果

在解压目录执行；需要 Apple Silicon Mac、Xcode Command Line Tools、Python 3.12。Mac helper 依赖系统 Mac Catalyst / iOSSupport 的 EAGL 环境，其他平台不可直接运行。Python 依赖版本为本次实际测试环境版本。

```sh
python3.12 -m venv .venv
.venv/bin/python -m pip install -r reference/requirements.txt
.venv/bin/python tools/verify_package.py
.venv/bin/python tools/render_reference.py fixtures/synthetic/input.png fixtures/synthetic/all13.json output.png
.venv/bin/python tools/compare_rgba.py fixtures/synthetic/all13.png output.png
.venv/bin/python tools/verify_reference.py
swift run --package-path ios PajiParameterCheck ios/Tests/PajiColorParametersTests/vectors.json
```

首次运行自动从源码编译 Mac helper。包中不放本机二进制、虚拟环境、开发者缓存或个人照片。`verify_reference.py` 报错不应改阈值掩盖；先确认运行环境和输入边界。

安装完整 Xcode 的环境还可运行 `swift test --package-path ios`；本机仅有 Command Line Tools，缺少 XCTest，因此使用上述独立校验程序。

## 验证状态

本次 Mac 源码重编后，**11 个历史预测重放 + 30 个模型回归，共 41/41 RGBA8 全等**。历史预测曾在原项目被标记为与修改过的本机研究副本 PRAW 对拍通过；本次没有重新采集原生 App。30 个新参考由本包模型生成，只用于接入回归，不是新增原生 ground truth。

更晚的既有记录为本机安装环境 40/40 PNG、40/40 JPEG 解码 RGB 零差，包含 13 个全部调色项同时设置案例；见 `evidence/mac-installation-40-anonymous-results.json`。该环境存在 PlayCover 修改历史，不等于未经修改的 iPhone 商店版。私人原片未放进包，故这 40 例不是随包可重跑的测试。

Swift 参数层在 Mac 的 Debug 和 Release 构建均通过 **72 组系数的 Float32 位型比较及 8 项输入检查**，见 `evidence/swift-verification.json` 和 `evidence/swift-release-verification.json`。本机只有 Mac SDK，本次未做 iOS target 编译、iPhone 真机 GPU 对拍、耗时或内存验收。Metal 移植后的精度需要重新测试。

## 接入目标

先完成标准 sRGB、方向已归一化、不透明 RGBA8 静态照片的 13 项调色。颜色参数中性 `p=0.5`；锐度和清晰度中性 `p=0`。同一轮组合应从固定的编辑输入重算，不能每拖一次就继续处理上一张预览结果。

本包不包含 143 款滤镜资源、RAW 显影、AI 通透 / 美颜模型、非中性人脸形变、实时相机预览优化或 HDR / Display P3 原生管线。
