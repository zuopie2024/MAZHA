# P4 · 分类筛选项（filters）与 SectionHeader 让开浮条

日期：2026-12-02　版本：APK 2300

## 1. 上游依据

FongMi 的 `categoryContent(tid, page, quick, filters)` 第四个参数就是首页 `class` 里同 id 的
`filters`（类型/地区/年份/排序等），站点用它做二级筛选。MAZHA 之前只算三参（`tid`、`page`、
是否快选），所以带筛选项的站源在分类页永远只能翻页，筛不了。

上游口径：

- `C:\pt\up\FongMi\app\src\main\java\com\fongmi\android\tv\api\loader\JsLoader.java` 里
  `categoryContent(tid, page, quick, filters)`；
- 首页返回 `{"class":[{"type_id":"..."}], "filters":{"<type_id>":[{"key","name","value":[{"n","v"}]}]}}`。

## 2. 落地

| 位置 | 改动 |
| --- | --- |
| `lib/catvod/js/js_site_client.dart` | `category(tid, {page = 1, filters = const {}})`，第四个参数按 `Map<String,Object?>` 传给脚本 |
| `lib/catvod/catvod_repository.dart` | `_categoryWithJsSite(site, tid, page, {filters})` 透传，日志加 `filters=<条数>` |
| `lib/ui/home/home_view.dart` | `CategoryListView.filters`、`CategoryStrip.filters`、`_FilterBar` / `_FilterChip`、`_selected` + `_reload()`（切换筛选清空列表从第 1 页重拉）、`SectionHeader` 让开浮条 |
| `lib/ui/site/site_view.dart` | `_SiteBody` 把 `home.filters[category.typeId]` 传给 `CategoryStrip` |

分类页只在 `widget.filters` 非空时画筛选条；筛选项全部来自首页，代码里没有写死任何分类名或取值。

### SectionHeader 让开浮条

真机（707dp 竖挂浮条）上「自检分类」右侧的「更多」被浮条压住，看得见点不到。修法：

```dart
final double gutter = DockGutterScope.of(context);
final double rightPad = gutter > 0 ? gutter + 20 : 16;
padding: EdgeInsets.fromLTRB(16, 18, math.max(16, rightPad), 10)
```

+20 是因为浮条的可点区域比视觉宽度更宽：只让到边缘时点击仍会落进浮条命中区，
按钮在真机上「按了没反应」（widget 测试里是过的，因为测试环境没有浮条）。

## 3. 自检夹具

`C:\pt\jsdemo`（本地 8899，通过 `adb reverse tcp:8899 tcp:8899` 暴露给真机）：

- `/api/home` 增 `"filters": {"demo": [{"key":"area","name":"地区","value":[{"n":"不限","v":""},{"n":"大陆","v":"cn"}]}]}`；
- `/api/list?tid=&page=&area=`：带 `area` 回「筛选片 cn」，不带回「分类片 1」；
- `spider.js` 的 `categoryContent(tid, page, quick, filters)` 把 `filters.area` 拼进 URL。

## 4. 测试

| 文件 | 条数 | 覆盖 |
| --- | --- | --- |
| `test/p4_category_filters_test.dart` | 2 | 有/无筛选项的渲染；点「大陆」→ `filters {'area':'cn'}` 且 `page==1`；再点一次取消 |
| `test/p4_js_category_filters_test.dart` | 2 | 真实 QuickJS：`filters` 到脚本第四参，URL `/api/list?tid=movie&page=2&area=cn&year=2026`；无筛选传空表 |
| `test/p4_category_strip_more_test.dart` | 1 | 点「更多」进分类页且筛选项随之带过去 |
| `test/p11_section_header_gutter_test.dart` | 1 | gutter 0/96 时标题行右边界 |

合计 **6 passed**；`flutter analyze lib` 0 error；全量 `flutter test --no-pub` **1528 passed / 18 failed**
（18 条与基线同集：`app_smoke`、`l10n_coverage`×2、`l10n_keys`、`player_tracks` 编译、`source_health_*`×10、
`vertical_dock_geometry`×2）。

## 5. 真机取证（SM-W9025，1856×2160 / 420dpi）

| 图 | 内容 |
| --- | --- |
| `docs/evidence/upstream_p4/p4_35_section_header_more_clear_of_dock_2300.png` | 站源页「自检分类」右侧「更多」已从浮条下让出 |
| `docs/evidence/upstream_p4/p4_36_category_filter_bar_2300.png` | 分类页顶部筛选条：`地区 不限 大陆` |
| `docs/evidence/upstream_p4/p4_37_category_filter_area_cn_result_2300.png` | 点「大陆」后：芯片高亮、列表换成「筛选片 cn」（角标 `地区=cn`） |
| `docs/evidence/upstream_p4/p4_38_category_filter_log_2300.txt` | 日志三跳 |

日志原文：

```
SOURCE_03_C js.home site=demo_js categories=1 list=2 fetches=1
SOURCE_03_C js.category site=demo_js tid.len=4 page=1 filters=0 hits=1 fetches=2
SOURCE_03_C js.category site=demo_js tid.len=4 page=1 filters=1 hits=1 fetches=3
```

`filters=0 → filters=1` 这一跳就是「点大陆」把筛选值送进脚本的证据，`hits` 与条目也从
「分类片 1」变成「筛选片 cn」。

## 6. 结论

- **PASS**：分类页筛选条按站源声明的 `filters` 渲染；选中值进脚本第四参并在真机换了结果；
  同值再点可取消；切换筛选从第 1 页重拉（不会把新条件拼到旧列表后面）；
  浮条形态下「更多」可点。
- **PARTIAL**：只验证了一组筛选（单 key、两个值）；多组筛选同时选、以及「筛选 + 翻页」组合
  只有单测覆盖，真机未逐一取证。
- **NOT TESTED**：真实公网站源的 `filters` 形态（有的源把 `value` 写成字符串数组、
  有的用 `ext` 挂参数），本轮只按标准 `[{key,name,value:[{n,v}]}]` 走通。

## 7. 过程踩坑

1. `lib/ui/home/home_view.dart` 与 `lib/ui/site/site_view.dart` 都有 `CategoryStrip` 调用点，真正
   渲染「点播源 → 某站」的是**前者**（`_SiteContentView`）；只改后者真机毫无变化，白跑两轮构建。
2. 用 PowerShell `Set-Content` 回写 Dart 源码或 Markdown 会把非 ASCII 写成非 UTF-8（Dart 文件出现
   118 个非法字节，之后 `edit` 直接报 `invalid UTF-8 text`）；正确做法是 `git checkout --` 还原后
   用 `edit` / `write` 工具重做，不要用 shell 重写源码。
3. 真机点「更多」的命中点在**文字上方**约 20~40px（`TextButton` 的内边距），按文字 bbox 中心点会落空。
