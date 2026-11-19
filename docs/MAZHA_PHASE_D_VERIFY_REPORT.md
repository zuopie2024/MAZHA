# 阶段 D 补证报告（D-VERIFY-1）

> 本任务只补证据、核边界、做真机验收准备，**未改业务代码**。
> 代码提交仍是 `6f804e2`，文档提交仍是 `a4970cd`；本报告与新增测试单独提交。

## 0. 一句话结论

设备这次**解锁成功**（14:11 之后），原有「真机全 BLOCKED」变成「四条主链路里三条在真机上跑通」：
入口与页面渲染 ✅、整包导出 ✅、导入拒绝 ✅、迁移预览与幂等应用 ✅、重启后状态回退 ✅。
同时**在真机上抓出两个 UI 缺陷**（入口点击命中不稳、状态行渲染在错误区块）和**一条结构性边界**
（同一 `siteKey` 的内容身份会撞车）。收藏的「新增」路径在 UI 上不存在，因此收藏增删与墓碑仍是 BLOCKED。

## 1. 基线固定

| 项 | 值 |
|---|---|
| HEAD | `a4970cdbd89fd951670908731a97e822cb9b6fc2` |
| 分支 | `main` |
| 工作区 | clean（补证前） |
| 代码提交 | `6f804e2` |
| 文档提交 | `a4970cd` |
| 构建 APK | `18,757,504 B`，SHA256 `6AE6FBA0D5F956776E374A4B9F207698D4F7945F4FA705B24F8A7BE928A8F4BB` |
| 设备上 APK（`pm path` 拉回实测） | 同尺寸、同 SHA256（证据 `apk_identity.txt`） |
| versionCode / lastUpdateTime | 2055 / `2026-11-19 13:50:27` |

阶段 0/A/B/C 未重做；未执行 `git clean`、`git reset`、未改写任何历史提交。

### 阶段 D 文件变更清单（`6f804e2` 共 18 文件 +4,558 行）

新增数据层（9）：`lib/data/{data_identity,tombstones,favorites,backup_package,backup_service,webdav_client,sync_engine,watch_migration,pan_qr_provider}.dart`
新增 UI（2）：`lib/ui/data/data_hub_view.dart`、`lib/ui/data/data_hub_entry.dart`
新增测试（5）：`test/{data_identity_favorites_backup,webdav_client,sync_engine,watch_migration_and_qr,data_hub_entry}_test.dart`

**保护文件（只这两个，且都在同一提交里）**

| 文件 | 改动 | 是否独立提交 |
|---|---|---|
| `lib/main.dart` | +7 行（2 import + 启动 `load()` 墓碑与收藏） | **否 —— 审查缺口** |
| `lib/ui/mine/mine_view.dart` | +5 行（1 import + 3 行入口 + 2 行注释） | **否 —— 审查缺口** |

## 2. 边界核查①：订阅身份 vs「URL 不是永久身份」

实际实现（`lib/data/data_identity.dart:119-123`）：

```dart
static DataIdentity subscription(String url) => DataIdentity(
  kind: DataKind.subscription,
  scope: 'sub',
  local: fingerprintUrl(url),   // 归一化 URL 的 sha256 前 12 位
);
```

所以订阅身份是 **`subscription:sub:<指纹>`**，不是把 URL 原文塞进身份串。
**注意：阶段 D 报告与规范文档里写的 `subscription:<归一化URL>:` 是错的**，本报告更正为
`subscription:sub:<fingerprint12>`；URL 原文只保存在 `subscription_urls` 与 `BackupPackage` 里。
另有一处注释不一致：`fingerprintUrl` 的文档注释写 “sha1”，实现用的是 `sha256`（只是注释错，行为对）。

两句口号的分工：

* **订阅条目**（一条 URL 就是一条订阅）：身份 = 归一化 URL 的指纹。换 URL = 新条目，旧条目消失。
* **内容**（观看记录 / 收藏）：身份 = `siteKey + vodId`，与 URL 完全无关。URL 只是 `origin` 溯源字段，
  **不是身份**，所以换订阅地址不会让片子变成另一部片。

| # | 场景 | 订阅身份 | 内容身份 | 判定 |
|---|---|---|---|---|
| ① | URL 不变、站点 key 变化 | 不变 | 受影响站点变成新身份 | 旧记录变 `unmatched`，**人工确认**，不自动合并 |
| ② | URL 变化、站点 key 不变 | **新身份**（旧条目消失） | 不变 | 走 A4-MIGRATION `rebind`，自动写新 origin |
| ③ | URL 与 key 都变 | 新身份 | 新身份 | `unmatched`，**人工确认** |
| ④ | 同一 URL 重复导入 | 归一化后同一身份 | — | 去重（`mergeSubscriptions` URL 并集） |
| ⑤ | 两个不同订阅有相同 siteKey | 两条订阅身份 | **撞车**：`siteKey:vodId` 相同 | **不得自动合并**，但当前结构无法区分 → 见 §2.1 |
| ⑥ | 订阅删除后重新导入 | 同 URL → 同身份恢复 | 不变 | 收藏不受影响；`origin` 重新指向该 URL → `alreadyOk` |

