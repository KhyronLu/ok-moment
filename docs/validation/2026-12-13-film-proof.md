---
title: 同位复拍、胶片试印与实况慢门的调研和验证
type: validation
project: OK Moment
updated: 2026-12-13
---

# 从同一个机位到同一张底片

用户希望接续反重力的最新开发。以 2026-12-13 的 DEC-029 至 DEC-031 为基线，保留实况封面优选、摆姿引导、独立设置页与 Duo 原生侧栏。以下实屏用同一段合成夜景验证，左侧是本卷成片，右侧是新胶片下的光轨。图像来自模拟器，不是相机实拍。

![Duo 展开横屏试印，左侧八种选择，右侧分界对照](film-proof-20261213/duo-trails.png)

## 公开产品里哪些做法值得用

| 参考 | 用户能做什么 | OK Moment 的取舍 |
| --- | --- | --- |
| 开源 [Open Camera 的 Ghost image](https://opencamera.org.uk/help.html) 与 [MatchFrame](https://getmatchframe.com/) | 把上一张或指定照片叠到实时取景器，便于同机位再拍。 | 已有摆姿能提取骨架。这次补齐建筑、旅行旧照、穿搭与物品等整幅参考，连续拍摄也不会换掉参考图。 |
| 开源 [darktable 快照](https://docs.darktable.org/usermanual/development/en/module-reference/utility-modules/darkroom/snapshots/) | 用活动分界线检查两版处理的局部差别。 | 保留大图长按看原图。在试印页用能拖动的分界线比较当前成片和试印，支持单独看右边的版本。 |
| [富士胶片模拟包围](https://fujifilm-dsc.com/en-int/manual/x-t2/taking_photo/bracketing/index.html) 与 [Lightroom 移动版的版本管理](https://helpx.adobe.com/lightroom/mobile/review-rate-and-manage-versions/create-versions-of-your-photo-edits.html) | 一次拍摄可比较多个胶片版本，同一张照片也能尝试不同调整。 | 同一份原片按需生成候选，选择后才另存成片。不默认批量写入相册，不给旧记录换掉配方快照。这版没有另建版本库。 |
| [Apple 实况长曝光](https://support.apple.com/en-mide/guide/iphone/iphd8dbb3291/ios) 与 [Slow Shutter Cam](https://apps.apple.com/us/app/slow-shutter-cam/id357404131) | 利用一段时间内的运动，让水流柔化或留下光迹。 | 复用已有实况短片，不改相机快门或增加采集模式。合成后仍能试不同胶片。 |

公开资料只用于确认交互和用途。下面的算法、数据结构和参数是本项目的实现，未推断闭源产品内部代码，也未引入它们的资源或第三方依赖。

## 怎么用

| 设置里选参考 | 主屏对位 | 普通照片换胶片 |
| --- | --- | --- |
| ![设置页同位复拍](film-proof-20261213/pro-settings.png) | ![复拍参考滑杆](film-proof-20261213/pro-reference.png) | ![普通照片只有试印](film-proof-20261213/pro-single.png) |

1. 从「… → 取景器与构图辅助 → 同位复拍」选择照片，或在本卷大图点两张方框图标。主屏可调 10% 到 85% 不透明度、暂时隐藏或结束。尽量匹配原照片方向、画幅和机位，画面按当前取景框居中铺满。参考不会自动改变焦段或画幅。
2. 打开本卷大图，点「胶片试印」。左侧始终是本卷，点不同胶片切换右侧，左右拖动对比局部，右上角切换完整试印。首格恢复当前胶片和强度。其余胶片采用自己的默认强度，沿用本卷手调、构图和相框。新拍记录当前有原图加七款胶片可选。
3. 实况照片多出「定格 / 丝绢 / 光轨」。固定手机拍流水或夜间车灯，在本卷选效果后点「另存」选择 JPEG 或 HEIF。当前封面仅用于定格，慢门使用整段短片，原实况可继续播放、换封面或按原流程导出。

| 18 Pro 光轨对照 | 18 Pro 丝绢整图 | Duo 合起 |
| --- | --- | --- |
| ![光轨](film-proof-20261213/pro-trails.png) | ![丝绢](film-proof-20261213/pro-silk.png) | ![合起的 Duo 右侧留出系统栏](film-proof-20261213/closed-trails.png) |

[拖动对比后的 Duo](film-proof-20261213/duo-drag.png) · [展开横屏复拍](film-proof-20261213/duo-reference.png)

## 实现与限制

- [FramingReference](../../OKMoment/UI/FramingReference.swift) 只在内存保存一张参考。系统选图器交付单张数据，按 EXIF 解码到最长边 1440 像素以内。本卷图去除相纸框后按编辑参数生成。主预览叶视图叠加，不向共享纹理、分析、Gemini 或照片渲染器传入参考。删除对应记录或结束复拍时释放。
- [FilmProof](../../OKMoment/Pipeline/FilmProof.swift) 和 [试印页](../../OKMoment/UI/FilmProofSheet.swift) 用原始像素重算候选，切换模式会取消旧预览。独立静态任务保留选定配方和参数。可选字段兼容旧 export.json，恢复只重放 queued。写入结果未知要先核对相册。禁用或缺失短片时不以快门原图冒充慢门。
- [SlowShutter](../../OKMoment/Pipeline/SlowShutter.swift) 串行读取带显示变换的原片，按时间划分最多 96 个采样区间。用低分辨率亮度小图寻找相对第一帧的平移，至少三个象限的误差同时改善才接受。取共同有效区域，在半浮点线性光下递推均值或逐通道最大值。逐帧物化合成结果，避免持有整条延迟渲染链。慢门预览最长边 1280，静态导出最多 1920 像素，受源视频分辨率和裁切限制。定格保留其像素来源的分辨率。
- 这两种效果依赖实况视频的采样间隔。快速点光源可能断续，手持旋转、大范围平移、主体覆盖大部分画面时可能出现重影或误对齐。实际视角也可能随实况视频裁切发生变化。建议用稳定机位。

## 验证证据

- Xcode 27.2。重新生成 61 个 App 源文件和 16 个测试文件，校对 Debug / Release 签名团队、包标识与共享 scheme。macOS 运行 `bash scripts/test_core.sh`，93 项通过。iOS 27.2 的 18 Pro 与 Duo 模拟器运行 `xcodebuild test`，各 134 项通过，0 跳过。
- [实况测试](../../Tests/LivePhotoTests.swift) 用旋转视频、移动白条和已知位移验证方向、均值与光轨的像素差异、裁切、取消后切换，以及原图和原 MOV 字节不变。[存储与取景测试](../../Tests/StudioTests.swift) 覆盖旧任务解码、历史 LUT、恢复后冻结的胶片、模拟相册写入、参考图 EXIF、去相框、选择性删除及无效输入。
- 隔离的临时 XCUITest 工程使用相同 App 源码和独立模拟器包标识。测试输入为 720×960 的 60 帧合成夜景，20 fps。验证切换慢门、拖动分界线、换胶片、看全图、从大图返回复拍、改变透明度、隐藏和移除、设置页重新选本卷。普通照片检查慢门控件不可见。独立 UI 流程不计入每台 134 项。实际点选个人相册和写入 Photos 未执行。
- 两款模拟器的单元测试报告合计有 10 条线程优先级等待警告，涉及实况合成测试、取封面和 P3 转换。试印逐帧读取隔离后，18 Pro、Duo 展开与合起的三次独立界面复验报告均为零运行时警告。既有相机和摆姿代码仍有 Swift 并发编译警告。
- 通用真机 Debug 构建和严格签名校验通过。已安装到连接的 iPhone Duo，iPhone 18 Pro 离线，CoreDevice 返回 4016，未更新该机。2026-12-13 10:19 PST 复查时 18 Pro 已恢复连接，复用与 Duo 相同的签名构建成功更新。devicectl 回读确认设备、安装路径、包标识和版本 1.0（构建 1）一致。没有打开真实相机或写入用户相册。后续用固定机位测试水流和车灯，也要检查 Duo 双显时只有主屏出现参考图，并复核实拍对位、处理时间、温度、相册格式和重复导出。
