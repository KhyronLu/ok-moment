---
title: GitHub访问恢复与多Mac克隆交接
type: handoff
project: OK Moment
updated: 2026-11-14
---

# 当前状态

GitHub访问已恢复，目标仍是私有仓库`KhyronLu/ok-moment`。用户明确要求切Git为KhyronLu并上传最新代码。功能分支`codex/environment-adjustments-20261110`已成功推送，默认main从c7ed885安全快进到ef09f40，包含此前滞留的全部22个提交。收尾文档在本次结束前同步两分支，不使用force push。

旧交接中的“远端Repository not found，未推送”已成为历史。App功能、方向、手机验收与待测范围仍见`handoff-2026-11-10-personal-recipes-auto-adjust.md`；本轮没有修改App源码或执行新的构建/真机测试，不能把远端同步说成性能验收。

## 认证根因与修复

Git从osxkeychain拿到的是OdilerCai；KhyronLu已授权的CLI登录另存在系统钥匙串。官方CLI2.104.0安装到本机`~/.local/bin/gh`，按官方release checksums核验，沿用已有登录，没有重新请求设备码。

本项目`.git/config`将GitHub credential username/helper限定为KhyronLu及该CLI绝对路径，未来提交使用KhyronLu的已核实账号ID对应noreply邮箱。其他项目原有Git helper不修改，历史提交作者不重写，令牌从未写入仓库。`.git/config`不随clone迁移，新Mac需独立登录。

REST确认身份KhyronLu、private=true、push/admin=true；git credential fill核对用户名KhyronLu（不打印秘密），fetch/push均实际成功。个人Xcode Team配置保留为工作区唯一工程差异，未提交。

## 实际验证

已从GitHub默认main全新克隆到`/tmp/okmoment-github-clone-20261114`，HEAD与本地ef09f40相同，工作区干净，`git fsck --full`通过。7张ColorStyle LUT的SHA256与清单全部匹配；原图、三个我的配方、四旧款配置齐全；克隆工程不含个人Team。

收尾文档提交后再次核对远端main和功能分支的最终SHA，并拉取该新克隆进行复核。最终提交以会话返回值及GitHub为准，不为了自引用把SHA写回同一提交。

## 另一台Mac继续

按`docs/development/multiple-macs.md`登录KhyronLu并clone默认main，打开工程，Xcode配置同Team/Bundle ID。无需重新发明方向方案、换掉真实配方或重新授权已信任的手机；新电脑仍按手机提示信任电脑。

每台保留独立checkout，用提交同步。Basic Memory项目固定ok-moment，笔记存储与连接另行配置。手机沙盒照片、个人签名、聊天和记忆不会随Git自动迁移。