### 2.1 结构性边界（找出来的问题）

单测 `两条订阅提供同一 siteKey 时，收藏身份完全相同 —— 结构上无法区分来源` 断言了撞车：
`favorite:csp_A:42` 无论来自哪条订阅都是同一个身份。后果：

* 两台设备各自从**不同订阅**收藏同一部片 → 同步时会被当成同一条（`rev` 大者胜），这是合并语义上的误并；
* 唯一能区分的信息是 `origin` 文本，但它不参与身份判定。

建议（未实施，等批准）：把来源纳入身份（例如 `favorite:<siteKey>@<origin指纹>:<vodId>`），
或在 `BackupMerge` 冲突判定里把 `origin` 不同视为冲突而非更新。**这是阶段 D 的已知缺口，不是已完成能力。**

## 3. 边界核查②：A4-MIGRATION 只按 siteKey 的边界

证据：`docs/evidence/source_p7_phase_d_verify/boundary_verify_test.txt`（新增 `test/phase_d_boundary_verify_test.dart`，11 passed）。

* 相同 `siteKey`、不同内容：只按 siteKey 判定（`fill`），片名不参与 —— 这是设计，不是缺陷，
  因为同 siteKey 下 vodId 才是区分项，而迁移只补 `origin`、不动 `vodId`。
* 同一 `siteKey` 出现在两条订阅：`ambiguous`，`apply` 返回 `changed=false`，一条都不写。
* 无 `origin` 旧记录 + 唯一命中：`fill`，写 `origin`，`rev` +1。
* 迁移失败/重复：第二次 `alreadyOk`、`changed=false`、`rev` 不变。
* 前后对照表（真实输出）：

```
idx | key | vodName | status    | origin(before -> after)                      | originPrev                    | rev
0   | k1  | 甲       | ambiguous |  ->                                          | -                             | 1 -> 1
1   | k2  | 乙       | rebind    | http://old.example.com/tv -> http://b.example.com/tv | http://old.example.com/tv | 3 -> 4
2   | k3  | 丙       | ambiguous |  ->                                          | -                             | 1 -> 1
```

记录数 3→3（不删）、`key` 与 `vodName` 逐条不变、`ambiguous` 行零改动 —— 与任务书「不得为了提高
成功率放宽歧义保护」一致，本轮**没有放宽任何判定**。

## 4. 边界核查③：保护文件逐行说明

### `lib/main.dart`（+7）

```dart
import 'package:m3_catvod/data/favorites.dart';   // 新增：收藏 store
import 'package:m3_catvod/data/tombstones.dart';  // 新增：墓碑 store
...
await container.read(tombstonesProvider.notifier).load();   // 先墓碑
await container.read(favoritesProvider.notifier).load();    // 后收藏
```

* **必要性**：C3 硬要求「删除必须先记墓碑」。若启动时不先读墓碑，远端旧数据在首次同步时会把
  已删条目复活（`FavoritesStore.replaceAll` 依赖墓碑裁剪）。
* **为什么不能放进新模块**：`ProviderContainer` 的启动顺序只在这里定义；放到 UI 层会因为懒加载而晚于首屏。
* **影响面**：仅新增两次 `load()`，不改任何既有顺序（仍在 `singleFileSources` 之后、健康度恢复之前）。
* **测试证据**：`test/data_identity_favorites_backup_test.dart`「墓碑挡复活」；`test/sync_engine_test.dart` 端到端。
* **独立提交**：**没有**（与数据层同批进 `6f804e2`）→ 记为审查缺口。

### `lib/ui/mine/mine_view.dart`（+5）

```dart
import 'package:m3_catvod/ui/data/data_hub_entry.dart';
...
const SizedBox(height: 10),
// 阶段 D 入口：收藏 / 整包备份 / 来源迁移 / WebDAV。
// 抽成独立组件，避免在这一页引入中文字面量（l10n 守卫会拦）。
const DataHubEntry(),
```

* **必要性**：新页面必须有入口，否则用户无法到达（真机验证也做不到）。
* **为什么不能放进新模块**：入口必须在「我的」页面上；但**文案与布局都抽到了 `lib/ui/data/data_hub_entry.dart`**，
  这一页只留一个组件引用 —— 因为该页有 l10n 守卫测试（源码不得残留中文字面量），
  直接把中文写进来会让 `l10n_coverage_test` 多报 2 条失败（实测过，已回退）。
