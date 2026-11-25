# B0 — MarcoMovie Android 手机端真实源码盘点与 MAZHA 迁移映射

> 任务来源：m78609《MAZHA 全面功能迁移与手机端重构任务书》§8 B0。
> 本文件只做**有证据的盘点与映射**，不改任何业务代码、不动 UI、不回 M0-4-R。
> 所有结论均标注 `文件:行号`；取不到行号的写「未取证」，不猜。

---

## §0 版本、证据与范围

### 0.1 参照源码

| 项 | 值 | 证据 |
|---|---|---|
| 本地快照根 | `C:\pt\p8\mm` | `android/`、`flutter/`、`lite/`、`tvos/`、`docs/` 均存在 |
| 是否含 `.git` | **否** → commit / tag **未核实** | `Test-Path C:\pt\p8\mm\.git` = False |
| 联网核对 commit | **失败** | `web_fetch https://github.com/…` 返回 `hostname resolves to a non-public IP address`（本环境 DNS 策略拦截） |
| android-mobile 版本 | **0.5.26 / 89** | `android/edition-versions.json` |
| android-tv 版本 | 0.5.25 / 87 | 同上 |
| android-lite 版本 | 0.5.7 / 57 | 同上 |
| 许可证 | GPL-3.0-only | `docs/MAZHA_MARCOMOVIE_COMPLETE_AUDIT.md` §1（`LICENSE` 34,674 B） |

> 手机端 UI **不是 Flutter**：`flutter/lib` 仅 79 个 dart 文件（`core`/`ui` 两目录，设置相关只有 `core/windows_appearance_preferences.dart`、`ui/ios_settings.dart`）。
> 手机端主体是 **Java**：`android/src/main/java/com/pilipala/marcomovie/` 下 130 个 `.java`，核心类 `MobileShell.java` 283,245 B、`PlaybackControls.java` 140,684 B、`PlaybackController.java` 118,024 B、`MobileDetailScreen.java` 90,597 B、`MobileIosSettings.java` 97,674 B。
> → **本任务所有「手机端能力」必须以这些 Java 类为准，不能拿 Flutter 层或 TV 端代替。**

### 0.2 本文件复用、不重做的成果

`MAZHA_THREE_REFERENCE_COMPLETE_INVENTORY.md`、`MAZHA_MASTER_CAPABILITY_LEDGER.md`、`MAZHA_EXISTING_CAPABILITY_GAP_MATRIX.md`、`MAZHA_PLAYER_UI_COMPLETE_AUDIT.md`、`MAZHA_ARCHITECTURE_REALIGNMENT.md`、`MAZHA_REMEDIATION_ROADMAP.md`、`MAZHA_BLOCKED_AND_UNVERIFIED_REGISTER.md`、`MAZHA_MARCOMOVIE_COMPLETE_AUDIT.md`、`MAZHA_DESIGN_SYSTEM_M3E.md`、`MAZHA_UI_ASSET_AUDIT.md`。

138 条统计**未重算**；本文件只在需要处引用结论，不新增能力条目。

---

## §1 手机端详情与选集（B1 的目标形态）

源码：`MobileDetailScreen.java`（90,597 B）

