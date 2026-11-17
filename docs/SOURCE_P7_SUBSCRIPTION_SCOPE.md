# 订阅源站点展示绑定（P7 · versionCode 2029）

## 一、需求

换源面板（长按底部「首页」/ 点播源弹出的“切换播放源”）必须**只展示当前选中订阅源的站点**：

- 订阅源选择器即站点列表的筛选入口；
- 切换订阅源后列表立刻换到新源，不得残留上一源的站点；
- 不得把多条订阅源合并后一起铺开；
- 未解析完成显示该源自己的加载态，失败显示该源自己的错误态，**不得回退展示其它源**；
- 没有选中订阅源时给明确的未选择态；
- 后台仍保留全部订阅源的解析数据（首页聚合、全站搜索继续用合并结果）。

## 二、根因

`lib/ui/shell/source_sheet.dart` 原来读的是 `parsedConfigProvider`——这是**全体订阅源合并后的配置**（合并上限 8 条，供首页与聚合搜索使用）。因此：

- 面板天然显示“所有订阅源合并去重后的站点”，与“当前选中源”无关；
- 切换订阅源只影响 `subscriptionListProvider.activeUrl`，面板不会变；
- 解析中/失败时 `AsyncValue` 可能带着上一份 value，列表会停留在旧数据上。

## 三、改动

### 3.1 新增“当前订阅源”配置 provider

`lib/providers/catvod_providers.dart`：

```dart
/// 只解析“当前选中订阅源”自己的配置，供换源面板等“按源展示”的界面使用。
/// 与 parsedConfigProvider（全体合并、供首页/搜索）并存，互不替代：
/// 这里失败不会回退到合并结果，界面显示该源自己的错误。
final activeSubscriptionConfigProvider = FutureProvider<ParsedConfig?>((ref) async {
  final active = ref.watch(subscriptionListProvider.select((state) => state.activeUrl));
  final url = active?.trim() ?? '';
  if (url.isEmpty) return null;
  final repository = ref.watch(catVodRepositoryProvider);
  return repository.parse(url).timeout(const Duration(seconds: 45));
});
```

- 依赖 `activeUrl`：切源自动重建；
- 45s 与 `catvod_providers.dart` 里合并解析的超时口径一致（多仓递归 `budget` 默认 25s，外层留余量）。

### 3.2 换源面板改为“按源 + 状态机”

`lib/ui/shell/source_sheet.dart`：

```dart
enum SourceSheetPhase { noSelection, loading, failed, empty, ready }

SourceSheetPhase sourceSheetPhaseOf({
  required String activeUrl,
  required bool loading,
  required bool hasError,
  required int siteCount,
}) {
  if (activeUrl.trim().isEmpty) return SourceSheetPhase.noSelection;
  if (loading) return SourceSheetPhase.loading;   // 必须早于 error/value
  if (hasError) return SourceSheetPhase.failed;
  if (siteCount == 0) return SourceSheetPhase.empty;
  return SourceSheetPhase.ready;
}
```

- `build()` 改为 watch `subscriptionListProvider.select((s) => s.activeUrl)` + `activeSubscriptionConfigProvider`；
- `final bool loading = activeUrl.isNotEmpty && activeConfig.isLoading;`
- `final config = loading ? null : activeConfig.value?.config;` —— 这一行是“不残留旧源”的关键：切源瞬间 `AsyncValue` 会带旧 value 处于 loading，此时把 `config` 置空，宁可显示加载态；
- 副标题按状态：`未选择订阅源` / `正在解析当前订阅源…` / `当前订阅源解析失败` / `共 N 个站点 · 仅当前订阅源`；
- 空/加载/错误态统一由新增 `_SourceSheetStatus` 呈现（标题 + 说明 + 可选动作）；
- 错误态带「重新解析」→ `ref.invalidate(activeSubscriptionConfigProvider)`，只重解析当前源。

### 3.3 增删源/刷新后不残留