* **影响面**：`_Row` 与既有分组结构未动；插入位置在「网盘账号」之后、`偏好` 分组之前。
* **测试证据**：`test/l10n_coverage_test.dart` 保持基线失败数（1 条既有失败），
  `test/data_hub_entry_test.dart` 断言入口标题/副标题/InkWell。
* **独立提交**：**没有** → 同上，审查缺口。

## 5. 边界核查④：QR Provider 实际 UI 路径

证据：`qr_provider_usage.txt`、`qr_ui_paths.txt`。

| 问题 | 答案 |
|---|---|
| 是否共用现有原生扫码 Drawer | **是**。两个入口都走 `showPanQrLoginDrawer` → `PanQrLoginShell` |
| 夸克走哪条 | `lib/ui/pan/quark_tv_login_view.dart:203` → `PanQrLoginShell`（二维码由 `QuarkPan.newSession()` 的 `qrData` 原生绘制） |
| 阿里走哪条 | `lib/ui/pan/aliyun_qr_login_view.dart:18` → `showPanQrLoginDrawer(content: AliyunQrLoginDrawer)`；**同一容器** |
| 阿里 webView 的作用 | 只做**后台授权引擎**（1×1 不可见挂载）：用只读 JS 从官方页面取二维码节点的 `src`/`toDataURL`，再交给原生舞台绘制（`_extractJs` 见 `aliyun_qr_login_view.dart:47-60`） |
| 是否存在独立整页扫码入口 | 不存在 |
| 是否有网页裁切或伪造二维码 | **没有**：不截图、不裁切；取不到就在原生舞台报错并允许刷新（`aliyun_qr_login_view.dart:33-34` 注释与实现一致） |
| 取消/过期/成功/重新授权是否一致 | 既有 Drawer 一致；但**新增的 `PanQrProvider` 抽象没有被任何 UI 使用** |

**本轮发现（关键）**：`PanQrProvider` / `PanQrRegistry` 只在自身文件与测试里出现，**零 UI 接线**；
而且 `AliyunQrProvider.capability = webView` 与产品实际能力（从官方页取码、原生绘制）**不一致**，
会让人误以为阿里只能网页登录。E1 落地时必须先改这个标签（或直接让阿里 provider 走
`nativeQr` + 后台取码），并把 Drawer 接到 registry 上 —— 这属于改保护文件，按任务书要先出设计说明。

## 6. 真机验收（逐项，14:11–14:19，设备已解锁）

前置确认：`adb devices` 正常（`RFCX61NMQQM`）、前台是 `com.m3catvod/.MainActivity`、
设备 APK 指纹与构建一致、应用正常启动（`我的` 页 235 站点 / 4 条订阅 / 已就绪）。

| 项 | 结果 | 证据 |
|---|---|---|
| 入口渲染「数据与同步」 | **PASS** | `device_hub_entry.png` |
| 数据页四块渲染（收藏/整包/迁移/WebDAV） | **PASS** | `device_hub_page.png` |
| 整包导出 | **PASS**：`已导出 9568 字符到 /data/user/0/com.m3catvod/app_flutter/mazha-backup-1795068953031.json（格式 mazha.backup v1）` | `device_export_ok.png` |
| 导出文件可读性 | **PARTIAL**：路径在应用私有目录，release 下 `ls` 返回 `Permission denied`，无法用 adb 直接拉取校验 | 本报告 §6.1 |
| 导入（非法内容） | **PASS**：`导入被拒绝: notJson`，原数据未变 | `device_import_rejected.png` |
| 迁移预览 | **PASS**：`共 6 条: 补 origin 0 / 改绑 0 / 已正确 0 / 歧义 0 / 未匹配 6` | `device_migration_preview.png` |
| 迁移应用 | **PASS**：零改动时提示「没有需要改动的记录（幂等）」 | `device_migration_apply.png` |
| 重启后状态 | **PASS**：收藏 0 条仍在、迁移回到「未预览」、WebDAV 未连接（无脏写） | `device_hub_after_restart.png` |
| 收藏新增/取消 + 墓碑 | **BLOCKED**：UI 没有「加入收藏」入口（详情页属保护文件，未接线），因此无法造出收藏，也测不到墓碑 | — |

### 6.1 无法闭环的两处

1. **导出文件外部校验**：`getApplicationDocumentsDirectory()` 落在 `/data/user/0/...`，release 包不能
   `run-as`。要么改成写 `getExternalStorageDirectory()`（应用专属目录可 adb 读取），要么加「分享/另存」按钮。
2. **收藏链**：缺「加入收藏」入口 → 收藏增删、重启保持、墓碑删除都停在 BLOCKED，不能算通过。

