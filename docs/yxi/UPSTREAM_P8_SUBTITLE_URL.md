# P8 字幕：搜不到时能手填直链（外挂字幕真机生效）

## 1. 缺口

字幕链路本来就有（`SubtitleService` 检索 → 下载 → 解码 → 解析，`SubtitleOverlay` 渲染），
但**只有一条入口**：按片名去 SubtitleCat 搜。真机上冷门片/中文片名一搜就是
`subtitle-no-result`：

```
2026-12-03T05:04:17 SUBTITLE fail code=subtitle-no-result detail=kw=自检片 A
```

用户手里明明有 `.srt` 链接（自建片源、朋友给的、别的站下的），却没有地方填 —— 只能放弃字幕。

## 2. 修法

`lib/ui/player/widgets/subtitle_picker.dart`（字幕来源页）底部加一块常驻的「字幕直链」：

```dart
void _submitUrl() {
  final String raw = _urlController.text.trim();
  final Uri? uri = Uri.tryParse(raw);
  final bool schemeOk = uri != null &&
      (uri.isScheme('http') || uri.isScheme('https')) &&
      uri.host.isNotEmpty;
  if (!schemeOk) {
    setState(() => _urlError = '请填 http(s) 开头的字幕直链');
    return;
  }
  setState(() => _urlError = null);
  Navigator.of(context).pop<SubtitleOffer>(
    SubtitleOffer(
      title: uri.pathSegments.isEmpty ? raw : uri.pathSegments.last,
      language: '外挂',
      url: raw,
    ),
  );
}
```

口径：

- **只认 http(s)**：`file://` / 空串一律拦在本地、不发请求、不改当前字幕，错误写在输入框下；
- **扩展名不强制**：`load()` 按文件名推断格式（srt/vtt/ass），推不出来还有通用解析兜底；
- **复用既有下载链**：这里只交出 `SubtitleOffer(url: …)`，下载/解码/解析仍在 `SubtitleService.load()`，
  所以「手填」与「搜到」走的是同一条路，不会长出第二套逻辑；
- `language` 标成 `外挂`，肉眼能分辨这条字幕是用户自己给的，不是字幕站匹配的。

## 3. 验证

### 3.1 单测

`test/p8o_subtitle_url_test.dart` **3 passed**：

| 用例 | 断言 |
|---|---|
| 填 `http://127.0.0.1:8899/sub/demo.srt` → 加载 | 返回 offer：`url` 原样、`language=外挂`、`title=demo.srt` |
| 填 `ftp://example.com/a.srt` → 加载 | 仍停在字幕页、显示「请填 http(s) 开头的字幕直链」、不返回 offer |
| 空输入 → 加载 | 同上（只报错，不返回） |

`flutter analyze lib --no-pub`：0 error。

### 3.2 真机（APK 2329）

夹具新增 `GET /sub/demo.srt`：120 条 cue，每 5 秒一条，正文写「手填字幕 第 N 条（秒）」。

| 步骤 | 结果 |
|---|---|
| 播放《自检片 A》→ 更多 → 字幕来源 | 页面顶部如实报 `subtitle-no-result: kw=自检片 A`，底部出现「字幕直链」输入框 + 加载 |
| 粘贴 `http://127.0.0.1:8899/sub/demo.srt` → 加载 | 日志 `SUBTITLE manual lang=外挂 cues=120 fallback=false truncated=false`，回到播放页 |
| 更多 → 能力信息 | 字幕行从「未开启」变成 **「已取到 120 条（外挂字幕）」** |
| 画面 | 02:15 时画面底部显示 **「手填字幕 第 28 条（135 秒）」**（设置里延迟为「延后 1.0s」，135s 对应第 28 条，时间对得上） |

证据：`p8_21_subtitle_picker_url_entry_2329.png`（入口）、`p8_22_subtitle_status_row_2329.png`（状态行）、
`p8_23_subtitle_overlay_from_url_2329.png`（画面上的字幕）、`p8_24_subtitle_url_log_2329.txt`（日志）。

## 4. 结论

- **PASS**：手填 `.srt` 直链能真正在画面上显示；非法地址被本地拦掉、不发请求；与「搜到」共用同一条下载解析链。
- **PARTIAL**：只支持网络直链，**没有本地文件选择器**（`file://` 与 SAF 都没接）；也没有「最近用过的直链」记忆。
- **NOT TESTED**：`.ass` / `.vtt` 的直链（解析器有单测覆盖，但没在真机上过一遍）；HLS 内嵌字幕（`video_player` 不暴露 subtitle group，仍只能靠外挂）。
