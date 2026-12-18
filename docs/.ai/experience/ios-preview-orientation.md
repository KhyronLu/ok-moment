---
title: iOS 实时预览方向的分段验证
updated: 2026-12-12
---

方向必须分别验证捕获输入、图像处理、纹理写入和屏幕展示。macOS Metal 纹理读回正确不等于 iPhone CAMetalDrawable 显示正确；本项目在旧测试通过后仍收到真机取景倒置反馈。

排查先区分90°/180°旋转、上下反射和左右镜像。用不同颜色四角和 UP/LEFT 文字作为目标；同一视频帧经 CGImage 与 Metal 对照，可缩小错误边界。2026-11-08 用户确认本项目 CG 对照方向正常，因而保留采集90°和已正确的静态导出路径，仅修改 Metal 输出。

当前约定：图像拟合只做原点归零、居中与 aspect-fill；输出行序由 `ImagePipeline.renderPreview` 的 `CIRenderDestination.isFlipped` 明确控制。不要同时叠加 CIImage Y 翻转。前摄未来的左右镜像是独立显示策略，与行序转换无关。

所有 GPU 渲染路径都必须平衡在途 semaphore：编码失败立即释放；成功只在 command buffer completion 释放，保留像素缓冲区到 GPU 完成，不在 draw 等待 GPU。

测试使用真实 BGRA CVPixelBuffer 四角和非零原点 CIImage，并与 CGImage 输出比较。最终修复仍需不带诊断参数的真机预览、两张照片、回看重算与导出对照；测试通过不得替代该步骤。

## 变更历史

- 2026-11-08：首次记录；显式输出行序修复已构建测试并安装，最终真实 Metal 显示尚待用户反馈。

- 2026-11-08：恢复无诊断参数的 Metal 管线后，用户确认取景、回看和成片方向均正常；不扩展为帧率或全部真机清单通过。

## 折叠内屏与方向更新（2026-11-08）

用户在原方向通过后报告展开内屏竖屏倒置，故单次竖屏通过不能外推到另一屏幕状态。固定90°不是通用相机安装方向。RotationCoordinator必须绑定已进入window的真实MTK layer，不能用nil layer的preview角0当有效数据；设备/layer重建时invalidate旧KVO并读取初值，重新挂载未就绪时暂停/禁拍。

本次改为video connection=0，原始帧先按preview角转四方向、归零，再crop/style；输出isFlipped保持不变。capture角和preview角可能不同，快门冻结两者，照片EXIF使用capture角，角差90/270时照片cropAspect取倒数。31/35自动测试通过，已安装但因锁屏未启动，真实内/外屏仍待验收。

参考：[Apple RotationCoordinator](https://developer.apple.com/documentation/avfoundation/avcapturedevice/rotationcoordinator)、[自定义预览避免动态重配video connection](https://developer.apple.com/documentation/avfoundation/avcapturedevice/rotationcoordinator/videorotationangleforhorizonlevelpreview)。

- 2026-11-08：新增折叠内屏反馈与动态角度/冻结构图经验；不覆盖此前历史验收记录。

- 2026-11-08 后续反馈：动态角度补修后用户仍说“只有竖屏是对的”，故BUG-005未关闭。初始preview/capture/render均90°只证明初值传递，不能证明其他物理方向正确。固定portrait界面下preview角不必随capture重力角一起变化；继续记录有效interfaceOrientation和实际渲染角，不凭合成测试反号。

## 最新适用边界：Portrait两阶段（2026-11-08）

上文动态四方向及静态窗口角未获用户验收，仅作历史。用户现锁定Portrait、后摄与当前屏幕，禁止iOS27/fullscreen/effectiveGeometry及内外屏补偿。系统PreviewLayer要等待session运行及真实window挂载后绑定coordinator；先实测，再把视频/照片角集中到connection90并删去CI方向链。isFlipped只管行序，EXIF只解码一次。当前生命周期修改待用户确认，不称为已证实根因。

- 2026-11-08：停止四方向和折叠适配；阶段1已安装但锁屏阻止启动，待竖持确认。

- 2026-11-08：用户阶段1后要求恢复滤镜，阶段2方向集中到video/photo connection90且不镜像，删除动态角与CI旋转。EXIF一次解码回归、竖向四色buffer Metal/CG测试通过；实机读到1398×1864直立buffer。这里只证明连接和合成链路，滤镜版实际画面仍待用户确认。

## 单一connection方向与系统角来源（2026-11-08）

固定90是前提假设，不是所有显示/传感器状态的事实。用户实测原生正常、同buffer CG/Metal均错时，不能继续只归因isFlipped。对照日志显示正常原生竖向布局实际0/180，用户已授权改为系统角。保留单一旋转边界：系统实际layer计算preview角→采集connection；FrameStore不含角度、CI不旋转。照片在快门取同一已应用video角，只EXIF一次解码。会话重启必须重新应用角度，渲染层不能因数值没变化而吞掉恢复回调。

- 2026-11-08：按用户新授权取消固定90约束，保留Portrait和无CI旋转；系统角连接版37核心/51模拟器通过，实显验收待反馈。上述旧禁coordinator经验仅为历史。

- 2026-11-08 验收补充：用户对70a8b7e确认“预览、回看、相册都正常”。保留系统角→connection唯一旋转边界；本次当前屏竖持通过，不外推所有屏幕状态或性能。

## 2026-12-12 追加 · Duo 方向范围

DEC-027 仅在 Duo 放开横向布局。物理方向和界面布局分开，预览和静态照仍遵循系统角与 connection。共享中间纹理不翻转，最终 drawable 统一翻转一次，外屏镜像留在视图。实况 MOV 在解码时应用轨道显示变换一次。四角读回与模拟器布局通过后，还要独立验收真实传感器和相册方向。

- 变更记录 2026-12-12 新增 Duo 横向界面及实况轨道边界，保留既有竖持实测历史。
