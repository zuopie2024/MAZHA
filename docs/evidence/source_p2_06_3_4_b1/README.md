# evidence / source_p2_06_3_4_b1

B1（HLS Manifest Proxy）取证文件。所有真机数据来自 SM-W9025 / Android 15 / `versionName=0.1.0`，
APK `17,058,995 B` / `25A42C1727CFB335308D310C9B1FE3E110B0F31F1196B48E7849ED5EFBDBDB9F`（2026-11-10 19:09:59 安装）。

| 文件 | 用途 |
| --- | --- |
| `boot_proxy_b1.log` | 冷启动：`PROXY runtime READY port=9978 …` 与 `AGG config ver=fp2:…` |
| `ports_b1.txt` | 启动后三端口监听快照（6678 guard / 9978 应用 / 10001 未起） |
| `ports_after_player.txt` | 播放器打开后的端口快照（10001 弹幕服务出现） |
| `proxy_curl_matrix_b1.txt` | 9978 与 6678 的 `do` 行为矩阵（200/400/403/501/000） |
| `shijie_master_via_proxy.m3u8` | 视界 master 经 9978 取回并重写后的全文 |
| `shijie_master_with_headers.txt` | 带 `headers=<base64>` 时的重写结果（含 `&h=`） |
| `shijie_variant_head.txt` | 视界 variant 前 8 行（`do=segment` 重写与 `?hash=` 保留） |
| `guangying_master_via_proxy.m3u8` | 光影 master 经 9978 重写后的全文 |
| `guangying_variant_head.txt` | 光影 variant 前 8 行（分片跨 host 到 `v14.wsyzyts.vip`） |
| `playback_shijie_b1.log` | App 内播放视界：`PROXY hls status=200 in=97` 与 `Source error` |
| `playback_shijie_b1_full.log` | 同一轮完整 logcat 片段（含 extractor 嗅探失败原因） |
| `regression_dm84_playback.log` | Dm84 MP4 直连回归（`206 video/mp4` + `PLAYER init ok`） |
| `selftest_hls.txt` | `HlsManifestSelfTest`：98 断言 PASS |
| `selftest_proxy_runtime.txt` | `ProxyRuntimeSelfTest`：89 断言 PASS |
| `selftest_upstream.txt` | `UpstreamTransportSelfTest`：108 断言 PASS |
| `selftest_scheduler.txt` | `SpiderTaskSchedulerSelfTest`：30 断言 PASS |
| `selftest_probe.txt` | `ProbeAnalysisSelfTest`：69 断言 PASS |
| `ui_chips.png` | 搜索页（关键词 chip，进入视界/光影验证的入口） |
| `ui_sheet.png` | 聚合来源面板（3 个来源，用于选站回详情） |
| `ui_playback_error.png` | 视界播放失败 UI（`Video player had error wx: Source error`） |
| `ui_dm84_player.png` | Dm84 真实起播画面（含弹幕） |
| `ui_results_page.png` | 8 源聚合结果页（`3 源有结果 · 2 无结果 · 2 质量隔离`） |
