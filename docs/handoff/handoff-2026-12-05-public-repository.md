---
title: 最新开发内容同步与公开仓库
type: handoff
project: OK Moment
updated: 2026-12-05
---

# 仓库与代码入口

用户明确要求推送最新内容并将 `KhyronLu/ok-moment` 公开。已先推送最新App代码所在分支，再切换仓库可见性；GitHub API确认 `private=false`、`visibility=public`。

最新App代码基线为 `51b5443`，位于 `codex/face-model-assets-20261114`。后续本轮提交仅更新文档与先前留存的双机克隆记录。`main` 保留此前的验收边界，仅同步公开说明及开发分支入口，不合入待验收的V11美颜。

```sh
git clone https://github.com/KhyronLu/ok-moment.git
cd ok-moment
git switch codex/face-model-assets-20261114
```

克隆无需登录，推送仍需仓库写入权限。Xcode签名和记忆存储需在每台电脑独立配置，见多Mac开发说明。

# 已验证及未覆盖

- 当前账号 `KhyronLu`，仓库管理员权限已核实；源代码push返回up-to-date。匿名API请求也成功返回公开仓库信息。
- 使用SHA256核验的官方 Gitleaks 8.30.1 扫描全部本地分支51个提交，无密钥发现；文件清单未见凭据、签名文件、IPA或原始日志。
- 本轮仅同步、公开及文档更新，没有改App代码、运行App测试或占用手机。代码同步不代表美颜质量或60fps验收。
- V11的用户最新反馈仍是新拍照片脸部异常，调试尚未恢复。完整验证、暂停原因和后续顺序见 [开发分支V11交接](https://github.com/KhyronLu/ok-moment/blob/codex/face-model-assets-20261114/docs/handoff/handoff-2026-11-15-beauty-v11-pose-following.md)。

收尾复核远端两分支SHA、公开API及匿名访问；最终提交号由本次会话与远端读取结果记录，避免自引用。
