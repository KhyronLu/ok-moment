---
title: Project Progress
type: project-progress
project: OK Moment
updated: 2026-12-05
description: >
  项目开发进度实时记录：阶段、分支、代码状态、最近进展。每次会话更新。
  AI 在本文件新增进展或修改当前状态后，必须同步更新 frontmatter 的 updated 字段为当日日期（YYYY-MM-DD）。
---

# Project Progress

> 记录当前任务状态、分支和最近进展。每次会话更新。
> 新进展插在「当前状态」之后、旧「最后更新」之前。

---

## 当前状态

- **2026-12-05 最新内容同步与仓库公开**：用户明确要求推送最新内容并公开仓库。已用 `KhyronLu` 核实管理员权限，fetch 后开发分支与远端均为 `51b5443`，执行 push 返回 up-to-date；随后 GitHub API及未登录的API请求均确认 `private=false`、`visibility=public`。V11 真人效果仍未验收，开发分支保持 `codex/face-model-assets-20261114`，不合入 `main`；默认分支文档补充最新开发分支入口。Gitleaks 8.30.1 官方发行包 SHA256 核验后扫描全部本地分支的51个提交，未发现密钥泄露；未发现凭据、签名文件、IPA或原始日志入仓。补交原有双机克隆记录并更新公开说明，本轮不改App源码、不重跑App测试、不恢复手机调试。最终文档提交SHA以收尾远端复核为准。

- **2026-11-15 V11真机复验与用户暂停**：用户解锁后，真机99项美颜专项、额外1项三图同输入一致性、核心152及路由变更后模拟器4项定向通过。实测Video／Advanced热中位10.614／11.082ms，V11取景统一Advanced并预热，旧版取景不改；三图282点／姿态最大差0。正常包已覆盖并无参数启动。66个实景取景窗均值53.529fps，含切镜／手动调节，未稳定60。用户随后表示新拍照片脸仍异常，晚点调试；按要求停止，未读取此次新片，真人效果未验收，主分支不合。详见V11交接最新追加。

- **2026-11-15 V11 抬低头削脸与取景拖尾**：用户三张V10同参数新片及回复确认动作中变化、停止后继续缓变都有。V11新片用相对宽度自然下颌模式，旧V8–V10保留；全点／姿态原始运动基线与过滤结果分离，提亮和几何独立时钟。核心152、模拟器96相关通过；合成T90由1.310s降至.276s，不代表相机端到端时延。正常签名构建和严格codesign通过，覆盖安装成功，但无参数启动被Locked拒绝；真机模型计时未执行，已停止等待进程。慢推理有效期与退让交互新增2项回归通过，旧正常过期不变、最迟source age1s清除，真人抬低头／侧脸／近脸及60fps尚未验收。见同日V11验证／交接。

- **2026-11-15 V10 下巴、上颈、图边及触摸隔离**：同源分项消融及完整CPU参考核对恢复削脸的挤尖、下巴平面固定造成脸颈折角、lookup越界边条。V10用全网格自然度角校准、下移颈部anchor和两道单调C2 cap；保留V8/V9像素。137核心、81模拟器、34指定iPhone专项通过，正常V10已装并启动。参数文字穿透相机对焦先红后绿，3项UI真实触摸通过；该最终UI修复已进正常V11包。用户V10新片反馈仍有抬低头变化／拖尾，继续V11，未把自动化写成全部真人问题通过。

- **2026-11-15 V9 跳动隔离、前摄布局与原版前端核对**：用户反馈参数栏点击／转头后下巴脖子整体跳动，提供实拍并要求REA核对原版检测。V9新两项形变增加按位移扩展的C2颈部过渡，保留V8历史；取景控件去折射，黑色分类仍玻璃，前摄切镜行紧凑居中。123核心、67模拟器相关、20真机渲染／保存、4真机Template网络及2项UI触摸测试全过，实拍仅本地对照。REA确认原版有状态Template/ROI/Align，当前单次裁片缺该前端；新自训练Template模型完成prepared转换验证，未接live，当前Align配对／连续ROI仍待核。已请求V9真人转头与前摄布局复验，未称抖动或60fps验收通过；详见同日V9交接。

- **2026-11-15 V8 削脸／头包脸与颈部保护**：按用户要求从原始 Paji 1.3.1 IPA 静态绑定恢复来源，接入真实 397 点削脸与 122 点头包脸、原 atlas／拓扑和自训练 Pose advanced v2/w001。美颜新增两项独立滑杆，默认 0，取景、拍摄、回看／导出共用算子；V8 将瘦脸归零行收回下巴，保护颈部，旧照片版本与原图快照不迁移。117 核心、59 项模拟器模型／渲染、2 项 UI 真触摸及 20 项指定 iPhone Pose／Metal／主链测试通过，正常 App 已装回 18 Pro 并无诊断参数启动。实际侧脸、近脸与满负载帧率待反馈，未称验收；详见 `docs/handoff/handoff-2026-11-15-paji-shape-v8.md`。

- **2026-11-14 Align 运行时基础（尚未接入）**：加入两种 w001 FP32 Core ML、最终裁片推理和 282 点坐标回映射；三份发布真实裁片与 PyTorch 全头最大差 Video 5.34e-5、Advanced 8.40e-5。73 项 macOS 核心测试和模拟器无签名构建通过；检测框到最终裁片前端、实时与成片美颜及模拟器/手机运行验收仍未完成。

- **2026-11-14 Touliang 运行时基础（尚未接入）**：加入双边仿射 w001 Core ML 与参考 RGBA8 前处理、纹理 soft-light 合成工具；三份真实输入的模型输出与 PyTorch 最大差 ≤5.97e-7，合成图预处理逐元素一致、合成最大差 1 个 8-bit 值。72 项 macOS 核心测试和无签名模拟器构建通过；代码尚未连接取景或成片，模拟器/真机运行与完整美颜功能均未验收，详见 `docs/handoff/handoff-2026-11-14-face-runtime-foundation.md`。

- **2026-11-14 人脸检测运行时开发（未完成美颜）**：加入 w001 Detect 的 FP32 Core ML 原始头、Swift 预处理/解码/NMS 与独立模型加载器，Xcode 正确编译模型；尚未接到相机帧或成片渲染。Mac 上三张发布验证图的已准备张量经 Core ML 和 Swift 解码，得到 1/1/2 张脸，与发布 PyTorch 检测框最大坐标差约 0.0002 px；一张 377×531 合成图的预处理与 OpenCV 灰度画布最大差 1 个 8 位等级，尚需实图端到端验证。71 项 macOS 核心测试、模拟器无签名构建通过；模拟器模型 XCTest 及真机效果/性能尚未运行。模型和美颜链路仍未完成，详见新交接。

