# SOURCE-03-B 巴士动漫端到端业务闭环验收

- 测试时间：2026-11-06 12:03–12:17（本地时间）
- 设备：Samsung SM-W9025（`RFCX61NMQQM`，Android，折叠屏展开态 1856×2160）
- 包名/版本：`com.m3catvod`，versionName `0.1.0`
- 分支：`main`
- 审计基线：`ba9ba41`（`docs/SOURCE_03_A_BUSINESS_CHAIN_AUDIT.md`）
- 本阶段代码提交：`d35ced3`（诊断日志基础设施）
- 本阶段验收构建：`app-arm64-v8a-release.apk`
  - 大小 **16,932,499 B**
  - SHA-256 **`465E17A8034A01A7A7C9F292189E01CCFE39152CF18F0A6255113E40D53D8558`**
  - 安装方式 `adb install -r` → Success，随后 `am force-stop` + `am start` 冷启动
- 固定测试源：**巴士动漫 `Dm84`**（现网订阅内站点，48 站之一），未更换、未新增测试源

---

## 1. 先说结论

**B1–B7 全部有真机证据，B6 达成「READY + 画面 + 连续 80 秒以上递增进度」。**

| 编号 | 验收项 | 结论 |
| --- | --- | --- |
| B1 | 订阅与站点加载 | **PASS** |
| B2 | 分类 | **PASS** |
| B3 | 搜索 | **PASS** |
| B4 | 详情与选集 | **PASS** |
| B5 | 播放地址获取 | **PASS**（含一条线路级 FAIL，见 §7） |
| B6 | Media3 实际播放 | **PASS** |
| B7 | 播放记录 | **PASS** |

同时发现两个**真实缺陷**（本轮只记录、不擅自修）：

1. **解析线路缺 Referer/UA**：`hdr=0` 时有线路直接 `Source error`（《宗门修仙传》线路1）。
2. **失败播放会写入一条 0 进度记录**：《宗门修仙传》在记录里留下 `看到 00:00 / 00:00`。

---

## 2. 关键卡点：为什么之前一条日志都看不到

不是代码没生效。把安装包解压后检查 `lib/arm64-v8a/libapp.so`，`SOURCE_03_B` / `media3.prepare` / `history.write` 三个字符串**都在**，但真机 `adb logcat` 里 `I flutter` 只有 4 行系统噪声。

结论：**release AOT 构建下 Dart 的 `debugPrint`/stdout 不会被 Android 收进 logcat**。之前几轮排查方向（缓冲区滚动、代码没编进去）都不成立。

处理（提交 `d35ced3`）：新增 `lib/diag/diag_log.dart`，把诊断行**追加写文件**：

```
/storage/emulated/0/Android/data/com.m3catvod/files/source_03_b.log
```

应用私有外部目录，免权限、`adb pull` 可直接取。同时保留 `m3catvod/diag` 原生通道（`Log.i("M3C", …)`）作为备用。

取证据的命令：

```bash
adb pull /storage/emulated/0/Android/data/com.m3catvod/files/source_03_b.log
```

---

## 3. 实际业务调用链

```
订阅(2 条 URL)
  └─ CatVodRepository.parse             → SOURCE_03_B subscription.read
      └─ applyConfig(TvBoxConfig)       → SOURCE_03_B site.initialize
          └─ _dispatch(site, stage)     → SOURCE_03_B site.home / category / detail / search / play
              ├─ 首页      → 推荐 / 国漫 / 日漫
              ├─ 分类页    → 国漫 全量列表
              ├─ 搜索      → 多站聚合（玩偶 13 / 巴士 4）
              └─ 详情      → 线路1 · 集数
                  └─ player()           → SOURCE_03_B media.resolve（原始 → 最终地址）
                      └─ PlayerFacade.initialize → SOURCE_03_B media3.prepare ok/failed
                          └─ PlayerStage 相位 → SOURCE_03_B media3.ready
                              └─ 每 5 s      → SOURCE_03_B media3.position + history.write
```

代码位置：

| 阶段 | 文件:行 |
| --- | --- |
| 订阅读取 | `lib/catvod/catvod_repository.dart:129` |
| 站点初始化 | `lib/catvod/catvod_repository.dart:188` |
| 分发（home/category/detail/search/play） | `lib/catvod/catvod_repository.dart:277` |
| 播放地址解析 | `lib/catvod/catvod_repository.dart:795` |
| Media3 准备 | `lib/ui/player/controller/player_facade.dart:82` |
| READY / 进度 | `lib/ui/player/widgets/player_stage.dart:291` / `:317` |
| 观看记录写/读 | `lib/providers/history_providers.dart:177` / `:105` |
| 日志落盘 | `lib/diag/diag_log.dart` |

