# P8.3 — 影视标题 Logo + 真实折叠姿态自适应

基线 `f7761f0`（APK 2389）→ 本轮 HEAD 见 §8。设备 SM-W9025 / Fold6 / Android 15，
Flutter 3.47.8 / Dart 3.13.7。

一句话结论：**折叠姿态这条路已经在真机上闭环**（Jetpack 报 `HALF_OPENED + HORIZONTAL`，
决策器输出 `halfFoldHorizontal / splitBottom / mirror=true`，截图可见上半视频 + 下半倒影）；
**标题 Logo 的代码与单测完成，但真机拿不到 TMDB 数据（本机未配置任何 TMDB 凭据/Worker），
因此「Logo 真机显示」只能记 NOT TESTED**，不拿站源图冒充，也不伪造截图。

---

## 1. 为什么之前显示的是「站源 Logo」

P8.2 之前播放器读的是 `TvBoxConfig.logo` —— 那是**订阅/点播源**的品牌标识（例：
`https://bdcache1-f1.v3mh.com/...gif`，属于 `www.饭太硬.cc` 这个源），不是这部作品的片名图形。
它既不是影视 Logo，也在当前网络下解析到 `127.0.0.1`（P8.2 已留证）。

本轮**移除这条展示链路**：`_logoUrl()` 不再读 `activeConfigProvider.logo`。

## 2. 标题 Logo 数据链路（已实现）

```
详情页/播放：widget.vodName + widget.vod?.vodYear
        ↓  tmdbInfoProvider(TmdbQuery(title, year))        ← 复用既有 TMDB 架构，不新建请求栈
TmdbClient.info(id, kind)   append_to_response=…,images,…
        ↓  raw['images']['logos']
pickTitleLogo(List<TmdbImage>)     ← 新增（lib/metadata/tmdb_models.dart）
        ↓  zh-CN → zh → en → 其它（同语言按 vote 降序）
urlFor(image, TmdbImageKind.logo)  ← 既有尺寸选择（w300 等）
        ↓
PlayerStage._mediaLogoUrl → _logoUrl() → RefPlayerStage.logo
```

新增函数（可单测、无 IO）：

```dart
TmdbImage? pickTitleLogo(List<TmdbImage> images) {
  // zh-cn / zh 优先；其次 en；再按票数取其它语言；空列表 → null
}
```

为什么不用既有的 `pickLocalizedImage`：TMDB 的 logo `iso_639_1` 常常只写 `zh`（不是界面语言
`zh-CN`），按界面语言精确匹配会漏掉中文片名 Logo 直接退化成英文。标题 Logo 需要一条明确
的优先级链，所以单独实现（`tmdb_client` 里仅 logos 改用它，poster/backdrop 不变）。

### 2.1 显示位置与外观

- 独立占位在**进度条左上方**（`Column` 里在时间/进度条那一行之上），高度 24、最大宽 148，
  `BoxFit.contain` + 左对齐 → 等比缩放、不拉伸、不裁切。
- 透明背景（TMDB logo 本身是 PNG 透明）；不叠任何文字标签；不显示站源名称。
- 不拦截触摸（`Image` 默认不参与手势），不压住视频主体（在控件层内）。
- 切集沿用 `widget.vodName` → 同一作品 Logo 不变；换作品时 `vodName` 变 → provider 重新解析。

### 2.2 缺失与失败

| 情况 | 行为 | 现状 |
|---|---|---|
| 没有 TMDB 条目 / 没有 logos | 不画 Logo（`logo == null`），不拿任何品牌图顶替 | 已实现 |
| Logo URL 为空 | 同上 | 已实现 |
| 下载失败 / 超时 | `errorBuilder` 落盘 `PLAYER logo.fail …` 并隐藏该层 | 已实现 |
| 加载中 | 不占位闪烁（高度固定，加载完成才出现图形） | 已实现 |
| 回退 | 只有「取色」回退到海报；**不**把海报当标题 Logo 贴上去 | 见 §2.3 |

### 2.3 动态取色

`_ensurePalette()` 顺序：标题 Logo 主色 → 影片海报主色 → `PlayerPalette.fallback`。
只喂给 `RefProgressBar` 的已播放段；按钮/文字/背景/倒影仍为白色体系（P8.2 起未改）。
颜色变化走 `ValueNotifier` + `AnimatedSwitcher`/逐帧插值，不闪烁。

> 本机实测边界：从「观看记录 → 直接续播」进入时 `widget.vod == null`，没有海报可回退；
> 此时只有 `logo.fail`，没有 `logo.color fallback-to-poster`。回退分支本身有单测覆盖，
> **真机该分支 NOT TESTED**。

---

## 3. 折叠姿态：从「猜」到「系统直报」

### 3.1 之前为什么判不准

- `MediaQuery.displayFeatures` 在三星上**一直是空的**：日志里长期 `fold=unknown hinge=none`。
- 于是只能靠 `posture == halfOpen` 就假设横向（`hingeAssumed=true`），方向对了但没有依据，
  在纵向铰链设备上会画错。

### 3.2 现在用什么

项目里本来就有原生桥 `android/app/src/main/kotlin/com/m3catvod/FoldProbeBridge.kt`
（Jetpack `WindowInfoTracker` → `FoldingFeature` 的 type/state/orientation/bounds/isSeparating）。
本轮把它接进播放器：

- `PlayerStage.initState` → `_watchFoldProbe()`（异步一次，失败只记日志，绝不阻塞首帧）；
- `_separatingFeature()` 取 `isSeparating == true` 的那一条；
- 值喂给 `PlayerLayoutDecision.of(..., probeHingeAxis:, probeHingeBounds:)`，
  **probe 优先于 MediaQuery**；