- **2026-11-14 人脸模型接入准备（未完成）**：用户明确磨皮、提亮、瘦脸需取景与成片生效。已打开 Xcode；从 OSS 下载指定两组 detect、两组 align 及 Touliang 双边仿射 w001，十个权重 SHA 均匹配模型卡，20 个资产校验通过。两种检测权重相同；Align 手机近景误差和三轮前端依赖、Touliang 纹理后处理及版本限制见 `docs/handoff/handoff-2026-11-14-face-model-integration.md`。Align 两版及 detect 三个 raw heads 已做单次合成输入 Core ML 转换对拍；完整 detect decode 因 rank-6 不支持而未转。尚无 App 集成、整图对拍、模拟器或真机验收，不能声称已实现美颜或性能达标。

- **当前分支**：codex/face-model-assets-20261114
- **阶段**：环境自动建议、三套完整个人配方已接入并安装18 Pro与Duo；68核心/97模拟器通过。用户确认新配方可见、强度面板去遮罩后不变灰；长时性能与发热仍未完整通过。
- **代码**：原生采集、实时配方、拍摄存储、回看修改和偏好已实现；详见 README.md
- **工具链**：Xcode 工程、Python 3 工程生成器、macOS 共享核心测试脚本
- **2026-11-15 分类固定黑色操作区**：按用户澄清将滤镜、调色、美颜移到快门上方的黑色区；展开后分类仍在原地。倍率与切镜保持在其上方的取景底边，取消完成、滑杆和具体项在取景下沿展开。2 项模拟器交互测试通过，验证分类处于黑色区且切换时固定；最新签名构建已安装启动并收到正常首帧，实际观感和瘦脸抖动仍待用户验收，见同日交接追加。
- **2026-11-15 交互与满强度瘦脸复修**：按用户反馈补上按钮按压、展开收起与分类选中反馈，取消完成及选项可点击完整留白区域；去掉修图、倍率和翻转的玻璃效果，底部改为倍率／切镜在分类上方。实时瘦脸加入运动自适应的轮廓稳定，保持满强度最终幅度和成片算法。11 项共享渲染测试和 2 项模拟器交互测试通过；真实侧脸、近脸和帧率待复验，详见同日交接追加。
- **2026-11-15 相机分级调节界面**：按用户交互稿实现一级「滤镜／调色／美颜」，点击后在取景底部展开具体选项与单滑杆。按追加要求采用 iOS 26+ 原生 Liquid Glass，镜头倍率和前后摄切换固定在快门上方。左右为最近照片与修图。取消恢复进入前参数，完成保存偏好；调节中仍可拍摄。20 项 iOS 模拟器相关测试通过，已签名安装并启动指定 18 Pro。实屏、交互与实际验收范围见 `docs/handoff/handoff-2026-11-15-camera-inline-controls.md`。
- **2026-11-14 前摄成片方向通过实拍**：用户明确前摄成片默认跟随取景。已添加菜单选项并在真机确认默认取景与快门均镜像、原图 4032×3024 和 EXIF 5。用户回看相册确认正确。美颜近脸与后摄透亮观感的验收延后，当前保留实验分支。
- **2026-11-14 前摄自拍镜像与 12MP 复测**：用户确认自拍取景左转方向正确、系统相册文字正向，选定默认启用自拍镜像。菜单提供持久化的「前摄镜像取景」切换。真机前、后摄 60 fps 模式均拍出 4032×3024；前摄检测到脸的 66 个非拍摄窗口均值 59.70 fps。后摄实拍样本的透亮色调成功存档并参与成片重算。用户要求近脸与后摄透亮视觉延后复测。
- **2026-11-14 美颜 V7 透亮与前摄照片方向**：在快门时保存当前画面已应用的 Touliang 色调，回看和导出沿用；未生成时以该照片重算。拍摄连接在快门时明确设为非镜像。V6 真机拍下两张 4032×3024 原图，当次后摄原图同参数重算脸部平均亮度高 16 个 8-bit 等级。V7 84 项 macOS 核心测试、签名和通用模拟器构建通过，最新结果见交接。
- **2026-11-14 美颜 V6 与 60 fps 取景**：用户在 V5 确认侧脸方向暂时正确，报告闪烁、跳动和贴近镜头后的背景条纹。V6 对实时检测点、提亮跨帧过渡并加入边缘保护。后摄采用保留 12MP 拍照能力的 4:3 60 fps 格式，小窗采用独立纹理，同一命令提交。83 项 macOS 核心测试通过，真机详细时序、前摄和成片检查见交接。
- **2026-11-14 美颜 V5 与滤镜小窗**：按真机反馈重定位侧脸，从密集下颌点建网格，按嘴部投影压低远侧变形。侧脸参考样片下庭位移向量均差从 1.59 降到 1.35 px。预热瘦脸依赖并保持取景缓冲尺寸，滤镜小窗合批提交。真机首轮美颜诊断 60 个一秒窗，主取景均值 29.78 fps，小窗均值 9.94 fps，启动窗一次低于 24 fps。此段后摄无脸。81 项 macOS 核心、签名及通用模拟器构建通过，真机成片和侧脸视觉复测仍待确认。
- **2026-11-14 美颜 V4 与 OK Moment 点位**：用现有点位实现下颌网格和分频磨皮，调整美颜面板的点位显示名。用像素蛋糕两张存档原图核对，V4 眼部基本不动，正侧脸下庭平均移动 8.21 和 2.43 px，参考为 6.64 和 2.12 px。3 张模型样片完成取景、回看和 JPEG 导出，单开磨皮时轮廓范围外无达到 2 个 8-bit 等级变化的像素。81 项核心测试、签名构建、模拟器构建和 22 项模型校验通过，取景和成片的真机视觉效果待确认。
- **2026-11-14 侧脸美颜 V3 与前后摄切换**：眼睛倾角校正后，单张侧脸样片的下颌点相对参考偏差 Video 18.0→4.6 px，Advanced 21.2→5.6 px。使用内收轮廓磨皮，实际下颌点驱动瘦脸，回看及导出从同一原图构图分析。用当次原图复现个人配方背景拉伸并修复重新渲染。前摄按钮可切换真机相机输入，取景按自拍镜像显示。80 项既有核心测试和 1 项新增侧脸回归通过，真机采样与尚待验证项见本轮交接。
- **2026-11-14 屏幕共享与真机取景复测**：用户澄清停止 OK Moment 屏幕共享后相机恢复，并确认 App 能看到实景；随后不截图、不镜像的控制台采样出现正常变化的采集帧、有效人脸及 Touliang 纹理。仅关闭模拟器而保留当时的共享状态不能恢复。共享实现与系统根因尚未查明；三种美颜的用户视觉反馈和拍照/相册验收进行中，见 BUG-012。
- **2026-11-14 美颜 V2 实验暂停**：用户确认磨皮变明显，但侧脸时区域可能和桌面融合、瘦脸是 bad case，成片也有异常；未通过验收。V2 保留 V1 照片算法，提亮仅用模型全局色调以避免旧帧空间残影，下颌变形和局部磨皮已调整。macOS 80 项通过；真机 XCTest 两次在连接前中断，V2 尚无真机自动化通过记录。最新优化版约 142 个日志窗口均值 23.14fps、75 窗低于 24 且未检测到脸，仍须优化；用户要求明天继续。
- **2026-11-14 模型美颜实验接入与真机黑屏排查**
  - 新照片版本化接入人脸检测、Video/Advanced Align、Touliang 和磨皮/瘦脸/提亮；保留历史照片重算语义。检测框单次对齐并非模型卡多轮前端，样本误差和质量边界见 DEC-027，不能当成已验收。
  - macOS 共享核心 78 项通过，模拟器及 18 Pro 美颜相关定向各 27 项通过；真实样图临时测试通过但不是实时取景验收。完整真机 109 项中 Paji 3 个测试共 63 条断言失败，在未改动基线复现相同失败；未通过全套测试。
  - 用户报告 App 取景黑屏，原生和最简相机会话、物理主摄均黑，采集帧亮度固定；重启后系统相机恢复但 App 仍黑，脱离 Xcode 调试器和控制台直接启动、Release 构建、接入前旧版及其他第三方相机均黑，根因待查，见 BUG-012。未完成实时人脸、照片效果和帧率验收。
  - 两款受影响 App 权限均已开启；设备相机服务同期出现 VideoToolbox 参数错误。临时 BGRA 输出和零旋转对照仍黑，测试修改撤回，根因未确定。