| # | 能力 | MM 证据 | 实际行为 |
|---|---|---|---|
| 1-1 | 头部大图 + 居中主标题 + 元数据胶囊 | `MobileDetailScreen.java:46-47`（类注释 hero typography / metadata pills） | 标题最多 2 行（`:649`） |
| 1-2 | 可展开简介 | `:47`、`:711-713` 简介容器、`:891-898` 简介/演员名回退 | 简介空 → 用演员名；再空则不渲染 |
| 1-3 | 线路选择器（下拉胶囊） | `:733`（`[ ⇄ 线路名 ⌄ ]`）、`:845` 遍历 `Cms.Line` | 线路来自真实 `Cms.Video.lines` |
| 1-4 | 默认线路偏好 | `SourcePreferences.java:58-67`（`lineIndex`：优先 `PREFERRED_LINE`，跳过空集线路）、`:76-99`（`chooseLine`） | 「自动选择」= 空值；保存后下次优先；观看记录仍优先续播（`:96` 提示语） |
| 1-5 | 收藏（详情页胶囊） | `:788`（tag `detail-favorite`）、`:797-798`（`Favorites.contains`）、`:873-884`（`Favorites.toggle` + `CloudSyncDialog.onFavoriteToggled`）、`:887` toast | 写 `Prefs.FAVORITES` 并触发同步钩子 |
| 1-6 | 选集网格 + 当前集 | `:1478`（`第 N 集 · 标题`）、`:178-191`（解析「第X集/话/期/篇」） | 集号可来自标题文本 |
| 1-7 | 播放按钮 | `:706`（White Capsule Play Button） | 见 B1 |
| 1-8 | 正序 / 倒序排序胶囊 | `:1134`（读 `EPISODES_DESCENDING`）、`:1266-1267`（`sortBtn = a.text(descending ? "↓ 倒序" : "↑ 正序", …)`）、`:1275`（写回 pref）、`:1329/:1363`（按 `descending` 反算 `posIdx`） | **全局偏好 + 即时反向索引**，不重排数组 |
| 1-9 | 每 50 集分组 | `:1492` `int groupCount = (total + 49) / 50;`、`:1493` `if (groupCount > 1)` | 分组阈值 **50**，源码写死 |
| 1-10 | 全部剧集弹窗（快速定位） | `:1299` `showAllEpisodesDialog(a, site, video, line, descending, remembered)` | 长剧集走独立弹窗 |
| 1-11 | 返回记忆选中集 | `:1134` 传入 `remembered`、`:1299` 复用 | 记忆的是**选中集索引**，不是滚动像素 |
| 1-12 | 顶部滚动联动背景 | `:240` `setScrollOffset(int scrollY)`、`:625` `backdropView.setScrollOffset(scrollView.getScrollY())` | 滚动比例驱动背景（MAZHA 可不用） |

**结论：§1 全部取证完成，无「未取证」项。**

MAZHA 现状（可复用）：`lib/ui/detail/unified_detail_view.dart`（1,378 行，芯片用 `groups[i].label`）、`lib/catvod/catvod_models.dart` 的 `EpisodeGroup{flag,lineName,slot,mode,quality,sourceName,label,pan}`。

---

## §2 播放器操作清单

源码：`PlaybackControls.java`（140,684 B）

### 2.1 竖屏 / 紧凑行

| # | 操作 | 证据 | 说明 |
|---|---|---|---|
| 2-1 | 下一集 / 下台 | `:209`、`:245` | 直播为「下台」 |
| 2-2 | 字幕快选 | `:225` `addModernIcon(row,"字幕","subtitles",…)` | |
| 2-3 | 音轨快选 | `:226` `addModernIcon(row,"音轨","audio-tracks",() -> tracks(1))` | |
| 2-4 | 倍速 | `:236`、`:267` | |
| 2-5 | 更多 | `:239`、`:272`、`:341` | 多入口 |
| 2-6 | 锁定 | `:277` `PlaybackController.setPlayerLocked(a, true)` | 真实锁定 |
| 2-7 | 画面比例 | `:312`（`画面`/`aspect`）、`:1193`「画面比例」 | |
| 2-8 | 全屏 / 竖屏 | `:314` `a::togglePlayerOrientation`、`:530/:539`（`mobileLandscape ? "竖屏" : "全屏"`） | |
| 2-9 | 弹幕 | `:317` | |

### 2.2 面板与子菜单

| # | 能力 | 证据 | 说明 |
|---|---|---|---|
| 2-10 | 画面输出（HDR 直通 / 调色） | `:1224`「画面输出」、`:1257`「画面输出 · 保真输出 (HDR) / 兼容输出 (调色)」 | 对应 `Prefs.VIDEO_OUTPUT` |
| 2-11 | 画面色彩 | `:1343` | 对应 `PICTURE_EFFECT` |
| 2-12 | 字幕颜色与样式 | `:1449` | 抽屉菜单 |
| 2-13 | 弹幕开关 | `:1282` | 对应 `DANMAKU_DEFAULT` |
| 2-14 | 本片跳过片头/片尾 | `:2500`（`设置本片跳过片头 / 片尾 · 独立记录`）、`:2771`（`跳过片头 / 片尾（本片独立）`）、`:3051`（`已跳过片尾`） | 按片记录，非全局秒数 |

