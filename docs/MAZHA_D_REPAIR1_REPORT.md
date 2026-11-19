# D-REPAIR-1 报告：收藏身份作用域化、入口单点、状态归属、QR 能力语义

> 基线：阶段 D 代码 `6f804e2`、文档 `a4970cd`、补证测试 `005fedd`、补证报告 `4b788bc`、APK 2055。
> 本任务**只做修复与验收**，不重做阶段 0/A/B/C，不改「启动只加载上次源」，不动播放器与代理。
> 全部完成后停下，**不进阶段 E**。

## 0. 状态总表

| 项 | 代码 | 单测 | 真机 | 判定 |
|---|---|---|---|---|
| P0 收藏身份跨订阅碰撞 | 已改 | 15 passed | 迁移 UI 已渲染（2055）；**2056 验收被锁屏打断** | **PARTIAL** |
| P1-U1 入口单点稳定性 | 已改（单飞守卫 + 撑满宽度） | 2 passed | **BLOCKED**：设备 15:24 起停在 Knox 图案解锁 | **BLOCKED** |
| P1-U2 状态归属 | 已改（四桶状态） | 编译期 + 结构审查 | **BLOCKED**（同上） | **BLOCKED** |
| P2 QR 能力语义 | 已改（capability / engine 两维） | 17 passed（QR 组） | 不涉及 UI 改动 | **PASS（语义层）** |
| P2 QR UI 接线 | 未改保护文件 | — | — | **BLOCKED（等审阅）** |

设备侧结论直说：**2056 装上去了、能启动、能进「我的」，但从 15:24 起设备进入 Knox 图案解锁，
`input keyevent`/`wm dismiss-keyguard`/上滑都解不开**（证据 `device_locked_knox_pattern.png`），
所以 U1 的 20 次连点、U2 的四区块状态、收藏迁移真机复跑全部停在 BLOCKED，不写成通过。

## 1. P0：先审计，再改身份

### 1.1 审计出的调用链（改动前）

| 环节 | 位置 | 改动前行为 |
|---|---|---|
| 身份生成 | `lib/data/data_identity.dart:96-103` | `favorite:<siteKey>:<vodId>` —— **不含订阅**，两个订阅提供同一站点就撞车 |
| 持久化 | `lib/data/favorites.dart` 键 `favorites.v1` | 只存 `siteKey/vodId/…`，没有订阅字段 |
| 新增/取消 | `FavoritesStore.toggle` / `remove` | `remove` 用 `siteKey`+`vodId` **重新拼**墓碑身份 |
| 墓碑 | `lib/data/tombstones.dart` | 纯字符串相等；身份一改，旧墓碑就挡不住新记录 |
| 合并 | `lib/data/backup_package.dart:250-309` | 只比 `vodName/flag/positionMs/durationMs`，同身份不同来源被静默覆盖 |
| 订阅 | `lib/providers/subscription_providers.dart:208-233` | 只有 URL 列表，**没有任何稳定订阅 id** |

根因一句话：**收藏身份里没有订阅维度，而订阅本身没有稳定标识**。
「URL 不是永久身份」也在这里落地：URL 会变，id 不该变。

### 1.2 改完的身份模型

```
favorite:<subscriptionId>:<siteKey>:<vodId>      ← 新（作用域身份）
favorite:<siteKey>:<vodId>                       ← 旧格式，只用于历史识别
subscription:<归一化URL的sha256前12位>:           ← 订阅身份（未变，仍是「指纹」不是永久 id）
```

- `subscriptionId` 由 `lib/data/subscription_ids.dart` 的 `SubscriptionIdStore` 生成并持久化
  （键 `subscription_ids.v1`），形如 `sub_<ms36>_<seq36>`；
  **必须带自增序号** —— 只用时间戳会在同一毫秒内生成相同 id（单测抓到的真 bug）。
- `ensure(url)`：同一 URL 重复导入 → 同一个 id；
- `rebind(oldUrl,newUrl)`：订阅换地址 → id 不变；
- `rememberSiteKeys(url, keys)`：解析成功后记下该订阅的站点集合，供迁移判归属；
- 两个订阅即使 `siteKey`+`vodId` 完全相同，身份也不同（场景 1 断言）。
- `origin` 只做**来源溯源**与冲突核对，不进身份。

### 1.3 历史兼容与墓碑

`FavoriteMigration.plan/apply`（`lib/data/favorite_migration.dart`）：