## 7. 真机抓到的两个 UI 缺陷（新增发现）

| # | 现象 | 复现 | 影响 | 建议 |
|---|---|---|---|---|
| U1 | 「数据与同步」入口单点经常不响应：`(700,1040)` 单点 4 次里 0 次打开；连续点 `(700,1000)/(700,1060)/(700,1120)` 才打开 | 14:11–14:19 共 6 次尝试 | 用户会觉得入口是死的 | 入口行外层 `Material` + `InkWell` 的命中区与视觉不一致（怀疑 `Material` 未撑满行高或父级 `ListView` 的 padding 吃掉边缘），需要在 E1/D 修复时把 `InkWell` 提到 `Material` 同级并加 `behavior: HitTestBehavior.opaque` 验证 |
| U2 | 状态行挂在错误区块：导出成功、导入被拒、迁移幂等提示都显示在「WebDAV 同步」标题右侧 | 每次操作后都能看到 | 语义误导，用户以为 WebDAV 出错 | `DataHubView` 的 `_status` 文本应绑到各自卡片，而不是页级共享变量 |

两条都**没有改代码**（本任务只补证）。U2 属低风险文案位置问题，U1 影响「能不能进得去」，建议优先修。

## 8. WebDAV 真实服务测试方案（未执行，等账号）

用独立测试账号，不在生产盘上跑：

1. **环境**：一台可写 WebDAV（Nextcloud 或坚果云），目录 `mazha-test/`，账号仅对该目录有权限；
2. **首次同步**：空远端 → `stat` 404 → `upload`（无 `If-Match`）→ 再 `stat` 得 etag；
3. **增量**：本地改一条收藏 → 去抖 3s → `upload(ifMatch: etag)` → etag 变化；
4. **双向修改**：设备 A 改收藏、设备 B 改历史 → 两端各同步 → 期望 `merge`，两条都留下（不覆盖）；
5. **删除**：A 删收藏并上传墓碑 → B 同步 → 该条目在 B 上被裁掉（不复活）；
6. **断连**：飞行模式 → `network` 失败 → 有界重试 3 次后停 → 恢复网络手动同步成功；
7. **认证失败**：改错密码 → `auth` → **不重试**、不进无限循环；
8. **多设备冲突**：A、B 同时改同一条 → 后者 `conflict`（同 rev 内容不同）→ 结果里列出冲突条数，不静默覆盖。

判定：只有 1–8 全部在真实服务上跑通且留日志，D1 才能从 PARTIAL 升到 PASS；否则维持现状。

## 9. UC / 百度

按指令**不启动开发**，保持 BLOCKED；不添加任何 UI 暗示「已支持」。

## 10. 状态对照（补证前 → 补证后）

| 项 | 阶段 D 交付时 | 本次补证后 | 依据 |
|---|---|---|---|
| D0 身份 + A4-MIGRATION | PARTIAL（真机 BLOCKED） | **PARTIAL**（代码/单测/真机预览与幂等应用已验，仍未跑「有 origin 需改绑」的真实数据） | §3、§6 |
| C1 收藏 | PARTIAL（真机 BLOCKED） | **BLOCKED**（更严格：UI 无新增入口，真机无法产生收藏） | §6 |
| C2 整包导出导入 | PARTIAL（真机 BLOCKED） | **PARTIAL**（导出、导入拒绝已真机验证；导入成功路径与文件外部校验未闭环） | §6、§6.1 |
| C3 本地墓碑 | PARTIAL（真机 BLOCKED） | **BLOCKED**（依赖 C1 产生删除动作） | §6 |
| D1 WebDAV | PARTIAL | **PARTIAL**（方案已给，无真实服务） | §8 |
| D2 去抖/重试/断点 | PARTIAL | **PARTIAL**（单测覆盖，无真实断网/重启验证） | §3 之外 |
| E1 QR Provider | PARTIAL | **PARTIAL**（接口在，**未接 UI**；阿里 capability 标签与实际不符） | §5 |
| E2 UC/百度 | BLOCKED | **BLOCKED**（按指令不启动） | §9 |

> 说明：C1/C3 这次从「PARTIAL」落到「BLOCKED」不是倒退，是把「真机没验」这条证据补齐后的更准确判定。

## 11. 本轮新增文件

* 测试：`test/phase_d_boundary_verify_test.dart`（11 passed，只验证行为，不改业务代码）
* 证据：`docs/evidence/source_p7_phase_d_verify/`（12 份：8 张设备截图 + 边界测试输出 + APK 指纹 + QR 路径检索 + 基线）
* 本报告：`docs/MAZHA_PHASE_D_VERIFY_REPORT.md`

业务代码零改动：`git status` 下 `lib/**`、`android/**`、`pubspec.yaml` 均无修改。
