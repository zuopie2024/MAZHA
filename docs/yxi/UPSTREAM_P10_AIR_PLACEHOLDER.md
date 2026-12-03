# P10 · 追剧行把「还没查」说成「没有安排」

## 1. 现场

追剧页（`我的 → 追剧`）四行都写着同一句 **「暂无官方播出安排」**：

| 剧 | 改前 |
| --- | --- |
| 缅北电诈覆灭纪实 | 暂无官方播出安排 |
| 两京十五日 | 暂无官方播出安排 |
| 指环王：力量之戒 | 暂无官方播出安排 |
| Amici | 暂无官方播出安排 |

可这四行其实分两种情况，数据模型里本来就能分开（`FollowedShow.airCheckedAt`：0 = 还没查过，
> 0 = 查过但 TMDB 没给下一集）。UI 把两者糊成了一句，用户没法判断「是还没查，还是确实没有」。

这和 P10 早先修过的「我的 → 追剧 把 4 部说成 0 部」是同一类错误：**拿「还没读」冒充「确实没有」**。

## 2. 修法

新增 `lib/ui/watchlist/air_placeholder.dart`：

```dart
String airPlaceholder({required int airCheckedAt}) {
  if (airCheckedAt <= 0) {
    return '还没查询播出信息';
  }
  final DateTime at = DateTime.fromMillisecondsSinceEpoch(airCheckedAt);
  final String mm = at.month.toString().padLeft(2, '0');
  final String dd = at.day.toString().padLeft(2, '0');
  final String hh = at.hour.toString().padLeft(2, '0');
  final String mi = at.minute.toString().padLeft(2, '0');
  return 'TMDB 暂无下一集 · 上次查询 $mm-$dd $hh:$mi';
}
```

两处追剧列表（`watchlist_view.dart` 的 `_FollowRow`、`watchlist_pane.dart` 的 `_FollowRow`）
把硬写的 `'暂无官方播出安排'` 换成这个函数；有下一集时的格式（`S1E24 · 2026-12-02 / 第 24 集`）不动。

## 3. 测试

`test/p10_air_placeholder_test.dart` **4 passed**：

| 用例 | 断言 |
| --- | --- |
| `airCheckedAt = 0` | 输出 `还没查询播出信息`，且**不含**「暂无」 |
| 查过（2026-12-03 09:20） | 以 `TMDB 暂无下一集 · 上次查询 ` 开头，含 `12-03 09:20` |
| 个位数月日时分（2026-01-05 07:03） | 含 `01-05 07:03`（补零） |
| 负数时间戳 | 按「还没查询」处理，不抛异常 |

## 4. 真机（APK 2345 `40,191,424 B` / `SHA256 DB3B24C1E92472EAD0689F4BAFC1274EDB3B8968BD03B1D595A3EAFA4859B373`）

追剧页四行现在各自带着真实查询时间：

```
缅北电诈覆灭纪实   TMDB 暂无下一集 · 上次查询 12-03 01:08
两京十五日         TMDB 暂无下一集 · 上次查询 12-03 05:45
指环王：力量之戒   TMDB 暂无下一集 · 上次查询 12-02 17:06
Amici             TMDB 暂无下一集 · 上次查询 11-30 14:07
```

证据 `p10_33_watchlist_air_timestamps_2345.png`；有下一集那一档的对照
`p10_34_watchlist_has_air_row_2345.png`（`S1E24 · 2026-12-02` + `第 24 集`，格式未变）。

## 5. 结论

- **PASS**：「查过但没有」这一档现在会写明「TMDB 暂无下一集」并给出查询时间；
  「从没查过」单独一句「还没查询播出信息」。
- **NOT TESTED**：「从没查过」这一档在真机上没截到——本机四部都已有 `airCheckedAt`
  （关注后每次都查过）。这一档目前只有单测覆盖，如实记录，不假装有真机图。
- 仍 **PARTIAL**：追剧页没有「上次查询」的手动刷新入口之外的重试策略（右上角刷新按钮已有），
  也没有「距下一集还有几天」的倒计时（P10 口径是「不预测」，保持不预测）。

## 6. 2026-12-03 追加：刷新失败也要说清楚（部分失败以前一声不响）

同一条线上的第二个谎报点。追剧页右上角「刷新播出信息」原来是：

```dart
_failed = failures > 0 && failures == shows.length;   // 旧
```

只有**四部全灭**才弹横幅。三部没查成功、只更新了一部时，页面不会给任何提示——
用户会以为「已经刷新过了」。本轮把它抽成纯函数并补上部分失败的文案：

```dart
AirRefreshOutcome airRefreshOutcome({required int refreshed, required int failures}) {
  if (failures <= 0) return const AirRefreshOutcome(failed: false, detail: '');
  if (refreshed <= 0) return const AirRefreshOutcome(failed: true, detail: '');  // 全灭：标题已说明
  return AirRefreshOutcome(failed: true, detail: '$refreshed 部已更新，$failures 部没更新');
}
```

横幅文案仍是「播出信息没能全部更新」，冒号后按档追加：全灭不追加（标题够了）、
部分失败写「N 部已更新，M 部没更新」。

### 6.1 与「上次查询」时间戳的关系

刷新失败时**不写** `airCheckedAt`，所以四行保持原来的时间（`12-03 01:08` 等）；
只有真的拿到 TMDB 结果才 `applyAir(...)`。真机 APK 2348 点刷新后：
横幅出现、四条时间戳一字不变 —— 没有把失败写成成功。

### 6.2 测试与真机

| 项 | 结果 |
|---|---|
| `test/p10_air_refresh_outcome_test.dart` | **4 passed**（全成功不弹 / 全灭不堆废话 / 部分失败写清数字 / 单条失败不写「0 部已更新」） |
| 回归 `p10_air_placeholder` + `p10_watchlist_loaded` | 合跑 11 passed |
| 真机 APK 2348（全灭分支） | 横幅「播出信息没能全部更新」，四条时间戳不变，`p10_38_watchlist_refresh_failed_banner_2348.png` |
| 真机 APK 2349（同一分支回归） | 同上，`p10_39_watchlist_refresh_all_failed_2349.png` |

**真机未覆盖**：部分失败分支（今天 TMDB 接口整体不可达，四部必然全灭，造不出
「三部成功一部失败」的真实场景），这一档只有单测。如实记，不假装截过图。
