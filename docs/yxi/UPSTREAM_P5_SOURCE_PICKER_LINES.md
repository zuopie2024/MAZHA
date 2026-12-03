# P5 换源菜单：每个源写清「几条线路、几集、当前播哪条」

## 1. 现场

详情页的「换源」菜单以前只有站源名 + 站源备注：

```
自检 JS 源 A
自检样本
```

而播放器顶栏写的是**线路名**（`自检线路A`）。同一个站源可以有多条线路
（本地夹具就是 `自检线路A$$$自检线路B`），用户在菜单里看不到
「这个源有几条线路、现在播的是哪一条」，只能选完进播放器才发现集数对不上。

## 2. 修法

### 2.1 抽一个可单测的纯函数

`lib/ui/detail/source_line_summary.dart`（普通 library，不依赖 widget 层）：

```dart
String switchLineSummary({
  required List<EpisodeGroup> groups,
  String currentFlag = '',
  String remarks = '',
}) {
  final List<EpisodeGroup> lines = <EpisodeGroup>[
    for (final EpisodeGroup g in groups)
      if (g.episodes.isNotEmpty) g,
  ];
  final String note = remarks.trim();
  if (lines.isEmpty) {
    // 站源没给线路：只说备注，绝不编「1 条线路」。
    return note;
  }
  final List<String> parts = <String>[
    '${lines.length} 条线路',
    '${lines.first.episodes.length} 集',
  ];
  final String flag = currentFlag.trim();
  if (flag.isNotEmpty) {
    final EpisodeGroup? hit =
        lines.where((EpisodeGroup g) => g.flag.trim() == flag).firstOrNull;
    if (hit != null) {
      parts.add('当前线路 ${hit.label.trim().isEmpty ? hit.flag : hit.label}');
    }
  }
  if (note.isNotEmpty) {
    parts.add(note);
  }
  return parts.join(' · ');
}
```

三条口径：

- **线路数只数真实线路**（`episodes` 非空的 `episodeGroups`），空线路不算；
- **集数取第一条线路**：各线路集数可能不同，逐条列会撑爆一行宽度，取第一条已足够回答「这是不是一个能看的源」；
- **当前线路只在真的播过、且 flag 真在列表里时才写**，用站源自己的 `label`，不自己造词；没播过就完全不写，避免把「第一条」冒充成「正在播的」。

### 2.2 详情页记住「刚播的是哪条线路」

`lib/ui/detail/unified_detail_view.dart`：

- 新增 `String _currentFlag = '';`（注释写明只服务于换源菜单）；
- 四处起播点写入：`_playFirst()` → `groups.first.flag`；`_playResume(target)` → `target.group.flag`；
  选集缩略图 `onTap` → `firstLine!.flag`；`showEpisodePicker` 的 `onPlay` → `target.flag`
  （那里先把 `group ?? groups.first` 收敛成 `final EpisodeGroup target`，避免 `_currentFlag = (group ?? groups.first).flag` 这种重复取）；
- `ListTile.subtitle` 换成
  `Text(switchLineSummary(groups: widget.hits[i].vod.episodeGroups, currentFlag: i == _selected ? _currentFlag : '', remarks: widget.hits[i].vod.vodRemarks))`
  —— 只有当前选中的那个源才传 flag（其它源没有「当前线路」可言）。

## 3. 验证

### 3.1 单测

`test/p5_source_line_summary_test.dart` **6 passed**：

| 用例 | 期望 |
|---|---|
| 单线路 + 备注 | `1 条线路 · 3 集 · 自检样本` |
| 两条线路（3 集 / 5 集） | `2 条线路 · 3 集` |
| `currentFlag` 命中 | `2 条线路 · 3 集 · 当前线路 B 线路` |
| `currentFlag` 不在列表 | 不出现「当前线路」 |
| 没有线路、只有备注 | 只返回备注；两者都空 → `''` |
| 空线路 + 有线路 | `1 条线路 · 4 集`（空线路不计） |

`flutter analyze lib --no-pub`：0 error（注意：错误行格式是 `error -`，不是 ` error • `，见 §5）。

### 3.2 真机

