# MAZHA 当前执行现场检查点（暂停存档）

> 本文件由用户「立即暂停 P3–P11 收尾任务」指令下生成，只记录**现场事实**。
> 它不代表任务完成，也不授权任何后续自动恢复；下一步由用户决定。
> 采集时间：2026-12-03 14:10（本地）；采集方式：只读命令（git / adb / 进程列表）。

---

## 1. 暂停的那一刻正在做什么

P7「豆瓣云桥」最后一条 NOT TESTED 的收尾：**榜单页（豆瓣热门电影 / 热门综艺）在
369dp 外屏与超大字号下的排布**。

起因是真机实测发现了新问题：`lib/ui/discover/douban_board_page.dart` 的网格用固定
`childAspectRatio: 0.52`，在 369dp × 2.0× 字号下每张卡的标签区放不下，
**片名第二行被下一行海报压掉**（不是 `RenderFlex overflowed` 报错，release 下静默裁切）。

当时的处理：改成按「当前窗口宽度 + 当前字号」算列数与卡高，并抽成两个纯函数。

---

## 2. 已完成的步骤（按时间顺序）

1. 真机复现（APK 2353，`wm size 968x2376` + `density 420` + `font_scale 2.0`）：
   榜单页片名两行被裁，`p7_19` 未保存（截图仍在 `C:\pt\p0\ee3.png`、`ee4.png`）。
2. 代码改动（**未提交**，见 §4）：
   - `lib/ui/discover/douban_board_state.dart` 新增
     `int doubanBoardColumns(double availableWidth, {double maxTileWidth = 132, double spacing = 12})`
     与
     `double doubanBoardTileHeight({required double tileWidth, required double textScale, posterAspect = 2/3, titleFontSize = 12, scoreFontSize = 11, titleLines = 2})`。
   - `lib/ui/discover/douban_board_page.dart` 的网格换成 `LayoutBuilder` +
     `SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: columns, mainAxisExtent: …)`。
   - `test/p7_douban_board_test.dart` 新增 4 条排布单测 + 1 条 `hotListFeed` 失败标记单测。
3. 校验：`flutter analyze lib --no-pub` **0 error**；
   `flutter test test/p7_douban_board_test.dart test/p7_douban_module_section_test.dart`
   **27 passed**。
4. 构建 APK **2354**（`--build-number=2354`）→ 已安装到真机（见 §5）。
5. 真机复核（APK 2354，369dp × 2.0×）：片名两行 + 豆瓣分完整显示，无裁切、无 overflow 日志
   （截图 `C:\pt\p0\ef2.png`，**尚未复制进仓库**）。
6. 3.0× 字号复采：`settings put system font_scale 3.0` → `am force-stop` → 重启 →
   进发现 → 榜单页 → 截图 `C:\pt\p0\ef4.png`（**尚未审阅、尚未入仓**）。
   第一次只改 `font_scale` 不重启时，App 仍按 2.0× 渲染（`ef3.png` 与 2.0× 完全一致），
   这一点在后续补证据时要写明，避免把 `ef3` 当成 3.0× 样本。

---

## 3. Git 状态

| 项 | 值 |
|---|---|
| 分支 | `main` |
| HEAD | `ce2324f0a5f8dc32f2d94ed0e9aa2d697be6314b` |
| 最近 5 条 | `ce2324f` fix(p7): tell a douban outage apart from a genuinely empty rail<br>`2f2e602` fix(p7): ask douban for shows with tag=综艺 instead of the retired type=tv<br>`a7099f3` feat(p7): give the douban rails a real board page with a paging cursor and ending state<br>`f77f7cc` docs(p11): measure that a fold/unfold cycle leaves the home screen pixel-identical<br>`b60ea6f` docs(p11): walk all four pages at 369dp with the largest text scale |
| stash | 空 |
| 未提交改动 | 3 个文件（见 §4） |

未执行、也不会执行：`git reset` / `git clean` / `git checkout` / `git rebase` / 任何删除或覆盖。

---

## 4. 已修改未提交的文件

```
 M lib/ui/discover/douban_board_page.dart
 M lib/ui/discover/douban_board_state.dart
 M test/p7_douban_board_test.dart
```

三处是同一件事（榜单页按字号自适应排布），互相依赖，**不能只取其中一部分**：
`douban_board_page.dart` 引用 `douban_board_state.dart` 的两个新函数，
测试同时覆盖两者。工作树当前是可编译、可跑测、已装机验证过的状态。

---

## 5. APK 与设备

| 项 | 值 |
|---|---|
| 已安装版本 | `versionCode=2354` / `versionName=1.0.2354`，`lastUpdateTime=2026-12-03 14:07:33` |
| APK 文件 | `build/app/outputs/flutter-apk/app-release.apk`，`40,216,064 B`，`SHA256 ED2D6FF06BD616B91D769BB26D694DA99F7B34B4E23AB0E182D7FC7F3B04E261` |
| 是否有构建在跑 | 否（Gradle 构建已在 14:07 前结束；无新构建启动） |
| 设备 | `RFCX61NMQQM`（Samsung `SM-W9025`，Android 15，420dpi，内屏 1856×2160） |
| 当前显示配置 | ⚠️ **仍是测试配置**：`wm size` 覆盖 `968x2376`、`density 420`、`system font_scale 3.0` |
| `adb reverse` | 空（本地夹具 8899 未占用） |
| 正在执行的 adb 命令 | 无（暂停时最后一条是 `screencap`，已结束） |

