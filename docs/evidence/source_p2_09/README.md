# SOURCE-P2-09 证据清单

本目录是《SOURCE-P2-09：全站源真实能力复核》的证据集合。所有日志证据在入库前已做脱敏：
完整 URL 的 path/query 一律替换为 `<redacted>`，`fid/pwdId/pwd/sign/token/key/dis_k/dis_t/expires` 的值替换为 `<redacted>`，
32 位以上 hex 串替换为 `<hex>`（见 `p09_redaction_report.txt`）。本地代理地址（`127.0.0.1:9978`）与图片代理路径保留原样，不含凭据。

## 1. 探针（E1）

| 文件 | 说明 |
| --- | --- |
| `p09_probe.log` | 设备冷启动探针原始 logcat（`M3CatVod:V`），48 站 × 7 阶段共 338 条 `PROBE` JSON，含 `PROBE_SUMMARY` |
| `p09_probe_sites.csv` | 由 `p09_probe.log` 解析出的站点×阶段表（48 行，含每阶段 status/ms/note） |
| `p09_probe_summary.txt` | 站点数、`PROBE_SUMMARY` 原文、各阶段状态分布、`PLAY_URL_RETURNED=true` 站点 |

复现：

```
adb shell am force-stop com.m3catvod
adb shell logcat -c
adb shell am start -n com.m3catvod/.MainActivity
# 等待约 250 s
adb shell logcat -d -s M3CatVod:V > p09_probe.log
python _p209/parse_probe.py p09_probe.log .
```

## 2. 能力矩阵（汇总产物）

| 文件 | 说明 |
| --- | --- |
| `p09_site_matrix.csv` | 48 行 × 20 列：配置/init/首页/分类/搜索/详情/播放URL/选集/媒体类型/master/variant/segment/播放器初始化/证据级别/失败分类/证据来源/备注 |
| `p09_matrix_stats.txt` | 证据级别分布（E0/E1/E2/E3/E4）与各级站点清单 |

## 3. 真机播放证据

| 文件 | 说明 |
| --- | --- |
| `p09_diag_shijie.jsonl` | 视界 HLS 会话 `sid=100464fc`：`source_selected`→`hls_master_received`(97 B)→`hls_variant_received`(33,743 B/363 段)→`hls_segment_received`(`ct_class=ts`)→`player_initialized`(1920×1080)→`playback_released` |
| `p09_logcat_shijie.log` | 同上会话的 `flutter` / `System.out`（`PROXY hls` / `PROXY media`）日志 |
| `p09_diag_dm84_mp4.jsonl` | Dm84 会话 `sid=93bbc504`：`player_url_returned`(kind=file, ext=mp4, host_domain=qq.com)→`media_type_detected`→`player_initialized`→`playback_released` |
| `p09_logcat_dm84_mp4.log` | Dm84 的 `PLAY probe … 206 video/mp4` / `PLAYER init ok` 日志 |
| `p09_diag_wanou.jsonl` | 玩偶（Quark）会话：`player_initialized`（历史轮次）与本轮失败前后的完整事件序列 |
| `p09_logcat_wanou.log` | 玩偶 Quark 播放链路：`QUARK play begin`（凭据已脱敏）→ `tv-direct ok=false` → `fid-save ok=false … 夸克网盘空间不足` |
| `ui_wanou_play.png` | 玩偶播放页截图（加载中/失败态） |

## 4. 快照与脱敏

| 文件 | 说明 |
| --- | --- |
| `p09_diag_before_probe.jsonl` | 探针开始前的 `playback_diag.jsonl` 快照（35 行），用于证明未改写历史诊断日志 |
| `p09_redaction_report.txt` | 脱敏执行记录（各文件 URL/凭据/hex 替换计数） |

## 5. 口径说明

- **E0 / 无诊断记录 ≠ 站源不支持**：诊断只在真实播放时产生，多数站源未进入播放路径。
- **BLOCKED ≠ 站源失效**：探针 8 s 无响应即判 BLOCKED；光影即反例（home BLOCKED，但 P2-07 抓到完整 playlist 并成功起播）。
- **search FAIL ≠ 无搜索能力**：每站仅用一个关键字（`黑色五叶草 第二季` 或探针内置词），命中率受关键字与站源索引影响；新6V、AiDj 即反例（search FAIL 但 `PLAY_URL_RETURNED=true`）。
- 未删除、未改写任何历史诊断日志；`p09_diag_before_probe.jsonl` 为原始快照。

- `p09_diag_*.jsonl` 中的 32+ hex 只有 2 个唯一值，均为 `cfg` 配置指纹（`fp2:caa8f739…9032d8ac…`），与设备日志 `AGG config ver=` 明文同源，非凭据。