- **2026-11-14 双机开发：新工作目录克隆并验证**
  - 在本机 `~/Documents/Codex/OK Moment` 直接克隆私有远端 `KhyronLu/ok-moment`。新克隆 `main` 与实际远端 `main` 均为 `9d29152`，`git fsck --full` 通过；此处是独立工作副本，不代表原工作副本已切换分支。
  - 核实 GitHub CLI 的活动账号为 `KhyronLu`、该账号拥有仓库权限。新克隆的提交身份和 GitHub 用户名按 DEC-022 写入仓库本地配置，全局配置未改；本次未推送。
  - Xcode 27.2（27B52）识别 `OKMoment` scheme，README 的 iOS Simulator Debug 无签名构建通过。未运行测试套件或真机，签名按多 Mac 指南单独配置。
  - 本会话的 Basic Memory MCP 仅可访问 `khyronlu-workspace`，无法访问独立 `ok-moment` 项目；本条作为待补同步的记录。
- **2026-11-14 GitHub认证修复与最新版推送**
  - 用户明确要求解决GitHub访问并推送KhyronLu/ok-moment私有仓库，补充“git换成Khyronlu”。已验证Git原先从osxkeychain解析出OdilerCai，而CLI已授权KhyronLu存于系统钥匙串；两者不是同一套活动凭据。
  - 安装官方GitHub CLI2.104.0并按官方checksums核验；沿用既有KhyronLu钥匙串登录，无需重新设备授权。本项目.git/config限定GitHub helper/username为KhyronLu，后续提交使用该账号已验证ID生成的noreply邮箱；原其他项目osxkeychain不改，不重写历史作者。
  - REST身份/仓库权限实读：KhyronLu、private=true、push/admin=true；git fetch成功。远端main与本地HEAD关系0远端独有/22本地独有，可快进而无覆盖他人提交。个人Team仅工作区，未暂存；没有上传密钥或凭据文件。
  - 功能分支已推送成功；远端main从c7ed885快进到ef09f40（含全部22个滞留提交），最新App代码可由默认main获取。收尾文档随后同步两分支，最终SHA由远端复核记录；本轮没有修改App/重跑构建，68/97为既有验证记录。
  - 全新克隆默认main到/tmp独立目录成功，SHA与本地ef09f40一致，git fsck --full通过，7张LUT按manifest的SHA256全部匹配，8个入口齐全且无个人Team。多Mac指南见docs/development/multiple-macs.md；认证经验与新交接已保存，旧not found记录保留为历史。
- **2026-11-14 多台Mac开发流程说明（未迁移）**
  - 用户询问如何在不同MacBook继续同一App；说明采用同一私有Git仓库、每机独立checkout与Xcode环境，换机前commit/push、开工前pull；并行开发用不同分支。当前功能分支为codex/environment-adjustments-20261110，不能只clone过期main当最新代码。
  - 本次只读复核：Xcode27.2(27B52)，工作区仅个人Team配置；Git ls-remote仍返回Repository not found，因此最新本地代码不能说已同步到GitHub或另一台Mac。需先核实仓库与访问权限，再推送该分支。
  - 签名建议每机Xcode登录同开发账号或同Team成员，保持同Bundle ID并使用自动签名；私钥不进Git。源码/配方/仓库交接可同步，手机沙盒照片、聊天与Basic Memory存储并非git clone内容。Basic Memory另行连同一存储或迁移必要笔记。
  - 本轮是操作说明和只读验证，未修改App、未配置新电脑、未重跑构建/测试；68/97及手机验收仍为此前记录。建议尚不构成已完成多机迁移。
- **2026-11-10 VSCO 智能配方推荐评估**
  - 回读 Basic Memory 的原包四款、环境测量与个人三配方记录，核对当前分支代码。取景已能在同一张 96px 小图试算七款真实风格，按显示域缺陷比较。源画面没有明显缺陷时，配方比较会提前退出。
  - 核对 VSCO 工程团队原文与 iOS 复盘。建议用用户选过的实拍样片验证审美排序，先离线盲选，再决定是否放进取景。参见决策日志的待确认评估。
  - 本轮完成资料和代码核对。68 核心／97 模拟器来自既有个人配方日志。本轮未执行新测试、采集新真机数据或验证审美命中率。
