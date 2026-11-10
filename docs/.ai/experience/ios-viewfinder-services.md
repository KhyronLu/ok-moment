---
title: iOS 取景辅助任务与验收边界
type: experience
project: OK Moment
updated: 2026-11-10
---

# 取景推荐、缩略图与拍摄并发

- Vision 分类名应从 `VNClassifyImageRequest.supportedIdentifiers()` 实读。英文直觉词不等于支持标识：本轮 revision 2 实际有 `cityscape`、`interior_room`，没有 `portrait`、`rain` 等原先猜测词。没有强证据时保持安静，不强制兜底 CCD。标识有效不代表真实场景命中质量已验收。
- 五图共享一帧、先缩小，再各自应用配方。缩略图与识别各自单任务在途、低优先级；generation 检查既在工作开始前，也在主线程发布前。已开始 Vision 请求可以完成，但禁用后不得发布旧结果。
- 主预览 fps 要按 GPU 成功完成的不同采集帧计数。MTKView 30Hz 重画同一帧不能当作30fps实时视频。本轮 FrameStore 只新增内存序号，未恢复角度字段。
- 本地保存与本卷读取交错时，新保存必须使旧加载 generation 失效并按 ID 去重。自动导出与删除要协调：清队列不能取消已出队工作；正在 Photos 事务中的记录禁删，待执行导出在删除开始前移除。
- 快门 UI 应等 `didFinishCaptureFor` 后才接收结果并释放忙状态，避免处理图片回调早于捕获结束导致下一次点击被设备拒绝。
- 模拟器验证布局、参数和图像算法；不能替代手机方向、自动对焦、曝光、场景识别质量、帧率及发热。对 AX 滑杆赋值成功也不能等同于实际触摸回调已触发。

## 变更历史

- 2026-11-10：根据本轮代码复核、Vision标识实读、50核心/66模拟器测试与CUA观察建立；真机性能仍按独立记录。
