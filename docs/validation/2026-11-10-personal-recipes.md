# 三套个人配方接入验证

2026-11-10，源包2026.11.10-recipes-trial.1。同一签名App在iPhone18Pro与Duo安装、正常启动，系统均iOS27.2。无手机屏幕共享。

## 自动化与模拟器

- 完整macOS核心68项、iOS模拟器97项通过（`/tmp/okmoment-personal-core.log`、`/tmp/okmoment-personal-ios.log`）。六组空间PNG最大1码值、强度0/crop/nonzero origin最大0、半强度/并发最大1，未改参考或放宽容差。
- Xcode generic simulator构建与设备签名构建成功，严格codesign通过，profile包含两台已授权设备。最终面板UI修复后另跑模拟器/设备构建和真实截图比较；纯UI改动未重新声称全套测试再次执行。
- 模拟器三条目可点选，主图与选中态改变；强度面板控件存在。此前模拟器拖动没有明确数值证据，不作为真实触摸通过。图片见`docs/ui-mock/personal-recipes-20261110/`。
- 用户对三条目及取景/回看/相册问题回复“能”，随后指出打开强度面板发灰；修复后明确“现在清楚了，打开面板不变灰”。没有把简短回复扩展为所有场景审美验收。
- 18Pro沙盒读到新「我的富士 NC」记录，拍摄强度1，当前stack与capturedStack一致；未读取或保存用户照片到仓库。

## 性能与容量边界

18Pro安装个人配方版后166个实际窗：主预览均28.95fps，最低14.6，6窗<24，末30窗最低23；分析均1.28Hz，辅助目标6fps/1.5Hz。采样混有启动、操作与切配方，未按配方逐窗标记，不能作为三款各自稳定≥24的证明。Duo仅一启动窗17.5fps，无足够持续测量。新版本发热、功耗、长期黑屏与全分辨率手机峰值内存尚未完整测量。

Mac12MP full空间处理→JPEG成功，进程physical footprint峰值约607MiB；JPEG解码＋理光正片＋所有十三项非中性约1.15GiB/1.328秒。不是手机性能结论。Duo原片元数据实读4032×3024；完整空间处理当前上限14MP，超限报错保留原图参数，不缩图冒充成功。

## BUG-008 面板遮罩

原生sheet背景遮罩使固定画面灰暗，与参数无关。改为背景可交互、不叠遮罩，面板纯黑。1206×2622模拟器截图中的900×450可见取景区域，相对关闭面板，修复前平均分量差105.93/max122；修复后mean0/max0。两机最终修复版无诊断参数正常启动，用户确认问题消失。

安装/启动证据：`/tmp/okmoment-personal-{18pro,duo}-install.json`，最终修复`/tmp/okmoment-undim-{18pro,duo}-{install,launch}.json`。控制台`/tmp/okmoment-personal-{18pro,duo}-console.log`。
