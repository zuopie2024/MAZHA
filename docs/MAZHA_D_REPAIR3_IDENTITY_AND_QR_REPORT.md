# MAZHA D-REPAIR-3：订阅身份稳定性与 QR 原生后端适配

- 基线：`367b1a9 docs(d-repair-2): read-only review — QR wiring blocked, subscriptionId gaps, device discipline`
- 分支：`main`；开工前 `git status --porcelain` 为空
- 阶段状态：阶段 D **PARTIAL**（本次只收 A 部分身份稳定性 + B 部分 QR 后端适配；UI 接线仍未做）
- 真机：本任务按指令**不操作 W25**，所有真机项标 NOT TESTED

## §0 状态总表

| 项 | 状态 | 依据 |
|---|---|---|
| A1 身份生成（UUID v4 + 碰撞重试 + 串行闸门 + 落盘） | **PASS** | `test/subscription_identity_stability_test.dart`（单测） |
| A2 rebind 生产接线 | **PASS**（单测+代码路径）／真机 NOT TESTED | 订阅页可改地址，改绑保 id |
| A3 detach 生产接线 | **PASS**（单测+代码路径） | 删订阅不删收藏/墓碑，退役身份不被复用 |
| A4 同 URL 不同配置的边界 | **PASS**（策略+测试固化） | 见 §4 |
| A5 12 条必测（实际 15 例） | **PASS** | 见 §5 |
| A6 验收（全量/analyze/独立提交/前后对照） | **PASS** | 见 §6、§8 |
| B1 `NativeQuarkQrBackend` 适配层 | **PASS**（MethodChannel mock 16 例）／真机 NOT TESTED | 见 §7 |
| B2 只新增后端、未接 UI、未改保护文件 | **PASS** | 见 §7.5 的 diff 证据 |
| B3 阿里保持真实语义（不虚构远程轮询） | **PASS** | 一行未改 |
| B4 MethodChannel 测试 + 回归 | **PASS** | 见 §7.4 |
| C 真机复验 | **NOT TESTED** | 本任务不操作设备 |
| 阶段 E 六项遗留 | 仍 NOT TESTED | 未改写 |

## §1 A1：身份生成机制

### 1.1 改前（D-REPAIR-1 实现）

```dart
static int _counter = 0;
String _mintId() => 'sub_${ms.toRadixString(36)}_${(++_counter).toRadixString(36)}';
```

三个问题：

1. `_counter` 是**进程内静态变量**，重启后从 1 重新开始；
2. 唯一性依赖「同一毫秒不重复取号」，只在单 isolate 内成立；
3. 没有碰撞检测——同毫秒 + 同序号直接产出重复 id。

### 1.2 改后（本提交）

位置：`lib/data/subscription_ids.dart`

| 需求 | 实现 | 行号 |
|---|---|---|
| 可靠唯一 ID | `sub_` + 自制 UUID v4（`Random.secure()` 16 字节，`bytes[6]=(b&0x0f)\|0x40`、`bytes[8]=(b&0x3f)\|0x80`） | `_uuidV4()` :407 |
| 不新增大型依赖 | 只用 `dart:math` + `dart:typed_data`，未引入 uuid 包 | — |
| 碰撞检测与重试 | `_mintUniqueId()` 与现有 id 查重，最多重试 8 次，兜底 `sub_<uuid>-<uuid前8>` | `_mintUniqueId()` :353 |
| 并发创建不重复 | `_serialized()` 串行闸门（`Completer` 链），ensure/rebind/detach/rememberSiteKeys 全走闸门 | `_serialized()` :153 |
| 进程重启不复用 | 记录全部落 `subscription_ids.v1`；重启后 `load()` 读回，`_mintUniqueId()` 与读回的 id 查重 | `load()` / `_persist()` |
| 测试可注入 | `@visibleForTesting static String Function()? debugIdGenerator;` | :118 |

`_serialized` 的实现（并发安全的核心）：

```dart
Future<T> _serialized<T>(Future<T> Function() action) async {
  final Future<void> previous = _lock;
  final Completer<void> gate = Completer<void>();
  _lock = gate.future;
  await previous;
  try {
    return await action();
  } finally {
    if (!gate.isCompleted) gate.complete();
  }
}
```

### 1.3 身份变更前后数据对照

见 `docs/evidence/source_p7_phase_d_repair3/identity_before_after.txt`（真实 store 往返输出）。摘要：

