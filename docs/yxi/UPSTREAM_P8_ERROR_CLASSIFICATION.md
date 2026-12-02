# P8 失败分类：把内核的 `ERROR_CODE_*` 接进「文案」和「恢复决策」

## 1. 现场：错误码被泛化，或者根本没被认出来

真机拿到过的三条原话（都来自 `VideoPlayerValue.errorDescription`）：

| 原话 | 改前结果 |
|---|---|
| `Video player had error iy: Source error` | 归 `source`，文案「源站没能提供可播放的视频流」——**能用，但丢掉了 `iy` 这个码** |
| `Video player had error 2001: ERROR_CODE_IO_BAD_HTTP_STATUS` | 落到 `hadError` 兜底，`kind=unknown`，卡片只写「播放器报错（2001）」，**没有任何可操作建议** |
| `第404集 已看完` 这类剧集文本 | 命中裸数字 `404`，被当成「地址失效」→ 恢复器去**重新解析地址**（白跑一轮） |

两个根因：

1. `lib/ui/player/controller/playback_error_text.dart` 只认自然语言（`source error` / `timeout` / `decoder` …），
   不认 ExoPlayer 的 `ERROR_CODE_*` 符号；
2. 判断状态码用的是「字符串里有没有 `404`」这种裸匹配，中文集号 `第404集` 会误中。

## 2. 修法

### 2.1 文案层：先认符号，再认关键词

`playback_error_text.dart` 新增

```dart
const List<(String, String, String)> _exoCodeHints = <(String, String, String)>[
  ('error_code_io_bad_http_status', '源站返回了错误状态码（HTTP 4xx/5xx），地址可能被限制或已失效', 'source'),
  ('error_code_io_file_not_found', '地址指向的文件不存在（404）', 'source'),
  ('error_code_io_network_connection_failed', '连不上源站（连接被拒绝或网络中断）', 'network'),
  ('error_code_io_network_connection_timeout', '连接源站超时', 'network'),
  ('error_code_io_cleartext_not_permitted', '这个地址是 http 明文，系统不允许明文播放（需要 https）', 'permission'),
  ('error_code_parsing_manifest_malformed', '播放清单（m3u8/mpd）格式损坏', 'format'),
  ('error_code_decoder_init_failed', '解码器初始化失败（这台设备不支持这个编码）', 'decoder'),
  ('error_code_drm_', '这路流带 DRM/加密保护，当前无法解密', 'drm'),
  ('error_code_behind_live_window', '已经落后直播太久，需要重新加载', 'live'),
  // …（共 20 条，见源码）
];
```

匹配顺序改成：**错误码符号 → DRM 关键字 → HTTP 状态码（带上下文的正则） → `source error` 等容器文案 → 网络/解码/格式关键词 → `Video player had error …` 兜底 → 原样回显**。

状态码提取改成只认上下文，避免集号误伤：

```dart
final RegExpMatch? statusMatch = RegExp(
  r'(?:response code|http status|status code)[^0-9]{0,4}(\d{3})',
  caseSensitive: false,
).firstMatch(text);
```

并对旧的裸数字分支先抹掉中文集号：`lower.replaceAll(RegExp(r'第\s*\d+\s*[集话期]'), ' ')`。

新增两个分类：`drm`（加密/版权受限）和 `live`（直播落后窗口），并补齐 `429 限流`、`5xx 源站故障` 两个分支。

### 2.2 恢复层：同一张符号表接到决策上

`lib/catvod/playback_recovery.dart` 新增

```dart
const List<(String, PlaybackFailureKind)> _exoCodeKinds = <(String, PlaybackFailureKind)>[
  ('error_code_io_file_not_found', PlaybackFailureKind.notFound),
  ('error_code_io_bad_http_status', PlaybackFailureKind.forbidden),
  ('error_code_io_network_connection_failed', PlaybackFailureKind.network),
  ('error_code_io_network_connection_timeout', PlaybackFailureKind.timeout),
  ('error_code_parsing_manifest_malformed', PlaybackFailureKind.format),
  ('error_code_decoder_init_failed', PlaybackFailureKind.decoder),
  ('error_code_drm_', PlaybackFailureKind.format),          // 与地址无关 → 交用户换源
  ('error_code_behind_live_window', PlaybackFailureKind.timeout), // 重拉即回直播点
  // …
];
```