APK **2328** `40,152,644 B` / `SHA256 87D5123D6FCFA8C08B09A7165B6B3E478DC31CFF2D1FE32CB4412EF7259D7AF8`
（本地夹具 `http://127.0.0.1:8899/config.json` + `adb reverse tcp:8899`，详情来自 `/api/detail` 的
`vod_play_from: "自检线路A$$$自检线路B"`）：

| 步骤 | 屏幕上的字 |
|---|---|
| 进详情 → 点「换源」（未播放过） | `自检 JS 源 A` / `2 条线路 · 3 集 · 自检样本` |
| 播放第 1 集 → 返回 → 再点「换源」 | `2 条线路 · 3 集 · 当前线路 自检线路A · 自检样本` |

同时日志 `history.write … flag=自检线路A … pos=566939 dur=600000` 说明记录的线路名与界面写的一致。

证据 `p5_32_source_picker_line_count_2328.png`、`p5_33_source_picker_current_line_2328.png`。

## 4. 结论

- **PASS**：换源菜单能回答「几个线路、几集、当前哪条」；线路数与集数都来自站源真实数据；没播过时不写「当前线路」。
- **PARTIAL**：只显示**第一条线路的集数**，其它线路集数不同时看不出来（宽度换来的取舍，逐条列要改成可展开）。
- **NOT TESTED**：公网站源里「同名多源 + 每个源多线路」的组合（本地夹具只有一个源两条线路）。

## 5. 踩坑

`flutter analyze` 的错误行是 `error - lib/…`（连字符），此前几轮我用
`Select-String -Pattern " error • "` 统计，永远是 0 —— 实际会漏报。
本轮第一次跑就是这样漏掉了两个错误：

```
error - The method 'switchLineSummary' isn't defined for the type '_UnifiedDetailViewState' …
error - Undefined name '_currentFlag' …
```

换成 `Select-String -Pattern "error -"` 后才看见。**以后统计编译错误一律用 `error -`。**

## 6. 2026-12-03 追加：多条线路集数不同时写区间，不再拿第一条冒充全部

§3 那张表里有一行是错的示范：

| 情况 | 当时的输出 |
| --- | --- |
| 两条线路（3 集 / 5 集） | `2 条线路 · 3 集` |

「3 集」只是**第一条线路**的集数。用户在菜单里看到 3 集，选了第二条发现是 5 集 ——
这一行等于在撒谎。现在改成区间，仍然是站源真实值，只是把「不一致」说出来：

| 情况 | 现在的输出 |
| --- | --- |
| 单线路 3 集 + 备注 | `1 条线路 · 3 集 · 自检样本` |
| 两条线路（3 集 / 5 集） | `2 条线路 · 3–5 集` |
| 两条线路都是 4 集 | `2 条线路 · 4 集` |
| 三条线路（5 / 9 / 7 集） | `5–9 集`（取真实最小/最大，中间的不影响） |
| 没有任何线路 | 空串（调用方不会拼出半句「集」） |

实现：`lib/ui/detail/source_line_summary.dart` 新增

```dart
String episodesLabel(List<EpisodeGroup> lines) {
  if (lines.isEmpty) return '';
  int min = lines.first.episodes.length;
  int max = min;
  for (final EpisodeGroup g in lines) {
    final int n = g.episodes.length;
    if (n < min) min = n;
    if (n > max) max = n;
  }
  if (min == max) return '$min 集';
  return '$min–$max 集';
}
```

`switchLineSummary` 的第二段从 `'${lines.first.episodes.length} 集'` 换成 `episodesLabel(lines)`。

测试 `test/p5_source_line_summary_test.dart` 由 6 条扩到 **10 passed**：
区间（3/5 → `3–5 集`）、集数相同只写一个数（4/4 → `4 集`）、当前线路那行同步改成
`2 条线路 · 3–5 集 · 当前线路 B 线路`、`episodesLabel` 单条 / 三条取最值 / 空列表返回空串。

**结论**：这一条从「拿第一条线路的集数冒充全部」修成区间描述，仍是纯函数、无新增网络或状态依赖。
**本轮没有重新上机点「换源」截图**：这一行的文本完全由这个纯函数产出（UI 只做字符串插值），
上机再点一次只能证明同一个字符串，故如实记为「仅单测 + 既有真机渲染证据 `p5_32` / `p5_33`」，
不假装有成对的改前/改后真机截图。