改前形状：`{"id":"sub_mwn6c66g_1dyy","url":"http://a.example.com/tv","firstSeen":…,"siteKeys":["csp_a"]}`

改后实跑（ensure → ensure → rebindChecked → detach → 新容器 load）：

```
IDS sub_c549d6ba-68bf-4fc9-8389-4ff161da1d62 sub_c549d6ba-68bf-4fc9-8389-4ff161da1d62 sub_c549d6ba-68bf-4fc9-8389-4ff161da1d62 conflict=false
REC  {id: sub_c549d6ba-…, url: http://b.example.com/tv, firstSeen: 1795075159133, siteKeys: [csp_a, csp_b], retired: true}
AFTER_RESTART {id: sub_c549d6ba-…, url: http://b.example.com/tv, firstSeen: 1795075159133, siteKeys: [csp_a, csp_b], retired: true}
```

四件事同时成立：两次 ensure 同 id；改绑后 id 不变；detach 只置 `retired`（url 保留）；重启后 id 与内容完全一致。

## §2 A2：rebind 生产接线

### 2.1 改前

`SubscriptionStore` 只有 `add` / `remove`，订阅列表里的 URL **不可改**——想换地址只能「删掉再加」，那会生成新身份，旧收藏/历史/墓碑全部断链。`SubscriptionIdStore.rebind` 写了但**无调用方**（`git grep rebind` 只命中测试）。

### 2.2 改后完整调用链

```
订阅页行内「修改地址」按钮
  lib/ui/subscription/subscription_view.dart:592   IconButton(tooltip:'修改地址', icon: AppGlyphs.edit)
  → :310  onEdit: () => _editUrl(url)
  → :113  _editUrl()  （await Haptics.tap(); if (!mounted) return;）
  → :120  showDialog<_EditUrlDialog>（:611，标题「修改订阅地址」，按钮「取消」/「改绑」）
  → lib/providers/catvod_providers.dart:236  rebindSource(oldUrl, newUrl)
       ├─ ref.read(subscriptionProvider.notifier).replaceUrl(...)   → 结果 status/id
       ├─ :245  sourceLog('SOURCE_02_ACTIVE rebind old=… new=… status=… id=… shown=…')
       └─ result.ok && current.url == oldUrl → switchTo(target)（当前源跟随，不加载全部订阅）
  → lib/providers/subscription_providers.dart:305  SubscriptionNotifier.replaceUrl()
       ├─ ref.read(subscriptionIdsProvider.notifier).rebindChecked(old,new)   ← 先判冲突
       │     └─ lib/data/subscription_ids.dart:256  新地址已属另一条在用订阅 → conflict=true 不动任何记录
       └─ _store.replaceUrl(old,new)（:179：保序、activeUrl 跟随、subscription_health 键迁移）
```

要点：

- **顺序是先拒后改**：身份层判定冲突在前，落盘在后；`duplicateUrl` 时两条订阅都不动。
- 改绑只搬 `id`，不新建记录；`firstSeen` 保留首次时间。
- 收藏身份 `favorite:<subscriptionId>:<siteKey>:<vodId>` 里的 `subscriptionId` 不变 → 收藏/历史/墓碑不断链（有测试）。
- 改绑后**旧地址不再占用该 id**：对旧地址 `ensure` 会拿到新 id，避免「旧地址重新加回来时把新订阅的收藏认领走」。

## §3 A3：detach 生产接线

### 3.1 改前

`SubscriptionNotifier.remove` 只删 URL 列表；`SubscriptionIdStore.detach` 无调用方 → 订阅记录永远停在那，`candidatesForSiteKey` 会继续把它算成候选，旧收藏可能被已删除的订阅「认领」。

### 3.2 改后

```
lib/providers/subscription_providers.dart:285  SubscriptionNotifier.remove(url)
  ├─ _store.remove(url)                                   （URL 列表 / activeUrl / health）
  └─ :292  await ref.read(subscriptionIdsProvider.notifier).detach(url)   → SubscriptionRecord.retired = true
lib/providers/catvod_providers.dart  forgetSource(url) → remove → load → 切到 remaining.first
```

三条规则（都由测试固定）：

1. **删除订阅不删数据**：收藏、观看记录、墓碑一条都不动（`retired` 只影响「候选」）。
2. **退役身份不被复用**：`detach` 后**不同 URL** 的 `ensure` 会生成新 id，绝不会再分配退役 id。
3. **同 URL 重新导入 = 认领原订阅**（`retired:false` 复活，id 不变）；**无法判断是否原订阅时不自动认领**：退役记录默认不进 `candidatesForSiteKey`，旧收藏迁移判 `unmatched`，交人工。

