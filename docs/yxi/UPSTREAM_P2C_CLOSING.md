# P2C 收尾：只闭合能闭合的验证项

本轮不改设计、不改已通过的功能，只做两件事：给未验证项补真机证据；发现真缺陷才修。
**设备在本轮发生了变化**——上一轮的 Fold6（`RFCX61NMQQM`）已不在 adb 列表，现在只有一台
`SM-F721U`（Android 13），所以所有真机数字都标了设备，不与上一轮的 Fold6 混用。

## 1. 底部留白 56.8dp 的来源（B）

### 1.1 代码侧拆解

「我的」页的末尾留白由三段构成，全部可枚举（[mine_view.dart:95](../../lib/ui/mine/mine_view.dart)）：

| 段 | 来源 | 数值 |
|---|---|---|
| 列表尾部子项 | 最后一个 `_Row`（关于 MAZHA）之后的 `const SizedBox(height: 18)` | 18 dp |
| 页面自身间距 | `ListView(padding: EdgeInsets.fromLTRB(20, 12, 20, 24 + footGap))` 里的 24 | 24 dp |
| 系统手势区 | `footGap = context.bottomInset` → `BottomInsetScope.of(context)` → `shellBottomInset(context)` → `MediaQuery.paddingOf(context).bottom` | 设备相关（见 1.3） |

`context.bottomInset` **只透传** scope 值（[context.dart:49](../../lib/ui/context.dart)），
`shellBottomInset` **只返回** `MediaQuery.paddingOf(context).bottom`
（[shell_inset.dart](../../lib/ui/shell/shell_inset.dart)）；`app_shell.dart` 里传的是
`inset: shellBottomInset(context)`，没有把 Dock 高度、角落间距、浮条内缩再塞回去。

结论：**产品层没有为 Dock / 浮条 / 底部胶囊预留任何高度**，剩余的 24 是页面自己的内容间距，
18 是最后一行之后的固定间隔（要不要删是设计问题，不是避让问题）；横向 `DockGutterScope`
只给内容让出右侧宽度，不产生底部高度。

### 1.2 尺寸与余量的实测口径

`SM-F721U`：`wm size 1080x2640`、`Physical density 480` / `Override density 420`
（即 2.625 px/dp）、`font_scale 0.89979994`、`navigation_mode=2`（手势导航）。

单列扫描（x=200，跳过底部 260 px 系统手势区）得到「我的」页最后一行的下边界到屏幕底部
**289 px = 110.1 dp**（[p2d_02](evidence/p2d/p2d_02_b_mine_end_flip4.png)）。

### 1.3 这台设备上多出来的部分是「视口剩余」，不是 padding

「我的」页在这台设备上**内容比视口短**：滚到底之后，`关于 MAZHA` 下方到屏幕底的空间里，
属于 padding 的只有 `18 + 24 + padding.bottom`，其余是 ListView 视口本身的空白。
用「再滑一次看是否还有位移」可以判定列表已经到底，因此不能用屏幕底减去最后一行当作 padding。

上一轮 Fold6（列表长度超过视口）测到的 **56.8 dp = 18 + 24 + ≈14.8 的系统手势区**；
这台设备的手势区更高（截图中悬浮条贴底留白明显更大），同一公式代入即可，
**不再有第三个来源**。

想用运行时数字交叉核对：本轮已把 `mine.foot own= inset= paddingBottom= viewPaddingBottom= dpr= height=`
写进 `lib/diag/entry_timing.dart` 的诊断行（APK 2377 已含），但这台 Android 13 设备上
`/storage/emulated/0/Android/data/com.m3catvod/files/` 始终没有生成——日志落盘在
Android 13 上没成功，于是**日志口径的交叉核对标 NOT TESTED**，不以像素估算冒充运行时值。

状态：**PARTIAL**（代码拆解 + 像素实测 + 「无产品层占位」成立；运行时日志核对未取到）。

## 2. 四条网盘线路（C）

真实订阅端点今天已经不返回配置了：

```
curl -L -A okhttp/3.12.13 http://www.xn--sss604efuw.cc/tv
→ http=200 bytes=18399 type=image/x-ms-bmp，响应体是 JPEG（FF D8 FF E0 …）
```

