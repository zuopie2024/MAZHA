# P5b：换源后按真实集号对齐（不再「第几条对第几条」）

## 1. 问题

换源时 MAZHA 之前只换「第几个命中项」，选集下标沿用旧的 `_playingIndex`：

- A 源给出 `第1集…第8集`，用户看到第 8 集；
- 切到 B 源（集名是 `[2.1GB] 01.mp4`、`S01E02` 混排，或缺第 3 集）时，同一个下标可能指向完全不同的集，甚至越界。

上游 MisaTV 用 `lib/services/matching/episode_normalizer.dart` 把集名归一化成集号，再按集号对齐；本块复用 P5a 已移植的 `lib/catvod/episode_normalizer.dart` 做同样的事。

## 2. 新增

`lib/catvod/episode_align.dart`（纯函数，零 UI 依赖）：

```dart
int? indexOfEpisode(List<String> names, int episode);     // 真实集号 == episode 的下标
int? alignedEpisodeIndex(List<String> names, int episode); // 先按集号；该位置解析不出集号才回退到 episode-1
```

两条硬规则：

1. **找不到就返回 null**，调用方保持原状，绝不猜；
2. 回退只允许在「那个位置的集名本身解析不出集号」时发生 —— 只要它能解析出不同集号，就不动。

## 3. 接入

`lib/ui/detail/unified_detail_view.dart`：

- 新增 `int? get _currentEpisodeNumber`（当前选中集的真实集号）、`List<Episode> _episodesOf(AggregateHit hit)`。
- `_selectResource(int index)` 里：换源前记 `watched`，换源后取新源集名列表，`alignedEpisodeIndex(names, watched)`：
  - 命中 → `setState(_playingIndex = aligned)` + 胶囊「已切源并定位到第 N 集」；
  - 未命中（新源没有这一集）→ 不改选中，胶囊「新源里没有第 N 集，选集保持未选中」。

**不生成任何新源里不存在的集**，也不改站源返回的选集顺序。

## 4. 测试

`test/p5_episode_align_test.dart` **7 passed**：

- 标准「第N集」命中；
- 不同命名风格混排（`S01E01` / `第02集 更新` / `S01E03` / `04 完结`）按集号命中；
- 站源缺集返回 null；
- 集名解析不出集号时允许保守回退；
- 该位置能解析出不同集号时绝不回退；
- 越界 / 非法输入返回 null；
- 带体积前缀（`[2.1GB] 03.mp4`）解析不出集号 —— 明确记为已知限制，对齐层不猜。

相关测试合计 **30 passed**（含 `p5_episode_normalizer_test`、`detail_episode_media_test`、`detail_scroll_tap_test`）。

## 5. 产物

- `flutter analyze lib --no-pub`：**0 error**（297 issues 均 warning/info）
- APK **2201**：`39,214,902 B` / `SHA-256 AA8719AFD6C9A376C24601CD275ED25BE2F3F47F157AAC030B377D92C1E93D30`，装机 Success

## 6. 如实标注

- **真机端到端 PARTIAL**：本机订阅里当前命中的作品只有单一源（`光影 | 不卡`），`换源` 段不可点，无法在真机走「A 源第 8 集 → 切 B 源」的完整路径；逻辑由 7 条单测覆盖。
- 未覆盖：跨源**季**对齐（S02E08 ↔ 第 8 集）目前只按集号，不区分季 → NOT TESTED。