- **最后更新**：2026-11-10 三套个人配方上机、强度面板遮罩修复
  - 用户反馈“没看到新的个人配方”后，从评估转为实际接入，并要求普通竖屏iPhone。独立版本前缀colorstyle_20261110_recipes_trial1_，新增完整LUT→明暗→清晰度→细节→整体强度；原图+我的3款+旧4款，原列表仅增加横滑。旧5条配置/旧LUT/旧shader逐字节或逐字段核验不变，未重置默认/偏好。
  - 新CI处理器fullROI、任务内last-use复用纹理，不跨帧共享；preview/full显式系数，显示最长边1280，完整导出不偷缩图，超过14MP明示错误保留原图与参数。Duo实际original读到4032×3024。8缩略图初始6fps；候选改96px完整处理、健康预算≤600ms，保持确认后才切换。
  - 68核心/97模拟器通过；三款×preview/full黄金图max1、0强度max0、半强度max1、crop/nonzero max0、并发max1。Mac12MP个人配方full→JPEG峰值physical footprint约607MiB；JPEG解码+全13项约1.15GiB，1.328s；不是手机峰值。日志/tmp/okmoment-personal-{core,ios,golden,12mp-smoke,12mp-combined-smoke}.log。
  - 同一已核验签名包在18Pro与Duo安装/启动成功，profile包含两台。用户确认三个条目能看到；18Pro沙盒新增我的富士NC记录、capturedStack强度1且当前stack相同。对三款实景美感不作代验结论。166窗18Pro采样均28.95fps、最低14.6、6窗<24；Duo仅1启动窗。均不宣称所有配方/长时/发热通过。
  - 用户反馈打开强度面板画面灰；模拟器复现系统sheet遮罩。仅改CameraScreen的presentationBackgroundInteraction(.enabled(upThrough:.large))及纯黑面板，图像管线/参数不动。900×450可见取景区域对关闭面板：修复前平均分量差105.93/max122，修复后均0。模拟器/签名构建与strict codesign通过，修复包两机安装并无诊断参数启动；用户回复“现在清楚了，打开面板不变灰”，BUG-008关闭。
  - GitHub只读验证仍Repository not found，未推送；个人Team只保留工作区。新实现本地提交、Basic Memory与交接同步见本轮收尾。
- **最后更新**：2026-11-10 环境测量与整组应用/撤销
  - 用户明确保留已验收系统角connection方案，并要求配方建议结合真实滤镜；已删除固定场景映射。192px/1.5Hz测明暗/色度/边缘，源与渲染同方向交集保护滤镜刻意风格；建议稳定后仅提示，普通应用只改13项，可选配方单独确认。beauty不变、快门不等分析、一次撤销；本卷同算法明确触发，原图与两快照不变。
  - 62核心/91模拟器测试全过，日志/tmp/okmoment-autoadjust-full-core.log、/tmp/okmoment-auto-ios.log；新测试覆盖停止/改栈/关页迟到结果、事务保存失败、待导出保护、原键缺失还原。初次roll整record比较失败源于既有ISO8601只存秒，fixture改为回读磁盘基线后保留全部严格断言，未改存储行为。
  - 模拟器真实操作通过取景应用/撤销、快门留页、本卷分析/应用/撤销，实屏docs/ui-mock/auto-adjust-20261110。Duo签名build/strict codesign、安装启动成功；用户对提示/应用撤销/方向/拍摄问题回复“ok了”。未共享手机屏幕。
  - Duo iPhone19,4/iOS27.2(24B91020)采样105窗：主预览平均27.89、最低11.7、8窗<24，末30窗最低24.9；分析均1.41Hz、平均310ms。辅助目标15fps/1.5Hz，未降级。新配方候选健康耗时门槛可能未达，不能声称本轮已观察到候选提示；长时发热/黑屏与所有条件未验收。
  - 收到MyRecipes包：92文件SHA全过，旧4 LUT逐字节相同；三新款含空间处理，不能直接换算为13项或只套LUT。用户指出手机看不到新项后明确推进实际接入；独立版本保留旧4、原图和历史快照，详见docs/colorstyle/my-recipes-20261110.md。
- **最后更新**：2026-11-10 原图入口完成并上机，快门真机通过
  - 用户追加原图入口、询问RAW/sRGB；已说明当前系统已显影视频/JPEG→编码sRGB LUT/参数→成片，沙盒原图不是RAW。JSON前置original_srgb_v1，原四款与bc52650逐项全等；默认与清空偏好仍回理光负片，保存原图选择则可恢复该选择。
  - 新原图路径跳过配方阶段，沿用独立crop/beauty/tweaks；保留ICC及视频颜色附件，统一转sRGB；旧neutral/历史快照解码基线不变。原图面板隐藏无效强度控件，保留手动调色；未加新源码或bundle资源，工程无需重生成。
  - 54核心/70模拟器全过（/tmp/okmoment-original-core.log、/tmp/okmoment-original-ios.log）；原图像素中性、P3→sRGB JPEG/HEIF/review、旧解码兼容和五缩略图回归实际执行。签名build/strict codesign、安装、无诊断参数正常启动成功（/tmp/okmoment-original-device.log、-install.json、-launch.json）。模拟器08–09实屏检查原图/四款及面板，原图实景观感未获用户反馈。
  - 用户对快门版明确确认“中心点击正常，照片已保存”，BUG-007关闭。13项已由用户确认实时生效；未回答黑屏是否再次发生，BUG-006仍开放。旧四款555窗报告不充当新增原图后的性能验证。
  - Basic Memory的ok-moment已写typed decision：codex/decisions/2026-11-10-original-four-recommendation-boundary；最终验证追加进度笔记。源包RAW边界已复制到docs/colorstyle作为依据。
- **最后更新**：2026-11-10 调色真机生效、修复快门中心漏点
  - 用户确认恢复的调色入口“生效”，同时报告快门无响应，未对黑屏是否复发作结论。
  - 模拟器坐标复现：按钮中心无响应，白色环缘可存片；plain按钮的两个Circle.stroke没有填充中心命中区。加contentShape(Circle())，新版同坐标中心立即存片。未改采集、方向、存储与参数。
  - 模拟器/签名真机构建及strict codesign通过，最新修复版已安装启动18Pro（/tmp/okmoment-shutter-*）；手机指尖中心触摸待用户。52/68是本轮此前完整回归，单行修复另用构建+实际坐标验证。
