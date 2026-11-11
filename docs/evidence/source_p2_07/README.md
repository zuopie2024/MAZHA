# SOURCE-P2-07 evidence index

只读审计产物（2026-11-11）。未改生产代码、未改测试代码、未构建/安装 APK。

## 配置（当前有效订阅）

| 文件 | 说明 |
|---|---|
| `sub_raw.bin`（**不入库**，本地生成） | 订阅原始载荷（JPEG 包装，19,951 B，`FF D8 FF E0`，EOI 在偏移 2399） |
| `_decoded.txt`（**不入库**，本地生成） | EOI 之后 base64 解码 + 跳过 `//` 注释行后的 JSON 文本 |
| `sub_config_raw.json`（**不入库**，本地生成） | 解析后的完整配置（含站点 ext，仅本机使用） |
| `sub_config_redacted.json` | 脱敏版本（`ext`/`api`/`jar` 长值替换为 `<redacted:len>`） |
| `sub_sites.csv` | 48 站字段表（key/name/type/api/searchable/quick/filterable/has_ext/ext_len） |
| `sub_decode_summary.txt` | 解码统计（48 sites / 6 lives / 31 searchable / 4 组共享 api） |
| `fp_proof.txt` | Dart 真实实现算出的指纹（`fp2:caa8f739…9032d8ac…`，与设备日志一致） |
| `site_matrix_config.csv` | `config_probe.dart` 产出的逐站配置矩阵 |

## 站点探针（应用自带，冷启动一次）

| 文件 | 说明 |
|---|---|
| `probe_p2_07.log` | `logcat -s M3CatVod:V` 全量（220 KB，336 条 `PROBE` + `PROBE_SUMMARY`） |
| `probe_sites.csv` | 逐站五阶段（home/category/search/detail/player）状态与耗时、列表数、note |
| `probe_summary.txt` | `PROBE_SUMMARY tested=48 pass=23 partial=10 blocked=11 fail=4 elapsed_ms=123812` + 各阶段分布 |
| `probe_sites.md` | 同上的 markdown 表 |

## 真机播放

| 文件 | 站源 | 内容 |
|---|---|---|
| `play_1.log` / `row2_1.log` / `row2_6.log` | 视界 | master 97 B → variant 27,002 B / 496 分片 → TS 851,452 B；`PLAYER init ok 1920x1080` |
| `play_2.log` / `row2_2.log` / `row2_5.log` | 玩偶 | TS 分片 328 KB–2.1 MB 经代理（`ct=video/mp2t`） |
| `play_3.log` / `row2_3.log` | 海绵 | `url.len=0` → 网盘直链 `drive.quark.cn`，4K / 32:59 起播 |
| `play_guangying.log` | 玩偶（误命中，失败样本） | `PLAYER init failed … Source error`（依赖网盘/授权） |
| `row3_*.log` | 玩偶 | 同一站源重复命中，用于确认关键词只命中单站 |
| `ui_search_k2.png` / `ui_sheet_nailao.png` / `ui_after_rows.png` | — | 现场截图（搜索页、来源面板、播放后） |

## HLS 清单与分片（E2/E3）

| 文件 | 说明 |
|---|---|
| `m_shijie_master.m3u8` | 97 B，1 条 `EXT-X-STREAM-INF`（800 kbps / 1920×1080），相对 URI |
| `m_shijie_variant.m3u8` | 27,002 B，496 个 `.ts`，`VERSION:3` `VOD` `TARGETDURATION:8` `DISCONTINUITY×5`，**无 KEY/MAP/BYTERANGE/PART** |
| `m_guangying_master.m3u8` | 560,196 B，3,374 个绝对跨 Host `.ts`（`?sign=`），**无 KEY/MAP** |
| `m_*_headers.txt` | 三份清单的响应头（`Content-Type: application/vnd.apple.mpegurl` 等） |
| `seg_shijie_head.bin` / `seg_shijie_headers.txt` | 首 1 KiB + `206`、`Content-Range: bytes 0-1023/851452`、`video/mp2t`、首字节 `0x47` |
| `seg_guangying_head.bin` / `seg_guangying_headers.txt` | 首 1 KiB + `206`、`bytes 0-1023/420556`、`video/mp2t`、`0x47` |

## 汇总

| 文件 | 说明 |
|---|---|
| `site_hls_matrix.csv` | 48 站 × （配置 + 探针 + 证据等级 + 资源形态 + 容器/加密/URI 风格/跨 Host/Range/播放证据） |
| `site_hls_stats.txt` | `total=48 / probe=48 / PLAY_URL_RETURNED=4 / E0=43,E3=1,E4=4 / 形态分布` |

## 工具（只读）

| 文件 | 说明 |
|---|---|
| `tools/decode_current_subscription.py` | 从本地 `sub_raw.bin` 解码（EOI → base64 → 跳过 `//` 行），输出站点表与脱敏配置 |
| `tools/config_probe.dart` | 调 `lib/config/config_fingerprint.dart` 真实实现复算指纹（`disabledSites:{'seed'}`） |
| `tools/parse_probe.py` | 把 `probe_p2_07.log` 解析成逐站五阶段表 |
| `tools/analyze_manifest.py` | 清单标签统计（`EXT-X-MAP/KEY/BYTERANGE/PART` 等）与 URI 形态（脱敏） |
| `tools/build_matrix.py` | 合并配置 + 探针 + 手工证据，产出 `site_hls_matrix.csv` 与统计 |
| `tools/play_rows*.ps1`、`tools/play_guangying.ps1` | 真机 UI 驱动脚本（聚合搜索 → 选源 → 播放 → 抓 logcat） |

## 脱敏

报告与 CSV 只保留主机名、路径特征、参数**键名**；不含完整 URL、`sign` 值、Cookie/Authorization、密钥内容。
`sub_config_raw.json` 含站点 `ext` 原文，仅本机使用，不随报告外发。

## 复现（不依赖入库文件）

sub_raw.bin / _decoded.txt / sub_config_raw.json 含站点 ext 原文，**不入库**。需要复算时：

```
curl -s -o docs/evidence/source_p2_07/sub_raw.bin https://cdn09022024.gitlink.org.cn/api/v1/repos/xxooo/in/raw/in.bmp
python docs/evidence/source_p2_07/tools/decode_current_subscription.py
dart run docs/evidence/source_p2_07/tools/config_probe.dart
```