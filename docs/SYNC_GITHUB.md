# MAZHA · GitHub 同步基线（MAZHA-GITHUB-001）

本文件只记录「本机 ↔ GitHub」的同步事实与长期更新规则，不含产品行为说明。

## 1 仓库

| 项 | 值 |
| --- | --- |
| 地址 | https://github.com/zuopie2024/MAZHA |
| 可见性 | **PRIVATE** |
| 默认分支 | `main` |
| 远端名 | `origin` |
| 传输 | HTTPS + `gh auth setup-git`（credential helper = `gh auth git-credential`） |

仓库定为私有是**刻意选择**：`lib/metadata/tmdb_default_credentials.dart` 内含编译进安装包的
TMDB v4 只读 Token（源码注释本身写明它不是秘密存储）。改代码不在本次同步范围内，
因此以私有仓库的方式控制访问面。

## 2 首次同步（2026-12-08）

| 项 | 值 |
| --- | --- |
| 本机 HEAD（同步前后一致） | `e7f68babaff49b6e79f148b604fe4e0007262217` |
| 远端 `main` HEAD | 同左（`git ls-remote` 逐字比对） |
| 提交数 | `main` 716 个；全部分支 718 个 |
| 跟踪文件 | 3128（远端 tree 校验同为 3128 个 blob） |
| 推送体积 | 约 1.15 GiB（历史含验收截图与录屏，`.git` 打包后 1184 MB） |
| 分支 | `main`、`diag/p3.6a-transfer-probe`、`proto/media3-engine` |

上传范围：`lib/` 451、`test/` 228、`docs/` 2182、`android/` 249、`assets/` 5，
外加 `pubspec.yaml` / `pubspec.lock` / `analysis_options.yaml` / `AGENTS.md` /
`LICENSE` / `NOTICE` / `README.md` / `scripts/` / `shaders/` / `tool/` / `.metadata`。

排除：`build/`、`.dart_tool/`、`android/build`、`android/.gradle`、IDE 临时文件、
本地 APK 与其它构建产物（均由 `.gitignore` 生效，远端 tree 复核为 0 命中）。

## 3 同步时的本机产物

| 项 | 值 |
| --- | --- |
| APK `versionCode` | 2400 |
| APK 字节数 | 40,292,068 |
| APK SHA-256 | `BB35ADC19503C7117E5F0D7F10AED214829625A9C0FBB6C3FB52835394F8C179` |

## 4 敏感信息检查

同步前对 3128 个跟踪文件做模式扫描：私钥块、`AKIA*`、`ghp_*`、`sk-*`、`AIza*`、
`xox[baprs]-*`、证书块均 0 命中；无 `.jks` / `.keystore` / `.p12` / `.pfx` /
`key.properties`；无 `.env`。唯一已知项即上文 TMDB 只读 Token。

## 5 长期更新规则

1. `origin` 只指向 MAZHA 自身仓库；BunPod、Yingxia、MarcoMovie、FongMi 等参考实现
   **不添加为 remote**，其代码不直接覆盖本仓库。
2. 每次功能推进落独立提交，提交信息写清「做了什么」，并在对应阶段文档记录测试与
   APK `versionCode` / SHA-256。
3. 移植参考实现前必须完成：逐文件差距分析 → 许可证审查 → 兼容性测试 → 真机验收。
4. 禁止 `git push --force` 覆盖远端默认分支；出现分叉时以独立同步分支保留两边历史。
5. 仓库保持私有；若将来要转公开，先移除 §1 所述 Token 并改为运行时配置。

## 6 回滚

本机 `D:\Programs\DeepSeek Harness\ANDMD3\_backup_github_sync_20261207_234526\`
保存了同步前的 `git bundle`（`--all`，1180 MB）与基线元数据；需要回到同步前状态时用
`git clone <bundle>` 或 `git fetch <bundle>` 恢复，不依赖远端。
