# EDWIN

沿用用户全局研发规范，使用简体中文。先读 docs/project/requirements.md 和 docs/project/development_status.md。按 amila-dev-standards 处理当前阶段。

- 保留输入原文，只有本人预览并确认才能发送。在线整理禁止触发开发。
- 仅读取项目和会话索引，不导入聊天历史。日志不写正文和凭据。
- 本机 Swift 与系统 SQLite。按变更范围运行 tests/run.sh 或 deploy/build.sh --interface。真实收发测试需有明确授权，只用虚构任务和临时项目。
- 从 v0.2.6 起，交付每个新版本时，在 Mac 上完成验证、提交与本地版本标签后，运行 `bash deploy/release.sh --publish`，核对远端版本、DMG 下载链接及回下载结果。只推源码或标签不算完成发布。