- **最后更新**：2026-11-10 恢复原四款、居中快门、调色入口与验收澄清
  - 用户核对源包后确认只使用富士NC/CC、理光负片/正片。恢复原ID/LUT/默认浮点值，保留旧资源供历史快照重算；快门严格居中。此前五项近似映射停止使用。
  - 用户指出参数减少：恢复快门左侧胶囊内强度、色温/颗粒/褪色和13项调色，直接沿用已有FrameStore setter；瘦脸折叠且仅存值。原图、capturedStack、recipeSnapshot和本卷查看/导出/删除范围不变。
  - 推荐按固定类别映射四款；明确人像优先NC，不按光向/色温在人像滤镜间比较；文案从“人像光线”改为“人像场景”。亮度/饱和度只用于部分类别门槛，接受前不会切换。
  - 对RGB/RAW解释追加纠正：通用RGB参数可以恢复；源包RAW_MIGRATION明确NC残差/高光保护、理光逐图tone和动态菜单不在手机LUT内，不能把两种缺失都称为UI问题。未新增RAW。
  - 52核心/68模拟器测试通过（/tmp/okmoment-four-core.log、/tmp/okmoment-four-ios.log）；最新控件布局和标签追加后模拟器/签名真机构建、strict codesign成功，已安装启动到18Pro（/tmp/okmoment-controls-{sim,device,install,console}.*）。模拟器实屏05–07已检查，不把AX控件出现当作真机拖动验证。
  - 18Pro/iOS27.2(24B119)此前用户确认“方向和操作都正常”，随后只取景黑且系统相机同黑。停止App测试及手机屏幕共享后用户确认系统相机恢复；两动作同时发生，根因未确定。新增会话启动/停止/中断/错误同步、保留可重试状态，无错误重启循环，不改方向。
  - 不共享手机屏幕下555窗口约9分23秒采样：平均28.15fps，35窗口低于24；末60窗26.1–30.0fps，但辅助预算主要降为3fps/暂停识别，不能声称全负载性能通过。详见docs/validation/2026-11-10-18pro-four.md。发热和黑屏复验待用户，BUG-006保留开放。
  - GitHub本轮访问仍Repository not found，未推送；本机个人签名工程保留且不纳入提交。Basic Memory使用ok-moment同步必要事实，不存聊天/凭证。
- **最后更新**：2026-11-08 取景实时强度确认、折叠内屏方向问题重新打开
  - 用户确认持续拖动强度时“能连续变化，效果正常”；这是取景实时交互的实际反馈，不扩展为fps/发热或所有回看功能通过。
  - 随后明确手机展开使用内屏时，竖持仍倒，四方向仅一个横屏正常。原方向验收不覆盖展开场景；已确认代码仍固定90°且没有实际显示层方向观察。
  - 已补：视频connection固定0°且不镜像；MTKView进入window后绑定RotationCoordinator并观察preview/capture各自角度，layout/重挂载时刷新。FrameStore等待有效preview角；CI先旋转再裁切/滤镜，保留已有Metal行序。快门冻结两个角，photo EXIF用capture角，角差为90°/270°时capture stack的cropAspect取倒数；原模型/目录/已拍记录不改。
  - macOS核心31项、iOS Simulator35项全过，包含非方图四色角4方向Metal/CG对照和比例转换；最终签名构建与严格签名校验成功，已安装到同一手机。日志 `/tmp/okmoment-fold-rotation-core.log`、`/tmp/okmoment-fold-rotation-ios.log`、`/tmp/okmoment-fold-rotation-device.log`、`/tmp/okmoment-fold-rotation-install.json`。
  - 自动诊断启动被系统拒绝（设备Locked），见 `/tmp/okmoment-fold-rotation-console.log`。已请用户解锁打开并测试内屏4方向；本轮尚未观察到新版本真实预览或角度日志，不能称已实机修好。没有绕过锁屏。
- **最后更新**：2026-11-08 ColorStyle 四款与实时调节接入、安装成功
  - 用户提供 ColorStyleKit ZIP 并要求实时流也可调强度。经全部来源 SHA 校验，新增版本化 65³ 富士 NC / CC、理光负片 / 正片，原三款、原图与参数快照不变。默认强度 1，额外数值和 beauty 默认 0。
  - 新风格使用独立 Metal compute 四面体核，经 CIImageProcessorKernel 接入；只读 Float32 LUT buffer 缓存，CI 管理各帧纹理与 command buffer，输入输出 RGBAf。保留新输入 profile/相机附件做真实 sRGB 转换；旧配方和已验证的显示方向边界保持原路径。
  - 取景新增四项参数选择+一条实时滑杆，setter 当场同步 FrameStore，快门记录当前 stack。回看移除取消式 65ms debounce，改单任务持续渲染最新值，删除/flush 继续排空在途任务。
  - 最终 macOS 29项、iOS Simulator 33项全部通过；四款 96×64 黄金 PNG 误差均0；生产 Metal核10276个独立Float黄金点最大误差约6.86e-7。包含编码域半强度、P3、缺失/损坏LUT、非零裁剪、持续拖动、删除/flush回归。Float核验算与CI完整8bit图像验算分开，不声称iOS浮点图像导入逐值相同。
  - 真机签名构建、严格 codesign 校验、安装及空参数启动成功。日志 `/tmp/okmoment-colorstyle-final-core.log`、`/tmp/okmoment-colorstyle-ios-tests.log`、`/tmp/okmoment-colorstyle-final-device.log`、`/tmp/okmoment-colorstyle-install.json`、`/tmp/okmoment-colorstyle-launch.json`。
  - 新增源码/资源后已重新生成工程，提交通用工程引用；本机 Xcode 个人 Team、Bundle ID、原 scheme 参数通过备份合并保留，不提交个人签名。来源 LUT 约17.6MB，加入测试夹具与说明。
  - Mac 锁屏阻止 CUA 检查新版布局；未绕过锁屏。已向用户询问手机上持续拖动的实际反馈；不把自动测试或启动成功当作真机 fps/发热/新滤镜审美验收。
- **最后更新**：2026-11-08 Metal 显示边界修复已上机，方向实测通过
  - 用户确认 CG 对照版方向正常，同一视频帧已将问题缩小到 Metal 显示路径。保持后摄采集 90°、照片 EXIF/导出和存储不变。
  - `ImagePipeline.imageFittedForPreview` 只做归零、居中和 aspect-fill；新增 `renderPreview`，显式 `CIRenderDestination.isFlipped = true`。移除原有图像 Y 翻转，生产和两项纹理回归共用同一 render 方法；编码失败释放在途槽位。
  - macOS 核心 21 项、iOS Simulator 23 项全部通过；签名真机构建、严格签名检查、安装与启动成功。证据 `/tmp/okmoment-explicit-preview-core.log`、`/tmp/okmoment-explicit-preview-ios-tests.log`、`/tmp/okmoment-explicit-preview-device.log`、`/tmp/okmoment-explicit-preview-launch.json`。
  - 启动 arguments 已核实为空，手机恢复正常 Metal 管线，不再运行 CG 对照分支。用户随后回复“取景、回看和成片方向都正常”，确认恢复 Metal 后的方向链路通过。此证据来自用户真机反馈；fps、发热及剩余清单仍未验收。
