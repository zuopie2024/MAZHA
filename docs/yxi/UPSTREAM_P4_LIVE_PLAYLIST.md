# P4：直播源清单解析（M3U / TXT）

上游依据：`C:\pt\up\FongMi\app\src\main\java\com\fongmi\android\tv\api\parser\LiveParser.java`
（GPL-3.0，与 MAZHA 同协议）。FongMi **没有** 多行 TXT 站点配置这种格式，
`.txt` 只用于直播清单；所以 P4 里的「TXT/M3U」按直播源实现，而不是站点配置。

## 1. 上游语义（逐行对照）

| 上游 | 语义 | 移植位置 |
| --- | --- | --- |
| `LiveParser.java:28` `M3U = ^(?!.*#genre#).*#EXTM3U.*` | 含 `#EXTM3U` 且不含 `#genre#` 才按 M3U | `looksLikeM3u()` |
| `:76` `text()` | 先判格式，再分派 | `parseLivePlaylist()` |
| `:98` `m3u()` | `#EXTINF:` 起频道；`group-title` 分组；`tvg-name/tvg-logo/tvg-chno/tvg-id/http-user-agent` 属性；非 `#` 且含 `://` 的行是地址（`地址|头`） | `_parseM3u()` |
| `:136` `txt()` | `分组名,#genre#` 起组；`频道名,地址1#地址2`；无分组先建空组 | `_parseTxt()` |
| `:159` Setting | `ua/header/referer/#EXTHTTP/#EXTVLCOPT` 等 | `_splitUrlAndHeaders()`（只取 `User-Agent`/`Referer` 等键值） |

**未移植**（如实记录）：DRM、catchup（回看）、`parse/click/format/origin/forceKey`
—— 它们只影响播放行为，不影响频道清单。

## 2. 契约

`lib/catvod/live/live_parser.dart`

```dart
String decodeLiveText(List<int> bytes);           // BOM / UTF-8 / Latin-1 三条干净路径
bool looksLikeM3u(String text);
LivePlaylist parseLivePlaylist(String text);
class LiveChannel  { name, number, logo, tvgId, tvgName, userAgent, urls, headers; bool get hasUrl; }
class LiveGroup    { name, channels; }
class LivePlaylist { epg, groups; int get channelCount; Iterable<LiveChannel> get channels; bool get isEmpty; }
```

`lib/catvod/live/live_probe.dart`

```dart
class LiveLoad        { playlist, bytes, format /* m3u|txt|unknown */, preview; }
class LiveProbeSummary{ name, url, groups, channels, epg, bytes, format, preview, error;
                        bool get ok; String get summaryLine; }
Future<LiveProbeSummary> probeLive(TvBoxLive live, Future<LiveLoad> Function(TvBoxLive) loader);
```

`lib/catvod/catvod_repository.dart`

```dart
Future<List<int>> _getBytes(String url);   // 底层取回（okhttp UA + 一次重试）
Future<String>    _getText(String url);    // 订阅正文：decodeSubscriptionBytes
Future<LiveLoad>  loadLive(TvBoxLive live) // 直播正文：decodeLiveText —— 两者不能混用
```

## 3. 接线（站源运行时诊断页）

`lib/ui/settings/site_runtime_view.dart` 新增可注入的 `liveProbe` 与卡片
`_LiveProbeCard`，默认实现 `_nativeLiveProbe()` 取订阅里第一条 `lives`，
走 `repository.loadLive`，并落一行日志 `LIVE_PROBE <结论>`。
订阅没写直播源时卡片写「这份订阅里没有直播源（lives 为空），无需探针」。

## 4. 真机三阶段（同一份订阅、同一个源）

源地址：`http://193.123.86.190:14888/TV/iptv.php`。

| 版本 | 日志 | 页面 |
| --- | --- | --- |
| 2267 | `format=unknown bytes=2191 … head=http: http: http: …` | 综合 解析成功但没有任何频道（分组 0） |
| 2269 | 同上，卡片补上「取到 2.1 KB，但不是 M3U/TXT 形态 … 开头：http: http: …」 | 见 `p4_14_*2269.png` |
| 2271 | `format=m3u bytes=42900 groups=6 channels=188 epg=0` | 综合 6 个分组 · 188 个频道 · 无节目单 |
| 2272 | `format=m3u bytes=42900 groups=6 channels=188 epg=1` | 综合 6 个分组 · 188 个频道 · 有节目单 |

**根因**：`lib/config/subscription_envelope.dart` 的 `decodeSubscriptionBytes`
会做「JSON 注释清洗」（把 `//` 之后当注释删掉）。直播清单直接走它，
于是 `http://173.208.212.130:8181/720p/cctv1.m3u8` 被削成 `http:`，
42.9 KB 的 M3U 变成 2.1 KB 的一串 `http:`。用 PC 直接 curl 同一地址拿到的
是标准 `#EXTM3U`，由此定位。

**修法**：拆出 `_getBytes()` 只负责取回；订阅走 `decodeSubscriptionBytes`，
直播走 `decodeLiveText`（只处理 BOM / UTF-8 / Latin-1，不动正文）。

**顺带修的第二个真机问题**：该源用 `x-tvg-url=` 声明节目单，而解析只认
`url-tvg`/`tvg-url`，所以 2271 显示「无节目单」。补上 `x-tvg-url` 后 2272 变「有节目单」。

## 5. 测试

| 文件 | 条数 | 覆盖 |
| --- | --- | --- |
| `test/p4_live_parser_test.dart` | 11 | 格式判定、空文本、M3U 分组+EPG、频道属性、UA 与 `|` 头、无地址条目不算频道、TXT `#genre#`、多地址 `#`、`|` 头、无分组先建空组、`x-tvg-url` |
| `test/p4_live_probe_test.dart` | 5 | M3U 结论行、失败如实记因、解析成功但 0 频道、未知格式点明形态、**订阅信封解码会把 `//host` 吃掉（反面证据）** |

`flutter analyze lib --no-pub`：0 error（316 issues，与提交前同量级）。
全量 `flutter test --no-pub`：**1476 passed / 18 failed**（18 条与基线 `C:\pt\p0\base_fail.txt` 同集）。

## 6. 结论

- **PASS**：M3U / TXT 两种清单按上游语义解析；真机上同一份订阅解析出 6 分组 188 频道；
  节目单地址（含 `x-tvg-url`）能读出；格式不对时如实说明形态而不是谎称「源是空的」。
- **PASS**：找到并修掉「订阅信封解码会把 M3U 的 `//` 当注释吃掉」这个会让整功能静默失效的 bug，
  并用测试把反面证据固定下来。
- **PARTIAL**：诊断页只探第一条直播源；直播频道列表页与播放（换成真实直播播放）未做，
  本片只到「能解析出清单」。
- **NOT TESTED**：TXT 形态的真实网络样本（只有单测夹具）；GBK 编码的真实清单；
  DRM / catchup / `parse` 类 Setting（明确未移植）。

APK：**2272** `40,042,452 B` / `SHA256 63F628A621650D4C10BD77CB30A18067480E0069478669F8DB898E1FF926EDF1`。
