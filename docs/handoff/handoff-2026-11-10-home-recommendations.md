---
title: 普通竖屏首页与本地取景推荐
type: handoff
project: OK Moment
updated: 2026-11-10
---

## 当前摘要（以本节和末尾追加为准）

最终追加：用户新增“原图”入口已完成，首页最左原图+原四款，JSON原四款逐项保持一致。原图不走LUT，beauty/手动调色独立，隐藏滤镜强度；输入profile/video附件与ColorStyle同策略真实转sRGB，旧neutral历史路径不变。当前采集仍非RAW视频/JPEG，未增加RAW。最终54核心/70模拟器通过，签名build/strict codesign/install/无诊断参数launch在18Pro成功，日志/tmp/okmoment-original-{core,ios,device,install,launch}.*。截图08–09。用户已确认13项生效、快门中心点击正常且照片已存，BUG-007关闭。原图实景观感、黑屏及长时间全负载性能未新验收。

本轮所有已授权实现和构建安装完成。Basic Memory已记录typed decision与最终验证，项目ok-moment；无须继续安装/扩展RAW。远端仍未同步，个人签名pbx只留工作区。下一步仅按用户新反馈继续，不能恢复五款近似滤镜或旧旋转路径。

用户已完成18Pro开发者模式、登录签名、信任与相机授权，且确认过方向/操作正常，下面“等待权限”是历史。随后按用户确认恢复原四款、居中快门；52核心/68模拟器通过。恢复强度/色温/颗粒/褪色及13项入口版已安装启动，用户确认实时生效，但反馈快门无响应。已用模拟器坐标定位空心描边按钮的中心漏点，正在加contentShape(Circle())并复验，见BUG-007。

追加：contentShape修复后模拟器同坐标中心可存片，模拟器/真机构建和strict codesign通过，已安装启动18Pro。手机快门中心尚待用户确认；不把原52/68说成这个单行UI修改后又完整执行了一次。

黑屏BUG-006仍开放：用户确认停止测试进程和手机屏幕共享后原生相机恢复，两个动作同时做，根因未确定。后续手机屏幕共享一直关闭。555窗口采样平均28.15fps、35窗口低于24；末60窗26.1–30.0，但大多辅助预算降至3fps/暂停识别，不能声称全程性能通过。详见docs/validation/2026-11-10-18pro-four.md。

推荐只用场景固定映射人像NC、鲜明正片、街景负片、明确日常CC；并未按人像光线在四款中比较，提示已改“人像场景”，用户对此提问不构成新功能授权。源包RAW_MIGRATION说明RAW NC高光保护/残差、理光逐图tone等未在手机LUT中；恢复RGB控件不等于移植RAW。不改系统角connection策略、原图、capturedStack或recipeSnapshot；旧Mono等资源保留。

最新代码在工作区，个人Team工程改动不要提交。修复完成需补本地提交、Basic Memory和上机反馈，远端本轮Repository not found尚未推送。已安装调色版日志/tmp/okmoment-controls-console.log，进程714；下一版编译日志/tmp/okmoment-shutter-{sim,device}.log。设备目标始终18Pro，不能混装此前Duo。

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
