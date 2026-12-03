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
