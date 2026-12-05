# 在另一台 Mac 继续开发

2026-12-05 更新。仓库：[KhyronLu/ok-moment](https://github.com/KhyronLu/ok-moment)，已按用户要求公开，克隆无需登录。默认 `main` 保留此前的验收边界，最新 V11 美颜开发代码在 `codex/face-model-assets-20261114`，真人效果尚未验收，暂未合入 `main`。

## 首次配置

1. 安装兼容目标手机系统的完整 Xcode；当前工程已验证的版本为27.2(27B52)。打开一次完成系统提示的组件安装。
2. 若需要推送，安装[官方 GitHub CLI](https://cli.github.com/)，或使用已登录正确账号的 GitHub Desktop。只克隆公开仓库可跳过登录。CLI 登录步骤如下：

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

继续最新美颜开发时，在仓库目录执行 `git switch codex/face-model-assets-20261114`。该分支的 [V11交接](https://github.com/KhyronLu/ok-moment/blob/codex/face-model-assets-20261114/docs/handoff/handoff-2026-11-15-beauty-v11-pose-following.md)保留了已完成验证与真人效果待验收的范围。

3. Xcode Settings中登录开发用Apple账号，App target选择同一Team、开启自动签名，保持`com.khyronlu.okmoment` Bundle ID。新Mac独立管理签名，不把私钥或凭据加入Git。需要真机时连接手机并按手机提示信任新电脑。
4. 新电脑上的Codex先读`AGENTS.md`、`docs/.ai/`三件套与`docs/handoff/`最新交接；公开仓库状态见12月5日交接，美颜功能与验收边界见开发分支的11月15日V11交接。Basic Memory的存储或连接需另外配置，源码克隆不会自动迁移笔记和聊天。

仓库已包含工程、滤镜和测试资源，通常不必重新生成。若新增源码/资源需运行`python3 scripts/generate_project.py`，生成后重新检查本机Team及启动参数。无相机可加`--demo`运行固定样片；模拟器不能验证手机帧率或方向。

## 每次换电脑

在干净工作区、同一工作分支上，开工前`git pull --ff-only`，收工前提交相关文件并`git push`。遇到未提交改动先核对，不用reset覆盖。个人签名工程差异与业务改动分开处理，不能把所有变化一并提交。

若两台同时做不同功能，各开`codex/`开头的功能分支，推送后再审查合并。每台保留独立本地仓库，以Git同步提交，不同时编辑同一个云盘目录。

只做同步检查不需要重新宣称App测试通过。改了模型/滤镜/采集后，按README执行对应核心测试、构建和真机验证。App沙盒照片不在Git仓库中，不能靠克隆工程恢复。
