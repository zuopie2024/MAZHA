# MAZHA 历史债务总账（HISTORICAL DEBT REGISTER）

> 任务：m77000「全局纠偏与重整」第一轮交付物 ①。
> 事实基线：`HEAD = 258bf00`（2026-11-20 16:05:50 +0800），工作区 clean；
> `flutter test` **879 passed / 16 failed**；`flutter analyze lib --no-pub` **243 issues / 0 error**；
> 装机 APK **2067** `18,828,904 B` / `SHA256 E6BB86EE8F60DA315A1F7C40670ED52438378C3FFF6701F9A090EA9AD5F38EEC`。
>
> 本文件只记录**可追踪**的历史债务：每条都有真实提交、文件行号、测试或真机证据。
> 状态词：`OPEN`（未解决）/ `PARTIAL`（部分解决）/ `FIXED`（已修，含回归证据）/ `BLOCKED`（外部条件阻塞）/ `NOT TESTED`（无验证）/ `ACCEPTED`（设计取舍，不再修）。

## 0. 债务类型分布

| 类型 | 条目 | 说明 |
|---|---|---|
| A 历史架构错误 | D-001 … D-008 | 双模型、双入口、双恢复、默认重试、dev 代码进包 |
| B 历史实现错误 | D-009 … D-024 | 只模型不接线、只识别不落地、修一半 |
| C 历史验收错误 | D-025 … D-029 | 单测/页面打开被当成真机通过或起播 |
| D 历史遗留堆积 | D-030 … D-032 | 基线红测试、死常量、状态索引缺失 |

---

## A. 历史架构错误

### D-001 线路显示名与 provider / 解析方式混为一谈

| 字段 | 内容 |
|---|---|
| 所属系统 | 播放 / 订阅 |
| 问题类型 | 历史设计错误 |
| 首次发现 | 2026-11-20（E-W1 纠偏，m76797） |
| 相关提交 | `85924c4`（错误方向）→ `586825f`、`3038d17`（修正）→ `258bf00`（报告） |
| 相关文件 | `lib/catvod/catvod_models.dart:65-76`、`:155-175`；`lib/ui/detail/unified_detail_view.dart:722` |
| 原始目标 | 让玩偶三条线路有可读名称 |
| 实际行为 | 第一版把用户确认的名称 `夸父原/夸父智/嘟嘟无限` 判为「伪造别名」删除，界面退回 `轉存原畫/分享原畫/代理普畫`；同时详情页芯片绕过 `label` 直接用 `flag` |
| 问题原因 | 把「显示名 = 别名」当成事实错误；没有把 `flag`（spider 原样）与 `label`（显示）分开建模 |
| 用户影响 | 用户确认的正确名称被删；同一线路详情页与播放页两个名字 |
| 当前状态 | `FIXED`（`_lineDisplayNames` + `EpisodeGroup.sourceName/quality`；芯片改 `label`） |
| 修复策略 | 保留（三分：`flag` / `displayName` / `sourceName`） |
| 依赖 | 无 |
| 验收方式 | `test/pan_provider_test.dart` 30 例 + 2067 真机截图 |
| 证据 | `docs/evidence/source_p7_phase_e/e_w1b_line_names_2067.png`、`…_2066_before_ui_fix.png` |

### D-002 网盘分享链接被判成 HTTP 直链（分派顺序错误）

| 字段 | 内容 |
|---|---|
| 所属系统 | 播放 |
| 问题类型 | 历史设计错误 |
| 首次发现 | 2026-11-20 审计（`docs/MAZHA_BUSINESS_CORRECTION_AUDIT.md` §1） |
| 相关提交 | `85924c4`（前置 provider 判定） |
| 相关文件 | `lib/catvod/catvod_repository.dart:906-958`（原 http 分支在 provider 判定之前） |
| 原始目标 | 播放器把任意可播 URL 交给内核 |
| 实际行为 | `https://pan.baidu.com/s/…`、`https://drive.uc.cn/s/…` 会先命中 `http(s)` 分支被当成直链媒体，永远到不了网盘判定 |
| 问题原因 | 先写「直链」后补「网盘」，分支顺序按历史增量堆积，没有中间层协议判定 |
| 用户影响 | 百度/UC 线路被当直链硬播 → 一定失败，且错误信息误导 |
| 当前状态 | `FIXED`（`detectPanProvider` 前置于 http 分支） |
| 修复策略 | 保留（判定顺序 + 拒绝分派） |
| 依赖 | 无 |
| 验收方式 | 真实 `CatVodRepository(routeMode: RouteMode.off)` 抛「百度网盘」「UC网盘」单测 |
| 证据 | `test/pan_provider_test.dart` |