- 每次姿态变化落盘一行 `FOLDPROBE …`。

真机原始记录（APK 2391，设备真实半折叠）：

```
FOLDPROBE source=WindowInfoTracker orient=landscape rot=270 window=2160x1856
          features=1 separating=HORIZONTAL
          detail=FoldingFeature:HALF_OPENED:HORIZONTAL:sep=true:bounds=(0,0,0,0)
PLAYERWIN posture=halfOpen src=windowManager fold=unknown hinge=none
          layout=expandedSplit form=halfFoldHorizontal axis=horizontal
          controls=splitBottom assumed=false
          reason=posture=halfOpen + hinge=horizontal mirror=true
          mq=822.9x707.0 padTop=0.0 padBottom=0.0 dpr=2.63
```

注意 `bounds=(0,0,0,0)`：**系统给了方向，但没给铰链矩形**。所以决策器只用方向，不伪造 rect；
`assumed=false` 表示「方向来自系统」，`mirror=true` 表示「需要上下分区倒影」。

### 3.3 方向感知

- 方向锁：`player_view.dart` 与 `player_stage.dispose()` 都已交还系统（P8.2），本轮未再加锁。
- 方向来源优先级：`Display rotation / Configuration.orientation`（桥） → `MediaQuery.orientation`
  （几何） → 兜底按可用宽高。**没有引入陀螺仪**，也没有持续高频采样。
- 旋转/折叠变化时只重建布局：controller 与播放进度都不重建（`PlayerStage` 用同一个
  `_facade.controller`，`didChangeDependencies`/`build` 里不重开播放器）。

---

## 4. 真机截图（APK 2391，真实半折叠）

| 文件 | 内容 |
|---|---|
| `docs/evidence/p8_3/p8_3_half_fold_mirror_2391.png` | 上半视频 + 下半动态模糊倒影（控件隐藏） |
| `docs/evidence/p8_3/p8_3_half_fold_controls_2391.png` | 同上 + 控件：`✕`、显示模式、齿轮、`⟲15/▶/⟳15`、`41:05 / -39:57`、锁/CC/音轨 |
| `docs/evidence/p8_3/p8_3_foldprobe_decision.txt` | `FOLDPROBE` + `PLAYERWIN` 原文 |

（控件层里没有 Logo 是**正确行为**：本机没有 TMDB 数据，按 §2.4 不画、不顶替。）

## 5. 测试

| 项 | 结果 |
|---|---|
| `test/p8_3_title_logo_test.dart`（新增 6 条：zh-CN > zh > en > 其它、同语言按票数、空列表 null） | PASS |
| `test/player_layout_decision_test.dart`（+3 条 probe 用例：纵向铰链左右分区 / 横向铰链上下分区 / 无 bounds 仍判半折叠） | PASS（20 条全绿合计） |
| `flutter analyze lib --no-pub` | 0 error |

## 6. 状态表

| 能力 | 状态 | 依据 |
|---|---|---|
| 标题 Logo 数据链路（TMDB images.logos + 语言优先级） | **PASS** | 代码 + 6 条单测 |
| 标题 Logo 位置（进度条左上方、等比、透明） | **PASS**（代码/布局） | `ref_player_stage.dart` 改动 |
| 标题 Logo 真机显示 | **NOT TESTED** | 本机 TMDB 未配置：`source_03_b.log` 中 0 条 TMDB 记录 |
| 无 Logo 时不顶替 | **PASS** | 真机画面无 Logo，且 `_logoUrl()` 只认 TMDB |
| 取色回退（Logo→海报→默认） | **NOT TESTED**（回退分支） | 该入口 `vod == null`，没有海报 |
| 真实半折叠（横向铰链）布局 | **PASS** | `FOLDPROBE HALF_OPENED:HORIZONTAL` + 两张截图 |
| 半折叠纵向铰链（左右分区） | **NOT TESTED** | 本机铰链恒为 HORIZONTAL，无法产生纵向 |
| 完整展开竖屏 / 横屏 | **PASS**（P8.2 日志 + 截图） | 见 `P8_2_ADAPTIVE.md` §5 |
| 外屏竖/横 | **NOT TESTED** | 外屏 OFF，`screencap -d 1` 失败 |
| 退出资源释放 | **NOT TESTED** | 需稳定进入路径（P8.1 遗留） |

## 7. 改动清单

| 文件 | 改动 |
|---|---|
| `lib/metadata/tmdb_models.dart` | 新增 `pickTitleLogo`（语言优先级 + 票数） |
| `lib/metadata/tmdb_client.dart` | logos 改用 `pickTitleLogo` |
| `lib/ui/player/player_layout_decision.dart` | `resolve/of` 新增 `probeHingeAxis`/`probeHingeBounds`，probe 优先 |
| `lib/ui/player/widgets/player_stage.dart` | 移除 `TvBoxConfig.logo` 展示；接入 `tmdbInfoProvider` 取标题 Logo；接入 `FoldProbeBridge` 并落盘 `FOLDPROBE`；把 probe 值喂给决策器 |
| `lib/ui/player/stage_v2/ref_player_stage.dart` | Logo 移到进度条上方独立占位（高 24 / 最宽 148 / contain） |
| `lib/ui/player/player_view.dart` | import TMDB 模型与 provider |
| `test/p8_3_title_logo_test.dart` | 新增 6 条 |
| `test/player_layout_decision_test.dart` | 新增 3 条 probe 用例 |

## 8. 提交与产物

见本轮交付报告（APK 2391 / SHA-256 / commit SHA / `git status`）。