`PlaybackFailureKind` 只有这么几种，所以映射按**恢复路径**归靠，而不是硬造新类型：

| 符号 | 归到 | 恢复动作 |
|---|---|---|
| `IO_FILE_NOT_FOUND` / `IO_BAD_HTTP_STATUS` | `notFound` / `forbidden` | 重新解析地址 → 换线路 |
| `IO_NETWORK_*` / `IO_READ` | `network` / `timeout` | 先重试同地址 → 重解析 → 换线 |
| `PARSING_*` / `DRM_*` | `format` | `isAddressIndependent` → 交用户（不浪费重试） |
| `DECODER_*` / `AUDIO_*` | `decoder` | `isAddressIndependent` → 交用户，并说明「解码器错误与地址无关」 |

顺带把裸 `401/403/404/410` 的匹配也做了集号抹除——「第404集」不再触发重新解析。

## 3. 测试

| 文件 | 条数 | 覆盖 |
|---|---|---|
| `test/playback_error_text_test.dart` | **17** | 原有 6 条不变 + 新增 11 条：HTTP 状态码符号比容器文案更具体、连接失败/超时归网络、清单与容器损坏分开成文、解码器、DRM 单独一类、直播落后窗口、明文 http 不给「换线路」误导、429 限流、5xx 源站故障、`第404集` 不猜状态码、`license` 关键字归 drm |
| `test/p8_recovery_error_codes_test.dart` | **9** | 符号 → 分类 6 条 + 分类接进决策 4 条（网络先重试、地址失效重解析、解码器/DRM 交用户、集号不算 404） |
| `test/p8_live_error_hint_test.dart` | **4** | 回归：直播口径文案没被这轮改动破坏 |

关键断言举例：

```dart
final PlaybackErrorText info = describePlaybackError(
  'Video player had error 2001: ERROR_CODE_IO_BAD_HTTP_STATUS',
);
expect(info.kind, 'source');
expect(info.summary, contains('错误状态码'));   // 不再是泛化的「源站没能提供…」
expect(info.diagnostic, contains('ERROR_CODE_IO_BAD_HTTP_STATUS'));
```

```dart
final RecoveryDecision d = RecoveryPlanner().plan(
  failure: classifyPlaybackFailure(raw: 'ERROR_CODE_DECODER_INIT_FAILED'),
  budget: RecoveryBudget(),
  hasAuthorizationEntry: true,
  hasNextLine: true,
  manualLinePinned: false,
);
expect(d.action, RecoveryAction.askUser);   // 地址无关，不白刷一轮
```

## 4. 真机回归

APK 2323（本地夹具停掉后回到公网源），播一个必定失败的直播频道 `晴彩广场舞`：

- 卡片仍写「源站没能提供可播放的视频流，换个频道或稍后再试」，
  按钮 `下一个频道 / 重新解析 / 重试` 齐全；
- 日志 `SOURCE_03_D recover kind=unknown action=askUser auto=false flag=睛彩频道 fails=1 next=-`。

也就是说这轮改动**没有破坏**原有可识别路径；真机没有复现到 `ERROR_CODE_*` 那段，
所以符号映射目前只有单测覆盖（见下方 NOT TESTED）。证据 `p8_20_error_card_after_classification_2323.png`。

## 5. 结论

- **PASS**：内核错误码符号进入文案分类与恢复决策；`DRM`、直播落后窗口、`429`、`5xx` 各有专属文案；
  `第404集` 不再被当成 HTTP 404。
- **PARTIAL**：`ERROR_CODE_*` 表是「ExoPlayer/Media3 常见符号」的经验集合，没穷尽全部（例如 `ERROR_CODE_VIDEO_FRAME_PROCESSING_FAILED` 仍会落兜底）；`drm`/`live` 两个分类目前只有文案，还没有对应的专属动作（DRM 仍走「交用户换源」，直播仍走「重新解析」）。
- **NOT TESTED**：真机上真实触发 `ERROR_CODE_DECODER_*` / `ERROR_CODE_DRM_*` / `ERROR_CODE_BEHIND_LIVE_WINDOW` 的现场（需要能造这些失败的片源或 DRM 内容）；本轮这些路径只有单测证据。