### D-003 同一线路两套字段表达（flag / label 分裂）

| 字段 | 内容 |
|---|---|
| 所属系统 | 播放 |
| 问题类型 | 历史架构错误（重复模型） |
| 首次发现 | 2026-11-20（D-001 审计过程） |
| 相关提交 | `586825f` |
| 相关文件 | `lib/catvod/catvod_models.dart:155-175`、`lib/ui/detail/unified_detail_view.dart:722`、`lib/ui/player/player_view.dart:371` |
| 实际行为 | 详情页用 `groups[i].flag` 渲染、播放页用 `label`，同一条线路两个名字；`_lineAlias` 只作用于 label，所以删表后详情页仍显示原名 |
| 问题原因 | `EpisodeGroup` 只有 `flag`/`label` 两个字段，缺少「站源原名 / 显示名 / 槽位 / 画质」维度 |
| 用户影响 | 界面命名不一致；修一处不生效 |
| 当前状态 | `FIXED` |
| 修复策略 | 保留（`sourceName` + `label` + `quality` + `slot`） |
| 验收方式 | 源码静态护栏测试（详情页必须用 `groups[i].label`） |
| 证据 | `test/pan_provider_test.dart` 静态护栏用例 |

### D-004 dev 原型代码随发布包进树

| 字段 | 内容 |
|---|---|
| 所属系统 | 全局 |
| 问题类型 | 历史遗留堆积 |
| 首次发现 | 2026-11-25 审计 |
| 相关提交 | 多次播放器视觉迁移提交（`P2_S12_P_UI-2C-*`） |
| 相关文件 | `lib/dev/` 14 个文件：`kernel_selftest.dart`、`legacy_probe.dart`、`fold_probe/*`(6)、`player_proto/*`(6) |
| 原始目标 | 视觉/内核实验页与自检入口 |
| 实际行为 | 生产 `lib/` 内保留完整原型播放器（`proto_player_page.dart` 300+ 行）与折叠探针，随 APK 编译（无 tree-shake 保证） |
| 问题原因 | 原型直接写在 `lib/`，没有 `dev` flavor 或 `assert` 隔离 |
| 用户影响 | 包体与维护成本；误改原型可能影响生产入口 |
| 当前状态 | `OPEN` |
| 修复策略 | `REMOVE`（迁移到独立包/`--dart-define` 门禁） |
| 依赖 | 确认无生产引用（需一次 `dart analyze` 死代码扫描） |
| 验收方式 | `flutter build apk --analyze-size` 对比 + grep 生产引用为 0 |
| 证据 | `lib/dev/**` 文件清单 |

### D-005 聚合搜索统计口径混杂

| 字段 | 内容 |
|---|---|
| 所属系统 | 订阅 / 搜索 |
| 问题类型 | 历史设计错误 |
| 首次发现 | 2026-11-20 真机（截图 `n3.png`：「已完成 122/147 · 25 搜索中 · 4 源有结果 · 39 无结果 · 78 失败 · 1 原因未知 · 还在搜索…」） |
| 相关文件 | `lib/catvod/aggregate_search_coordinator.dart:144-158` |
| 实际行为 | 一行状态里混入「已发现源/参与源/成功/失败/超时/取消/有结果」多套分母，`122/147` 与 `25 搜索中` 相互矛盾（122+25>147） |
| 问题原因 | 统计字段逐个加，分母未统一 |
| 用户影响 | 用户无法判断「是源没有结果，还是源没参与」 |
| 当前状态 | `OPEN` |
| 修复策略 | `FIX`（统一分母 = 参与源；未参与单列） |
| 依赖 | 无 |
| 验收方式 | 单测：给定 N 参与源，各项之和 = N |
| 证据 | 真机截图（本会话未归档，记录于对话） |