证据 [p2d_03](evidence/p2d/p2d_03_c_subscription_endpoint.txt)。也就是说：

- 无法拿到真实站点表 → 无法进到含 `夸父原 / 夸父智 / 嘟嘟无限 / 优汐原` 的真实剧集；
- 应用里 50 个站点是**上一台设备留下的缓存快照**，与新鲜订阅不一致（本机 `点播源` 显示
  「还没有订阅源」而「我的」显示 50 站点，见 [p2d_07](evidence/p2d/p2d_07_b_mine_hero_state.png)），
  不能当成真实在线数据来取证。

因此本轮 **四条线路的真实链路 = NOT TESTED**。上一轮已固定的部分不变：

| 线路 | provider 识别 | 登录入口 | 二维码/配置中心 | 登录后恢复 | 媒体地址解析 |
|---|---|---|---|---|---|
| 夸父原 | 单元测试 PASS（`quark://` → quark） | 未验 | 未验 | 未验 | 未验（旧日志 `parse=0 url.len=0`） |
| 夸父智 | 单元测试 PASS（分享链 → quark） | 未验 | 未验 | 未验 | 未验 |
| 嘟嘟无限 | 单元测试 PASS（家族 scheme → unknown，不弹码） | 未验 | 未验 | 未验 | 未验 |
| 优汐原 | 订阅内 0 条，不做推断 | — | — | — | — |

用本机 fixture（`127.0.0.1:8899`）代替真实站点会违反「不得构造模拟 URL」的约束，本轮没有这样做。

## 3. 详情页点击到首帧（D）

本轮给入口加了轻量时间戳（`lib/diag/entry_timing.dart`，写 `DETAILT <epoch 微秒> <step>`）：

- `discover.tap`：`_openWork` 第一行（用户点击进来到跳转函数）
- `openUnifiedDetail.route` / `openWorkDetail.route`：入口函数体第一行
- `detail.init`：`initState` 里
- `detail.firstFrame`：`addPostFrameCallback` 里
- `detail.pending.start` / `detail.pending.done hits=N`：命中任务起止

契约层面（上一轮已验）：进页不等待 `aggregateSearch`、不弹阻塞框、先骨架后填充、
失败给页内重试。本轮**没能产出毫秒数字**：日志落盘在 Android 13 上没成功（见 §1.3），
而且当前没有可点的真实卡片（发现页骨架态）。

状态：**NOT TESTED（本轮毫秒值）**；契约 **PASS（上一轮证据不变）**。

## 4. 全局转场（E）

- 录屏这次拿到了：`adb shell screenrecord --time-limit 14 --bit-rate 6000000`，
  期间在 点播源→发现→记录→搜索→我的 之间连续切换 15 次，产出
  [p2d_05_nav_record.mp4](evidence/p2d/p2d_05_e_nav_record.mp4)（11,317,156 B / 14 s，magic `ftyp`）。
- 用 ffmpeg 按 `fps=4` 抽出 **56 帧**（采样间隔 250 ms），逐帧统计（裁掉状态栏 120 px 与
  底部手势区 260 px）：
  - **整帧黑 0 帧、整帧白 0 帧**；
  - `max black% = 0.798`、`max white% = 0.712`；
  - 均值区间 152.1–237.0；
  - 两处「均值骤降 > 40」分别落在 f_027 / f_043，都是**发现页的深色 hero 海报**
    （[p2d_06](evidence/p2d/p2d_06_e_frame_027_discover_hero.png)），不是黑屏。
- 另有 screencap 序列（导航 10 帧 + 设置子页 6 帧 + 路由子页 1 帧）作为**补充证据**，
  采集间隔写死在脚本里（点击后 320 ms、返回后 420 ms），统计口径同上：
  只有发现页那两帧 black% 是 4.609 / 0.618（同为深色海报），其余全部 `0.000`。

阈值口径：`black% = 灰度<12 的像素占比`、`white% = 灰度>250 的占比`；
判「整帧」用 `> 90%`，所以 0.798% 与整帧黑屏差两个数量级。