## §4 A4：同 URL 不同配置的边界

**产品决定：归一化 URL 相同 ⇒ 同一订阅。** 依据：

1. MaZha 的「订阅」在当前模型里就是一个**地址**（`subscription_urls` 存的就是 URL 字符串），没有第二标识；
2. 用户可见的唯一标识也是地址（列表里显示 URL）；
3. 改绑语义要求「URL 变、身份不变」，若同 URL 允许并存多条订阅，改绑目标就会歧义（搬给谁？）。

**因此不可避免的限制**（写进文档、不隐藏）：

- 同一 URL 在服务端换了内容（CDN 指向另一份配置），本地无法与「原订阅更新」区分——按同一订阅处理。
- 由此 `siteKeys` **只做并集、绝不覆盖**（`rememberSiteKeys` 改并集；改前是覆盖，会丢历史站点 → 旧收藏迁移时误判 unmatched）。并集带来的副作用是候选可能变多，因此迁移侧保留歧义保护：同 `siteKey` 命中多条订阅 → `ambiguous`，`apply.changed=false`，不自动合并。

## §5 A5：测试明细（15 例，对应任务书 12 条）

文件：`test/subscription_identity_stability_test.dart`（全部走**真实** `SubscriptionIdStore`，只把存储介质换成 `SharedPreferences.setMockInitialValues`；读写、JSON 编解码、串行闸门都是生产代码。所谓「进程重启」= 新建 `ProviderContainer` 只 `load()`，不带内存态）。

| 任务书条目 | 测试名 | 手法 |
|---|---|---|
| 1 重启后生成新 ID | `1. 进程重启后：同 URL 拿回原 id，新 URL 生成新 id` | 两个容器先后 load |
| 2 同一毫秒连续创建 | `2. 同一毫秒连续创建多个订阅：id 互不相同` | 6 个 URL 背靠背 ensure |
| 3 并发 ensure | `3. 并发 ensure：同 URL 只产生一个身份` | `Future.wait` 5 次同 URL |
| 11 碰撞检测与重试 | `11. 碰撞检测与重试：生成器一直返回重复值时仍得到唯一 id` | `debugIdGenerator` 固定返回同一串 |
| 12 旧数据升级兼容 | `12. 旧数据升级兼容：无 retired 字段的旧记录仍可读写` | 预置旧格式 `sub_mwn6c66g_1dyy` |
| 5 改绑后 ID 不变 | `5. 改绑后 id 不变；收藏身份不变` | `rebindChecked` + 收藏身份串比对 |
| 5 改绑生产入口 | `改绑生产入口：SubscriptionNotifier.replaceUrl 保持顺序/当前源/健康状态` | 走 Notifier |
| — 改绑冲突 | `改绑冲突：新地址已属于另一条订阅时拒绝，两条都不动` | `duplicateUrl` |
| — 旧地址释放 | `改绑后旧地址的身份不再被占用（不会误认领旧收藏）` | 对旧地址 ensure |
| 7 detach 后重导入 | `7. detach 后同 URL 重新导入拿回原 id` | retired→false |
| 7 不复用 | `7b. detach 后不同 URL 不会复用退役 id` | 断言新 id ≠ 旧 id |
| 8 detach 不删收藏/墓碑 | `8. 删除订阅不删除收藏与墓碑（生产入口 SubscriptionNotifier.remove）` | 走 Notifier，断言数据仍在 |
| 8 不认领 | `退役订阅不参与旧收藏归属判定（不得自动认领）` | `candidatesForSiteKey` 为空 → 迁移 `unmatched` |
| 9 同 URL 策略 | `9. 同 URL 视为同一订阅，但 siteKeys 只做并集、不覆盖` | 断言 `{csp_a, csp_b}` |
| 10 歧义保护 | `10. siteKeys 累加后，同 siteKey 多订阅 → 迁移判成歧义而不是乱并` | `candidates=2` → `ambiguous` |

结果：**15 passed**。

## §6 A6：验收数据