### D-006 Riverpod 3 默认自动重试只关了两处

| 字段 | 内容 |
|---|---|
| 所属系统 | 播放 / 订阅 |
| 问题类型 | 历史实现错误（框架默认值） |
| 首次发现 | 2026-11-20 真机 6 次重复 `QUARK play begin` |
| 相关提交 | `bfb130a` |
| 相关文件 | `lib/providers/retry_policy.dart`、`lib/providers/catvod_providers.dart:589`、`:978` |
| 原始目标 | 失败立即呈现给恢复计划/用户 |
| 实际行为 | riverpod 3.4.3 `ProviderContainer.defaultRetry`（`lib/src/core/provider_container.dart:983`）对任何非 `Error` 异常重试 10 次；只有 `detailProvider`/`playerProvider` 显式 `retry: noProviderRetry` |
| 问题原因 | 框架默认行为被忽略，只在出问题后局部关闭 |
| 用户影响 | 授权类失败被重试 6+ 次（~40 s 转圈） |
| 当前状态 | `PARTIAL`（两处已关，其余 provider 仍继承默认） |
| 修复策略 | `FIX`（在 `ProviderContainer` 全局设置 `retry` 策略，白名单放行幂等查询） |
| 依赖 | 盘点全部 Network provider |
| 验收方式 | 全局容器级单测：抛 `Exception` 只调用 1 次 |
| 证据 | 2064 vs 2063 logcat（`QUARK play begin` 6+ → 1） |

### D-007 错误分类与恢复策略两套并行

| 字段 | 内容 |
|---|---|
| 所属系统 | 播放 |
| 问题类型 | 历史架构错误 |
| 首次发现 | 2026-11-20 审计 |
| 相关文件 | `lib/catvod/catvod_repository.dart:1150-1278`（`QuarkAuthRequired`/`SourcePlayException`）、`lib/catvod/playback_recovery.dart`（恢复计划器）、`lib/ui/player/player_view.dart:417-453`（`_onPlaybackError`） |
| 实际行为 | 错误既有类型化异常，又有 `PlaybackRecoveryPlanner` 的 kind 分类，还有 UI 侧 `_onPlaybackError` 的文案分支；三处都能决定「刷新/重试/换线」 |
| 问题原因 | 分阶段增量添加，没有收敛到单一入口 |
| 用户影响 | 同一错误可能触发双重恢复（刷新 + 重试），或用户取消后被恢复复活 |
| 当前状态 | `OPEN` |
| 修复策略 | `REFACTOR`（唯一 `PlaybackFailure` 分类 + 唯一恢复决策点） |
| 依赖 | D-006 先落地 |
| 验收方式 | 错误矩阵单测：6 类错误 → 唯一决策 |
| 证据 | 代码路径 |

### D-008 取消 / 释放责任分散

| 字段 | 内容 |
|---|---|
| 所属系统 | 播放 |
| 问题类型 | 历史架构错误 |
| 相关文件 | `lib/ui/player/controller/player_facade.dart`（dispose）、`lib/catvod/playback_recovery.dart`（重试计时）、`lib/catvod/pending_playback.dart`（待恢复请求） |
| 实际行为 | 退出播放器时三处各自清理：facade.dispose、recovery 计时器、pending store；无统一「播放会话」owner |
| 问题原因 | 缺少 `PlaybackSession` 概念 |
| 用户影响 | E5（退出后 streams/connections/tasks 归零）无法被证明 |
| 当前状态 | `OPEN` |
| 修复策略 | `REFACTOR`（会话对象持有全部句柄，dispose 一次性释放） |
| 依赖 | D-007 |
| 验收方式 | 真机 + `dumpsys`/`netstat` 前后对比 |
| 证据 | 无（未测） |

