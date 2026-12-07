# P8.5 播放器收尾：半折叠竖屏去倒影 · 控制区 · 片名 Logo

基线 `c3b683b`（P8.4 交付）。本轮只做 P8.5 要求的三件事，**没有重写** P8.4 的姿态/加速度计/方向稳定算法。

## 1. 结论表

| 项 | 状态 | 证据 |
|---|---|---|
| 半折叠 + 横屏 → 上视频 / 下倒影 / 分区控件 | PASS | 2392 真机 `PLAYERWIN form=halfFoldHorizontal controls=splitBottom mirror=true mq=822.9x707.0` + 截图 |
| 半折叠 + 竖屏 → 不显示倒影 | PASS（代码+单测）/ PARTIAL（真机未复现该姿态） | `test/p8_5_player_rules_test.dart` 第 1–2 例 |
| 完全展开 + 竖屏 → 无倒影 | PASS | 2394 真机 `t3_logo_2394.png`（无镜像区） |
| 完全展开 + 横屏 → 无倒影 | PASS | 2392 真机 `p8_4_expanded_landscape_controls_2392.png` |
| 纵向折线（左右分区，不做上下倒影） | NOT TESTED | 硬件不可得（Fold6 只有一条水平折线） |
| 控件延迟隐藏 | PASS | 2394 真机：控件 3 s 后自动隐藏（`t2/t4` 帧无控件） |
| 任意位置触摸唤醒（含锁定态） | PASS | 2394 真机：点画面后控件恢复（`t5_locked_wake.png`） |
| 拖动进度条时不自动隐藏 | PASS（单测）/ PARTIAL（真机未逐帧计时） | `RefProgressBar.onDraggingChanged` 上报 + 规则测试第 6 例 |
| 片名 Title Logo 真机显示 | PASS | 2394 日志 `PLAYER tmdb … query=镀金时代 id=81723 kind=tv logo=https://images.tmdb.org/t/p/w500/587nfTtVtNQynuc2HJNS9NdHq70.png` + `t3_logo_2394.png` |
| 无 Logo 作品不画假 Logo | PASS | 2393 真机 `PLAYER tmdb state=data … logo=none` 时画面无 Logo |
| 电影 / 电视剧各一例 | PARTIAL | 电视剧（镀金时代）已验；电影未单独取证 |
| 切集 / 换作品 / 记录恢复 | PARTIAL | 记录恢复进入即命中（本轮路径）；切集与换作品未逐项截图 |

## 2. 半折叠竖屏为什么之前会出倒影

`PlayerLayoutDecision.resolvePosture` 原来只要 `posture == halfOpen` 就进入 `halfFoldHorizontal` 分支并 `showMirror: true`，没有看「这块画布到底是横的还是竖的」。P8.4 把窗口方向的裁决权交给物理姿态后，竖持半折叠会被要求转成横屏，但**转过去之前的那一帧**仍是竖画布，于是竖画布也套了上下分区 + 倒影。

修法（`lib/ui/player/player_layout_decision.dart`）：在纵向折线分支之后增加一条硬规则——

```dart
if (!landscapeHold) {
  return PlayerLayoutDecision(
    form: PlayerForm.expandedPortrait,
    controls: PlayerControlLayout.portrait,
    showMirror: false,
    mirrorAxis: Axis.horizontal,
    reason: 'posture=halfOpen + hold=portrait -> flat portrait (no mirror)',
    requestedOrientations: orientationsFor(false),
    …
  );
}
```

倒影于是只属于「物理半折叠 + 横向持握」这一种语义，而不是所有 `HALF_OPENED` 的默认装饰。

## 3. 下半区控制区

- 常驻：中央播放/暂停、±15 s、进度条、左侧当前时间、右侧**负值剩余时间**、片名 Logo、方向锁。
- 低频：选集 / 画面比例 / 播放速度 / 字幕 / 音轨 / 刷新会话 / 重新解析 / 锁定屏幕 → 全部在「更多」面板（`ref_more_sheet.dart`）。
- 显示策略：`_scheduleHide()` 3 s 后隐藏；`onTapSurface` 改为
  - 控件不可见 → **只唤醒**（不切换、不误触）；
  - 控件可见 → 切换可见性；
  锁定态不再吞掉唤醒手势。
