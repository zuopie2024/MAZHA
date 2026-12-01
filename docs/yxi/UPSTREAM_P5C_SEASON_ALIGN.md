# P5c：跨源「季 + 集」对齐（上游 `episode_normalizer` 的季信息用起来）

## 1. 问题（P5b 遗留）

P5b 的换源对齐只看**集号**：`alignedEpisodeIndex(names, episode)`。

真机上真正会错位的场景是多季作品：

| 场景 | P5b 行为 | 后果 |
| --- | --- | --- |
| A 源 `S02E08`，B 源 `S01E08` | 把两集当同一集 | 换源后跳到**别的季**的第 8 集 |
| A 源 `S02E08`，B 源只有 S01 的 1–10 集 | 命中 B 源第 8 条 | 静默换了季，用户以为还是第 2 季 |

站源的集名里本来就带季（`S02E08`、`第二季 第08集`），`normalizeEpisodeInfo` 也早就解析出
`season` 字段——缺的是把它用在换源这一步。

## 2. 规则（`lib/catvod/episode_align_season.dart`）

```dart
int? indexOfSeasonEpisode(List<String> names, {int? season, required int episode});
int? alignedSeasonEpisodeIndex(List<String> names, {int? season, required int episode});
```

按优先级：

1. **季与集都对上** → 命中；
2. **两边都没有季信息** → 等价于 P5b，按集号命中；
3. **只有一边有季**（A 源写 `S02E08`、B 源写 `第8集`）→ 命中，因为 B 源没有可比的季，
   强行拒绝会让绝大多数单季站源失去对齐能力；
4. **两边都有季但对不上** → 返回 `null`，**不换到别的季去**，由调用方如实提示；
5. 目标源该位置本身解析不出集号 → 保守回退 `episode - 1`（与 P5b 一致）；
6. 目标源该位置解析出**别的**集号 → 不回退，返回 `null`。

关键取舍：**宁可「没定位」也不要「定到别的季」**。选集保持未选中比跳到错集代价小得多。

## 3. 接入

`lib/ui/detail/unified_detail_view.dart`：

- `_selectResource(int index)` 改调 `alignedSeasonEpisodeIndex(names, season: watchedSeason, episode: watched)`；
- 新增 `int? get _currentSeason`（读当前播的那一条的季号，没点过集就是 null）；
- 文案不变：命中「已切源并定位到第 N 集」，未命中「新源里没有第 N 集，选集保持未选中」。

## 4. 测试

`test/p5c_episode_season_align_test.dart` **9 passed**（纯函数，覆盖上表 1–6）：

- `S01E08 / S02E08 / S02E09` 里 `season:2, episode:8` → 下标 1（不串季）；
- 无季信息 → 退化为集号；
- 只有一边带季 → 仍命中；
- 目标源只有 S01 → `season:2, episode:8` 返回 null；
- 目标源该位置是 `[A] x.mp4`（解析不出集号）→ 回退到下标；
- 目标源该位置是 `第05集`（解析出别的集号）→ 不回退；
- 超出集数 → null；无季时行为与 P5b 完全一致。

一处测试数据修正：最初用 `[2.1GB] a.mp4` 当「解析不出集号」的样本，实际 `normalizeEpisodeInfo`
把 `2` 当集号解析了出来（旧噪声表对这串不生效），于是「精确命中下标 0」。换成
`[A] x.mp4 / [B] y.mp4` 才是真正的无集号样本 —— **改测试不改实现**。

## 5. 验证

- `flutter analyze lib --no-pub`：**0 error / 308 issues**（与基线一致）；
- `p5c_episode_season_align_test` + `p5_episode_align_test` + `p5_episode_normalizer_test` +
  `detail_scroll_tap_test` 合计 **35 passed**；
- 全量 `flutter test --no-pub`：**1429 passed / 18 failed**（18 = 仓库既存失败，与基线同集）；
- APK **2250**：`39,914,668 B` / `SHA256 E6B72F1E04FA54107897B77D02D6E2C1B67F824C63E29423BC574EE0FED5B84E`，
  `adb install -r` Success，启动正常（首页/搜索/详情/播放均无异常）。

## 6. 结论

- **PASS**：跨源季+集对齐的规则实现并接入换源路径，9 条纯函数单测覆盖全部判定分支；
- **PASS**：无季信息时行为与 P5b 完全一致（不可回归）；
- **PARTIAL**：真机端到端未覆盖「A 源 S02E08 → B 源只有 S01」这条路径 —— 本机订阅里
  《指环王：力量之戒》虽有 4 个源，但它们的 `选集` 全是 0（无可播放集），
  进入详情页时 `_playingIndex` 恒为 -1，换源分支根本不会触达；
- **NOT TESTED**：跨季换源后的播放起点、以及「季号写在 `vodPlayFrom`（线路名）而不是集名」
  的作品（当前只用集名里的季）。