---

## B. 历史实现错误

### D-009 夸克分享解析（shareId → stoken → 转存 → 新 fid → 媒体地址）未实现

| 字段 | 内容 |
|---|---|
| 所属系统 | 账号与网盘 |
| 问题类型 | 未完成 |
| 首次发现 | 2026-11-20 审计（`MAZHA_BUSINESS_CORRECTION_AUDIT.md` §1） |
| 相关文件 | `lib/catvod/catvod_repository.dart:906-911`（只认 `quark://`/`quarkown://`）、`:1339-1359`（`_looksLikeUnsupportedPan`） |
| 原始目标 | 站源给分享链接即可播放 |
| 实际行为 | 只有站源直接给出 `quark://` 直供串才会走 `_playQuark`；真实分享链接（`https://pan.quark.cn/s/…`）无解析路径 |
| 问题原因 | 一直依赖站源侧的直供串（第三方 jar 内部完成解析），MAZHA 自己没实现 |
| 用户影响 | 换站点/换线路后无法播放；依赖第三方 jar 才能播 |
| 当前状态 | `BLOCKED`（E-W2 要求真实分享样本与账号，未提供） |
| 修复策略 | `REPLACE`（自建 Quark resolver：shareToken → stoken → 目录 → 转存选中文件 → 轮询 → 媒体地址） |
| 依赖 | 真实夸克账号 + 有效分享链接 |
| 验收方式 | 单测（协议）+ 真机（首帧） |
| 证据 | `_playQuark` 仅接受 `quark://` |

### D-010 百度 / UC 网盘只有识别，没有 Provider

| 字段 | 内容 |
|---|---|
| 所属系统 | 账号与网盘 |
| 现状 | `lib/catvod/pan_provider.dart` 能识别 baidu/uc 并拒绝借用夸克接口；无授权、无分享解析、无播放 |
| 用户影响 | 玩偶的「嘟嘟无限（baidu）」「优汐（uc）」线路在真机上只能得到「这条线路属于百度网盘…不会借用夸克接口硬播」 |
| 当前状态 | `BLOCKED`（缺官方授权方案与样本；D 阶段已判 UC/百度 BLOCKED） |
| 修复策略 | `DEFER` → 需要合法授权方案再 `REPLACE` |
| 验收方式 | 真实账号扫码 + 首帧 |

### D-011 阿里云盘请求头未贯通到播放器

| 字段 | 内容 |
|---|---|
| 相关文件 | `lib/catvod/aliyun_pan.dart:103-106`（`kAliyunWebHeaders`：`Referer: https://www.alipan.com/` + 桌面 UA）、`:119`、`:155`、`:559`；`lib/ui/pan/aliyun_view.dart:440`（`PlayerView`） |
| 实际行为 | API 请求带头，媒体请求未证明带同样的 Referer/UA/Cookie |
| 用户影响 | 阿里 CDN 可能 403，或只能播低码率 |
| 当前状态 | `PARTIAL`/`NOT TESTED` |
| 修复策略 | `FIX`（`PlayerContent.headers` 透传 + 真机抓包） |
| 验收方式 | 真机 403→200 对比 + 首帧 |

### D-012 `proxy://` 无分派（矩阵原判「已完整实现」不成立）

| 字段 | 内容 |
|---|---|
| 相关文件 | `lib/catvod/catvod_repository.dart:958`、`:1380`（仅 `_looksLikeUnsupportedPan`）；全仓无 `proxy://` 解析分支 |
| 实际行为 | 站源给 `proxy://` 时不会被识别成代理方案，会落到内核或报未接入 |
| 用户影响 | 需要反代的站源播放失败 |
| 当前状态 | `OPEN`（台账已把 2.9-10 从 `已完整实现` 降为 `CORE_ONLY`） |
| 修复策略 | `FIX`（协议分派 + 本地代理） |
| 验收方式 | 单测分派 + 真机 Range |

### D-013 详情页滚动后线路 / 选集点击无响应（P0）