- 拖动互斥：`RefProgressBar` 新增 `onDraggingChanged`，`player_stage` 收到 `true` 时 `_hideTimer?.cancel()`，`false` 时重新计时。

## 4. 片名 Logo

### 4.1 为什么之前「代码写了但看不见」

1. `player_stage.dart` 的 `_mediaLogoUrl` **声明后从未赋值** → `_logoUrl()` 恒为 null；
2. `_logLogoOnce` 用 `_lastLogoLog == url` 去重，null==null 直接 return → 既没 Logo 也没日志，看日志会误以为「没触发」。

### 4.2 现在的链路

```
PlayerStage._wireTitleLogo()
  → tmdbInfoProvider(TmdbQuery(title: logoTitleOf(widget.vodName), year: vod?.vodYear))
    → TmdbClient.resolve()（官方 Key；未配置时抛/空）
    → TmdbWorkerGateway.resolve()  https://yingxia-tmdb.getmegaportal.com
        /v1/search?q=…            → mediaType/id/name/year（无 logo）
        /v1/details?type=&id=&language=zh-CN → logo/images
  → TmdbInfo.logoUrl → _mediaLogoUrl
  → RefPlayerStage.logo（进度条上方一行，高 22 / 最宽 140 / contain）
```

关键点：`logoTitleOf()` 先剥「第X季 / 第X部 / Season N / S1 /（2025）」再查。真机实测：带季号整串查询命中的是**没有 Logo 的错误条目**（`tv 81723` vs `movie 503845`），归一后才拿到 `tv 81723` 的 logo。

### 4.3 参考位置（抽帧实测，非文字描述）

`docs/player/reference-keyframes/ref_020.jpg` 放大 4× 后读数：

- Logo 块在**左下、时间行上方**，左缘与时间文字 `00:38:39` 左对齐；
- Logo 块高约为时间文字（11 sp）的 2 倍，宽约占控件区 **12%**；
- 与下方时间行间距约 4 dp；
- 其下依次是 `当前时间 | 黄色渐变进度条 | 右侧时间`，再下一行左 `锁 + 26.6 MB/s`、右 `CC + 音轨`。

据此把 Logo 设为 `height: 22 / maxWidth: 140 / bottom: 4`，与原实现「独立一行、进度条上方」的结构一致，只是尺寸更贴参考。

### 4.4 取色边界

`PlayerPaletteCache.resolve(logo ?? poster)` 只喂给 `RefProgressBar` 的已播放段（`palette.primary → palette.tertiary` 渐变）。播放按钮、时间文字、锁、图标、倒影、背景都不读 palette。

## 5. 真机日志（2394，摘录）

```
18:29:45 PLAYER tmdb state=loading raw=镀金时代 第四季 query=镀金时代 year= id=-1 kind=none logo=none
18:29:50 PLAYER tmdb state=data    raw=镀金时代 第四季 query=镀金时代 year= id=81723 kind=tv logo=https://images.tmdb.org/t/p/w500/587nfTtVtNQynuc2HJNS9NdHq70.png
18:29:50 PLAYER logo kind=tmdb-title resolved=https://images.tmdb.org/t/p/w500/587nfTtVtNQynuc2HJNS9NdHq70.png
```

## 6. 产物

- APK **2394**：`40,276,120 B`，SHA-256 `84D748EB61AF0CA7B4B51125E5397125FCFF52EF9EEA2D03938D71043906CDE2`，`versionCode=2394`。
- 截图：`docs/evidence/p8_5/t3_title_logo_2394.png`、`t5_locked_wake_2394.png`、`t2_no_mirror_portrait_2394.png`；参考对照：`ref_logo_zoom.png`、`ref_logo_band.png`。
- 测试：`test/p8_5_player_rules_test.dart` 8 例（倒影四态、拖动互斥、锁定唤醒、片名归一）。

## 7. 没做到的

- **半折叠竖屏**真机未复现（设备当前姿态读数 `flat`，无法在不伪造的前提下再造半折叠竖屏），因此该行只到「代码+单测」。
- 纵向折线分区、外屏两态：硬件/传感器不可得，全部 NOT TESTED，未用 `wm size` 冒充。
- 退出资源释放（P8.1）本轮未复测。
