# SOURCE-P2-06-3-4-A 证据索引

Batch A：应用侧代理服务基础设施（生命周期 / 端口 / 能力 / 错误语义）。
真机：SM-W9025 / Android 15 / `0.1.0`；APK `17,047,719 B / 5CF88E1F…180FA9`（安装 2026-11-10 18:02:31）。

| 文件 | 内容 |
| --- | --- |
| `boot_proxy.log` | 冷启动 `PROXY runtime READY port=9978 preferred=9978 fallback=0 caps=[direct, hls_proxy, segment_proxy]` |
| `ports_listen.txt` | `ss -ltnp`：6678 属 guard、9978 绑 `[::ffff:127.0.0.1]` |
| `ports_after_player.txt` | 播放器打开后 10001（Go 弹幕）出现，6678/9978 不变 |
| `proxy_curl_matrix.txt` | 9978 全矩阵：ck 200 / m3u8 501 / segment 501 / jar 501 / drive 501 / unknown 400 / 无 do 400；6678 对照 |
| `proxy_runtime_log.txt` | 运行期 `PROXY request do=… url_len=… status=…`（脱敏日志样例） |
| `selftest_proxy.txt` | JVM 自检 `all 88 assertions passed` |
| `selftest_scheduler.txt` | `all 30 assertions passed`（调度器无回归） |
| `selftest_probe.txt` | `all 69 assertions passed`（探针分析无回归） |
| `ProxyRuntimeSelfTest.java` | 自检源码快照（13 项覆盖 + 安全断言） |
| `regression_search.log` | 聚合搜索回归 `src=8 hit=3 timeout=0 fail=0 isolated=2 ms=1921` |
| `regression_dm84_playback.log` | Dm84 MP4 直连 `PLAYER init ok dur=0:23:49.828 size=1920x1080` |
| `ui_dm84_player.png` | Dm84 真实画面（含弹幕） |
| `regression_shijie_unrewritten.log` | 视界本轮 `PLAYER flag=FF有广` + `Source error`（Batch A 未实现 HLS） |
| `shijie_legacy_url.txt` | 视界 URL 现为 `127.0.0.1:9978`，9978 收到 `do=m3u8` 并回 501 |
| `ui_search_chips.png` / `ui_after_poster.png` / `ui_sheet_shijie.png` | 搜索页与来源面板定位截图 |