- **最后更新**：2026-11-08 新 UI 与删除已接入并无线安装
  - 用户在看过示意后要求先接入 App，已实现全屏取景、胶囊配方、大快门、最近照片/偏好入口、四滑杆回看、折叠美颜，以及有取消选项的删除确认。轻点缩略图回看最近，长按进入全部照片。
  - 删除仅移除指定 App 内 UUID 原图及参数目录；等待旧编辑任务链结束，终止已删编辑器并刷新列表/缩略图，不碰系统相册、其他记录或偏好。模型和目录格式不变。
  - macOS 核心 20 项通过（`/tmp/okmoment-ui-integration-core.log`）；iOS 27.2 Simulator XCTest 22 项通过（`/tmp/okmoment-ui-ios-tests.log`），含 rapid edit → delete / flush 回归；最终模拟器与签名真机构建成功。
  - Simulator 手动检查了取景页、偏好展开/返回、演示拍摄、拒绝相册后回看保留、删除提示及取消。未删除手机上的用户照片。
  - `devicectl` 确认手机经 localNetwork 配对连接；最终版已安装并成功启动，证据 `/tmp/okmoment-ui-install.json`、`/tmp/okmoment-ui-launch.json`。临时日志可能被清理。
  - 用户仍反馈真实预览反向，并明确“竖着拿，取景是 180 度旋转”。本次 UI 提交未改 Camera/Pipeline，方向问题继续独立修复，未声称真机方向或 fps 达标。
  - UI 提交 `096dfcd` 后加临时 Debug 方向诊断：真机推荐竖屏角度为 90°，视频/照片连接未镜像。手机当前运行 `--compare-cg-preview`，把同一视频帧经 CGImage 显示以定位采集与 Metal 边界；等待用户反馈是否转正。这不是正式方向修复。
  - 新增真实 BGRA CVPixelBuffer 四角非对称回归（红/绿/蓝/黄），覆盖 Metal 纹理读回与 CGImage 对照。最新 macOS 21 项、iOS Simulator 23 项全部通过，日志 `/tmp/okmoment-four-corner-core.log`、`/tmp/okmoment-direction-ios-tests.log`。仍不替代真实相机及 drawable 显示验收。
- **最后更新**：2026-11-08 交付静态取景/回看/偏好示意与删除确认
  - 用户反馈已可真机拍摄，但取景倒置、成片正确，且回看缺少删除按钮。按后续明确的“先出示意、方向 bug 另任务”要求，本轮交付静态设计，不改业务代码。
  - `docs/ui-mock/` 包含独立 SwiftUI 渲染脚本、四张 1170×2532 PNG、总览、离线 HTML 图册和逐页说明；插画为固定占位，不访问相机或记录。README 已加索引和带文字/四色角标的真机方向清单。
  - 删除入口位于回看左上角，确认文案说明删除 App 内原图及参数、保留系统相册副本；仅设计，尚未实现存储删除操作。数据模型和存储目录未变。
  - 独立示意脚本编译、渲染成功并逐图检查；`bash scripts/test_core.sh` 18 项通过，日志 `/tmp/okmoment-ui-mock-core-tests.log`。本轮未重新构建/安装 App，未做两张真机方向对比或 fps 验收。
  - pipeline 子 agent 只读排查：视频/照片连接 90°、实时 Y 翻转与 EXIF 解码为待分段验证边界；无证据确认根因，不盲改旋转角度。详见本日 handoff。
  - 既有个人签名 `project.pbxproj` 修改保留，不纳入静态示意提交。
  - 本地静态稿提交 `94daf0f`；推送返回 Repository not found，GitHub 尚未同步。旧临时 gh 已丢失，恢复下载受 403/404 阻碍；未变更凭证。详见本日 handoff。
- **最后更新**：2026-11-07 真机签名、安装与启动成功
  - 使用 Xcode 27.2（27B52）和已有 Personal Team，完成 iOS 27.2 真机 Debug 签名构建；日志 `/tmp/okmoment-phone-build.log` 显示 BUILD SUCCEEDED。
  - 用户已开启开发者模式，并在手机信任自己的开发者签名；`devicectl` 安装及启动 `com.khyronlu.okmoment` 均返回 success，启动结果见 `/tmp/okmoment-phone-launch.json`。
  - Documents 工作区构建产物附有 FinderInfo 等扩展属性。用 `ditto --norsrc --noextattr` 制作 `/tmp/okmoment-device-install/OKMoment.app` 后，严格 codesign 验证通过，再安装该副本；不将此现象直接归因为此前的未信任启动拒绝。
  - Xcode 已选择连接的手机作为运行目标。用户的本地 Team 配置保留在 project.pbxproj，尚未提交。
  - Device Hub 当前显示设备模型，未获得可判断相机权限弹窗或取景页的画面。以上只证明签名、安装与启动请求成功；相机权限恢复、真实预览、拍摄、帧率、方向、回改和重启持久化仍待逐项实测。
- **最后更新**：2026-11-07 完成最终集成与验证
  - 六步功能全部实现；偏好以独立 recipe / beauty JSON 持久化，回改保护原图和拍摄快照。详见 README.md。
  - 共享核心测试 18 项全部通过，包含真实 Metal GPU 方向、像素还原、配方校验与持久化验证。对应脚本 `bash scripts/test_core.sh`。
  - 最终 generic iOS Release 无签名构建成功（`/tmp/okmoment-final-device.log`）；generic iOS Simulator Debug `build-for-testing` 成功（`/tmp/okmoment-final-tests.log`）。临时日志仅供本机核查，可能被系统清理。
  - 已修复 Metal drawable 上下方向；回看/设置/后台暂停 MTKView，过期渲染任务会取消；快门繁忙期间禁用其他 sheet 入口。
  - `xcrun devicectl list devices` 返回无设备，Simulator runtime 为空。未执行 iOS UI 与真机权限/帧率验收，不把构建结果当作设备验收。
  - `origin` 已核实为用户指定的 `KhyronLu/ok-moment` 私有仓库；提交与远端内容以 Git 历史为准。
