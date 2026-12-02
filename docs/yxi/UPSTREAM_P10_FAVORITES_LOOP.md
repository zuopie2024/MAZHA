# P10 收藏：加、重启不倒、跨订阅仍在、从列表取消 —— 一条闭环走完

## 1. 本轮验的是什么

收藏的数据层（`lib/data/favorites.dart` 的 `FavoritesStore` / `favorite:<site>:<vod>` 身份）
与页面（`lib/ui/favorites/favorites_view.dart`）早就有了，但从没在**真机 + 真实订阅**上把头尾走通：
点 ♡ 之后「我的」那一行会不会变、"收藏"页能不能点开、杀进程重启后还在不在、
换一条订阅会不会被藏起来、在收藏页里取消之后列表与计数是否一致。

## 2. 真机走过的路径（APK 2334/2335，公网订阅 `http://www.xn--sss604efuw.cc/tv`）

| 步骤 | 观察 | 证据 |
| --- | --- | --- |
| 详情页点 ♡ | 心变实心触发色，日志 `DETAIL favorite result=FavoriteToggle.added site=AiDj vod=7699699228624309272 scope=sub` | — |
| 回「我的」 | 收藏行从 `已收藏 1 部` → **`已收藏 2 部 · 点开回看`** | `p10_23_favorite_count_two_2334.png` |
| `adb shell am force-stop` 后冷启动 | 仍 `已收藏 2 部`；继续观看卡片也还在（`异界争雄录 · 第2集 · 还剩 1 分钟`） | `p10_24_favorite_survives_restart_2335.png` |
| 进「收藏」页 | 标题 `收藏 · 2`，两条各自带站源标签与收藏日期（`AiDj 收藏于 2026-12-03` / `玩偶 收藏于 2026-12-02`） | `p10_25_favorites_page_two_2334.png` |
| 点第一条 | 打开同一部片的统一详情（标题/简介/选集 265 都在），返回回到收藏列表 | — |
| 在收藏页点实心心取消 | 该行消失、标题变 `收藏 · 1`；数据与同步里的「收藏 2 条」同步变 1 条 | `p10_26_favorites_after_remove_2334.png` |
| 切到 468 站的另一条订阅（`cdn.jsdelivr.net/gh/25175/tvyuan@master/tvbox_multi.json`，解析 15.8 s） | 「我的」仍显示 `已收藏 1 部` —— **收藏不按当前订阅过滤**；跨订阅靠卡片上的「来源」区分 | `p10_27_favorites_across_subscription_2335.png` |

第 7 条值得写清楚，因为它和 `docs` 里「收藏身份迁移」那段容易读混：
**身份**带订阅作用域（`favorite:<订阅id>:<site>:<vod>`，避免两条订阅提供同一站点时互相删掉），
但**列表不过滤** —— 用户在 A 订阅里收藏的片，换到 B 订阅仍能在「收藏」页看到并点开（能否播放取决于 B 里有没有那个站源）。
这是有意的：收藏是"我想回看"，不是"这个订阅里的片单"。

## 3. 本轮改的一处代码

在收藏页取消收藏时**没有日志**（详情页那颗心会打 `DETAIL favorite result=…`），
出问题只能靠肉眼截图比对。`lib/ui/favorites/favorites_view.dart` 的 `_remove` 补一行同口径日志：

```dart
sourceLog(
  'DETAIL favorite result=FavoriteToggle.removed site=${favorite.siteKey} '
  'vod=${favorite.vodId} from=favorites_page',
);
```

`from=favorites_page` 用来区分"在详情页取消"与"在收藏页取消"两条来源；
用户可见的反馈（`AppFeedback.info('已取消收藏：…')`）保持不变。

## 4. 踩坑记录（省下一轮时间）

- **一旦离开 App 去过系统设置页（比如被带去开"所有文件访问"），回来之后所有 `input tap` 都会静默失效**
  —— 界面还是那一帧，但触摸不再进入 Flutter。判定方法：连续点两三个**必然有反应**的控件（返回箭头、行内按钮）都毫无变化，
  且日志没有任何新行。修法：`am force-stop` + `am start` 重新进 App 再操作。
- 订阅行的「切换」是点**整行**（不是铅笔/垃圾桶）；切换成功后日志是
  `SOURCE_02_ACTIVE ready key=src_xxx sites=51 gen=2`，要等它出现再截图，否则看到的是上一套站源的数字。
- 页面里 Hero 卡（订阅源入口）在横条之上，闹钟弹窗会盖住它 —— 先 `停止` 再点。

## 5. 结论

- **PASS**：收藏 → 计数 +1 → 杀进程重启仍在 → 收藏页可点开回详情 → 在收藏页取消后计数与列表同步；
  收藏跨订阅保留，卡片带「来源」。
- **PARTIAL**：收藏页不能按站源筛选/搜索；没有"全部取消"；收藏页内取消动作此前无日志（本轮已补）。
- **NOT TESTED**：收藏上限（几千条）时的列表性能与 `favorites.v1` 迁移；同一部片在两个站源各收藏一次后的去重展示；
  收藏页在 369dp 折叠外屏与 2.0 字号下的行内布局。
