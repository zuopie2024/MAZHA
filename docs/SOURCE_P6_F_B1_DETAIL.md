# SOURCE-P6-F 第一批：统一详情页分区重排

基线：`main @ c7d5a0b`（P6-E-R2 诊断提交），工作区 clean，订阅「豆豆 | 片单」未改动。

## 1. 改了什么

### 1.1 分区顺序（唯一来源）

新增 `lib/ui/detail/detail_section_order.dart`：

```dart
const List<String> kUnifiedDetailSectionOrder = <String>[
  '演员及人物', '线路与选集', '类型', '制作公司', '猜你喜欢', '资源中心',
];
```

页面按任务书顺序渲染：Hero → 剧情简介 → **演员及人物 → 线路与选集 → 类型 → 制作公司 → 猜你喜欢 → 资源中心**。
`lib/ui/detail/unified_detail_view.dart` 的 SliverList 子节点按此重排，`线路与选集` 现在紧跟在演员之后、直接复用原有 `_SourcePanel`（真实站源线路 + 选集，点击仍进同一播放上下文），没有第二套选集入口。

### 1.2 平台 / 剧照 / 结构化字段收进末尾紧凑信息区

新增 `_CompactInfo`，把原本插在主序中间的 `_ProvidersSection`、`_StillsSection`、`_DetailInfoSection` 合并成一个区块，放在资源中心之后，不再打断 演员 → 线路 → 类型 → 公司 → 推荐 的主线。

### 1.3 资源中心默认折叠

新增 `_CollapsedSection`（默认收起）+ `ResourceCenterState`：

- 收起态只显示一行：「资源中心 / N 个来源 · 当前 <来源名>」+ 展开箭头；
- 点击展开完整资源列表（原 `_ResourceCenter` 全量逻辑不变，仅通过 `showHeader: false` 去掉重复标题）；
- 再次点击收起；资源、线路、选集、播放能力与原来完全一致，没有增加寻找步骤。

## 2. 测试

新增 `test/detail_section_order_test.dart`（7 例）：

| 用例 | 断言 |
| --- | --- |
| 顺序与任务书一致 | 六个分区逐项相等 |
| 分区不重复 | `toSet().length == length` |
| 线路与选集位置 | `indexOf('线路与选集') == indexOf('演员及人物') + 1` 且早于「类型」 |
| 资源中心收尾 | `last == '资源中心'` |
| 资源中心默认收起 | `ResourceCenterState().expanded == false` |
| 展开/收起切换 | 两次 `toggle()` 往返 |
| 摘要文案 | `3 个来源 · 当前 玩偶哥哥`；0 来源时为 `暂无可用来源`（不编造来源名） |

```
flutter test test\detail_section_order_test.dart test\aggregate_search_coverage_test.dart --no-pub
→ +13 All tests passed!
flutter analyze lib --no-pub
→ 219 issues / 0 error
```

## 3. 真机验证（SM-W9025 内屏 1856×2160）

| # | 项 | 结果 | 证据 |
| --- | --- | --- | --- |
| 1 | 演员及人物 → 线路与选集 顺序 | PASS | `p6f_order_top.png`（鬼影战士：演员及人物 → 线路与选集，含「线路 玩偶哥哥┃4K弹幕」「选集 1」） |
| 2 | 类型 → 制作公司 → 猜你喜欢 顺序 | PASS | `p6f_order_lower.png`（动作/惊悚 → Columbia Pictures/Mandalay/Project X → 猜你喜欢真实推荐 6 部） |
| 3 | 资源中心默认折叠摘要 | PASS | 同上，一行「1 个来源 · 当前 玩偶哥哥┃4K弹幕」+ 下箭头 |
| 4 | 点击展开完整资源 | PASS | `p6f_resource_expanded.png`（展开后单条资源：鬼影战士 / 玩偶哥哥┃4K弹幕 / 2026 · 更新至TC超清版 / voddetail/134598.html） |
| 5 | 平台/剧照/结构化字段不再打断主序 | PASS | 详细信息（状态 Released、原始标题 Ghost Soldier）位于资源中心之后 |
| 6 | 无第二套详情页 | PASS | 只改 `UnifiedDetailView`，未新增路由 |
| 7 | 折叠后仍能切线路/选集 | PARTIAL | 展开列表即原 `_ResourceCenter` 逻辑（未改），但本机只有一个来源，切源路径未实测 |
| 8 | 折叠态设备重启后是否记忆 | NOT_TESTED | 当前按任务书「默认折叠」实现，不做持久化 |

补充：本机详情页 `flutter error` 计数为 2（日志中为 TMDB 图片/接口相关既有告警，未新增崩溃、页面未黑屏）；如需我下一步定位可单独列项。

## 4. 构建与装机

| 项 | 值 |
| --- | --- |
| APK | `app-arm64-v8a-release.apk` |
| 大小 | `17,364,235 B` |
| SHA256 | `3D5567B5ECF6DA9F76A9504D38A4019AB85F995ED31706C8E14649A696A7E53D` |
| versionName | 0.1.0 |
| 装机时间 | `2026-11-13 15:43:27` |

## 5. 影响面

- 只动 `lib/ui/detail/unified_detail_view.dart` 与新增 `detail_section_order.dart`、测试文件；
- 播放器引擎、站源解析、聚合搜索、健康管理、导航、`spider/`、`android/`、`pubspec.yaml` 均未改动；
- 原有 `_SourcePanel` / `_ResourceCenter` / `_PeopleSection` / 推荐跳转逻辑保留，仅改变挂载位置与折叠包装。
