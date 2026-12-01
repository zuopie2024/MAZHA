# P8d：字幕引擎（解析 / 解码 / 偏移 / 回写）

> 目标链：P8 要求「字幕、音轨、音效」。音轨已有（`lib/ui/player/controller/player_tracks.dart` 读内核真实轨道），
> 字幕在 MAZHA 里**完全不存在**（全仓 grep `subtitle|srt|caption` 只命中播放页的轨道副标题文案）。
> 本片只做「引擎」，不碰播放页 UI —— 先把可验证的纯逻辑落地，接 UI 留到下一片。

## 1. 上游依据

`C:\pt\up\MisaTV\lib\services\subtitle\subtitle_text.dart`（GPL-3.0，与 MAZHA 同协议）。

逐项对齐的语义：

- 时间码：`HH:MM:SS,mmm` 与 `HH:MM:SS.mmm` 都收；缺小时 `MM:SS,mmm` 也收；认不出**返回 null**（不是 0）。
- SRT：按空行分块，块内找含 `-->` 的行，正文取其后所有行（保留多行）。
- WebVTT：剥掉 `WEBVTT` 头，`NOTE` / `STYLE` / `REGION` 整块跳过，时间行尾部的 `align:start` 等设置忽略。
- ASS/SSA：只取 `Dialogue:` 行，字段 2/3 为起止，末字段为文本，`{\b1}` 这类样式标签剔除、`\N` 转换行。
- 分派：扩展名优先；解析出 0 条时**按内容再嗅探一次**（扩展名会说谎）。
- 偏移：整体 ±秒；完全落到 0 点前的条目丢弃，跨零的钳到 0。
- 回写：`cuesToSrt`，保证能再解析回来。

## 2. 落地

`lib/catvod/subtitle/subtitle_text.dart`：

```dart
class SubtitleCue { final double start, end; final String text; bool contains(double seconds); }
double? parseSubtitleTimecode(String raw);
List<SubtitleCue> parseSrt(String text);
List<SubtitleCue> parseVtt(String text);
List<SubtitleCue> parseAss(String text);
List<SubtitleCue> parseSubtitleFile(String fileName, String text);
List<SubtitleCue> shiftCues(List<SubtitleCue> cues, double offsetSeconds);
String cuesToSrt(List<SubtitleCue> cues);
String cueTextAt(List<SubtitleCue> cues, double seconds);
SubtitleDecode decodeSubtitleBytes(List<int> bytes);   // {text, usedFallback}
```

与上游的一处**有意的差异**：上游 `SubtitleText.decode` 在严格 UTF-8 失败后会用 `charset` 包按 GBK 解码；
MAZHA 目前没有这个依赖，所以这里降级为 Latin-1 单字节映射，并把 `usedFallback = true` 交回调用方
（宁可让 UI 提示「编码可能不准、换一个字幕」，也不静默输出乱码当作成功）。

## 3. 测试

`test/p8d_subtitle_text_test.dart` **15 passed**：

- 时间码 3 条（含「认不出返回 null」）
- SRT 3 条（多行正文、坏块全跳过、`cueTextAt` 左闭右开不双命中）
- WebVTT 1 条（NOTE/STYLE 跳过 + cue 设置忽略）
- ASS 1 条（样式标签剥离、`Comment:` 行不算）
- 文件分派 2 条（扩展名说谎 → 嗅探成功；真 SRT 走扩展名）
- 偏移 1 条（后移 / 前移丢弃 / 跨零钳 0）
- 回写 1 条（`cuesToSrt` → `parseSrt` 往返一致，含毫秒与多行）
- 解码 3 条（UTF-8 BOM、UTF-16LE BOM、非 UTF-8 不抛异常但标记 fallback）

## 4. 结论

- PASS：解析/解码/偏移/回写四类纯逻辑，15 条单测覆盖，含上游语义的边界（坏块不编造、左闭右开、跨零钳 0）。
- NOT DONE：字幕**来源**（assrt 需 token、SubtitleCat 需 HTML 抓取）与**播放页叠加显示**都还没接，
  所以真机上看不到字幕 —— 本片不宣称「播放页支持字幕」。
- 已知限制：GBK 老字幕会被标记 `usedFallback`，而不是被正确解码。

## 5. P8e：字幕源解析（SubtitleCat，免 token）+ 真实抓取夹具

上游 `C:\pt\up\MisaTV\lib\services\subtitle\subtitlecat_provider.dart`（GPL-3.0）用 cheerio 抓
`subtitlecat.com`：`/index.php?search=<kw>` 出结果表，`subs/<id>/<name>.html` 是详情页，
详情页里挑一条 `.srt` 直链下载。这里用正则逐条对齐，**只做解析**（网络层留给调用方注入）。

`lib/catvod/subtitle/subtitlecat.dart`：

```dart
class CatRow { url, name, size, downloads, languages }
class CatLangRow { lang, url }
class CatPick { lang, url, label }
List<CatRow> parseCatSearch(String html);      // 只认 subs/*.html，按 URL 去重
List<CatLangRow> parseCatDetail(String html);  // 只认 .srt，语言取同行第一个 <td>
CatPick? pickCatDownload(List<CatLangRow>);    // 简中 > 繁中 > 中文 > 英文 > 第一条
bool catRelevant(String name, List<String> keywords);  // 关键词 ≥2 字且规范化后包含
```

