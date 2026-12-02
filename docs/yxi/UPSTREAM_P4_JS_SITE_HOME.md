# P4 · JS 站源首页（homeContent）接通

**日期**：2026-12-02  **APK**：2290  **提交**：见 `git log`

## 1. 现场：点进 JS 站源是一片空白

订阅只有本地自检站（`demo_js` / `demo_js_b`）时，点「点播源」进 `自检 JS 源 A`：

- 页头正常：`自检 JS 源 A` + 副标题 `长按底部「首页」换源`；
- 正文**整页空白**，既没有「推荐」也没有分类条；
- `source_03_b.log` 里**没有任何 home 相关日志** —— 不是取回空数据，是根本没调用。

## 2. 根因

`lib/catvod/catvod_repository.dart` 的 `home(String siteKey)` 是：

```dart
Future<HomeContent> home(String siteKey) =>
    _dispatch(siteKey, 'HOME', () async { … _macCms.home(root) … _api.home(siteKey) … });
```

它**只走内核通道**。而 search / category / detail / player 四跳早就有 `_jsSiteOrNull(siteKey)` → `_xxxWithJsSite` 的进程内 QuickJS 分流。JS 站源（`api` 是 `js:` / `*.js`）在内核通道里跑不动脚本，返回空 `class`/`list`，于是首页按「空内容」渲染 —— 用户看到的就是白页。

判定依据（同一份订阅）：

| 动作 | 现场日志 | 结论 |
| --- | --- | --- |
| 搜索 | `js.search site=demo_js hits=1 fetches=1` | 通 |
| 分类 | `js.category site=demo_js tid=movie page=1 hits=2` | 通 |
| 详情 | `js.detail site=demo_js has=true lines=1` | 通 |
| 播放 | `js.play site=demo_js parse=0` | 通 |
| **首页** | 无任何日志 | **缺分支** |

## 3. 修法

### 3.1 客户端：`lib/catvod/js/js_site_client.dart`

新增 `Future<HomeContent> home()`：

```dart
Future<HomeContent> home() async {
  for (final String action in _kHomeActions) {      // homeContent → home → homeVod
    try {
      final String raw =
          await _engine.invokeWithHttp(action, <Object?>[true], fetcher: _fetch);
      final Object? decoded = _tryDecodeJson(raw);
      if (decoded is! Map) continue;
      final HomeContent home = HomeContent.fromJson(decoded.cast<String, dynamic>());
      if (home.categories.isNotEmpty || home.list.isNotEmpty) return home;
    } on Object {
      continue;                                      // 没这个动作 / 跑失败：换下一个写法
    }
  }
  return const HomeContent();                        // 全都没有：空首页，不编分类
}
```

- 三种首页写法都要认：drpy 系多为 `homeContent(filter)`，也有只写 `home` / `homeVod` 的脚本。
- `_kHomeActions` 在文件末尾单独定义一份（不复用探针里的那份），避免 `js_site_probe.dart ↔ js_site_client.dart` 循环 import。
- 空结果返回 `const HomeContent()`，页面自己显示「这个源没有内容」，**不拿别的源的数据顶替**。

### 3.2 仓储：`lib/catvod/catvod_repository.dart`

`home()` 改成块体，先分流：

```dart
Future<HomeContent> home(String siteKey) {
  final TvBoxSite? jsSite = _jsSiteOrNull(siteKey);
  if (jsSite != null) {
    return _homeWithJsSite(jsSite);
  }
  return _dispatch(siteKey, 'HOME', () async { … 原内核通道逻辑不动 … });
}
```

新增 `_homeWithJsSite`（与 `_searchWithJsSite` / `_categoryWithJsSite` / `_detailWithJsSite` / `_playerWithJsSite` 同构）：

```dart
Future<HomeContent> _homeWithJsSite(TvBoxSite site) async {
  try {
    final JsSiteClient client =
        _jsClients[site.key] ??= await JsSiteClient.open(site: site, cache: _scriptCache);
    final HomeContent home = await client.home();
    sourceLog('SOURCE_03_C js.home site=${site.key} '
        'categories=${home.categories.length} list=${home.list.length} '
        'fetches=${client.fetches}');
    return home;
  } on Object catch (error) {
    sourceLog('SOURCE_03_C js.home site=${site.key} failed=$error');
    rethrow;
  }
}
```

## 4. 测试

`test/p4_js_site_client_test.dart` 扩到 **14 passed**，新增三条首页用例：

| 用例 | 断言 |
| --- | --- |
| `homeContent 带回真实分类与推荐位` | `categories.single.typeName == '电影'`、`list.single.vodName == '首页片'`、`urls.single == '/api/home'`、`fetches == 1` |
| `只写了 homeVod 的脚本也能拿到首页` | 回退到 `homeVod` 拿到 `备用首页`，且 `fetches == 0`（脚本自己就是答案） |
| `三种首页动作都没有时返回空首页` | `categories`/`list` 皆空，不抛异常、不编分类 |

## 5. 真机验证（APK 2290）

`40,117,428 B` / `SHA256 B97F97C16037EA1CB719A6CEBB46F6DE520055584DFD3A9B840451964F657B95`

| 步骤 | 结果 |
| --- | --- |
| 点播源 → `自检 JS 源 A` | 页头 + **「推荐」区出 2 张卡**（自检片 A / 自检片 B，角标 `自检样本`） |
| 同页分类区 | **「自检分类」** 出 2 条，右侧「更多」箭头 |
| 日志 | `SOURCE_03_C js.home site=demo_js categories=1 list=2 fetches=1` |
| 分类自动加载 | `SOURCE_03_C js.category site=demo_js tid.len=4 page=1 hits=2 fetches=2` |

证据：

- `docs/evidence/upstream_p4/p4_33_js_site_home_rendered_2290.png`
- `docs/evidence/upstream_p4/p4_34_js_site_home_log_2290.txt`

说明：卡片海报是占位图，因为自检站的 `vod_pic` 指向不存在的本地图片；**片名、角标、分类都是脚本真实返回**，不是编的。

## 6. 结论

- **PASS**：JS 站源的首页在真机上出「推荐 + 分类」，日志有 `js.home`；分类条继续走 `js.category` 分页；三种首页写法都认；都没有时给空态而不是白页。
- **PARTIAL**：自检站没有真实海报，所以封面加载路径未在本次取证（走的是公共 `VodPosterCard`，其它真站源已验证）；首页 `filters`（筛选项）本次未接 UI。
- **NOT TESTED**：真实公网 JS 站源的 `homeContent` 返回 `filters` 时的筛选交互；首页 20 条以上时的横向性能。
