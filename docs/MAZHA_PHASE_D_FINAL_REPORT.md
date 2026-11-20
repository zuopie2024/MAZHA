# MAZHA 阶段 D 最终报告（最后一轮 P0–P4）

- 基线：阶段 D 上一批 6 个提交完成，APK 2062，工作区 clean。
- 本轮分支：`main`；交付 APK **2063**。
- 本报告只写**代码里真的接了什么、跑到哪一步**；没跑到的一律 PARTIAL / BLOCKED / NOT TESTED。

---

## 0. 一页速览

| 项 | 判定 | 依据 |
|---|---|---|
| P0 二维码 Provider 生产接线 | **PASS（接线）/ PARTIAL（授权闭环）** | 8 条接线测试 + 真机二维码真实渲染（原生 `startAuth ok qr.len=4860`）+ 2 s 轮询回 `用户未确认授权`；**最终扫码授权无账号可验** |
| P1 夸克 | PARTIAL | 下载地址解析与播放链路在，CDN 过期不预判，真实播放未验证 |
| P1 阿里云盘 | PARTIAL | 授权/直链/过期字段齐，真实播放未验证 |
| P1 UC 网盘 | **BLOCKED** | 仅链接识别，无授权/无下载地址/无播放 |
| P1 百度网盘 | **BLOCKED** | 仅链接识别与脱敏日志，无授权/无下载/无播放 |
| P2 SAF 设备验证 | **PASS** | 导出到 Download、系统回显、选择器重选、完整恢复、坏文件拒绝、坏版本拒绝、原数据不变，全部真机留图 |
| P3 阶段 D 遗留复核 | 见 §3 | 9 项逐条重判，不沿用旧 PASS |
| P4 最终报告 | 本文件 | — |

---

## 1. P0：二维码 Provider 生产接线

### 1.1 接线前后

改前（只读审计结论）：`PanQrProvider` / `PanQrRegistry` / `QuarkQrProvider` / `AliyunQrProvider` /
`NativeQuarkQrBackend` 在生产代码里**零引用**；夸克扫码视图 `_QuarkTvLoginViewState` 自己持有
`MethodChannel('m3catvod/quark')` 并直接 `startAuth`/`poll`/`exchange`。

改后：

| 文件 | 变化 |
|---|---|
| `lib/data/pan_qr_wiring.dart` | 新增：`quarkQrProviderProvider`（`QuarkQrProvider(backend: NativeQuarkQrBackend())`）、`aliyunQrProviderProvider`、`panQrRegistryProvider` |
| `lib/data/native_quark_qr_backend.dart` | 新增 `hasNativeSession()`：读原生 `status.loggedIn`，**不往 `quark_cookie` 写标记** |
| `lib/ui/pan/quark_tv_login_view.dart` | 删掉视图内的通道常量；改为 `provider.request()` / `poll()` / `cancel()`；**删除视图内换票**，成功只做 `_finishSuccess()` |
| `lib/ui/pan/aliyun_qr_login_view.dart` | 接入同一 Provider 接口（`request` / `poll` / `cancel`）；保留官方页面 WebView 与只读 `toDataURL` 提取，**不引入定时器远程轮询** |
| `test/qr_wiring_test.dart` | 8 条：注入点能力、原生后端声明、**源码静态护栏**（夸克视图不得再出现通道/`'exchange'`；阿里不得出现 `Timer.periodic`/`takeScreenshot`）、取消后零请求 |

### 1.2 真机证据（APK 2063，SM_W9025）

```
I/QuarkTvAuth: GET /oauth/authorize http=200 body.len=4978
I/QuarkTvAuth: startAuth ok qr.len=4860 qt.len=32
I/QuarkTvAuth: GET /oauth/code http=400 body={"status":-1,"errno":11003,"error_info":"用户未确认授权"...}
```

- 抽屉里渲染出**真实二维码**（`docs/evidence/source_p7_phase_d_final/device_quark_qr_from_provider.png`），
  说明 `provider.request()` → 原生 `startAuth` → `qrBase64` → 视图解码 这条链在设备上通了。