| 判定 | 触发条件 | 动作 |
|---|---|---|
| `alreadyScoped` | 已是作用域身份 | 不动 |
| `migrate` | 旧身份唯一命中一个订阅 | 改身份 + `subscriptionId` + `rev+1` |
| `ambiguous` | 同 `siteKey` 命中多个订阅 | **不迁**，保留旧身份 |
| `unmatched` | 一个都不命中 | **不迁**，保留记录 |
| `collision` | 目标身份已存在 | **不合并**，保留两条 |

- 幂等：第二次执行 `changed=false`（场景 9）。
- 墓碑跟着换身份：`applyIdentityMigration(tombstoneRekeys:)` 把旧身份墓碑搬到新身份，
  `rev` 取大 —— 否则「删了又被旧数据复活」（场景 10）。
- 记录数量、`key`、片名、`origin`、`originPrev` 全部保留，只改 `identity/subscriptionId/rev`。

### 1.4 12 个必测场景（`test/favorite_scoped_identity_test.dart`，15 passed）

| # | 场景 | 结果 |
|---|---|---|
| 1 | 两订阅同 siteKey 同 vodId | 两个身份 |
| 2 | 两订阅同 siteKey 不同 vodId | 两个身份 |
| 3 | 同一订阅 URL 变化 | id 不变 |
| 4 | 同一订阅重复导入 | 只生成一个 id |
| 5 | 两订阅 URL 相同 | 同一订阅（同 id） |
| 6 | 旧收藏唯一匹配 | `migrate`，只改身份与版本 |
| 7 | 旧收藏对应多候选 | `ambiguous`，`apply` 不改 |
| 8 | 旧收藏无法匹配 | `unmatched`，保留旧身份与记录 |
| 9 | 迁移重复执行 | 幂等（第二次 `changed=false`） |
| 10 | 旧墓碑跟随迁移 | 新身份能挡住复活 |
| 11 | BackupMerge 跨订阅同名 | 不当成同一条 |
| 12 | WebDAV 合并同 siteKey | 合并后仍是两条 |

补充 3 条：取消收藏写的墓碑与新身份一致；同身份同 `rev` 但来源不同 → 记冲突不覆盖；目标身份已存在 → `collision` 不合并。

### 1.5 迁移前后对照（真实输出）

`test/phase_d_boundary_verify_test.dart` 里跑出来的表（阶段 D 补证时采，字段语义未变）：

```
0 k1 甲 ambiguous "" -> "" rev 1->1
1 k2 乙 rebind http://old.example.com/tv -> http://b.example.com/tv originPrev 旧值 rev 3->4
2 k3 丙 ambiguous "" -> "" rev 1->1
```

`ambiguous` 行一个字都没写，`rebind` 行只动 `origin`/`originPrev`/`rev` —— 这就是「不放宽歧义保护」的证据。

## 2. P1-U1：入口单点为什么没反应

先纠正自己阶段 D 报告里的猜测：**不是命中区问题**。
`material_ui-1.8.0/lib/src/ink_well.dart:1485` 显示 `InkWell` 内部
`GestureDetector` 已经是 `HitTestBehavior.opaque`，整行本来就能点。而且这个版本的
`InkWell` **没有 `behavior` 参数**（我第一版按 Material 默认行为写的改动直接编译失败，已回退）。

真因：**冷启动站点探针把主 isolate 占满时，指针事件在队列里排队**，`push` 跟着晚到
（与阶段 B 记录的 52 s 输入延迟同源）。所以本轮能做的是把「连点」这件事收敛掉：

- 入口改为 `StatefulWidget`，加**模块级**单飞守卫：`push` 未归位前不再压第二层
  （`State` 字段不够 —— `push` 期间这行会被重新 inflate，实例态被重置，真机连点正是这个路径）；
- 行内容撑满宽度（`SizedBox(width: double.infinity)`），右侧留白也属于这一行；
- 单测 2 条：渲染 + 行宽撑满（连点守卫放真机验，页面依赖安全存储，不适合塞进 Widget 测试）。

真机：**BLOCKED**。2056 上 15:24 点了一次入口后截图仍是「我的」，随后设备锁屏，
无法判定那一次是「输入排队」还是「守卫卡住」——不做结论，等解锁后按「点一次、等页面出现（最多 20 s）」
的方式重跑 20 次。

## 3. P1-U2：状态到底挂在谁身上