| 项 | 结果 |
|---|---|
| 身份测试 | 15 passed |
| 全量 `flutter test` | 见 §9（`092cebb` 16 条失败集合逐条一致） |
| `flutter analyze lib --no-pub` | 0 error / 245 issues（与阶段 D 基线同数） |
| 当前源隔离 | 未改：`lib/providers/catvod_providers.dart:137 ref.keepAlive();`、单源 `list.activeUrl` 逻辑未动 |
| 启动是否加载全部订阅 | 未改：`main.dart` 只加 `subscriptionIdsProvider.load()`（读身份表，不读订阅内容、不拉站点） |
| 收藏/墓碑/BackupMerge | 未改语义；`backup_package.dart` 的 `_differs` 仍比 `origin`/`subscriptionId` |
| 保护文件 | `lib/ui/pan/**`、`android/**`、`lib/ui/player/**`、`lib/theme`、`lib/widgets`、`lib/l10n`、`pubspec.yaml` 相对 `367b1a9` **diff = 0** |

## §7 B：`NativeQuarkQrBackend`

### 7.1 原生契约（读出来的，不是猜的）

`android/app/src/main/kotlin/com/m3catvod/QuarkTvAuth.kt`：

- `:39` `private const val CHANNEL = "m3catvod/quark"`
- `:84-98` 方法分发：`startAuth` → `startAuth()`；`poll` → `poll(str(call,"queryToken"))`；`exchange` → `exchange(str(call,"code"))`
- `:140-143` startAuth 返回 `{qrBase64, queryToken, expiresInSec:160}`
- `:159/:163/:164/:165` poll 返回 `{state:"confirmed", code}` / `{state:"waiting"}` / `{state:"expired", message}` / `{state:"waiting"(errno 其它)}` / `{state:"error", message}`
- `:199` exchange 返回 `{ok:true, nickname, space}`；`:194` `{ok:false, message}`
- `:109` 异常统一 `result.error("quark_error", …)`

### 7.2 适配层实现（`lib/data/native_quark_qr_backend.dart`）

| 要求 | 实现 |
|---|---|
| 复用现有通道 | `MethodChannel('m3catvod/quark')`，只调 `startAuth`/`poll`/`exchange` |
| 不换掉电视设备码流程 | 未使用 `QuarkPanQrBackend`（那条走 `uop.quark.cn` 的 PC 二维码接口，是另一套链路） |
| 状态映射 | `confirmed`→confirmed（缓存 code）；`waiting`→waiting；`scanned`→scanned（原生今天不返回，保留兼容）；`expired`→expired；`error`→failed |
| qrBase64 → 字节 | `decodeQrBase64()`：去 `data:` 前缀 → base64 解码 → 校验 PNG 或 JPEG 魔数 |
| 错误分类 | `NativeQuarkErrorKind{channelUnavailable, native, timeout, badPayload}`；`TimeoutException`→timeout（`retryable=true`）、`MissingPluginException`→channelUnavailable、`PlatformException`→native（带原生 code） |
| 取消/释放 | `release(token)`：清 code/bytes、加入 `_released` → 之后 `poll` 直接返回 failed、`exchange` 抛异常，**零通道调用** |
| 不产生重复授权任务 | `newSession()` 复用未释放的会话（只 startAuth 一次，测试断言 `startAuth` 调用次数=1） |
| 不改变现有夸克登录流程 | 未接 UI、未改 `quark_tv_login_view.dart`（见 §7.5） |
| 凭据语义 | `nativeCredentialMarker = 'native:quark-tv'`：原生 token 留在 Android `quark_tv_auth`（Keystore 加密），Dart 侧只拿标记串，**不是 Cookie、不落明文** |

### 7.3 与既有链路的关系（为什么不能直接替换）

| | 现有 UI 链路 | `QuarkPanQrBackend` | 本次 `NativeQuarkQrBackend` |
|---|---|---|---|
| 通道 | `m3catvod/quark`（原生电视设备码） | `uop.quark.cn` PC 二维码接口 | `m3catvod/quark`（同现有 UI） |
| 凭据产物 | Android Keystore 内的 acesss/refresh token | PC Cookie（`__puus`/`__pus`） | 同现有 UI（原生 token + 标记串） |
| 能否直接顶替 UI | — | **不能**（换体系） | **能**（同一契约，仅需上层接线，本轮按指令不做） |

### 7.4 测试（`test/native_quark_qr_backend_test.dart`，16 passed）

用 `TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler` 挂 `m3catvod/quark` 假原生：

