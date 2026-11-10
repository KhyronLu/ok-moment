---
title: 普通竖屏首页与本地取景推荐
type: handoff
project: OK Moment
updated: 2026-11-10
---

## 已实现与约束

分支 `codex/home-camera-recommendations-20261110`。用户指定本轮 iPhone 18 Pro，保留已通过的系统角只写 connection、CI/Metal 不旋转，覆盖新附件中固定90的过期段落。瘦脸仅存值并标待开放。没有参考JPG，按文字布局。

新首页：安全区顶栏、中央滤镜取景、Portra/CCD/GR/Chrome/Mono五同景小图、预览外快门/状态/灵感行、拍照/修图双入口。状态胶囊保留实时强度；轻量本地推荐只在稳定且不同于当前配方时出现，手动接受，关闭当前类别后等待类别变化。开关持久化。Vision使用已核验的支持标识，场景质量仍需实机。

本卷只查看大图、JPEG/HEIF导出、确认删除。捕获完成回调后先写本地，再串行后台导出，拍完不跳页。新保存使旧列表读取失效/按ID去重；待导出记录删除前取消排队，正在Photos导出的记录禁删。原图、capturedStack、recipeSnapshot、旧LUT与目录结构不变。旧13项和编辑器算法保留但新UI不显示。

性能：五图最长128px/初始15fps，识别最长256px/1.5Hz；两低优先级队列、单任务在途。低主预览fps逐级降辅助预算，不能宣称已达标。Debug `--viewfinder-diagnostics`记录去重复帧后的GPU完成fps、thumbfps、sceneHz及耗时。瘦脸不形变；smooth仍全图轻降噪、brighten整体提亮。

## 已有验证

50核心测试（`bash scripts/test_core.sh --build-system native`）、66模拟器测试通过；模拟器/generic iOS签名构建通过。日志 `/tmp/okmoment-home-core.log`、`/tmp/okmoment-home-ios-final.log`。模拟器CUA检查首页五格、Mono、拍完留页、本卷新旧记录、大图导出入口和拒相册设置恢复；图片 `docs/ui-mock/home-20261110/`。AX slider赋值未触发真正拖动，不记作触摸通过。HEIF/JPEG真实编码、EXIF一次解码回归通过。

## 当前上机进展

iPhone18Pro/iOS27.2(24B119)已通过线缆识别。开发者模式初始关闭，用户已开启并验证Enabled。Xcode无账号且旧profile不含新手机；用户已登录，设备专用签名构建已通过。更新profile后严格校验发现embedded.mobileprovision封签过期，正在clean build重新签名，再校验、安装和启动。最终结果追加下方。

## 下次继续

先读本文件末尾、项目进度最新条目，不能把此前Duo方向反馈当本轮18Pro验收。先完成上机，记录真实fps/缩略图Hz/识别Hz、方向、点按对焦和EV、推荐交互。无需重开方向策略争论。个人签名工程只在工作区；提交用暂存的通用生成工程，不要git add整个pbxproj。GitHub本轮只读重试仍Repository not found，未推送；不要把本地提交说成远端同步。Basic Memory项目固定ok-moment，已记本轮决策，最终验收待补。

### 上机追加

实现提交 `0406503`。clean build后strict codesign通过，iPhone18Pro安装成功（/tmp/okmoment-home-18pro-install.json）。启动被设备Security信任检查拒绝，已请用户到VPN与设备管理信任自己的开发者账号；等待回复。日志/tmp/okmoment-home-18pro-console.log。此次GitHub只读访问仍Repository not found，未推送。

### 最新：已启动，停在首次相机授权

用户已信任并解锁，devicectl诊断启动成功，参数仅 `--viewfinder-diagnostics --orientation-diagnostics`，非demo/native。CUA确认真实18Pro上新UI已打开，但仍显示中文“允许OK Moment访问相机？”弹窗；尚无视频或fps数据。当前控制台会话7864向/tmp/okmoment-home-18pro-console.log收集输出（后续先查进程与日志，不盲目重启）。

用户尚待回答的验收问题：允许相机后竖持前台30秒，切五配方、拖胶囊强度、点按/上下拖曝光、拍两张进本卷；反馈方向、拍完留首页、流畅度和发热。不要把“已打开”当作这些均通过。下一步先让相机授权完成，再读实际日志并记录数字；无需重建重复安装，除非发现新问题。