改动前八处回调共用 `_busy` + `_status`，页面只在「WebDAV 同步」标题旁渲染它 ——
于是「导出成功」「导入被拒绝: notJson」「迁移幂等」全跑到 WebDAV 区块去了。

改法不是挪字符串，而是换状态归属：

```dart
final Set<_HubSection> _running = <_HubSection>{};
final Map<_HubSection, String> _statusOf = <_HubSection, String>{};
enum _HubSection { backup, migration, favorite, webdav }
```

- `_run(section, label, body)` 只改自己那一桶，一个区块在跑不再禁用别的区块；
- 每个卡片内各自渲染 `_statusLine(section)`，错误保留原始文案（`导入被拒绝: notJson` 这种）；
- 收藏身份迁移的提示也归到收藏卡内。

真机逐项验证：**BLOCKED**（设备锁屏）。

## 4. P2：QR 能力语义与接线

- `PanQrCapability` 原来把**实现手段**（webView）当**产品能力**。现在拆两维：
  `nativeQr / webAssistedQr / webLoginOnly / unsupported` + `PanQrEngine { native, webView, none }`。
- 夸克：`nativeQr` + `native`；阿里：`webAssistedQr` + `webView`（码来自官方登录页，仍是用手机扫）。
- 注册表 `usable` 同时排除 `unsupported` 与 `webLoginOnly`。
- 测试 17 passed（QR 组），断言两个维度都成立。

接线方案见 [`MAZHA_D_REPAIR_QR_WIRING_PLAN.md`](./MAZHA_D_REPAIR_QR_WIRING_PLAN.md)：
`PanQrLoginShell` 本身是通用外壳，**接口能承载 Provider**；落地点在两个**保护文件内部**的状态机
（`quark_tv_login_view.dart:203`、`aliyun_qr_login_view.dart:18`），按任务书「必须触碰保护文件先出方案」的要求
**停在这里等审阅**，本轮没有改这两个文件。

## 5. 测试、静态检查与构建

| 项 | 结果 |
|---|---|
| 全量 `flutter test` | **752 passed / 16 failed** |
| 16 条失败 | 与 `092cebb` 基线逐条同源（`app_smoke`1、`l10n_coverage`1、`player_tracks`1、`source_health_e2e`4、`source_health_persistence`3、`source_health`4、`vertical_dock_geometry`2） |
| 本轮新增测试 | 15（收藏作用域身份）+ 1（入口行宽）= 16；`favorite_scoped_identity_test.dart`、`data_hub_entry_test.dart` |
| `flutter analyze lib --no-pub` | **0 error / 245 issues**（与阶段 D 基线同数，未新增） |
| APK | versionCode **2056**、`18,770,480 B`、SHA256 `CEA8C6B156BB250996DDAFDBB191703ED68AD5347C47151AD07B284CA8DFC755`、装机 `2026-11-19 15:22:55`、设备 SM_W9025（`RFCX61NMQQM`） |

## 6. 提交（每个 P 独立，可单独回滚）

| 提交 | 范围 |
|---|---|
| `d2a9dbb` | P0 数据身份：`subscription_ids.dart`、`favorite_migration.dart`、`favorites/tombstones/data_identity/backup_package` 改造、收藏迁移卡、启动装载、15 条测试 |
| `89977e9` | P1-U1：入口单飞守卫 + 撑满宽度 + 2 条测试 |
| `6cede0c` | P1-U2：四桶状态归属 |
| `2a410c0` | P2：capability / engine 两维拆分 + 测试更新 |
| 本文档 + 方案文档 + 证据 | 文档提交 |

工作区在代码提交后为 clean；`lib/theme`、`lib/widgets`、`lib/l10n`、播放器、代理内核零改动。

## 7. 新发现的问题

1. **`material_ui` 的 `InkWell` 没有 `behavior` 参数**，且默认已 opaque —— 以后别再按 Material 3 上游文档改这层。
2. **Knox 工作挑战图案锁**会让 `input keyevent`/`wm dismiss-keyguard` 全部失效，真机验收必须在解锁窗口内做完，
   否则只能记 BLOCKED。
3. `SubscriptionIdStore` 的 id 生成必须带序号，否则同毫秒碰撞会让两个订阅共用一个 id（已修，有测试钉住）。

## 8. 需要用户出手

- **解锁 W25**（Knox 图案），我才能把 U1 的 20 次连点、U2 四区块状态、收藏迁移真机复跑补上；
- P2 的 Drawer 接线要动两个保护文件，**等审阅放行**。