`lib/ui/subscription/subscription_view.dart` 的 `_addUrl` / `_useUrl` / `_removeUrl` / 「重新解析」原来只 `ref.invalidate(parsedConfigProvider)`，现在同时 `ref.invalidate(activeSubscriptionConfigProvider)`（4 处），保证面板下次打开是新状态。

## 四、测试

`test/source_sheet_phase_test.dart`（5 例）：

| 用例 | 断言 |
| --- | --- |
| 未选中 | `siteCount=143` 仍返回 `noSelection`，即使上游带旧错误 |
| 切源加载中 | `loading=true` 且带旧 value（`siteCount=100`）返回 `loading`，不是 `ready` |
| 加载优先于错误 | `loading=true, hasError=true` → `loading` |
| 解析失败 | `hasError=true, siteCount=143` → `failed`（不拿旧站点冒充） |
| 成功但空 / 有站点 | `empty` / `ready` |

相关套件：`flutter test test/source_sheet_phase_test.dart test/subscription_crawl_test.dart test/subscription_test.dart` → **32 passed**。

`flutter analyze lib --no-pub` → **242 issues / 0 error**（新增 2 条 info 属既有风格项）。

## 五、真机验证（W25 / SM-W9025，内屏）

| 步骤 | 结果 | 证据 |
| --- | --- | --- |
| 选中「饭太硬」 | 面板副标题「共 49 个站点 · 仅当前订阅源」，列表为豆豆/我的云盘/玩偶哥哥… | `p7_sheet_active_49.png` |
| 切到 `tvbox.xn--4kq62z…top` | 「共 100 个站点 · 仅当前订阅源」，列表换成【免费分享】/配置\|中心/花卷\|4K… | `p7_sheet_active_100.png` |
| 切到多仓 `tvbox_multi.json` | 解析中先显示加载态（无旧列表），完成后「共 214 个站点 · 仅当前订阅源」，列表换成搜索\|豆瓣/配置\|中心/本地\|视频… | `p7_sheet_loading_switch.png`、`p7_sheet_active_multi.png` |
| 切回「饭太硬」 | 「共 49 个站点」+ 原列表恢复 | `p7_sheet_back_to_a.png` |
| 强杀进程后重启 | 仍是 49 个站点、选中态保持 | `p7_sheet_after_restart.png` |

同一时刻「我的」页 hero 显示的是**合并结果**（190 / 347 / 484 站，随抓取轮次变化），与面板的 49 / 100 / 214 明确不同 → 证明面板不再展示合并结果，合并数据仍保留给首页与搜索。

未覆盖：

- **真实网络失败态**：三份订阅在设备上当前都能解析成功，无法自然复现“切到 B 后 B 失败”；该分支由单测（`hasError → failed`）与代码路径保证，真机标 NOT_TESTED。
- 外屏（合盖小屏）未测，标 NOT_TESTED。
- 录屏未做，用**同一会话的连续截图**替代（四态各一张）。

## 六、构建与提交

- APK：`build/app/outputs/flutter-apk/app-release.apk`
  - size `18,447,860 B`
  - SHA256 `F7F50B5994DDD4BCDFB60B157AAEAA910E7AB365E794B41FDDABC59CC3665F05`
  - `versionCode=2029`、`versionName=0.1.0`
  - 装机时间 `2026-11-17 17:31:57`（`adb install -r --user 0` → Success）
- 保护范围：`git diff --stat 2692892 -- android spider pubspec.yaml` → 仅 `pubspec.yaml` 上批遗留的 1 行（`flutter_secure_storage`），`android/`、`spider/` 0 改动。
- 基线：`HEAD=cde365e`（versionCode 2028）。

## 七、下一步

本批只改展示绑定，未触碰抓取、聚合搜索与运行时。下一批按用户任务书继续：Spider 实例化失败归因（82 条 `IllegalStateException`）、任务生命周期与安全释放（`abandoned-running`）、DRPY3 真实样本接入、headers 对照实验、storeHouse 索引语义。
