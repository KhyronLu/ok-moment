---
title: Debug Log
type: debug-log
project: OK Moment
updated: 2026-11-08
description: >
  反复调试的 bug 追加记录，优先级与实现事实对齐。只追加，不删除或改写历史。
  AI 在本文件新增或修改任何条目后，必须同步更新 frontmatter 的 updated 字段为当日日期（YYYY-MM-DD）。
---

# Debug Log

## 2026-11-08 对 BUG-001 的真机反馈补充（未关闭）

当日后续实测信息：UI安装完成后用户明确反向类型为竖屏旋转180°。真机Debug读取推荐portrait角度90°，视频/照片连接未镜像；已用Debug CGImage/UIImageView路径对照同一视频帧，等待用户反馈。新增四角非对称CVPixelBuffer回归，macOS 21项和iOS Simulator 23项通过；尚不能确认根因或修复。

用户实测“预览倒、成片正”，原 BUG-001 的 macOS 测试结论不能扩展为真机修复成功。根因待查：CameraController 对视频/照片连接都设 90°；实时 CVPixelBuffer 路径另做 imageForMetalDrawable Y 翻转，照片解码则应用 EXIF。现有红上蓝下两行测试横向对称，无法区分 Y 反射与 180° 旋转，且未覆盖真实 YUV 输入和 iOS drawable present。

本轮只读诊断，无代码修复。下一步用带 UP/LEFT 文字和四色角标的目标，分段对照视频 buffer 经 CGImage、MTK 实显、JPEG 解码；记录安装版本后确定根因。若只在 MTK 显示倒置，修显示边界；若视频 buffer 已倒置，再查视频连接。不要同时盲改照片与视频方向。

> 反复调试的 bug 记录。只追加，不删除历史。
> 格式：`## BUG-NNN: 标题` + 日期/现象/根因/修复/验证限制/教训。NNN 三位递增。
> 字段：`- **日期**：` / `- **现象**：` / `- **根因**：` / `- **修复**：` / `- **验证限制**：` / `- **教训**：`

***

（尚无。遇阻塞级或反复复现的 bug 时按上格式追加。）

## BUG-001: Metal 实时预览与静态成片上下方向不一致

- **日期**：2026-11-07
- **现象**：Core Image 输出直接写入 drawable 纹理时，预览上下颠倒，但 CGImage/JPEG 方向正常。
- **根因**：Core Image 笛卡尔坐标与显示纹理的行方向不同；真实 GPU 红上蓝下测试复现。
- **修复**：ImagePipeline.imageForMetalDrawable 统一非零裁切原点归零、aspect-fill 和 Y 翻转；FilteredCameraPreview 使用同一 helper。
- **验证限制**：真实 macOS Metal GPU 回归与全部 18 项核心测试通过；iOS 相机实际方向仍需真机验证。
- **教训**：静态像素测试不能替代 drawable 纹理方向测试；不同输出目标必须分别验证。