- 每 2 s 一次的 poll 由 `provider.poll()` 驱动，返回 `用户未确认授权` 即 waiting 态。
- **未验证**：用夸克 App 扫码并确认后的「授权成功 → 凭据保存 → 原请求恢复」闭环（本机没有可用的夸克账号）。

### 1.3 保护文件与回滚

两处 UI 落点都是受保护文件，改动局限在**状态机数据源**，未改视觉、未改尺寸、未加新页面。
回滚只需还原这两个视图 + 删除接线文件（`git revert 2e89fe8` 即可回到「视图自持通道」的旧行为）。

---

## 2. P1：四家网盘（详见 `docs/MAZHA_PAN_PROVIDER_MATRIX.md`）

- **夸克 PARTIAL**：原生扫码 + 网页 cookie 兜底；`quarkTvApi.playUrl`/`saveSharePlayByFid` 解析地址；
  播放经 `MediaTransportPlan`（需要头时走 `segment_proxy`）；Range 用 `bytes=0-1` 探测。
  **缺口**：CDN 过期无预判，只有失败后恢复；真实播放未验证。
- **阿里 PARTIAL**：官方网页登录（refresh_token 或 WebView），`AliyunSession` 带 `expiresAt` 提前刷新；
  `downloadUrlOpen`/`downloadUrlOfOwnFile` 带服务端 `expiration`；播放走 `aliyun_view.dart:440 PlayerView`。
  **缺口**：API 头（`kAliyunWebHeaders`）未带进播放器；真实播放未验证。
- **UC BLOCKED**：`lib/catvod/cloud_drive.dart:62/108/118` 只有链接识别与预留键；无授权、无 API、无播放。
  原因：UC 无公开稳定开放授权，第三方实现依赖易变网页协议，无法验证。
- **百度 BLOCKED**：`catvod_repository.dart:645`、`subscription_crawl.dart:523`、`CatVodEngine.java:1014`
  只有识别与脱敏日志；无授权、无下载地址、无播放。原因：开放平台需资质审核，个人侧只有私有协议。

> 明确不做：不用通用 Provider 接口冒充「四家都已接入」，不为 UC/百度造空壳页面。

---

## 3. P3：阶段 D 遗留逐项复核（按最新代码 + 证据重判）

| # | 项 | 判定 | 依据（代码 / 测试 / 设备） |
|---|---|---|---|
| 1 | 设备身份稳定性 | **PASS** | `lib/data/device_identity.dart`（主键→旧键沿用→`dev-<uuid4>`）；`test/device_identity_test.dart` 10 例；真机导出包 `deviceId=dev-9a563749-…`（不再为空） |
| 2 | 收藏入口与身份作用域 | **PASS** | `lib/ui/detail/detail_favorite_button.dart` + `lib/data/favorite_scope.dart`；`test/favorite_entry_test.dart` 10 例；真机详情页收藏按钮置灰环 → 数据页「收藏 1 条 · 来源 …box@main/m.json · 玩偶」 |
| 3 | 备份导出、恢复、凭据排除 | **PASS** | SAF 导出到 `Download/mazha-backup-…json`（3581 B），包内 `excluded=[quark_cookie, aliyun.session.v1, aliyun.oauth.v1, webdav.password, keystore.private]`；系统选择器重选恢复「新增 0 / 跳过 2 / ok」；坏文件「恢复被拒绝: notJson（原数据未变）」；版本 99「unsupportedVersion（原数据未变）」 |
| 4 | WebDAV 基础同步 | **PASS** | 真实服务 `PROPFIND 404 → MKCOL 201 → PUT 10278 B 201`、再同步 `noop: 两边一致`（`docs/evidence/source_p7_phase_d_batch/dav_requests.log`） |
| 5 | WebDAV 真实冲突 | **PARTIAL** | `test/webdav_conflict_real_http_test.dart` 3 例（真 `HttpServer` 回环、旧 ETag → 412、`SyncStatus.conflict` 且不覆盖）；**真实双端并发**只有一台设备 → BLOCKED |
| 6 | 墓碑传播与防复活 | **PARTIAL** | `test/tombstone_cross_device_test.dart` 5 例（两份独立 prefs 副本：删→同步→不复活、旧备份回灌不复活、未全确认不清理、全确认才清理）；`_reloadAfterImport()` 修掉「导入成功界面不更新」；**双物理设备**未验证 |
| 7 | 设置范围校验 | **PARTIAL** | `PlaybackPosition.clamp` + `savePosition(durationMs:)`；`test/playback_position_range_test.dart` 7 例；**真机播放进度**无可起播源 → NOT TESTED |
| 8 | QR 生产接线 | **PARTIAL** | §1：8 例接线测试 + 真机二维码渲染/轮询；扫码授权闭环 NOT TESTED |
| 9 | 四家网盘能力 | PARTIAL / BLOCKED | §2 |