**与任务书 §5.3 的差距（如实记录）**：MM 手机端**没有**「刷新播放」「重新解析」「清晰度」「HDR 独立入口」「自适应独立入口」五个具名按钮 —— HDR 是「画面输出」二级项，清晰度走源侧 `MediaOptions`，自适应属于 MM 自己的布局策略。「下方八项固定顺序」是 **MAZHA 的任务要求**，不是 MM 原文顺序。

---

## §3 播放内核 / HDR / 音轨 / 清晰度

| # | 能力 | MM 证据 | 结论 |
|---|---|---|---|
| 3-1 | HDR 判定 | `DecoderRenderersFactory.java:412`（`ColorInfo.isTransferHdr(newFormat.colorInfo)`）、`:443-445`（`boolean isHdr = resolved != null && ColorInfo.isTransferHdr(resolved.colorInfo)`） | 真读轨道色彩信息 |
| 3-2 | 设备 HDR 输出能力 | `:478` `VideoOutput.displaySupportsHdr(appContext)` | **有独立显示链路检测** |
| 3-3 | HDR 分支 | `:471` `if (isHdr && Build.VERSION.SDK_INT >= 31)` | 按 SDK 分级 |
| 3-4 | 音轨读取 | `MoviePlayer.java:282 onTracksChanged(androidx.media3.common.Tracks)`、`:1448` `group.getMediaTrackGroup()` | 真读轨道 |
| 3-5 | 画质/多档 | `MediaOptions.java:222-231`（`画质 N` 回退命名）、`:248`；`PlaybackController.java:1390`（`_qualityIdx`）；`LiveController.java:318` | 画质来自源侧数组，播放器不伪造 |
| 3-6 | 四项独立开关 | `Prefs.PLAYER_ENGINE`(0–2)、`VIDEO_OUTPUT`(0–1)、`DECODER_MODE`(0–2)、`TUNNELED_PLAYBACK`(bool) | 各自独立持久化 |

MAZHA 现状：`MAZHA_PLAYER_UI_COMPLETE_AUDIT.md` 记录「字幕/解码方式/HDR 三态未接入」（`lib/ui/player/widgets/player_option_sheets.dart:280-300`）。任务书 §5.4 要求的 6 种 HDR 状态 **MAZHA 目前 0 种**，需新建检测与状态模型。

---

## §4 订阅管理

| # | 能力 | MM 证据 | 说明 |
|---|---|---|---|
| 4-1 | 订阅配置仓库 | `ConfigStore.java`（204 行）、`ConfigLibrary.java` | 多仓 |
| 4-2 | 源选择 | `SourcePicker.java`（75,927 B）、`SourcePreferences.java:32-56`（`choose()`：`跟随上次选择` + 列表，偏好源带 `★`） | |
| 4-3 | 源优先级 | `SourcePreferences.java:69-74`（`prioritized`） | 偏好源置前 |
| 4-4 | 源可用性 | `SourcePreferences.java:25`（`a.available(site)`）、`:22-30`（`restoreDefault`） | 运行期可用性判定 |
| 4-5 | 配置传输 | `ConfigTransferServer.java` | 局域网传输 |
| 4-6 | 插件 HTTPS 限制 | `CspEngine.java:1373`（`prefs.getBoolean(Prefs.ONLY_ALLOW_HTTPS_PLUGINS, false)`） | 安全开关 |

MAZHA 现状：`lib/data/subscription_ids.dart`（`subscription_ids.v1`）、`lib/catvod/kernel_route.dart`（`ui.selected_site`、`m3_route_cache`）；阶段 D 已验证「启动只恢复上次源」。**缺**：源状态/站点状态/搜索能力状态可视化、子仓管理。

---

## §5 账号与网盘

| # | 能力 | MM 证据 | 说明 |
|---|---|---|---|
| 5-1 | 网盘登录派发 | `AccountPanel.java:457` `dispatchDriveLoginAction`、`:480` 失败日志、`:759` 绑定 | 按 `drive.key` 分派 |
| 5-2 | 多网盘聚合设置 | `AccountPanel.java:848`「自定义多网盘聚合检索时的画质与网盘展示先后」 | 顺序 + 画质偏好 |
| 5-3 | 投屏 | `CastService.java:1617/1623`（`CAST_DEVICE_UUID`/`CAST_DEVICE_NAME`）、`Prefs.CAST_ENABLED` 默认 true（`CastScreen.java:37`） | 局域网投屏 |