---

## 4. B1 订阅与站点加载 —— PASS

原始日志（冷启动，2026-11-06T12:08:03）：

```
SOURCE_03_B history.read begin
SOURCE_03_B subscription.read len=31 kind=url
SOURCE_03_B subscription.read len=34 kind=url
SOURCE_03_B site.initialize sites=48 lives=6 parses=0
```

- 两条订阅都读到并合并，48 站、6 个直播源。
- 首页标题切到「🚌巴士 | 动漫」，加载出「推荐 / 国漫 / 日漫」三组真实内容（`B3_bus_home.png`）。
- 站点启用状态沿用既有实现（长按列表行启停），本轮未改。

## 5. B2 分类 —— PASS

点「国漫 · 更多」进入分类页，真实拉取到整页条目，封面带集数角标（第9话/第33话/第39话/第76话/第155话/第314话/第744话…），非占位数据。

截图：`B2_category.png`（分类名：国漫；条目：《宗门修仙传》《死灵法师！我即是天灾》《我和老婆制霸三界》《斗破苍穹 最终季》…）

## 6. B3 搜索 —— PASS

ASCII 关键词 `SPY`（规避 `adb shell input text` 的中文 NPE 限制，该限制属自动化输入缺陷，与 App 无关）。结果区出现**多站聚合标签**：

- `玩偶哥哥 | 4K弹幕 13`
- `巴士 | 动漫 4`

切到「巴士 | 动漫」标签后展示 4 条真实动画条目。截图：`B3_search.png`（聚合）、`B3_search_bus.png`（巴士 4 条）。

连续搜索未复用旧结果的实现沿用既有 provider（`searchProvider` 以 query 为 key），本轮未改。

## 7. B4 详情与选集 —— PASS

《世界最强魔女，始动》详情：封面、2026/日本/奇幻 冒险 搞笑、导演、主演、剧情简介、线路区「线路1 · 5集」全部真实。
《宗门修仙传》详情：「线路1 · 9集」。

两条线路都不是网盘线路（线路名为「线路1」，非「轉存原畫」），满足「非 Quark 线路」要求。

## 8. B5 播放地址获取 —— PASS（含线路级 FAIL）

真实解析（`原始地址 → 最终地址` 由 `content.parse` 驱动，不是硬编码）：

```
12:09:23 media.resolve site=Dm84 flag=线路1 parse=1 hdr=0 url.host=hhjx.hhplayer.com url.len=127
12:12:18 media.resolve site=Dm84 flag=线路1 parse=1 hdr=0 url.host=hhjx.hhplayer.com url.len=159
```

- 最终地址既不是 `quark://` 也不是 `quarkown://`，是站源解析后的 http 直链，随后被播放器重定向到 `vip.dytt-tvs.com` 起播（见 B6）。
- `hdr=0` 表示该线路没带任何自定义头。

**线路级 FAIL**：《宗门修仙传》线路1（`hhjx.hhplayer.com`）解析出地址后 Media3 直接 `Source error` ——

```
12:09:51 media3.prepare failed: PlatformException(VideoError, Video player had error wx: Source error, null, null)
```

该线路高度怀疑需要 Referer/UA（`hdr=0`），本轮只记录，不修改（任务书禁止顺手改解析器）。

## 9. B6 Media3 实际播放 —— PASS

《世界最强魔女，始动》线路1，真机起播（2026-11-06T12:12:22 起）：

```
12:12:22.466976 media3.prepare ok host=vip.dytt-tvs.com hdr=0
12:12:22.467114 media3.ready pos=0 dur=1439250
12:12:37.576096 media3.position pos=14594  dur=1439250
12:12:42.576234 media3.position pos=19597  dur=1439250
...
12:13:43.176780 media3.position pos=80194  dur=1439250
12:13:48.276637 media3.position pos=85295  dur=1439250
12:14:08.079936 history.write ... pos=97933  dur=1439250
12:14:13.083063 history.write ... pos=103027 dur=1439250
12:14:18.084570 history.write ... pos=108029 dur=1439250
```

- `prepare ok` → `ready` → 20 条 `media3.position` 采样，`pos` 从 0 递增到 **108,029 ms**，`dur` 恒为 1,439,250 ms（23:59），**连续播放 ≈ 108 秒 > 60 秒**。
- 画面：`B6_play_60s.png`（60 秒节点截图，画面正常无花屏/黑屏）。
- 声音：未做客观测量（未接入音频回环/未录屏取音轨），只确认播放器未报音频错误、`vol=1.0`，此项记为**未客观验证**。

## 10. B7 播放记录 —— PASS