| 字段 | 内容 |
|---|---|
| 相关文件 | `lib/ui/detail/unified_detail_view.dart`（线路芯片与选集网格） |
| 复现 | 2064「四渡」、2067「小鞋子」两次：滚动后点线路芯片、选集芯片均无反应，无 `PLAYER page create`/`pan.detect` 日志 |
| 反例 | 同页未滚动时点线路芯片可选中（`g4.png`） |
| 问题原因 | 未定位（怀疑 `Sliver` 命中盒或滚动未 settle 导致坐标落在缝隙，但同一帧坐标经二次核对仍失败） |
| 用户影响 | 真机无法进入播放 → 阻断 E1/E2/E4/E5 全部验收 |
| 当前状态 | `OPEN`（P0） |
| 修复策略 | `FIX`（先加命中日志：`GestureDetector` 包裹芯片打点，确认真实命中盒） |
| 依赖 | 无 |
| 验收方式 | 真机：滚动后单次点击命中并进播放页 |

### D-014 收藏成功无用户可见反馈

| 字段 | 内容 |
|---|---|
| 相关文件 | `lib/ui/detail/detail_favorite_button.dart:79`、`:103` |
| 实际行为 | 日志 `SOURCE_03_A favorite.snackbar skipped (no ScaffoldMessenger)`；收藏成功/取消后界面无提示（星标变化除外） |
| 问题原因 | 详情页 root 无 `ScaffoldMessenger`，降级为只打日志 |
| 用户影响 | 用户不确定是否收藏成功 |
| 当前状态 | `OPEN` |
| 修复策略 | `FIX`（详情页外层补 `ScaffoldMessenger` 或用局部 toast 组件） |
| 验收方式 | 真机点击后出现反馈 |

### D-015 真实起播 / 首帧 / CDN / 择优 / 资源释放全部无证据

| 字段 | 内容 |
|---|---|
| 对应阶段 | E1、E2、E4、E5 |
| 现状 | 订阅里可用的 235 站点中 165 个 `csp_*` 依赖 jar，站源探针 108 站里 player PASS = 0；玩偶 15 条线路全为网盘线路 |
| 阻塞条件 | ① 无合法直连 HTTP 站源 ② 无夸克账号 ③ 无第二条可播线路 ④ 无第二台设备 |
| 当前状态 | `BLOCKED`（E1/E2/E4/E5） |
| 修复策略 | `DEFER` → 条件满足后按 E 阶段判据重跑 |
| 验收方式 | 首帧时间、CDN 206、Content-Range、双线路切换、退出后句柄归零 |
| 证据 | `docs/MAZHA_PHASE_E_ADMISSION.md`、`docs/MAZHA_BUSINESS_CORRECTION_AUDIT.md` |

### D-016 WebDAV 双端真实并发冲突未验证

| 字段 | 内容 |
|---|---|
| 相关提交 | `6eaa32b`（单端真 HTTP 412）、`bebf684`（probe 语义） |
| 实际行为 | 有真 `HttpServer` 回环 412 用例；无两端同时改同一份数据的真实冲突 |
| 当前状态 | `BLOCKED`（单机 + 单设备） |
| 修复策略 | `DEFER` |
| 验收方式 | 两台设备各自改收藏 → 第二次上传 412 → 冲突可见可恢复 |

### D-017 墓碑跨设备只有 prefs 快照

| 字段 | 内容 |
|---|---|
| 相关提交 | `dcade09`（`test/tombstone_cross_device_test.dart` 5 例） |
| 说明 | 用两份独立 prefs 快照模拟两台设备，**不是**两台真实设备 |
| 当前状态 | `PARTIAL` |
| 修复策略 | `DEFER`（第二台设备） |
| 验收方式 | 双机同步 → A 删除 → B 不复活 |

### D-018 单设备 SAF 回灌「不复活」未读结果

