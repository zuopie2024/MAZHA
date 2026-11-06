# SOURCE-03-B-H 播放链路可靠性专项

- 基线提交：`8a0a20a`（含 `d35ced3` / `ddacbcd` / `8a0a20a`，工作区 clean）
- 分支：`main`
- 设备：SM-W9025（`RFCX61NMQQM`，在线）
- 测试源：`🚌巴士 | 动漫 / Dm84`（未更换）
- 测试时间：2026-11-06 12:20–12:36
- 代码提交：`3384b26`
- 验收构建：`app-arm64-v8a-release.apk` **16,932,907 B** / SHA-256 **`5AD5FD881FF604C8F43D5D40AA19F3DF5165665B02D49AF30488CCEC6BF22660`**
- 静态检查：`flutter analyze lib` 0 error、169 issues（与基线同量级，无新增错误）

---

## 一、结论先行

| 编号 | 验收项 | 结论 |
| --- | --- | --- |
| H1-1 | 原失败线路 Header | **PARTIAL**（查明：Header 从未丢失，源头就是空；真因是嗅探失败） |
| H1-2 | 正常线路回归 | **PASS** |
| H1-3 | Media3 请求 | **PASS** |
| H2-1 | 失败播放不产生无效记录 | **PASS** |
| H2-2 | 失败不覆盖有效进度 | **PARTIAL**（代码级+日志级，当前无稳定可复现的失败目标） |
| H2-3 | 正常播放记录 | **PASS** |
| H2-4 | 续播恢复 | **PASS** |

**最重要的结论：H1 的原假设不成立。** Header 在 `extract → map → datasource` 三跳上逐跳一致，没有丢；该站线路本身返回 `header = {}`。真正让线路报 `Source error` 的原因是**解析（WebView 嗅探）失败后，把「播放页 URL」当成媒体地址交给了 Media3**。

---

## 二、H1 完整调用链与取证

### 2.1 调用链

```
站源 spider (Java, csp_*)
  └─ Response{parse, url, header:Map}
      └─ _api.player(...)              MethodChannel → JSON
          └─ PlayerContent.fromJson    header 为 Map<String,String>，非 Map 时降级 {}
              └─ CatVodRepository.player()
                  ├─ parse==0 / 直链 → 原样返回
                  └─ parse==1      → WebView sniff(page) → withResolvedUrl(media)
                      └─ playerProvider (Riverpod)
                          └─ PlayerView  → headers: content.header
                              └─ PlayerStage → PlayerFacade(url, headers)
                                  └─ VideoPlayerController.networkUrl(url, httpHeaders: headers)
                                      └─ Media3 DefaultHttpDataSource（重定向自动带同组 Header）
```

### 2.2 三跳实测（同一线路，2026-11-06T12:33）

```
12:33:35.215691 SOURCE_03_B header.extract    n=0 keys=
12:33:37.960000 SOURCE_03_B media.sniff ok page.host=hhjx.hhplayer.com media.host=cibn-edge-5g.1ljx.com
12:33:37.995070 SOURCE_03_B header.map        n=0 keys=
12:33:37.996258 SOURCE_03_B header.datasource  n=0 keys= host=cibn-edge-5g.1ljx.com
```

- 三跳 `n=0` **完全一致**：没有任何一层把 Header 吃掉。
- `keys=` 为空说明站源返回的就是空 Header，不是传输丢失。
- 日志只记录「字段名/数量/主机名」，不打印任何 Header 值。

### 2.3 真因：嗅探失败 → 播放页被当媒体

在 `CatVodRepository.player()` 里，`parse=1` 走 WebView 嗅探；旧实现嗅探失败时 `return content`，于是**播放页 URL**（`hhjx.hhplayer.com/...`，HTML）被交给 Media3，ExoPlayer 拉到的不是媒体 → `Source error`。

SOURCE-03-B 阶段观察到的那次失败（12:09:51）就是这个路径；本次重测同一线路嗅探成功：

```
12:33:37.960 media.sniff ok  page.host=hhjx.hhplayer.com media.host=cibn-edge-5g.1ljx.com
12:33:38.641 media3.ready pos=0 dur=255000
```

### 2.4 修复

`lib/catvod/catvod_repository.dart`：嗅探失败不再回退到播放页，改为抛可读错误：

```dart
if (media == null || media.isEmpty) {
  throw SourcePlayException(
    '这条线路需要解析，但自动解析没有取到播放地址（${Uri.tryParse(url)?.host ?? '未知站点'}），先换一条线路试试。',
  );
}
```

未硬编码任何 Header、未覆盖站源 Header、未给无 Header 线路凭空补造。

