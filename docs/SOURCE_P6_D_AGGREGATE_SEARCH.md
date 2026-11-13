# SOURCE-P6-D 全站聚合搜索

## 1. 本批做了什么

在 P3-1 已有的聚合搜索骨架上补强，没有另起一套调度：

1. **去重引入类型桶**（`lib/catvod/aggregate_search_coordinator.dart`）
   - 新增 `String typeBucketOf(String typeName)`：动漫/动画 → `anime`；综艺/真人秀/脱口秀 → `variety`；
     含「剧」「电视」「连续」「美剧」「韩剧」「日剧」→ `tv`；电影/片/剧场版/纪录片 → `movie`；其余 `unknown`。
   - `groupAggregateHits` 的合并键改为
     `year.isEmpty ? '$titleKey|$type|\u0000${hit.sourceKey}' : '$titleKey|$year|$type'`。
   - 效果：同名同年的**电影**与**剧集**不再被误并成一条；无年份时仍然保守，只在同一站源内合并。
2. **失败可见 + 可重试**（`lib/ui/search/search_view.dart`）
   - 会话出错：`NullStatus.action` 增加「重新搜索」，`ref.invalidate(searchSessionProvider(keyword))`。
   - 无结果且存在不可用源：给出「重试这些站源」，不可用源数 = `failed + network + unknown + busy + isolated + unhealthy`。
   - 结果区在来源 chips 与网格之间增加一行状态：
     `session.done ? statusSummary : '${statusSummary} · 还在搜索…'`，
     由 `_hasProblems`（timeout / failed / networkError / unknown / busy / unhealthy 任一命中）控制；
     全部源健康完成时不占空间，不堆装饰。

## 2. 既有能力（本批复用，未重写）

- 调度：`AggregateSearchCoordinator.run()` 逐源并发（默认并发 6，单源 20s，整体预算 45s），
  单源异常被隔离，慢源到预算点标 `timeout` 后关流；`cancel()` 由 `autoDispose` 的流随关键词切换触发。
- 状态：`SourceSearchStatus` 区分 `searching / hasResults / empty / timeout / failed / needsAuth / busy /
  qualityIsolated / unhealthy / networkError / unknown / notParticipating`，
  对应 `SearchSession.statusSummary` 与无结果文案分类，**不把无结果、超时、接口异常混成一种状态**。
- 渐进返回：`searchSessionProvider` 是 `StreamProvider`，每完成一个源推一帧会话，UI 逐步出结果。
- 来源可追溯：每条 `AggregateHit` 携带 `site.key` / `vod.vodId` / `configVersion`；
  点击走 `openUnifiedDetail(..., siteKey: ..., vodId: ...)` 进唯一的 `UnifiedDetailView`，不用标题二次搜索。
- 不做分页：站源搜索接口没有分页参数，本批**不伪造分页**，一次取全量结果后由网格自行滚动。

## 3. 测试

新增 `test/aggregate_type_bucket_test.dart`（7 例）：

| 用例 | 断言 |
| --- | --- |
| 常见分类映射 | 电影/动作片/纪录片→movie；国产剧/美剧/连续剧→tv；动漫/动画片→anime；综艺/脱口秀→variety |
| 空值与未知分类 | 空串、空白、其它 → unknown，不抛异常 |
| 同名同年 电影 vs 剧集 | 不合并，得到 2 组、各 1 源 |
| 同名同年同类型跨源 | 合并成 1 组，`sourceCount == 3`，保留 A/B/C 三个来源 |
| 缺年份同类型跨源 | 不合并（保守策略） |

命令与结果：

```
flutter test test/aggregate_type_bucket_test.dart test/aggregate_search_coordinator_test.dart test/aggregate_search_coverage_test.dart --no-pub
→ 00:02 +36: All tests passed!
```

静态检查：

```
flutter analyze lib --no-pub
→ 0 error（仅 warning/info）
```

## 4. 构建与装机

| 项 | 值 |
| --- | --- |
| APK | `app-arm64-v8a-release.apk` |
| 大小 | `17,363,887 B` |
| SHA256 | `95C56282E81FF669461DE10323CAAC95152E5BAE3D0B9C448D0CF7598BDCFD32` |
| versionName | `0.1.0` |
| 装机时间 | `2026-11-13 13:52:11` |

## 5. 真机验收（SM-W9025 内屏 1856×2160）

**本批真机验收未能取证**：装机后发现设备上的订阅被清空（`我的` 显示 0 站点，`点播源` 显示「还没有订阅源」），
搜索页因此显示「还没有可搜索的源」；补加订阅时 `adb shell input text` 未能把 URL 写入输入框（输入框仍为占位符），
尚未恢复出可搜索的站源，**没有真实搜索结果可以截图**。

按纪律，不用模拟数据充数，逐项标记：

| # | 场景 | 结果 |
| --- | --- | --- |
| 1 | 常见片名多源并发 | NOT_TESTED（设备无订阅源） |
| 2 | 冷门名称无结果 | NOT_TESTED |
| 3 | 部分源超时、其它源正常 | NOT_TESTED |
| 4 | 快速改词旧结果不覆盖 | PARTIAL：`searchSessionProvider` 为 `autoDispose.family(keyword)`，换词即销毁旧流、旧帧不会写入新会话（代码路径已核对，未压测） |
| 5 | 同名不同年不误并 | PASS（单测覆盖：同名 2024/2026 得到 2 组）+ 本批新增同名同年异类型不合并 |
| 6 | 同作品多来源完整 | PASS（单测：合并后 `sourceCount == 3` 且保留全部 `sourceKey`） |
| 7 | 点不同源结果进对应详情 | NOT_TESTED（本批未构造多源结果） |
| 8 | 返回后关键词与结果保留 | NOT_TESTED |
| 9 | 分页与不支持分页的处理 | PASS（设计即不分页：站源接口无分页参数，不伪造；代码与文档一致） |
| 10 | 全部源失败提示 + 重试 | PARTIAL：空态/失败态与「重新搜索」「重试这些站源」已接入，未在真机上触发全失败场景 |

站源能力统计（**本批未能运行，全部 NOT_TESTED**）：无法给出「总数/启用数/canSearch 数」的实测值，
不引用旧报告数字。恢复订阅后需补做：`AGG plan` 日志给出参与源数与并发、`AGG summary` 给出每源
`status/resultCount/durationMs`，据此填表。

## 6. 变更文件

| 文件 | 变更 |
| --- | --- |
| `lib/catvod/aggregate_search_coordinator.dart` | 新增 `typeBucketOf`，合并键加入类型桶 |
| `lib/ui/search/search_view.dart` | 失败/无结果重试入口、结果区状态行、`_hasProblems` |
| `test/aggregate_type_bucket_test.dart` | 新增 7 例 |

保护范围 `android/`、`pubspec.yaml`、`spider/` 未改动。

## 7. 下一步（需恢复订阅后继续）

1. 重新添加订阅源（`https://cdn.qiaoji8.com/tvbox.json` 或用户自备地址），确认站点数与可搜索源数。
2. 跑 10 项真机验收并截图到 `docs/evidence/source_p6_d/`。
3. 采集 `AGG plan / AGG summary` 日志，补全每源能力表。
