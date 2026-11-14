---
title: GitHub多账号与私有仓库认证
type: experience
project: OK Moment
updated: 2026-11-14
---

# GitHub多账号访问

- 私有仓库`Repository not found`不能直接证明仓库不存在。先核对remote，再核对Git实际解析的账号及该账号的REST权限；网页登录、GitHub CLI活动账号与osxkeychain的Git凭据可能分别属于不同账号。
- 本次Git解析OdilerCai，而KhyronLu已授权登录存在CLI钥匙串。修复本仓库的credential helper后，git fetch和push恢复，不需要新OAuth或重建仓库。
- 多账号机器优先使用项目级credential设置，限定GitHub username与正确helper；提交身份是另一项配置，不能只改user.name就认为认证已切换。历史提交作者默认保留。
- 使用官方CLI读系统钥匙串，不在仓库、日志或命令参数写出令牌。若PATH缺CLI，使用稳定的绝对路径，并复核凭据确实可解析。CLI登录默认存钥匙串；不要用明文token文件修补。
- 本机旧Homebrew无法识别macOS27.2时，从GitHub CLI官方release下载arm64包并核对官方checksums即可；不必借本任务升级整个工具链。
- 推送前fetch并比较远端独有提交；只有确认祖先关系时才快进main，保持功能分支。推送后核对远端SHA并全新clone，避免只把本地commit当成远端同步。

## 变更历史

- 2026-11-14：根据BUG-009根因、REST身份/私有权限验证及实际fetch/push建立。新电脑仍须独立登录，项目级.git/config不随clone转移。
