# SOURCE-P2-06-3-4-B2-1 真机与构建证据

只读采集于 SM-W9025 / Android 15，APK `1EC14751…3283BA2BC`。
**未改动** ndroid/**、代理服务、播放器架构。

| 文件 | 用途 |
| --- | --- |
| `b21_baseline.txt` | 开工基线（HEAD/分支/status/APK/设备） |
| `b21_selftest.txt` | `flutter test test/player_hls_hint_test.dart` → 11 例全过 |
| `b21_analyze.txt` | `flutter analyze` 两个改动文件 → No issues found |
| `b21_playback_shijie_proxylog.txt` | 视界：master(97B) → **variant(27002B)** → segment 501 |
| `b21_playback_shijie.log` | 视界完整 logcat（含错误栈：`Response code: 501`） |
| `b21_playback_guangying.txt` | 光影：master(102B) → **variant(165684B, 983 段)** → segment 501 |
| `b21_guangying_cross_host.txt` | 光影跨 host 校验：主清单 `wsyzym3u8.com` → 分片 `wsyzyts.vip`，`sign` 参数完整 |
| `b21_playback_dm84_mp4.txt` | Dm84 MP4 回归：206 / video/mp4 / `PLAYER init ok` |
| `ui_dm84_player.png` | MP4 真实起播截图 |
| `b21_playback_nailao.txt` | 另一路 HLS 复现（奶酪入口落到光影线路），同为 master→variant→501 |
| `b21_search_regression.txt` | 聚合搜索回归摘录（src=8 / isolated=2 / unhealthy=0） |
| `ui_results_k2.png` | 结果页「3 源有结果 · 3 无结果 · 2 质量隔离」 |
| `b21_ports.txt` | 6678 / 9978 / 10001 三端口共存 |

## 复现命令

```powershell
# 1) 单测
flutter test test/player_hls_hint_test.dart

# 2) 抓代理日志（关键：PROXY 日志走 System.out）
adb logcat -c
# 在 App 内进入 HLS 源播放页并点「立即观看」
adb logcat -d -s System.out:V flutter:V ExoPlayerImplInternal:V

# 3) 期望看到
# PROXY hls status=200 in=<master>  ... manifest=1
# PROXY hls status=200 in=<variant> ... manifest=0 segment=<n>
# PROXY request do=segment ... status=501
```