| 字段 | 内容 |
|---|---|
| 现场 | 2064/2067：导出含收藏的包 → 取消收藏 → 从系统文件恢复 → 结果未被读取（截图 `k3.png` 未解析） |
| 当前状态 | `NOT TESTED` |
| 修复策略 | `FIX`（重跑） |
| 验收方式 | 恢复报告 `墓碑挡下 ≥1` 且收藏仍 0 |

### D-019 云盘流播放与本地重封装缺失

| 字段 | 内容 |
|---|---|
| 对应条目 | 2.10-5、2.10-6 |
| 现状 | 无本地 HTTP 包装、无按需 remux |
| 当前状态 | `BLOCKED`/未实现 |
| 修复策略 | `DEFER` |

### D-020 进度 clamp 已修但真机未验

| 字段 | 内容 |
|---|---|
| 相关提交 | `2407b05` |
| 代码 | `lib/providers/playback_providers.dart` `PlaybackPosition.clamp`（≤0→0；有 duration 截断；无 duration 12 h 上限） |
| 测试 | `test/playback_position_range_test.dart` 7 例 |
| 当前状态 | `PARTIAL`（无起播 → 无真实进度写入） |
| 修复策略 | `FIX`（起播可用后补） |

### D-021 设备身份稳定（单设备已验证）

| 字段 | 内容 |
|---|---|
| 相关提交 | `b0908bd` |
| 代码 | `lib/data/device_identity.dart`（`device.id.v1` / legacy `sync_device_id.v1` / `dev-<uuid v4>`） |
| 测试 | `test/device_identity_test.dart` 10 例 |
| 真机 | 导出包 `deviceId=dev-9a563749-…`（非空，D 前为空） |
| 当前状态 | `PARTIAL`（跨设备独立性未验） |
| 修复策略 | `KEEP` |

### D-022 收藏入口只在详情页

| 字段 | 内容 |
|---|---|
| 相关提交 | `11087ae` |
| 现状 | 详情页 Star 可收藏（作用域身份 `favorite:<sub>:<siteKey>:<vodId>`）；列表/搜索/历史无收藏入口 |
| 当前状态 | `PARTIAL` |
| 修复策略 | `FIX`（列表长按/更多菜单） |

### D-023 订阅改绑入口落在保护文件

| 字段 | 内容 |
|---|---|
| 相关提交 | `5df297a`（`lib/ui/subscription/subscription_view.dart` +93） |
| 说明 | 为让 `rebind` 有生产入口，在保护文件里加编辑按钮；已独立提交并记录 diff |
| 当前状态 | `ACCEPTED` |
| 修复策略 | `KEEP` |

### D-024 二维码统一抽象已接线，但授权闭环未验

| 字段 | 内容 |
|---|---|
| 相关提交 | `2e89fe8`（接线）、`2fa…` 前序 |
| 代码 | `lib/data/pan_qr_wiring.dart:16/26/44`；`lib/ui/pan/quark_tv_login_view.dart:61`；`lib/ui/pan/aliyun_qr_login_view.dart:116` |
| 真机 | 2063 日志 `startAuth ok qr.len=4860 qt.len=32`，抽屉渲染真实二维码 |
| 未验 | 扫码确认 → 授权成功 → 凭据保存 → 原请求恢复（无账号） |
| 当前状态 | `PARTIAL`（台账 2.10-2：`只有底层` → `WIRED`） |
| 修复策略 | `KEEP` + `DEFER`（等账号） |

---

## C. 历史验收错误

### D-025 「站源可初始化」被当成「站点兼容」

| 字段 | 内容 |
|---|---|
| 证据 | 探针 751 条 / 108 站：instantiate PASS 45、home PASS 28、**detail PASS 3**、**player PASS 0** |
| 说明 | 历史上多处把 `init/home` 成功写入兼容性结论；真实可播放站点为 0 |
| 当前状态 | `OPEN`（口径已在 `MAZHA_BUSINESS_CORRECTION_AUDIT.md` 纠正） |
| 修复策略 | `FIX`（能力台账分列 5 级证据） |

### D-026 「播放页打开」被当成「起播」

