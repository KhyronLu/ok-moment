# 在另一台 Mac 继续开发

2026-11-14。仓库：[KhyronLu/ok-moment](https://github.com/KhyronLu/ok-moment)，保持私有。最新版同步后，默认`main`和`codex/environment-adjustments-20261110`都包含个人三配方与环境十三项建议。

## 首次配置

1. 安装兼容目标手机系统的完整 Xcode；当前工程已验证的版本为27.2(27B52)。打开一次完成系统提示的组件安装。
2. 安装[官方 GitHub CLI](https://cli.github.com/)，或使用已登录正确账号的 GitHub Desktop。CLI 路径如下：

```sh
gh auth login --hostname github.com --git-protocol https --web
gh api user --jq .login
```

身份应为`KhyronLu`。若本机已登录多个账号，可用`gh auth switch --hostname github.com --user KhyronLu`切换。浏览器登录和旧Git凭据可能不同，网页能看仓库不代表Git已经用对账号。

```sh
gh auth setup-git --hostname github.com
git clone https://github.com/KhyronLu/ok-moment.git
cd ok-moment
open OKMoment.xcodeproj
```

3. Xcode Settings中登录开发用Apple账号，App target选择同一Team、开启自动签名，保持`com.khyronlu.okmoment` Bundle ID。新Mac独立管理签名，不把私钥或凭据加入Git。需要真机时连接手机并按手机提示信任新电脑。
4. 新电脑上的Codex先读`AGENTS.md`、`docs/.ai/`三件套与`docs/handoff/`最新交接；当前功能与方向约束见11月10日个人配方交接，远端状态见11月14日交接。Basic Memory使用项目`ok-moment`，其存储或连接需另外配置，源码克隆不会自动迁移笔记和聊天。

仓库已包含工程、滤镜和测试资源，通常不必重新生成。若新增源码/资源需运行`python3 scripts/generate_project.py`，生成后重新检查本机Team及启动参数。无相机可加`--demo`运行固定样片；模拟器不能验证手机帧率或方向。

## 每次换电脑

在干净工作区、同一工作分支上，开工前`git pull --ff-only`，收工前提交相关文件并`git push`。遇到未提交改动先核对，不用reset覆盖。个人签名工程差异与业务改动分开处理，不能把所有变化一并提交。

若两台同时做不同功能，各开`codex/`开头的功能分支，推送后再审查合并。每台保留独立本地仓库，以Git同步提交，不同时编辑同一个云盘目录。

只做同步检查不需要重新宣称App测试通过。改了模型/滤镜/采集后，按README执行对应核心测试、构建和真机验证。App沙盒照片不在Git仓库中，不能靠克隆工程恢复。