写入（身份三元组一致：站点 `Dm84` / 影片 `6324.html` / 线路 `线路1`）：

```
history.write site=Dm84 vod=6324.html flag=线路1 ep.len=16 pos=108029 dur=1439250
```

读取（退出播放页 → 记录页 → 再点进去续播）：

```
12:14:53 media3.ready pos=0      dur=1439250   ← 冷起播
12:14:56 media3.ready pos=108029 dur=1439250   ← 从历史续播，秒级对齐
```

记录页截图：`B7_history.png`——《世界最强魔女，始动》线路1 · 5，`看到 01:48 / 23:59`，8%。
续播截图：`B7_resume.png`。

身份一致性：记录里的站点、影片、线路与播放时完全一致，未串到别站别集。

---

## 11. `parses=0` 的统计口径（只解释，不改数字）

`SOURCE_03_B site.initialize … parses=${config.parses.length}`（`lib/catvod/catvod_repository.dart:191`）。

- `config.parses` 来自 **订阅配置里的 `parses` 数组**（TVBox 配置的「解析器列表」，每项一个外部解析服务地址）。
- 当前订阅（`http://www.xn--sss604efuw.cc/tv` 那条）解出来的配置中 `parses` 为空数组，所以 `length = 0`。
- 这与 `media.resolve … parse=1` **不是同一个字段**：后者是站源返回的播放内容上的「需要解析」标记（`content.parse`，见 `:801` 的 `if (content.parse == 0 || url.isEmpty)`）。`parse=1` 表示这条播放走站源自带解析；当前 48 站全是 `csp_*` 类型，解析由 site spider 在 Java 侧完成，**不依赖配置里的 `parses`**，所以 `parses=0` 并不等于「没有解析能力」。
- 结论：`parses=0` 是**订阅配置的事实**，不是缺陷；不改代码去让数字变好看。

---

## 12. 日志与安全

实现（`lib/diag/diag_log.dart`）：

- **串行写**：所有写入排在一条 `Future` 链上，避免并发把行切碎；
- **单行原子**：一次 `writeAsStringSync` 写完整行（ISO8601 时间戳 + 内容）；
- **容量上限 2 MB**：超过即轮转为 `source_03_b.log.1`（只留一代），长期运行最多 4 MB；
- **脱敏**：只写站点 key、影片 id、线路名、集数长度、位置/时长、URL 主机名与长度；**不写** access token / refresh token / Cookie / 授权二维码 / 完整直链（只留 host 与 len）。

## 13. 已知问题

| # | 问题 | 证据 | 影响 |
| --- | --- | --- | --- |
| 1 | 解析线路缺 Referer/UA 时 `Source error` | §8 日志 | 部分线路不可播（《宗门修仙传》线路1） |
| 2 | 起播失败仍写 0 进度记录 | `B7_history.png` 里《宗门修仙传》00:00/00:00 | 记录页出现无效条目 |
| 3 | 声音未客观验证 | 无音轨取证 | B6 的音频结论只到「无报错」 |
| 4 | `site.home/category/search/detail` 未见分发日志 | 日志中只有 `subscription.read` / `site.initialize` / `media.resolve` | 说明这些阶段走的是站源缓存或另一条调用路径，分发打点未覆盖，需 SOURCE-03-C 补 |

## 14. 对 SOURCE-03-C / D 的建议

- **C**：把 `_dispatch` 打点补到实际生效的调用路径（当前 home/category/search/detail 无日志）；补 `hdr` 透传与 Referer 兜底，解决 §13-1。
- **C**：起播失败时不要写 0 进度记录，或写 `failed` 标记（§13-2）。
- **D**：把 `parse=1` 的解析结果与最终播放在同一 trace id 下串联，便于跨阶段排障。

---

## 15. 交付清单

| 项 | 值 |
| --- | --- |
| 代码提交（诊断） | `d35ced3` chore(source-03-b): 落盘式诊断日志 + 原生 diag 通道 |
| 代码提交（日志可靠性） | 见下方「提交记录」 |
| 验收文档提交 | 本文件单独提交 |
| APK | `app-arm64-v8a-release.apk` 16,932,499 B |
| APK SHA-256 | `465E17A8034A01A7A7C9F292189E01CCFE39152CF18F0A6255113E40D53D8558` |
| 设备 | SM-W9025 / `RFCX61NMQQM` |
| 工作区 | 见提交时 `git status` |

截图/日志文件（`D:\Programs\DeepSeek Harness\ANDMD3\`）：

- `B3_bus_home.png`、`B2_category.png`、`B3_search.png`、`B3_search_bus.png`
- `B6_play_60s.png`、`B7_history.png`、`B7_resume.png`
- `source_03_b.log`（原始日志）
