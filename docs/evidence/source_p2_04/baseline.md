# SOURCE-P2-04 阶段 0：基线锁定

## 1. 代码基线

| 项 | 值 |
| --- | --- |
| 分支 | `main` |
| HEAD | `bacba34c2755f67a677c3d70419f47578e9ffdaf` |
| 工作区 | `git status --porcelain` 为空（clean） |
| P2-03 代码提交 | `a59f859`（在当前提交链上） |
| P2-03 文档提交 | `bacba34`（即 HEAD） |

## 2. 设备

| 项 | 值 |
| --- | --- |
| 型号 | SM-W9025（折叠屏，内屏 1856×2160） |
| 系统 | Android 15 |
| 连接 | `adb devices` → `RFCX61NMQQM device` |
| 应用包名 | `com.m3catvod` |
| versionName | `0.1.0` |
| 安装时间 | `2026-11-09 22:20:41` |
| 宿主 APK | `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` |
| APK 大小 | 17,013,535 B |
| APK SHA-256 | `BAC20F3622A351C3D2DC636FB5B3950533A529A1DAF73515DDBAE342CF535E85` |
| 与 P2-03 基线一致性 | 一致（同一 SHA-256） |

## 3. 订阅

| 项 | 值 |
| --- | --- |
| 地址 | `http://www.xn--sss604efuw.cc/tv` |
| UA | `okhttp/3.15` |
| 原始响应 | JPEG 19,951 B（`FF D8 … FF D9` + base64 尾包，头部 4 字节校验） |
| 解出 JSON | 48 `sites` / 6 `lives` / 0 `parses` |
| 静态统计 | `searchable=1` 31 / `=0` 17；`quickSearch=1` 24；`csp_*` 45 / drpy 3 |
| 设备侧 configVersion | `497e334e`（AGG 日志） |
| 宿主复算 configVersion | `60775829`（`TvBoxConfig.configVersion`，FNV-1a） |
| 结论 | **两者不一致**，见 `SOURCE_P2_04_STATIC_SEARCH_MATRIX.md` §4；逐站数据改以设备 `PROBE` 为准 |

## 4. 本阶段约束

- 生产代码零改动；不重建 APK，沿用 P2-03 基线包。
- 不修改订阅、Spider、JAR、ext、Cookie、聚合白名单、调度器、夸克授权与播放器。
- 证据全部落 `docs/evidence/source_p2_04/`，原始日志未裁剪（仅脱敏）。
