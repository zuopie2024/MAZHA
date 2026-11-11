# source_p2_08a3 证据索引

SOURCE-P2-08A3 / Sniffer miss 与播放历史日志隐私收尾。真机 Samsung SM-W9025 / Android 15 / versionName 0.1.0。

| 文件 | 说明 |
| --- | --- |
| a3_baseline.txt | 基线：HEAD cd1e3b5、祖先链、APK 前后大小/SHA256、设备状态 |
| a3_diff.txt | 本轮 diff（Sniffer.kt / history_providers.dart）与改动统计 |
| a3_selftest.txt | Java 60 + 28、Dart 9、analyze、全量 flutter test 250/1 |
| a3_before_after.txt | N1/N2 修复前后对照 + 业务未变证据（含续播位置） |
| a3_filelog_before_fix.log | 修复前设备 source_03_b.log 样本（5256 行，URL 与 32+ hex 已同形脱敏） |
| a3_filelog_after_fix_redacted.log | 修复后新 source_03_b.log（104 行，同样脱敏） |
| a3_logcat_play_bus.log | 修复后 logcat：巴士 fresh 播放，sniff start/hit 结构化、player[] 结构化 |
| a3_logcat_play_moli.log | 修复后 logcat：茉莉（=视界）线路播放，直链 HLS 不经 sniff |
| a3_logcat_full.log | 修复后全量 logcat（8821 行）供扫描 |
| a3_scan_report.txt | 敏感值扫描报告（history.write / sniff / 全量 M3CatVod 标签） |
| ui_history_after_fix.png | 观看记录列表（业务记录完整、进度正常） |

## 脱敏说明

- 所有入库日志证据中的 http(s)://… 与 32 位以上 hex 串已同形替换为 <URL_REDACTED> / <HEX_REDACTED>；
- 未入库原始设备日志副本（source_03_b.log.pre-a3）仅留在设备上用于对照。