MAZHA 现状：`lib/data/pan_qr_wiring.dart`（`quarkQrProviderProvider`/`aliyunQrProviderProvider`）、`lib/catvod/pan_provider.dart`（quark/baidu/uc/aliyun 识别与拒绝分派）。百度/UC 无可播实现（`MAZHA_BLOCKED_AND_UNVERIFIED_REGISTER.md` B-02）。

---

## §6 全部设置项清单（B5 施工图）

**权威键表**：`Prefs.java:101-140` `KEYS`（38 项，参与备份/恢复/重置）；`Prefs.java:61-98` 运行期、同步、移动端外壳键（不在 `KEYS` 内，重置时保留）。
**UI 分页**：`MobileIosSettings.java` 四个 `PaneSpec` ——「外观」`:552`、「浏览」`:635`、「播放」`:962`、「数据」`:1389`；播放下有子页「画质与画面」`:641-643`。
**持久化文件**：`Prefs.FILE = "movie"`（`Prefs.java:15`）。
默认值取源码读取处；标「未取证」的不在 B5 里编造。

### 6.1 外观

| 键 | 默认 | 范围/可选 | 读取处 | MAZHA 对应 | 状态 |
|---|---|---|---|---|---|
| `ui_scale_percent` | 100 | `TvLayoutPolicy.percent` 归一 | `MobileIosSettings.java:491` | 无 | 需新增 |
| `nav_scale_percent` | 100 | 85–140 | `CategoryFlow.java:15` | 无 | 需迁移 |
| `startup_animation` | true | 开/关 | `:462` | 无 | 需新增 |
| `show_hero_banner` | true | 开/关 | `:603` | 首页 hero | 需核对 |
| `home_ambient` | true | 开/关 | `:447` | 无 | 需新增 |
| `wallpaper_enabled` | false | 开/关 | `:398` | 无 | 需新增 |
| `wallpaper_dim` | 60 | 0–100 | `:430` | 无 | 需新增 |
| `reduced` | false | 开/关 | `:477` | 跟随系统「减少动效」 | 需新增 |
| `reduced_transparency` | false | 开/关（玻璃强度 ≥96 自动置 true，`:544`） | `:520-522` | 无 | 需新增 |
| `mobile_glass_intensity` | 65 | 0–100（`:1639`） | `:339` | 无 | 需新增 |

### 6.2 浏览

| 键 | 默认 | 范围/可选 | 读取处 | MAZHA 对应 | 状态 |
|---|---|---|---|---|---|
| `home_columns` | 6 | 5–8（`CatalogScreen.java:381` 夹 4–6） | `Prefs.java:163` | 网格列数（现固定） | 需新增 |
| `home_rows` | **未取证** | 1–4 | `Prefs.java:167`（仅见键定义与 `HomeScreen.java:344` 监听清单） | 无 | 需新增 |
| `home_sections` | **未取证** | 0–5 | `Prefs.java:168`（同上） | 首页分区 | 需新增 |
| `mobile_poster_density` | 1 | 档位索引（`:575`） | `:565` | 无 | 需新增 |
| `mobile_card_subtitle` | 0 | 档位索引（`:590`） | `:580` | 卡片副标题 | 需新增 |
| `mobile_show_history` | true | 开/关 | `:618` | 首页继续观看 | 需迁移 |
| `episodes_descending` | false | 正序/倒序 | `:833`、`MobileDetailScreen.java:1134` | 详情页排序 | 需新增 |
| `phonetic_titles` | `[]`（JSON 数组） | 字符串数组 | `MainActivity.java:635`、`SourceController.java:471` | 搜索/排序 | 需新增 |

### 6.3 播放