⚠️ 按用户指令「不要执行清理 / 不要自动恢复」，显示与字号覆盖**保持原样**，未复原为
`wm size reset` / `font_scale 1.0`。下次接手时若看到界面是窄屏大字，是这里的遗留，不是缺陷。

---

## 6. 已完成但未提交的成果

1. 榜单页按字号自适应排布的实现与单测（§4 的三个文件）。
2. APK 2354 的真机验证结论：369dp × 2.0× 下片名两行 + 豆瓣分不再被裁。
3. 四张尚未入仓的截图：`C:\pt\p0\ef1.png`（发现页 2.0×）、`ef2.png`（榜单页 2.0× 修复后）、
   `ef3.png`（改字号未重启的对照，**不可当 3.0× 证据**）、`ef4.png`（重启后 3.0× 榜单页）。
4. 更早一轮的同类截图 `C:\pt\p0\ee3.png`、`ee4.png` 记录的是**修复前**的裁切现象。

---

## 7. 尚未完成的任务

| 项 | 状态 |
|---|---|
| P7 榜单页 369dp×2.0 / 3.0 排布入库证据 + 文档 §2.4 | 代码与真机验证已完成，**证据与文档未写、未提交** |
| 上述三文件的提交 | 未提交（本次按要求只提交本检查点） |
| P7 剩余 | 无其他已知缺口；证据数 18 个文件（门槛 10） |
| P3 / P4 / P5 / P6 / P8 / P10 / P11 | 主体完成，仍挂着的 PARTIAL / NOT TESTED 已在各自 `docs/yxi/UPSTREAM_*.md` 里逐条写清 |
| P8 HLS 内嵌字幕 | **BLOCKED（架构）**：`video_player_platform_interface` 无 text track API |
| P9 网盘登录闭环 | **等用户出手**：需要任一网盘账号，或一条阿里云盘 `refresh_token` |
| P6 弱网 / P8 弱网档 | 等用户提供弱网条件 |
| 全量测试基线 | `1669 passed / 47 failed`；47 条与基线 `f77f7cc` 同集（`app_smoke_test` 的 webview 平台断言、`l10n_*` 的残留中文字面量） |

---

## 8. 恢复时的建议起点（仅供参考，未执行）

1. 先看 `git status` 是否仍是上面三文件；`flutter analyze lib --no-pub` 应 0 error。
2. 把 `C:\pt\p0\ef2.png`、`ef4.png` 复制进 `docs/evidence/upstream_p7/`（建议
   `p7_19_douban_board_369dp_2_0x_2354.png`、`p7_20_douban_board_369dp_3_0x_2354.png`），
   在 `docs/yxi/UPSTREAM_P7_DOUBAN_BOARD.md` 补 §2.4，把结论表里
   「榜单页在 369dp×2.0 / 3.0 下的排布」从 NOT TESTED 改成 PASS。
3. 再一起提交（代码 + 测试 + 证据 + 文档）。

---

## 事后更正（2026-12-03，d6316a7）

本文件第 40-43、97 行把 \ef4.png\ 记作「重启后 3.0× 榜单页」，这个判断**是错的**。
后来在 \lib/ui/text_scale.dart:24\ 查到 \kMaxCombinedTextScale = 2.0\：
\combinedTextScale(appScale, systemScale)\ 把乘积钳在 \[0.8, 2.0]\，
**系统给 3.0，App 只会按 2.0 渲染**。所以 \ef4\ 与 2.0× 截图逐像素相同不是「设置没生效」，
而是上限在起作用；它只能当 2.0× 证据。

- P11 §12 与 P7 §2.4 已据此更正（P7 那档从 NOT TESTED 改为 **BLOCKED 设计钳制 2.0**）；
- 护栏：\	est/p11_text_scale_test.dart\「系统给到 3.0 时渲染仍是 2.0」；
- 证据：\docs/evidence/upstream_p11/p11_78_text_scale_clamp_correction.txt\。

本文件其余内容为暂停时刻的原始快照，未改动。

补充（同一更正）：第 120-121 行的「建议文件名」当时按 3.0× 起名，实际落地时用的是
`docs/evidence/upstream_p7/p7_19_douban_board_369dp_2_0x_before_fix_2353.png` 与
`p7_20_douban_board_369dp_2_0x_after_fix_2354.png`（**2.0×**，因为 App 上限就是 2.0）；
`docs/evidence/upstream_p11/p11_70…p11_74` 那五张也已在 `e29c49b` 从 `3_0x` 改名成 `2_0x`。