状态：**PASS**（无整帧黑/白、无空白页、页面状态保留；录屏已取到并解码核对）。

## 5. 继续观看真实续播（F）

需要「真实订阅 + 可播放媒体」。当前订阅端点返回图片（§2），本机 fixture 不是真实站点、
也不允许当作真实链路证据，所以：

- 卡片渲染/去重/点击回调：上一轮 PASS（含同片去重与借封面）；
- **真实播放 → 退出 → 恢复原进度**：**NOT TESTED**。

## 6. 本轮代码改动

| 文件 | 改动 | 为什么 |
|---|---|---|
| `lib/diag/entry_timing.dart`（新增） | `markDetailEntry(step)` 写 `DETAILT <epoch us> <step>` 并立即 flush | 详情进入链路的毫秒口径不能靠 screencap 完成时间 |
| `lib/ui/discover/discover_view.dart` | `_openWork` 首行打点 | 点击时刻 |
| `lib/ui/detail/unified_open.dart` | 两个入口函数体首行打点 | Route 创建时刻 |
| `lib/ui/detail/unified_detail_view.dart` | `initState` / 首帧回调 / pending 起止打点 | 首帧与填充时刻 |
| `lib/ui/mine/mine_view.dart` | `_logFootOnce()` 记一次 `mine.foot own/inset/paddingBottom/…` | 留白来源要能用设备日志核对 |

没有为了「看起来完成了」而改动业务逻辑；`flutter analyze lib --no-pub` = 0 error。

## 7. 构建与测试

| 项 | 值 |
|---|---|
| APK | `versionCode=2377`，`40,287,940 B`，SHA-256 `080B3F9803A9A695CE2C30642E535D4F4C1072713189529C77A526AD28CD7772` |
| 全量测试 | 见 §7.1 结果行 |
| 设备 | `SM-F721U` / Android 13 / 1080×2640 / physical 480 · override 420 / `font_scale 0.90` / 手势导航 |

### 7.1 全量测试
``
flutter test --concurrency=1
→ 1815 passed / 9 skipped / 0 failed  (“All tests passed!”)
flutter analyze lib --no-pub
→ 0 error
``

插桩只是为了拿时间戳与留白数值，不改变任何业务分支；测试数与上一轮一致（1815），
说明没有引入行为回归。

## 8. 状态汇总

| 项 | 状态 | 依据 |
|---|---|---|
| B 底部留白来源 | **PARTIAL** | 代码三段拆解 + 像素实测 + 「无产品层占位」成立；运行时日志口径未取到（Android 13 上日志文件未生成） |
| C 四条网盘线路真实链路 | **NOT TESTED** | 订阅端点返回 JPEG，拿不到真实站点/剧集；不构造模拟 URL |
| D 详情点击→首帧毫秒 | **NOT TESTED** | 插桩已就位（APK 2377），但日志未落盘、且当前无可点真实卡片；契约层 PASS 沿用上一轮 |
| E 全局转场 | **PASS** | 录屏 14 s + 56 帧统计：整帧黑 0 / 整帧白 0，max black% 0.798、max white% 0.712 |
| F 继续观看真实续播 | **NOT TESTED** | 无可播放的真实订阅内容 |

## 9. 证据索引

| 文件 | 内容 |
|---|---|
| p2d_01_baseline.txt | git/apk/设备/窗口全量基线 |
| p2d_02_b_mine_end_flip4.png | 「我的」末尾（Flip4） |
| p2d_03_c_subscription_endpoint.txt | 订阅端点返回 JPEG 的 curl 证据 |
| p2d_04_e_video_stats.txt | 56 帧逐帧统计全文 |
| p2d_05_e_nav_record.mp4 | 连切 15 次的 14 s 录屏 |
| p2d_06_e_frame_027_discover_hero.png | 「均值骤降」那一帧的真实内容（深色 hero） |
| p2d_07_b_mine_hero_state.png | 「我的」顶部 50 站点与点播源页不一致的状态 |
| p2d_08_e_screencap_stats.txt | screencap 序列的补充统计 |