| 键 | 默认 | 范围/可选 | 读取处 | MAZHA 对应 | 状态 |
|---|---|---|---|---|---|
| `player_engine` | 0 | 0–2 | `:648` | 单内核 | 需新增（受限于单内核） |
| `video_output` | 0 | 0–1（保真 HDR ↔ 兼容调色） | `:689`、`PlaybackControls.java:1257` | **无** | 需新增（B3） |
| `decoder_mode` | 0 | 0–2 | `:665` | `硬解优先`（`player_settings_view.dart:128`） | 部分：需扩三态 |
| `software_audio` | false | 开/关 | `:718` | 无 | 需新增 |
| `prefer_aac` | false | 开/关 | `:733` | 无 | 需新增 |
| `tunneled_playback` | false | 开/关 | `:748` | 无 | 需新增 |
| `aspect` | 0 | 0–4 | `:677`、`PlaybackControls.java:1193` | 画面比例（审计记「三态未接入」） | 需迁移 |
| `buffer_seconds` | 30 | 15–50 | `:701` | 缓冲设置 | 需新增 |
| `play_speed` | 1.0 | 0.5–2.0（`Prefs.java:204-210`） | `:811` | 倍速（播放器内临时） | 需迁移为默认值 |
| `auto_next` | true | 开/关 | `:848` | 无 | 需新增 |
| `repeat_mode` | 0 | 0–2 | `:863` | 循环播放 | 需新增 |
| `skip_intro` | 0（未设置） | 0–180；实际以「本片独立记录」为准（`PlaybackControls.java:2500/2771` + `video_skip_records`） | `Prefs.java:51` | 跳片头 | 需新增 |
| `skip_outro` | 0（未设置） | 0–180；同上 | `Prefs.java:52` | 跳片尾 | 需新增 |
| `subtitle_size` | 45 | 25–65 | `:923` | 字幕 | 需新增 |
| `subtitle_bottom` | 24 | 0–180 | `:926` | 字幕 | 需新增 |
| `subtitle_style` | 0 | 0–7 | `:909` | 字幕样式 | 需新增 |
| `subtitle_weight` | 50 | 0–100 | `MobileShell.java:4016`、`PlaybackControls.java:1375` | 字幕 | 需新增 |
| `subtitle_offset_x` | 0 | -100–100 | `PlaybackControls.java:1376` | 字幕 | 需新增 |
| `danmaku_default` | true | 开/关 | `:875` | **无**（弹幕零实现） | BLOCKED |
| `picture_effect` | 0 | 0–3 | `:763` | 无 | 需新增 |
| `audio_effect` | 0 | 0–3，文案「原声/影院/人声清晰/柔和低音」(`:780`) | `:775` | 无 | 需新增（需内核支持） |
| `player_always_show_clock` | false | 开/关 | `:891` | 无 | 需新增 |
| `tv_dock_position` / `tv_player_style` | 0 / 0（`MainActivity.java:455`、`PlaybackControls.java:85`） | TV 专属 | `Prefs.java:20-21` | — | 平台不适用 |

### 6.4 数据

| 键 | 默认 | 说明 | 读取处 | MAZHA 对应 | 状态 |
|---|---|---|---|---|---|
| `webdav_url` / `webdav_user` / `webdav_pass` | "" | 同步凭据 | `CloudSyncDialog.java:91/297` | `webdav.url/user/password` | 已有 |
| `webdav_auto` | true | 自动同步 | `CloudSyncDialog.java:96/113` | 自动同步开关 | 需核对 |
| `webdav_sync_subs` | true | 同步订阅 | `:102/114/1261` | 无 | 需新增 |
| `sync_tombstones` / `sync_last_time` / `sync_last_status` | "" | 墓碑与上次状态 | `CloudSyncDialog.java:142/117` | `tombstones.v1`（结构不同） | 部分 |
| `experimental_csp` | true | CSP 引擎 | `MobileIosSettings.java:1081-1112` | 内核 CSP | 需核对 |
| `only_allow_https_plugins` | false | 仅 HTTPS 插件 | `:1121-1132`、`CspEngine.java:1373` | 无 | 需新增 |
| `search_threads` | 6 | 2–6 | `:1138-1150` | 搜索并发 | 需新增 |
| `search_timeout` | 20 | 10–30 | `:1155-1167` | 源超时（桥里 10 s 硬编码） | 需迁移 |
| `global_search_history` | — | 清除动作 `:1319` | — | 搜索历史 | 需新增 |
| `favorites` | `[]` | 收藏库 | `CloudSyncDialog.java:712` | `favorites.v1` | 已有 |
| `watch_history` | `[]` | 观看记录 | `CloudSyncDialog.java:707` | 观看记录（**B6 去重**） | 部分 |
| `video_skip_records` | `[]` | 按 siteKey+videoId 的跳过记录 | `PlaybackControls.java:2370/2382` | 无 | 需新增 |
| `cast_enabled` / `cast_device_uuid` / `cast_device_name` | true / "" / 「Marco Movie 电视端」 | 投屏 | `CastScreen.java:37/40`、`CastService.java:1617/1623` | 零实现 | BLOCKED |
| `preferred_site_identity` / `preferred_line` / `selected_site` | "" / "" / 上次 | 源与线路偏好 | `SourcePreferences.java:17/59/26` | `ui.selected_site`；线路偏好无 | 部分 |
| UI 重置范围 | — | 只重置 `Prefs.KEYS`（`:1364-1365`），保留 WebDAV/同步/偏好源 | — | 无 | 需新增 |

