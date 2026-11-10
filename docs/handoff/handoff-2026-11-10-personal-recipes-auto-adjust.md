---
title: 环境自动建议与三个个人配方交接
type: handoff
project: OK Moment
updated: 2026-11-10T08:57:00-08:00
---

# 当前结果

分支`codex/environment-adjustments-20261110`。本地`0057c79`实现环境13项建议与整组应用/撤销；`a6fc8e1`加入三套完整个人配方并修复调强度时的系统遮罩。两台手机（18Pro和Duo）都已安装最终修复包并以**无诊断参数**正常启动。用户先确认自动调整“ok了”，再确认三款可见；对面板灰问题最终明确“现在清楚了，打开面板不变灰”，BUG-008已关闭。

没有待执行的重复安装或权限授权。18Pro/Duo签名和系统信任都完成；当前个人Team只在工作区pbx保留，不提交。GitHub只读访问仍`Repository not found`，代码未推送，不能声称远端同步。

## 实现与约束

保留已验收系统角仅写connection、CI/Metal不旋转；不能恢复固定90或Duo特例。13项沿用paji13，分析源环境与当前渲染，只有双方同方向缺陷才给保守delta，防止抵消选定风格。稳定约1秒才提示、未接受不改栈、不等分析即可拍；普通应用只13项，可选配方一起应用另需明确点击，整组一次撤销。beauty不改。本卷同算法显式分析，原图/capturedStack/recipeSnapshot不可变。

三个人配方来自`ColorStyleKit-MyRecipes-iPhone-20261110.zip`，92文件SHA校验；版本前缀`colorstyle_20261110_recipes_trial1_`。颜色表已含相机菜单值，另执行正片明暗、理光清晰度、相机细节，再整体强度。不能替换旧float管线或只取LUT。新CI processor fullROI，任务内纹理复用，不跨帧共享。preview/full系数不同；显示1280最长边、导出完整裁切尺寸，上限14MP透明报错保留原图。Duo当前原片实读4032×3024。当前八条目横滑，原图→我的3款→旧4款；默认和上次偏好未重置。

主预览优先，八缩略图初始6fps、分析192px/1.5Hz；候选比较96px完整风格，健康预算下限时运行。固定场景表和Vision分类已删除，不能误报“人像按光向选NC”。详细决策DEC-019/020/021。

## 验证与剩余边界

68核心、97模拟器测试通过；六空间golden最大1码、0强度/crop/nonzero最大0、半强度/并发最大1。最后UI遮罩修改另做两构建/strict codesign和同图像素比对，可见900×450区域打开/关闭面板差异0；未为纯UI修改重复声称全测试重跑。

18Pro个人配方采样166窗：均28.95fps，6窗<24，末30最低23；未标记每窗所选配方。Duo仅1启动窗，不能声称新3款全程≥24。Mac12MP空间峰值607MiB、JPEG+全部13项1.15GiB，不是手机峰值。长期发热、黑屏BUG-006、每款持续性能、全尺寸手机峰值仍待按新反馈复验。手机屏幕共享关闭，不能为诊断轻易重新开启。

证据：`docs/validation/2026-11-10-personal-recipes.md`、`docs/validation/2026-11-10-duo-auto-adjust.md`；UI图`docs/ui-mock/personal-recipes-20261110/`。日志`/tmp/okmoment-personal-{core,ios,device,18pro-console,duo-console}.log`，最终修复安装启动`/tmp/okmoment-undim-{18pro,duo}-{install,launch}.json`。

Basic Memory项目固定`ok-moment`，已写环境建议typed decision与个人配方/BUG-008验证。只记录必要事实，不自动归档完整聊天。后续按用户新反馈继续，不重新争论已通过方向方案或重置配置。
