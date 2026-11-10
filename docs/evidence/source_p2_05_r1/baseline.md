# SOURCE-P2-05-R1 基线

| 项 | 值 |
| --- | --- |
| 分支 | `main` |
| HEAD | `f1f520ef02e4d73db383e4096f9578c8323301cb`（docs(source): SOURCE-P2-05 聚合搜索准入回归与来源上下文验收） |
| 父提交 | `9dbf3d1180cf8deee68bd027260540691c1e4227`（SOURCE-P2-04-R1） |
| 工作区 | `git status --porcelain` 为空（clean） |
| APK | `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` = 17,013,535 B / `BAC20F3622A351C3D2DC636FB5B3950533A529A1DAF73515DDBAE342CF535E85` |
| APK 是否重建 | 否（与 P2-03/P2-04/P2-05 同一包） |
| 设备 | SM-W9025（`RFCX61NMQQM`），Android 15，`versionName=0.1.0`，`lastUpdateTime=2026-11-09 22:20:41` |
| 订阅 | `http://www.xn--sss604efuw.cc/tv`，48 sites / 6 lives / 0 parses |
| 设备 configVersion | `497e334e`（= 禁用 `seed` 后的 47 站有效集合，见 P2-04-R1） |
| 探针状态 | 两份 sweep 日志 `bg starts = 0`（扫描期间无后台任务）；扫描末尾调度器快照 `running=0 keys=[]` |

## 本阶段动作边界

- 只读复核：代码静态审读 + 真机观察 + 日志分析。
- 未改生产代码、未改白名单、未改站点配置、未重建 APK。
- 真机仅执行「搜索 / 打开来源表 / 打开详情 / 点一次立即观看」四类只读操作，
  播放用于验证 Dm84 四级状态，未修改播放器设置。
