# AGENTS.md

<!-- mode: 半程合成 -->

## Permissions

IMPORTANT: 保持 iOS 原生本地非破坏渲染核心；已获用户授权进入 V1（含 Duo 双屏适配、Pro 长焦与用户自备 Keychain API Key 的可选 Gemini 拍摄助手，无账号/社区/云端成片）。
YOU MUST 会话开始先读 docs/.ai/ 三件套。
YOU MUST 核对 docs/handoff/ 最新交接。
YOU MUST 先复述现状，再推进已授权工作。
YOU MUST 改码前读 README.md 与决策日志。
YOU MUST 每次会话追加项目进度与验证证据。
YOU MUST 改规则前先读本文件，改后留痕。
YOU MUST 改代码前读取已存在的领域经验。
YOU MUST 先检索 Basic Memory 的相关记忆。
YOU MUST 完成后写入关键决策与验证结果。
YOU MUST 区分测试通过与真机实际验收。
YOU MUST 持续完成已授权任务，无须阶段复批。
禁止把凭证、密钥或完整聊天写入仓库。
禁止把编译通过描述为真机帧率验收。
禁止静默更改协作规则或覆盖用户改动。
禁止扩展 README.md 明确排除的功能。

## Toolchain

| 工具 | 精确版本 | 锁定位置 |
| ---- | -------- | -------- |
| iOS 最低版本 | 17.0 | scripts/generate_project.py |
| Swift 语言模式 | 5.0 | scripts/generate_project.py |
| 核心测试 Swift tools | 5.9 | scripts/test_core.sh |

## Commands

| 场景 | 命令原文 | 来源 |
| ---- | -------- | ---- |
| 生成工程 | `python3 scripts/generate_project.py` | scripts/generate_project.py |
| 核心测试 | `bash scripts/test_core.sh` | scripts/test_core.sh |
| 编译模拟器 | `xcodebuild -project OKMoment.xcodeproj -scheme OKMoment -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build` | README.md |

## Conventions

| 观察到的现象 | 要求 Agent 的行为 |
| ------------ | ----------------- |
| 会话进展与工程决策 | 追加 docs/.ai/project-progress.md 与 decision-log.md，保留历史 |
| 有根因和验证的 bug | 追加 docs/.ai/debug-log.md，编号 BUG-NNN |
| 跨会话交接 | 写 docs/handoff/handoff-YYYY-MM-DD-主题.md |
| 同日多份交接 | 按文件名日期比较，再按 frontmatter updated；无法区分时确认 |
| 过程文档改动 | 同步 updated 为当日日期 |
| AGENTS.md 改动 | 在 docs/.ai/agents-changelog.md 记录旧值、处置、新值 |
| 可复用经验 | 放 docs/.ai/experience/对应领域，修改正文时保留变更历史 |
| Basic Memory 检索或写入 | 指定项目 ok-moment，只记录必要事实、决策与验证，不存秘密 |
| Basic Memory 暂不可用 | 先写项目过程文档，记录待补同步，继续独立工作 |
| 跨 chat 记忆 | 主动写入和检索，不声称自动归档全部历史 |
| 修改配方或原图处理 | 保留 capturedStack、recipeSnapshot 与原始文件不可变约束 |
| 新增源码或资源 | 重生成工程，复核签名标识与 scheme 参数 |
| 并行 agent 工作 | 先划分文件归属，合并前检查实际代码与测试结果 |

## References

- 真机运行或修改配方 → 见 README.md
- 会话开始复述现状 → 见 docs/.ai/project-progress.md
- 核对最近交接 → 见 docs/handoff/
- 规则冲突或回溯口径 → 见 docs/.ai/decision-log.md
- 排查已知问题 → 见 docs/.ai/debug-log.md
- 修改协作规则 → 见 docs/.ai/agents-changelog.md
- 查同领域经验 → 见 docs/.ai/experience/

## Self-Maintenance

1. 改变规则的 PR 须同步改本文件，否则视为规则漂移
2. 规则写入错误发生处最近作用域，monorepo 进对应子包
3. 命令更名、重构后，提交前核对本文件并更新过期示例
4. 随发布或固定周期清除失效条目
5. 本文件修改走 PR/Review，与代码同等纪律