### 真实抓取夹具（2026-12-01 现场抓，不是手写 HTML）

- `test/fixtures/subtitlecat_search.html`（68,462 B，`search=Inception`，含 40 处 `subs/` 链接）
- `test/fixtures/subtitlecat_detail.html`（159,849 B，含 1 条真实 `.srt` 锚点）
- `test/fixtures/subtitlecat_sample.srt`（167,732 B，真实下载的 UTF-8 SRT）

三条夹具测试：搜索页夹具解析出 >5 条且 `catRelevant` 认得 Inception；详情页夹具解析出 `.srt`
并挑出一条；**真实 SRT 解出 >500 条 cue、首条起点 93.467s、94s 处有文本**。

一条测试期望最初写错（以为「Friends.S01 命中 Animal Friends」是想要的召回），实跑 false 后按
上游语义改正：**只要求整词包含、不做分词召回 —— 宁可少给，不给错片**（改测试不改实现）。

### 测试与产物

- `test/p8e_subtitlecat_test.dart` **13 passed**（解析 4 / 详情与优先级 4 / 相关性 1 / URL 1 / 真实夹具 3）
- `flutter analyze lib` 0 error
- 仍未做：搜索/详情的**网络请求**与**播放页叠加显示**，所以真机还看不到字幕（不宣称 PASS）
## 6. P8f：获取流水线（检索 → 挑语言 → 下载 → 解析）

上游同一套逻辑写在 `subtitle_service.dart` 里并直接持有 http 客户端；这里把网络收成一个注入点
`typedef SubtitleFetcher = Future<SubtitleResponse> Function(String url)`，全部逻辑用离线夹具验证。

`lib/catvod/subtitle/subtitle_service.dart`：

```dart
class SubtitleResponse { status, body, bytes, tooLarge; bool get ok }
class SubtitleException { code, detail }         // 稳定错误码见 SubtitleErrorCode
class SubtitleOffer   { title, language, url, detailUrl, size, downloads }
class SubtitleTrack   { language, cues, sourceUrl, usedFallbackDecode, truncated; textAt(sec) }
class SubtitleService {
  SubtitleService({required SubtitleFetcher fetcher, int maxDownloadBytes = 3MB, int maxCues = 20000});
  Future<List<SubtitleOffer>> search(String keyword);   // 相关性过滤 + 语言/下载量排序
  Future<SubtitleTrack> load(SubtitleOffer offer);      // 下载 + 解码 + 解析 + 上限保护
}
```

稳定错误码：`subtitle-empty-query` / `subtitle-network` / `subtitle-http-status` /
`subtitle-too-large` / `subtitle-no-result` / `subtitle-no-download` / `subtitle-parse-failed`。

`test/p8f_subtitle_service_test.dart` **10 passed**：真实夹具搜到候选、空检索词不发请求、
网络异常与 503 都是 `network`（带状态码）、页面超限 `tooLarge`、详情页无 `.srt` 时 `noResult`、
真实 SRT 解出 >500 条且 94s 有文本、空直链 `noDownload` 不发请求、404 → `httpStatus`、
200 空正文 → `parseFailed`、`maxCues=5` 时截断并标记、同语言按下载量降序。

## 7. P8g：字幕图层（纯展示）

`lib/ui/player/widgets/subtitle_overlay.dart`：

```dart
class SubtitleOverlay extends StatelessWidget {
  const SubtitleOverlay({required this.cues, required this.positionMs,
      this.bottomInset = 88, this.maxLines = 3, this.fontScale = 1, this.textAlign});
}
```

- 位置由外部注入，组件**不订阅播放器**，因此能在 widget 测试里用任意位置渲染；
- 命中空档返回 `SizedBox.shrink()`；`IgnorePointer` 保证不挡手势；
- 半透明底 + 白字 + 阴影，系统文本缩放被钳在 0.8–1.6，避免把画面挡满。

`test/p8g_subtitle_overlay_test.dart` **6 passed**：命中显示、空档不显示、交界左闭右开、
无轨道不渲染文本、`maxLines` 生效、`fontScale=1.5` → 30 且系统 3.0 倍被钳到 1.6。

## 8. 卡在哪：入口位置是产品决定，不擅自破规范

`lib/ui/player/controller/player_hud_actions.dart` 明确写着「**六项**固定顺序，不允许调用方重排」，
且现有测试断言恰好 6 条。要加「字幕」入口有三条路，各有代价：

| 方案 | 代价 |
| --- | --- |
| 加第 7 项 HUD | 直接违反「六项」产品规范，并让既有断言失效 |
| 放进「选集 · 线路」面板 | 语义不符（那是选集/线路），且面板已有固定结构 |
| 设置页「字幕」独立入口（搜索源/语言优先级/字号/延迟） | 最合规，但需要新增页面与状态 |

因此本片**不擅自接线**：服务与图层已就绪并有 16 条测试，接线等入口方案确定后一次做完。