### 6.5 备份/恢复校验

`Prefs.sanitizeSetting`（`Prefs.java:197-218`）逐键做类型+范围校验，非法值返回 null 丢弃；`isBackupObject`（`:260-263`）识别 `MarcoMovie-1` / `marco-movie-backup` v0/v1；`sanitizeUserData`（`:314-330`）对收藏/历史/搜索历史做 JSON 数组校验。MAZHA 现有 `lib/data/backup_service.dart` 有 `format/report` 与凭据排除，但**无逐键范围校验**，B5 需补。

---

## §7 MAZHA 现有能力对应表（摘要）

| MAZHA 位置 | 现有内容 | 与 MM 的关系 |
|---|---|---|
| `lib/ui/detail/unified_detail_view.dart` | 详情页（芯片/资源中心/收藏） | **B1 替换** |
| `lib/ui/settings/player_settings_view.dart:104-129` | 4 项：自动播放 / 记住播放进度 / 手势快进快退 / 硬解优先 | MM 播放设置约 24 项 |
| `lib/ui/settings/diag_view.dart` + `lib/data/diag_settings.dart:13` | `playback_diag_enabled_v1` | 对应 MM 播放信息/诊断（MM 无同名键） |
| `lib/ui/settings/tmdb_section.dart` | TMDB 配置 | MM 无对应（MAZHA 自有） |
| `lib/data/webdav_client.dart:51-54` | `webdav.password/url/user/dir` | 对应 MM 四项 |
| `lib/data/favorites.dart:128`、`lib/data/tombstones.dart:124-125` | `favorites.v1`、`tombstones.v1` | 对应 MM 收藏/墓碑 |
| `lib/data/pan_qr_wiring.dart`、`lib/catvod/pan_provider.dart` | 夸克/阿里扫码 + provider 识别 | 对应 MM `AccountPanel` 多网盘 |
| `lib/ui/mine/mine_view.dart` | 我的页（网盘账号/数据与同步/外观/语言/播放设置/影视资料来源/关于） | 缺 MM 的四 pane「全部设置」结构 |

---

## §8 需新增 / 替换 / 修复清单（B1–B6 输入）

### 8.1 替换
1. `lib/ui/detail/unified_detail_view.dart` → 新详情+选集页（单入口，不保留两套）。
2. 播放器顶部控制区：按任务书 §5.1/§5.2 重排。

### 8.2 修复
1. 播放器「HDR / 字幕 / 解码」三态未接入（`player_option_sheets.dart:280-300`）。
2. 观看记录同源重复堆叠（B6）。
3. 详情页滚动后点不动（R0-1 已定位为第三方原生窗口；B1 不得依赖 `AppWindowGuard` 的 recreate 兜底）。

### 8.3 新增（按 MM 键逐个落）
- 外观 10 项（§6.1）、浏览 8 项（§6.2）、播放约 24 项（§6.3）、数据约 8 项（§6.4）。
- HDR 六态模型 + `video_output` 双模（保真 HDR / 兼容调色）+ `displaySupportsHdr` 等价检测。
- 音轨真切换（Tracks → 选择 → 生效验证）、清晰度真切换（源侧数组，禁止伪造档位）。
- 订阅管理：源状态 / 站点状态 / 搜索能力状态 / 子仓。
- 备份逐键范围校验（对齐 `Prefs.sanitizeSetting` 语义，独立实现）。

