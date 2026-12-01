# P5 第一块：剧集标题归一化与「按真实集号」映射（移植自 MisaTV）

- 上游：`yagami-hue/MisaTV`（GPL-3.0），`lib/services/matching/episode_normalizer.dart`
- 移植方式：**轻量适配**（正则与判定顺序逐段对齐；去掉对 `text_key.dart` 的依赖，自带最小 `normalizeWidth` / `parseChineseNumber`）
- 落地：`lib/catvod/episode_normalizer.dart`、`test/p5_episode_normalizer_test.dart`（12 条）

## 1. 为什么要移植这块

详情页此前是「第 i 条 ↔ 第 i 集」的硬映射（`stillForEpisode(seasonInfo, i + 1)`）。只要站源出现下面任一情况，剧照、集号、集名就会整体错位：

- 集名带 `S02E05` / `EP05`，而不是纯序号；
- 站源从第 11 集开始排（更新中的连载源很常见），下标 0 其实是第 11 集；
- 综艺用日期集（`2024-05-10期`），日期里的数字被当成集号；
- 集名是 `更新至22集`、`第05集 决战`、`SP01 特别篇`。

上游这段解析器就是为这些形态写的，逻辑成熟、无 IO 依赖，适合直接搬。

## 2. 解析能力（与上游一致）

| 形态 | 提取结果 |
| --- | --- |
| `[4K] 庆余年.S02E05` | season 2 / episode 5 |
| `EP05`、`EP05-06连播` | episode 5 / 5–6 区间 |
| `第05集 决战`、`第十二集`、`第一百零五集` | 5 / 12 / 105 |
| `斗罗大陆 第2季 第18集` | season 2 / episode 18 |
| `更新至22集` | 22 |
| `2024-05-10期 第12期` | `dateOrdinal=20240510` + episode 12 |
| `SP01 特别篇` | `isSpecial=true` / 1 |
| `2024`（裸年份） | **不当作集号** |
| `[190MB] S01E32_4K.mp4` | 32 |

## 3. 移植时修掉的两个真实 bug

1. **汉字数字错位一位**：上游用「在 `零〇一二三四五六七八九` 里取下标 % 10」，而 `零`/`〇` 占两个位置，`十二` 会被算成 **13**。改成显式 `Map<String,int>` 后 `十二=12`、`一百零五=105`。
   这条是测试逼出来的（`Expected: <12> Actual: <13>`），不是推测。
2. **`SxxExx` 后接非空格就解析失败**：正则尾部是 `\b`，而 `S01E32_4K` 的 `32` 后面是 `_`（word 字符），边界不成立 → 集号丢失。改成 `(?=$|[^0-9])` 后 `[190MB] S01E32_4K.mp4` 能取到 32。

## 4. 接入点（两处）

`lib/ui/detail/detail_episode_media.dart`

```dart
int episodeNumberOf(List<String> names, int index) {
  final int? parsed = normalizeEpisodeInfo(names[index]).episode;   // 集名优先
  return (parsed != null && parsed > 0) ? parsed : index + 1;        // 解析不出来退回下标
}
```

- 「查看集数」抽屉：行号由 `i + 1` 改 `episodeNumberOf(widget.episodeNames, i)`，剧照按同一集号取；
- 详情页横向选集条：先算 `stripNames`，同样按 `episodeNumberOf(stripNames, i)` 取集号与剧照。

站源集数仍是唯一真相：`playable = number <= total`，超出站源集数的行依旧灰显「站源无此集」，**不会因为解析出更大集号就凭空生成线路或集数**。

## 5. 测试与产物

- `test/p5_episode_normalizer_test.dart` **12 passed**（编码形态、汉字数字、季集同现、更新至、日期集、特别篇、裸年份、文件名、标题清理、解析失败返回 null、全角数字）
- 详情相关五套测试合计 **43 passed**；`flutter analyze lib --no-pub` **0 error**（297 issues 均为 warning/info）
- APK **2199**：`39,190,114 B` / `SHA-256 E9E752DDAB41AC7FE70D1EC64F40EFD14D4EAE7C25D4D3EC2BBBA95C4167BF3F`，装机 Success；真机打开《寻色中国2》详情，选集 1/2 与剧照正常（`docs/evidence/upstream_p5/p5_1_detail_episode_numbering_2199.png`）

## 6. 未覆盖

- **真实「从第 11 集起排」的站源**没在手头订阅里出现，该场景只有单测覆盖，真机证据为 **PARTIAL**；
- 归一化只用于展示映射，尚未用于弹幕匹配与跨源同集判断（上游还有这两处用途），标 **NOT TESTED**。
