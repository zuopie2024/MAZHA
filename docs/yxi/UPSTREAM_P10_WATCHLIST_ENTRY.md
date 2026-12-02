# P10 追剧入口行：开机不再把 4 部说成 0 部

## 1. 现场

冷启动后立刻进「我的」：

| 位置 | 显示 |
|---|---|
| 追剧行（第一次） | **关注后看 TMDB 官方播出**（这是「一部都没关注」的空态文案） |
| 点进去的追剧页 | 4 条：缅北电诈覆灭纪实 / 两京十五日 / 指环王：力量之戒 / Amici |
| 返回「我的」之后 | 已关注 4 部 · 官方播出日期 |

也就是说：**数据一直都在，只是这一行先撒了谎**。同一屏的「收藏」行（已收藏 1 部）没有这个问题，所以是追剧这条链自己的问题。

## 2. 根因

`lib/data/watchlist.dart` 里 store 的初值就是空列表：

```dart
class WatchlistStore extends Notifier<List<FollowedShow>> {
  @override
  List<FollowedShow> build() => const <FollowedShow>[];
```

`load()` 是异步读盘。而 `load()` 只有两处调用方 ——
`lib/ui/watchlist/watchlist_pane.dart:40` 与 `lib/ui/watchlist/watchlist_view.dart:43`，
都在追剧页里。`lib/main.dart` 的启动序列加载了订阅、外观、播放设置、字幕设置、
观看历史、单文件站源、收藏、订阅 id……**唯独没有追剧**。

于是入口行拿到的是 `state.length == 0`，而「还没读」和「确实没有」在类型上长得一模一样。

## 3. 修法（三处）

1. **把「读过没有」变成显式状态**（`lib/data/watchlist.dart`）
   - `load()` 拆成 `Future<void> _read()`，`load()` 只负责包一层 `try { await _read(); } finally { markLoaded(); }`；
   - 新增 `class WatchlistLoaded extends Notifier<bool>` 与 `watchlistLoadedProvider`，初值 `false`。
2. **入口行按三态渲染**（`lib/ui/watchlist/watchlist_entry.dart`）

   ```dart
   final bool loaded = ref.watch(watchlistLoadedProvider);
   final int count = ref.watch(watchlistStoreProvider).length;
   final String subtitle = !loaded
       ? '正在读取追剧列表…'
       : (count > 0 ? '已关注 $count 部 · 官方播出日期' : '关注后看 TMDB 官方播出');
   ```

3. **启动时就真的去读**（`lib/main.dart`，第 78 行，紧跟观看历史之后）

   ```dart
   // 追剧列表在启动时就读取：'我的' 页那一行要显示真实关注数，
   // 以前只在打开追剧页时才 load，开机瞬间会把 4 部说成 0 部。
   await container.read(watchlistStoreProvider.notifier).load();
   ```

   第 3 步是关键：只做前两步时，行会永远停在「正在读取追剧列表…」（APK 2330 就是这样，
   截图见 `p10_21`），因为启动序列里根本没人调 `load()`。

## 4. 测试

`test/p10_watchlist_loaded_test.dart` **3 passed**：

| 用例 | 断言 |
|---|---|
| 读盘完成前 | 出现「正在读取追剧列表…」；**不**出现空态文案 |
| 读完之后有 1 部 | `watchlistLoadedProvider == true` 且「已关注 1 部 · 官方播出日期」 |
| 读完之后确实没有 | 空态文案；不再出现「正在读取」 |

写法：`SharedPreferences.setMockInitialValues(...)` + `UncontrolledProviderScope`，
显式 `container.read(watchlistStoreProvider.notifier).load()` 后再 `pumpAndSettle()`。

## 5. 真机

| APK | 结果 |
|---|---|
| **2330** `40,169,644 B` / `255A6166…30C455` | 冷启动先显示「正在读取追剧列表…」，8 秒后仍是它 —— 缺启动加载 |
| **2331** `40,167,620 B` / `E60B1292DF0DE0A0B3ACFACEE599B3155DD7F9F8A5A292FD4F71FB620E3AF778` | 冷启动后追剧行直接是「已关注 4 部 · 官方播出日期」；不再出现空态文案 |

证据：`p10_21_watchlist_loading_2330.png`（加载态）、`p10_22_watchlist_count_after_startup_2331.png`（读完后）。

## 6. 结论

- **PASS**：冷启动瞬间不再把已知的 4 部追剧显示成 0 部；读盘完成前给出「正在读取」而不是空态。
- **PARTIAL**：没有给这一行做骨架屏（只换了文案），加载期间行的排版高度不变；
  `watchlistLoadedProvider` 只是布尔，没有区分「读取失败」。
- **NOT TESTED**：磁盘读到损坏 JSON 时的用户可见反馈（`_read()` 里 `FormatException` 归零，与真空态仍不可区分）。