- **最后更新**：2026-11-07 完成 V0 基础实现，保留真机验收边界
  - 主 agent 已验证核心测试全通过、iOS Simulator Debug 和 generic iPhone Release 无签名构建通过；正在构建 simulator XCTest 测试产物，尚未运行 iOS 测试。当前环境缺少可运行的 iOS 模拟器 Runtime。
- **下一步**：方向本次已确认；其余README性能、发热、持久化与后台恢复清单按实际证据继续，不重复已通过的方向诊断。
- **本阶段禁止**：Agent UI、云端、账号、社区、重度美颜、Android、RAW、Live Photo

### ColorStyle 提交与同步状态（2026-11-08）

实现提交 `2c60e32` 已保存在本地。安装/启动 JSON 均为 success，launch arguments为空。再次推送 `origin HEAD` 返回 `Repository not found`，GitHub尚未同步；不更改凭证，不将本地提交描述为已推送。工作区仅保留个人签名工程差异。Basic Memory项目 `ok-moment` 已记录接入决策与验证。

## 2026-11-08 追加：后摄倍率上机，方向未关闭

用户反馈上一方向版只有竖屏正确，不能把31/35自动化通过写成四方向修好。随后明确追加1×、2×、广角入口，覆盖原V0不做多镜切换的这一项限制。

CameraController选择后置虚拟双广角/三摄，按系统显示乘数与硬件界限建立选项；缺少虚拟设备或不可解析倍率时回退wide。倍率写入与快门互斥在sessionQueue；拍摄互斥保持到didFinishCapture。CameraScreen加入胶囊按钮与失败提示，捕获期间禁用。FilteredCameraPreview仅增加Debug renderAngle/rawextent/有效界面方向/layer变换日志，旋转算法保持5b9e3db；LiveAdjustmentTests增加倍率映射和非法/越界回归。没有新增源码、资源或改变模型/原始记录。

验证：核心31项、iOS Simulator37项全通过，签名build、严格codesign、install通过；日志前缀 `/tmp/okmoment-zoom-`。真机日志确认DualWide、display multiplier=0.5，默认1×raw2，0.5×raw1/2×raw4选项；收到0.5×→1×实际切换。仅证明配置与采集倍率赋值，尚不代表三档成片构图/稳定性/性能通过。

手机初次Locked，随后诊断启动成功。初始内屏bounds466×678、原始帧1864×1398、interface=portrait、preview/capture/render均90°、MTK自身transform恒等；未取得四方向完整日志/反馈。当前以 `--orientation-diagnostics` 运行，仍为真实Metal预览，不是CG对照。GitHub此前Repository not found未解除，个人签名pbxproj保留，不纳入提交。

## 2026-11-08 追加：方向兼容候选与35/50mm已上机

用户已转完四方向。旧日志确认preview90→0后不恢复，capture180/270/0继续更新、renderer准确传0。TN3192/论坛850056与当前portrait+UIRequiresFullScreen离散窗口模式相符；不是Metal翻转根因确认。现在iOS27+该模式按实际windowScene方向向系统查询静态sensor角；旧iOS和照片gravity不改。新日志 `/tmp/okmoment-window-angle-console.log` 读到preview90/horizonPreview0/capture0，真实界面变化时preview也更新。41项模拟器测试通过，签名build/校验/install/启动成功（日志同前缀），已询问用户再次四方向确认，未获验收。

用户追加1×→35mm→50mm→1×循环及0.5去“广角”字样已实现/上机；物理主摄nominal26mm，raw2/2.6923/3.8462，2×仍raw4；旧系统缺nominal不伪造焦距。13项ZIP已安全检查SHA并开始完整Metal移植，尚未接入该安装包。pipeline负责参数/GPU，storage负责golden测试，basic_memory负责回看/共享控件，我负责取景/工程/验证，避免文件冲突。

## 2026-11-08 最新追加：Portrait阶段1已安装，等待用户方向确认

用户明确停止四方向、iOS版本和Duo内外屏特例。默认只运行NativeCameraPreview，session启动与window挂载完成后才创建coordinator；直接设置previewLayer.connection原始preview角，不镜像。Stage1不添加VideoDataOutput，滤镜/快门暂禁用，旧照片回看保留。Info仅Portrait且删除UIRequiresFullScreen；未启用横屏布局。旧动态CI路径仍在未启用分支，用户确认阶段1后才做阶段2彻底删除并固定connection90。

13项Metal移植、共享UI/模型与原生zoom ramp已完成。核心38项、iOS模拟器52项通过（/tmp/okmoment-paji13-final-core.log、/tmp/okmoment-portrait-native-ios.log）；最新Stage1隔离/标题变更另经签名构建、严格codesign、安装成功（/tmp/okmoment-portrait-stage1-device.log、install.json）。自动启动被Locked拒绝（同前缀console.log），已请用户解锁手动打开确认竖持文字正常。没有把安装或自动测试描述为真机验收。

13项跨GPU精度限制与三方审计见docs/color13/README.md。焦距循环已获用户确认，ramp手感、13项实时性能、大图导出尚待手机验证。个人签名工程保留本地，通用工程精确暂存；GitHub之前Repository not found，未宣称远端同步。

## 2026-11-08 最新追加：阶段2滤镜已恢复并启动

用户反馈“恢复滤镜，方向应该是正常了”，据此继续阶段2。默认Metal、实时强度/13项调色和快门已恢复，video/photo connection固定90°不镜像。删除CameraController动态coordinator/KVO、MTK layer回调、FrameStore角度、CI预览旋转、captureAngles及角差裁切；原图/快照/目录、zoom ramp和界面布局不变。系统原生对照仅Debug显式--native-preview可启用。

验证：37核心/51模拟器全过，新JPEG EXIF一次解码、导出/再导出/回看方向回归通过，竖向四色buffer Metal/CG仍通过。签名构建、严格codesign、安装及诊断启动成功，日志前缀/tmp/okmoment-portrait-stage2-（core.log、ios.log、device.log、install.json、console.log）。实机native=false，video/photo angle90 mirrorfalse，视频1398×1864；已请用户检查当前屏竖持文字、切滤镜/拖强度、两张照片回看及相册。未收到阶段2画面验收，未测fps/发热，BUG-005保持开放。个人签名pbxproj不提交，GitHub访问此前失败未恢复。

### 阶段2后续反馈：滤镜版方向仍错，转CG对照（2026-11-08）

本地阶段2提交9ae1511。用户随即反馈“方向又不正常了，刚才是正常的”，因此阶段2真机验收失败，37/51测试不能证明实显正确。未改90°或isFlipped，使用同一安装包的--compare-cg-preview绕过Metal，仅对同一视频buffer和滤镜结果经CG显示；已启动并询问当前屏竖持方向。日志/tmp/okmoment-portrait-stage2-cg-console.log，两路仍90/不镜像，原生对照未开启。等待反馈后只查重复旋转和输出行序，不新增coordinator或版本特例。