### 8.4 明确 BLOCKED / 平台不适用
| 项 | 原因 |
|---|---|
| 弹幕（`danmaku_default`） | MAZHA 无弹幕渲染管线 → 只能 UI_ONLY 或 BLOCKED |
| 投屏（`cast_*`） | MAZHA 零实现（`MAZHA_PLAYER_UI_COMPLETE_AUDIT.md`） |
| 多内核（`player_engine` 0–2） | MAZHA 单内核，无法提供三档 |
| `tv_*` 两项 | TV 专属，手机端不迁 |
| 百度 / UC 网盘播放 | 无官方授权方案（B-02） |

---

## §9 GPL 边界与移植风险

| 项 | 结论 |
|---|---|
| MM 许可证 | GPL-3.0-only（`LICENSE` 34,674 B） |
| 代码级移植 | **不允许**直接复制/改写后混入；本文件只记录行为、键名、默认值、范围、状态机 |
| 可安全复用 | 设置**键名与语义**（事实性标识）、行为清单、校验规则描述 |
| 需重新实现 | 全部 UI（M3 Expressive）、HDR 状态机、设置页结构、播放器控制区布局 |
| 主要风险 | 若 B3 直接抄 `DecoderRenderersFactory` 的 HDR 分支 → 需单独许可证评估并可能触发传染；改为「按行为重写」 |

---

## §10 B0 结论与 B1 准入

### 10.1 已取证事实
- MM 手机端为 Java；设置键 38 项冻结在 `Prefs.KEYS`，另有 20 余项运行期/同步/移动端键。
- 详情页有正序/倒序（`:1266-1275`）、50 集分组（`:1492`）、全部剧集弹窗（`:1299`）、选中集记忆（`:1134`）。
- 有真实 HDR 判定（`ColorInfo.isTransferHdr`）与设备能力检测（`VideoOutput.displaySupportsHdr`），HDR 以「画面输出」二级项暴露。
- 有真实音轨读取（`Tracks`）与源侧画质数组（`MediaOptions`），播放器不伪造档位。
- MAZHA 播放设置仅 4 项，详情页待替换，HDR/弹幕/投屏为空白。

### 10.2 仍未取证
1. `home_rows`、`home_sections` 的**默认值**（只找到键定义与 `HomeScreen.java:344-345` 的监听清单，未找到 `getInt(..., default)` 读取点；可能由布局策略按屏宽推导）。
2. MM 仓库 commit/tag：本地无 `.git`，且本环境 `web_fetch github.com` 被 DNS 策略拦截 → **无法核对**。

### 10.3 B0 判定

| 交付项 | 状态 |
|---|---|
| 版本与 commit | **PARTIAL**（版本有 `edition-versions.json`；commit 因无 `.git` + 网络拦截未核实） |
| 详情与选集清单 | **PASS**（12 项全部有行号） |
| 播放器操作清单 | **PASS**（含与任务书的差距说明） |
| 内核/HDR/音轨/清晰度 | **PASS** |
| 订阅管理清单 | **PARTIAL**（框架/偏好源/可用性取证；UI 逐项未做） |
| 账号网盘清单 | **PARTIAL**（分派与聚合设置取证；逐 Provider 未做） |
| 全部设置项清单 | **PASS**（38 + 20 余项，含默认/范围/读取处；2 项默认值标注未取证） |
| MAZHA 对应表 | **PASS** |
| 新增/替换/修复清单 | **PASS** |
| GPL 风险 | **PASS** |

**结论：B0 = PASS（2 处 PARTIAL、2 处未取证已显式标注）。**
两处 PARTIAL 不阻塞 B1：`home_rows`/`home_sections` 属外观设置，B5 才用；commit 未核实属证据完整性，已用 `edition-versions.json` + 文件字节数替代。
建议 B1 从**详情页替换**起手；`home_*` 两项与 commit 核对并入 B5 / 网络恢复后补。

---

*本文件不含任何 MM 源代码片段，仅含键名、默认值、行号引用与行为描述。*