> 与 138 条矩阵的关系：本次没有新增能力条目；2.10-2 由「只有底层」变为「已接线、待真机授权验证」，
> 2.10-5/7/8 仍「待验证」，UC/百度仍「未接入」。

---

## 4. 本轮改动与提交

| 提交 | 内容 |
|---|---|
| `2088859` | `docs(pan): qr provider wiring plan and protected-file change list (D final P0)` |
| `2e89fe8` | `feat(pan): wire qr providers into quark and aliyun drawers (D final P0)` |
| `fffbd6e` | `fix(backup): show requested file name instead of SAF document id (D final P2)` |
| 本轮文档提交 | 本报告 + `MAZHA_PAN_PROVIDER_MATRIX.md` + 证据 |

保护面：`lib/ui/pan/*` 两处状态机数据源（视觉零改动）、`lib/ui/data/data_hub_view.dart` 一处文案与日志。
`lib/ui/player`、`lib/theme`、`lib/widgets`、`lib/l10n`、`lib/ui/mine`、`android/**/auth*` 未改。

## 5. 验收数据

- `flutter analyze lib --no-pub` → **243 issues / 0 error**（比阶段 D 基线 245 少 2）。
- `flutter test` → **846 passed / 16 failed**；16 条与 `092cebb` 基线逐条同源
  （`app_smoke_test` 1、`l10n_coverage_test` 1、`player_tracks_test` 1、`source_health_e2e_test` 4、
  `source_health_persistence_test` 3、`source_health_test` 4、`vertical_dock_geometry_test` 2）。
- 本轮新增测试 8 条（`test/qr_wiring_test.dart`），加上一批 25 条（身份 10 / 双副本 5 / DAV 冲突 3 / SAF 7）。
- APK **2063**：`18,815,572 B`、SHA256 `947BDF5780475C14CA80BB964B53140EC5F40BD862C5C0ACB715AC1FDB92B123`、
  versionCode 2063、装机 `2026-11-20 13:26:56`、设备 SM_W9025（`RFCX61NMQQM`）。

## 6. 未完成项与阻塞原因

| 项 | 状态 | 原因 |
|---|---|---|
| 夸克扫码到「授权成功」整段 | NOT TESTED | 无可用夸克账号；二维码与轮询已真机验证 |
| 夸克/阿里真实网盘播放 | NOT TESTED | 无登录态、无可用分享链接/自有媒体文件 |
| WebDAV 真实双端并发冲突 | BLOCKED | 只有一台测试设备；单端 412 已用真 HTTP 覆盖 |
| 墓碑双物理设备 | PARTIAL | 用两份独立 prefs 副本等效验证，未上第二台设备 |
| 播放进度真机落盘/恢复 | NOT TESTED | 当前订阅无可用起播源 |
| UC / 百度接入 | BLOCKED | 无可用的公开、稳定、可验证授权接口 |

## 7. 阶段 E 准入清单（建议，不作为启动指令）

进入阶段 E 前必须先补齐：

1. **真实起播**：至少一条可播放的站点源/网盘文件，跑通首帧、Range、请求头、进度落盘。
2. **网盘授权闭环**：夸克扫码确认后的凭据保存与原请求恢复；阿里 refresh_token 过期自动续期实测。
3. **双设备**：WebDAV 真并发冲突 + 墓碑跨设备不复活。
4. **错误恢复**：401/410/DNS/超时/解码器五类在真实链路上的恢复动作。
5. **性能基线**：首帧、连续播放吞吐、代理缓存峰值、退出后残留。
6. UC/百度若仍无授权渠道，保持 BLOCKED 并在阶段 E 计划中明确不承诺接入。

> 本轮到此停止，不启动阶段 E。