### 后续：CG也倒，恢复系统对照读竖持角度（2026-11-08）

用户反馈同帧CG也倒、竖持不正常，仅横持正常，故不能只归因Metal。代码无残留CI预览旋转，未猜角度或改flip。已用--orientation-diagnostics --native-preview启动同一build，暂恢复系统预览（滤镜/快门诊断性停用）；最新日志只记录横向尺寸951×669时90°，随后会话暂停。正在等待用户当前屏竖持、前台系统预览的反馈和对应日志。此时尚未证明固定90错误或获得新根因。

### 原生竖持确认与方案约束待调整（2026-11-08）

用户已确认当前原生预览竖持正常。新日志在669×951布局使用0/180，在951×669使用90/270，说明不能把固定90作为所有当前屏竖持状态的正确值。已提出只在connection使用系统实际角度、CI/Metal不旋转、无Duo/iOS特例的方案。此方案与用户先前固定90/禁coordinator冲突，已明确说明并请求调整约束，待回复；尚未改实现或恢复滤镜。手机继续--native-preview。

## 2026-11-08 最新：用户授权系统角connection版，已安装

用户明确选择“按系统角度修复滤镜”，废止固定90/禁coordinator要求，仍只Portrait、后置、当前取景屏、CI/Metal零旋转。代码在session运行且MTK layer完整挂到window后获取系统preview角，仅写入采集connection；照片快门冻结同一已应用video角。FrameStore无角度、无CI.oriented、无设备/iOS特例，滤镜/13项/变焦和存储不改。

补充独立只读审查后增加：videoQueue清旧缓存并等当前revision首帧才ready；main检查revision/isRunning拒绝迟到ready；previewSourceID隔离旧view的解绑nil。后台重启清角请求并重新应用，未发现同步队列死锁或卡住路径。硬件在途帧实际方向仍不能用队列检查代替实测。

验证：37核心、51 iOS Simulator全过，EXIF一次解码回归扩展1/3/6/8（导出/再导出/回看）。最终签名build、strict codesign、install成功；自动launch再次被Locked拒绝。日志/tmp/okmoment-system-connection-{core.log,ios.log,device.log,install.json,console.log}。已请用户解锁打开，竖持切滤镜/拖强度并拍两张核对回看/相册；尚未收到这一版实际方向反馈，无fps/发热验收。个人签名pbxproj仍仅本地，远端此前访问失败未恢复。

## 2026-11-08 最新验收：滤镜版方向通过

用户对已安装提交70a8b7e明确回复“预览、回看、相册都正常”。本次系统角只写connection的滤镜方向修复获得真实用户确认，BUG-005按当前取景屏竖持范围关闭。保留系统角→connection、CI/Metal不旋转的实现，不再改角度策略。37核心/51模拟器为独立回归证据；fps、发热、全部内外屏组合与后台恢复没有额外验收证据。本轮仅更新文档和记忆，不改代码、不重新安装、不重复跑测试。

## 2026-11-10：普通竖屏首页与本地取景推荐

用户再次确认保留系统角→connection、CI/Metal不旋转，覆盖附件固定90旧段落；瘦脸仅存数值且标待开放。验收设备改为iPhone18Pro，参考JPG缺失时按文字布局。

已实现安全区顶栏、中央滤镜预览、Portra/CCD/GR/Chrome/Mono五格同景小图、独立快门/状态/灵感行、拍照/修图双底栏。缩略图128px目标15fps；独立256px Vision初始1.5Hz，规则优先级、稳定/dismiss、持久化开关与辅助负载降级。保留焦距循环并增加触点对焦/EV。快门先保存原图及栈后留首页，后台串行导出；临时本卷只读大图、JPEG/HEIF、确认删除，保留旧LUT与不可变拍摄快照。

并行归属：pipeline负责推荐/辅助队列与规则测试；storage负责本卷/Photos/格式/编码回归；basic_memory负责对焦几何/Camera接口与只读复核；主agent负责首页、CaptureModel、帧计数、资源、工程和验证。整合时修正新记录被旧加载覆盖/重复插入、在途自动导出与删除互斥、旧定时器清除新对焦手势，以及整个AVFoundation捕获完成后才释放快门UI。未改方向算法。

验证：50项macOS核心通过（`bash scripts/test_core.sh --build-system native`，/tmp/okmoment-home-core.log）；最终66项iPhone18Pro模拟器XCTest通过（/tmp/okmoment-home-ios-final.log）；模拟器和签名generic iOS构建、strict codesign通过（/tmp/okmoment-home-{sim,device}-build.log）。两格式EXIF1/3/6/8一次解码/重复导出、推荐稳定与关闭、触点/EV、beauty跨配方与重载、历史存储均有回归。不是相机采集或性能验收。

CUA检查模拟器五格、Mono灰阶、拍完不跳转、本卷新旧记录、大图及拒相册后本地保留/设置恢复。截图见docs/ui-mock/home-20261110。AX slider赋值未触发实际拖动，不计触摸验收；未伪造推荐展示或fps。

用户连接iPhone18Pro，实读iOS27.2(24B119)、wired。初次安装因开发者模式关闭被系统拒绝；用户开启后已读到Enabled，正在按该设备签名/安装。尚未声明新版真机验收或帧率通过。个人Team保留工作区，暂存生成器通用工程。Basic Memory已写本轮决策，最终安装/验证状态待补；GitHub此前Repository not found未解除。

### 本轮安装结果

实现已提交 `0406503`。用户完成Xcode账号登录，为新18Pro生成profile；clean build后strict codesign通过，安装成功。用户确认信任开发者，首次启动因Locked拒绝；解锁后诊断启动成功（/tmp/okmoment-home-18pro-launch.json与console.log），使用真实滤镜而非demo/native模式。CUA两次实读手机仍停在中文相机权限弹窗；已请用户允许并竖持切配方/拖强度/对焦EV/拍两张后反馈，尚未收到。没有视频帧或fps日志，不能声称本轮方向、成片、对焦、推荐质量或性能通过。

本机日志前缀/tmp/okmoment-home-18pro-；设备iPhone18Pro、iOS27.2(24B119)。GitHub本轮只读重试仍Repository not found，代码仅本地提交；工作区保留个人签名。只读独立复核三处并发修复及最终capture回调后未发现剩余问题，不等于真机验收。
