# B2-2a 证据目录

全部为本轮实现与真机验收的原始产物（只读采集，未修改）。

## 启动与端口

| 文件 | 内容 |
|---|---|
| `b22a_boot.log` | 冷启动；含 `PROXY ready label=app port=9978 preferred=9978 fallback=0 bind=127.0.0.1 caps=direct,hls_proxy,segment_proxy` 与 `AGG config … sites=48 enabled_sites=47` |
| `ports_after_exit.txt` | 退出播放后的监听端口：应用 `[::ffff:127.0.0.1]:9978`、guard `*:6678`、弹幕 `*:10001` |

## 视界 HLS 起播链

| 文件 | 内容 |
|---|---|
| `b22a_playback_shijie_start.log` | master(97B→408B) → variant(27,002B→187,706B, segment=496) → 首个 TS(`len=851452`) → `PLAYER init ok dur=0:33:05.273 size=1920x1080`；后续分片全部 `violation=none` |
| `b22a_segment_range206.txt` | 真机 `curl Range: bytes=0-1023` 经 9978 → `206` + `Content-Range: bytes 0-1023/851452` + `CL: 1024` |
| `ui_shijie_playing.png` | 起播画面（画面 + 字幕 + `00:21 / 33:05`） |
| `ui_shijie_5min.png` | 连续播放 `01:48 / 33:05` |
| `ui_shijie_8min.png` | 连续播放 `05:04 / 33:05` |
| `ui_shijie_controls.png` / `ui_controls2.png` | 播放器控件（进度条、选集、倍速） |
| `ui_shijie_after_seek.png` | 拖动到约 70% 后 `14:09 / 33:05`，继续播放 |
| `ui_episode_panel.png` | 点击"选集·线路"未打开面板的现场（说明第 11 项为何改用退出→新会话取证） |

## 内存与资源释放

| 文件 | 内容 |
|---|---|
| `b22a_rss_samples.txt` | 60 MB 分片经 9978 传输期间的 20 次 `dumpsys meminfo` RSS 采样 |
| `meminfo_after_exit.txt` | 退出后 PSS/RSS |
| `resource_release_post_exit.txt` | 退出 30 s：分片计数冻结 172→172、`established_9978=0`、线程明细 |
| `resource_release_post_exit_90s.txt` | 退出 90 s 复查（线程与内存回落） |
| `sockets_after_exit.txt` / `sockets_after_dm84.txt` | `ss` 过滤 9978 的连接数（均为 0） |
| `threads_after_exit.txt` / `thread_names_after_exit.txt` / `threads_during.txt` / `threads_after_dm84.txt` | 进程线程计数与 `app-proxy-*` 线程名分布 |

## 回归

| 文件 | 内容 |
|---|---|
| `b22a_playback_dm84_mp4.log` | Dm84 直链 MP4：`PLAY probe … status=206 type=video/mp4` → `PLAYER init ok dur=0:23:49.828`，无 `PROXY hls`/`PROXY media` |
| `ui_dm84_player.png` | Dm84 播放画面 |
| `b22a_search_regression.txt` | `AGG summary sid=1 kw=黑色五叶草 第二季 … src=8 hit=3 … isolated=2 unhealthy=0 ms=2678` |

## 测试矩阵执行状态

| 文件 | 内容 |
|---|---|
| `b22a_test_matrix_execution.csv` | T01–T44 逐条执行状态（已执行 23 / 部分 16 / 未执行 5）与证据指针 |