1. 映射原生 startAuth：token 取 `queryToken`，二维码解成 PNG 字节
2. qrBase64 带 `data:` 前缀也能解码
3. 非法 base64 / 非位图一律 `badPayload`，不当成成功（PNG 与 JPEG 都放行）
4. JPEG 位图也接受（上游换图格式时不误判成脏数据）
5. 重复 `newSession` 不产生第二个授权任务（`startAuth` 只 1 次）
6. 原生报错 → native 错误，且不是超时（带 `code='quark_error'`）
7. `waiting`/`expired`/`error`/`scanned` 各自映射
8. `confirmed` 但没带 code → failed（不假成功）
9. `confirmed` 记住 code，供 exchange 使用
10. `ok=false` → native 错误并带上原生 message
11. 还没 confirmed 就换票 → 本地拒绝，零通道调用
12. `release` 后 poll 立刻终止且不再发请求
13. `release` 后 exchange 也不发请求
14. `release` 后可以重新取码（新会话，不复用旧 token）
15. 原生迟迟不回 → timeout（可重试），不与 native 错误混淆
16. 与既有 Provider 契约兼容：塞进 `QuarkQrProvider` 后 confirmed → authorized，凭据来自 exchange

### 7.5 B2 边界证据

`git diff --stat 367b1a9 -- lib/ui/pan android/app/src/main/java android/app/src/main/kotlin lib/ui/player lib/theme lib/widgets lib/l10n pubspec.yaml` → **空**。

未接线声明：`NativeQuarkQrBackend` 目前**没有任何 UI 调用方**，也没有被注册进 `PanQrRegistry` 的默认实例；接入需改保护文件，按 D-REPAIR-2 报告等人工批准。

## §8 交付清单

| 交付项 | 位置 |
|---|---|
| 订阅身份稳定性报告 | 本文 §1–§6 |
| rebind/detach 生产调用链 | §2、§3 |
| 新增测试明细 | §5（15 例）、§7.4（16 例） |
| QR `NativeQuarkQrBackend` 调用链 | §7.1、§7.2 |
| MethodChannel 测试结果 | §7.4 |
| 全量测试与 `092cebb` 对账 | §9 |
| `flutter analyze` | §9 |
| Git 提交与 clean | §10 |
| 身份变更前后对照 | §1.3 + `docs/evidence/source_p7_phase_d_repair3/identity_before_after.txt` |

## §9 全量与静态检查

- 全量 `flutter test`：**783 passed / 16 failed**；16 条与 `092cebb` 基线同源（`app_smoke_test` 1、`l10n_coverage_test` 1、`player_tracks_test` 1、`source_health_e2e_test` 4、`source_health_persistence_test` 3、`source_health_test` 4、`vertical_dock_geometry_test` 2）。
- `flutter analyze lib --no-pub`：**0 error / 245 issues**（与阶段 D 基线同数，无新增 issue）。

## §10 未验证项与限制

| 项 | 状态 | 说明 |
|---|---|---|
| 改绑/删除的真机流程（点「修改地址」→ 改绑 → 收藏仍在） | **NOT TESTED** | 本任务按指令不操作 W25；真机需用户先解锁并遵守受控步骤 |
| `NativeQuarkQrBackend` 对真实原生的端到端扫码 | **NOT TESTED** | 只做了 MethodChannel mock；未接 UI，无法在真机触发 |
| 夸克 TV 授权成功后的实际播放 | **NOT TESTED** | 属阶段 E 遗留 |
| 同 URL 换内容（服务端改配置）的区分 | **限制** | 产品上视为同一订阅，见 §4，无技术手段区分 |
| 多设备并发改绑同一订阅 | **PARTIAL** | 串行闸门只在单进程内有效；跨设备冲突由 WebDAV 侧墓碑/rev 处理，本地不做分布式锁 |

## §11 下一步（等人工批准，不在本任务内）

1. QR Provider 接线（需改 `lib/ui/pan/quark_tv_login_view.dart`、`aliyun_qr_login_view.dart`、`pan_qr_login_*`）——D-REPAIR-2 已给方案，等批准。
2. 真机复验：收藏身份跨订阅、改绑保 id、detach 后可重导入；用户先解锁设备，按「读前台 → 截图 → 确认控件 → 单次点击 → 等 ≤20 s → 读界面验证 → 无变化即停」。
3. 阶段 E 六项遗留（真实起播/首帧、真实 CDN Range、恢复矩阵、网盘真实播放、线路择优、性能测量）——仍 NOT TESTED，不得改写为 PASS。