| 字段 | 内容 |
|---|---|
| 证据 | 阶段 C/D 多次记录 `PLAYER page create` 即视为播放链路通；阶段 C 全程未出现首帧 |
| 当前状态 | `OPEN`（已在 E 阶段准入中改判 NOT TESTED） |

### D-027 「Range 探针 200/206」被当成「真实 CDN Range」

| 字段 | 内容 |
|---|---|
| 证据 | `lib/catvod/catvod_repository.dart:1084` 只发 `Range: bytes=0-1` 探活；无真实 CDN 206/Content-Range 证据 |
| 当前状态 | `NOT TESTED` |
| 修复策略 | `FIX`（真实 CDN 抓包） |

### D-028 「UI 有设置项」被当成「支持该能力」

| 字段 | 内容 |
|---|---|
| 证据 | 2.5-3 解码、2.5-5 HDR、2.5-8 字幕：`lib/ui/player/panels/player_option_sheets.dart:280-300` `_CapabilityRow` 三态「未接入/未知/可用」 |
| 当前状态 | `OPEN`（台账 `UI_ONLY`） |
| 修复策略 | `FIX`（要么接底层，要么从 UI 移除） |

### D-029 「文档计划」被当成「已实施」

| 字段 | 内容 |
|---|---|
| 证据 | QR 接线方案（`2088859`）与实现（`2e89fe8`）分开提交，中间状态曾被报告中混写 |
| 当前状态 | `FIXED`（报告已区分「方案/实现」） |
| 修复策略 | `KEEP`（提交粒度纪律） |

---

## D. 历史遗留堆积

### D-030 16 条测试长期失败（基线红）

| 字段 | 内容 |
|---|---|
| 现状 | `flutter test` 879 passed / **16 failed**，与 `092cebb` 基线同源：`app_smoke`1、`l10n_coverage`1、`player_tracks`1、`source_health_e2e`4、`source_health_persistence`3、`source_health`4、`vertical_dock_geometry`2 |
| 风险 | 基线红会掩盖新增失败；每次只能按「同源」口头对账 |
| 当前状态 | `OPEN` |
| 修复策略 | `FIX`（先把 16 条改成显式 `skip`/`todo` 带 issue 号，或修绿） |
| 验收方式 | 全量绿或 16 条带注释 skip |

### D-031 死常量 `BackupKeys.deviceId`

| 字段 | 内容 |
|---|---|
| 证据 | `lib/data/backup_service.dart:22` `static const String deviceId = 'sync_device_id.v1';` 已无引用（改用 `DeviceIdentity`） |
| 当前状态 | `OPEN`（小债） |
| 修复策略 | `REMOVE` |

### D-032 历史状态标记缺少统一索引

| 字段 | 内容 |
|---|---|
| 证据 | `docs/*.md` 中 `PARTIAL` 出现 **552** 次、`BLOCKED` **353** 次、`NOT TESTED` **79** 次（词频统计，非唯一条目） |
| 说明 | 各阶段报告各自记状态，没有唯一索引；同一能力在 4–6 份文档里重复记状态 |
| 当前状态 | `OPEN` → 本任务用 `MAZHA_MASTER_CAPABILITY_LEDGER.md` + 本文件收敛 |
| 修复策略 | `KEEP`（历史文档不改）+ 唯一台账 |

---

## E. 债务 → 台账 → 阻塞登记 的对应

| 债务 | 台账条目 | 阻塞登记 |
|---|---|---|
| D-009 / D-010 / D-019 | 2.10-1、2.10-5 | B-01 夸克账号、B-02 百度/UC 授权 |
| D-012 | 2.9-10 | — |
| D-013 | 2.4-1、2.4-2 | B-06 真机点击 |
| D-015 | 2.5-*、2.6-1、2.6-3、2.10-7、2.10-8 | B-01…B-05 |
| D-016 / D-017 | 2.11-6、2.11-8 | B-03 第二台设备 |
| D-018 | 2.11-8 | B-07 SAF 回灌结果 |
| D-030 | 全部 | — |

> 本文件不修改任何历史文档、不改写任何历史状态；所有「已修」条目都附提交号与回归证据。