---

## 三、H2 完整调用链与取证

### 3.1 写入时机（修复前）

`lib/ui/player/widgets/player_stage.dart` 的 tick：

```dart
final int posMs = s.position.inMilliseconds;
final int durMs = s.duration.inMilliseconds;
final bool changed = posMs != _savedPositionMs || durMs != _savedDurationMs;
...
widget.onPositionChanged(posMs, durMs);   // → history.upsert
```

控制器刚建、播放未就绪时 `pos=0, dur=0`，而缓存初值是 `-1 / -1` → `changed=true` → **先写 0/0，再等真实进度覆盖**。prepare 失败时这个 0/0 就永久留在历史里（SOURCE-03-B 里《宗门修仙传》`00:00 / 00:00` 即此）。

### 3.2 修复

1. `player_stage.dart`：位置未动不落库，并留 `history.skip` 痕迹。

```dart
if (posMs <= 0) {
  if (!_notReadyLogged) {
    _notReadyLogged = true;
    sourceLog('SOURCE_03_B history.skip reason=pos-zero site=… ep.len=… pos=$posMs dur=$durMs');
  }
  return;
}
```

2. `lib/providers/history_providers.dart`：`upsert` 兜底丢弃 `pos<=0 && dur<=0` 的记录，并打 `history.preserve`——保证失败状态不会覆盖同一条目的有效进度。

没有删除任何历史、没有清库、没有改续播读取逻辑。

### 3.3 实测

```
12:33:38.640874 history.skip   reason=pos-zero site=Dm84 ep.len=16 pos=0 dur=255000
12:33:38.642941 history.write  site=Dm84 vod=6340.html flag=线路1 pos=201783 dur=255000
12:33:43.648 …                history.write  pos=206049 dur=255000
```

- 起播瞬间 `pos=0` 被跳过（`history.skip`），第一次真实写入发生在续播定位之后。
- 记录页现状（`H2_history.png`）：斗破苍穹 最终季 `00:35 / 04:58` 12%、宗门修仙传 `04:01 / 04:15` 95%、世界最强魔女 `02:04 / 23:59` 9%、`01:48 / 23:59` 8%——**没有 00:00 / 00:00 条目**。

---

## 四、真机验收矩阵

| 编号 | 内容 | 结论 | 证据 |
| --- | --- | --- | --- |
| H1-1 | 原失败线路 Header | PARTIAL | 三跳 `n=0 keys=` 一致；真因是嗅探失败（§2.2/2.3），已修回退逻辑，但当前无法稳定复现嗅探失败做「修复后」对照 |
| H1-2 | 正常线路回归 | PASS | 《斗破苍穹 最终季》`vod=6225`：`history.write pos=9922→30216 dur=298816`（30 s 连续） |
| H1-3 | Media3 请求 | PASS | `media3.prepare ok host=cibn-edge-5g.1ljx.com` → `media3.ready dur=255000` → 位置持续增长；画面见 `B6_play_60s.png` |
| H2-1 | 失败不产生无效记录 | PASS | `history.skip reason=pos-zero` + 记录页无 00:00 条目 |
| H2-2 | 失败不覆盖有效进度 | PARTIAL | `history.preserve` 分支 + `pos<=0` 前置跳过；无稳定失败目标做真机对照 |
| H2-3 | 正常播放记录 | PASS | `history.write` 正常写入，身份三元组 `Dm84 / 6225.html / 线路1` 一致 |
| H2-4 | 续播恢复 | PASS | 冷起播 `media3.ready pos=0` → 续播定位 `media3.ready pos=201783 dur=255000` |

时间：2026-11-06 12:20–12:36；APK SHA-256 见文首。

---

## 五、未做/边界

- 未拆分 `CatVodRepository`、未建 `KernelFacade`、未动 Quark/玩偶、未换测试源、未清数据。
- 未给任何线路补造 Referer/UA：本阶段证据表明失败与 Header 无关。
- 声音仍只到「无音频报错」，无音轨客观取证（沿用 SOURCE-03-B 的如实标注）。

## 六、遗留与建议

1. **嗅探稳定性**：WebView 嗅探偶发失败（SOURCE-03-B 12:09 失败、12:33 成功）。建议 SOURCE-03-C 加「重试 1 次 + 失败原因分类（超时/无媒体/被拦截）」。
2. **H2-2 需可复现失败目标**：建议在 C 阶段准备一个已知坏线路，专门验证「失败不覆盖」。
3. `site.home/category/search/detail` 仍无分发日志（分发打点未覆盖这些路径），C 阶段补齐。
