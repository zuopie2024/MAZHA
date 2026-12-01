# P2J：详情页全局动态视觉系统（背景层级 + 全组件取色）

## 基线

| 项 | 值 |
| --- | --- |
| 代码基线 | `d71fbcacbcef589e3dc6d046074acda414a49053` |
| 证据基线 | `81e9d4af489f84a7fe33fa38b1507fd1fd45bc3e` |
| 基线 APK | 2182 |
| 本轮 APK | **2185** |

## 1. 背景层级：从「三块各自调色」改成「一块画布」

修复前链路（三个不同浓度的混色，必然出现色带）：

| 位置 | 修复前 |
| --- | --- |
| 整页底色 `DetailTintBackground` | `accent@0.24 → secondary@0.13 → shadow@0.06`，stops `0.0/0.42/1.0` |
| Hero 收口 `heroFade` | 单独按 `accent@0.16` 混 surface |
| 玻璃带末段 | `glassTint`（再叠一层 accent），且一直是 100% 不透明 |

三处浓度不同 → Hero 底边一条比正文更浅的横带，正文起始又换一次底色。

修复后：`DetailDynamicColors` 新增 `pageTop / pageMid / pageBottom / heroFade / glassTint / surfaceCard`，
一处派生、三处共用：

- `DetailTintBackground` 直接读 `DetailDynamicScope` 的 `pageTop/pageMid/pageBottom`，
  且**前三成视口恒为 `pageTop`**（`colors: [top, top, mid, bottom]`，stops `0.0/0.34/0.66/1.0`）——
  Hero 占用的那段视口与主体同色，滚动跨过 Hero 底边时底色不跳变；
- `heroFade = dyn.pageTop`（不再单独混 0.16）；
- 玻璃带末段收敛到 `surfaceBase`（= `pageTop`）：`glass@0 → 0.26 → 0.52 → surfaceBase@0.88 → surfaceBase`，
  stops `0.0/0.28/0.58/0.82/1.0`；玻璃只负责中段染色与模糊，底部完全等于页面底色。

层级顺序（自下而上）：`Scaffold` → `DetailTintBackground`（整页底色渐变）→ `CustomScrollView`
（Hero 内部：海报 → scrim → 玻璃带 → Logo/标题）→ 内容层 → 悬浮控件层。
背景是整页舞台，不随内容滚动重绘，因此不会露白或断层。

## 2. 全组件动态取色接入清单

| 组件 | 取值 |
| --- | --- |
| 页面底色三段 | `pageTop / pageMid / pageBottom` |
| Hero 收口 | `heroFade == pageTop` |
| 玻璃带染色 | `glassTint = alphaBlend(accent@0.10, pageTop)` |
| 主操作组（播放·搜索片源 / 换源 / 追剧 / 日历） | `accent + accentFill + outline` |
| 选集标题行紧凑组（站源 / 季 / 查看集数） | `accent + accentFill + outline` |
| 横向选集选中态 | 缩略图 2dp `accent` 描边 + 集名 `accent` + 加粗 |
| 详细信息卡片底 | `surfaceCard` |
| 详细信息分隔线 | `divider` |
| 公司 Logo 胶囊描边 | `outline` |
| 演员头像占位底 | `accentSubtle` |
| 播出日历 / 集数抽屉 | `scheme.copyWith(primary: accent)`（选中 chip、日期高亮） |
| 消息胶囊 | `DetailAccentScope`（P2G 起） |
| 评分行 | 平台徽标保持自有品牌色，文字仍走主题层级（不拿海报色污染平台语义） |

## 3. 证据

| 文件 | 内容 |
| --- | --- |
| `p2j_1_warm_gold_top_2185.png` | 暖金（妈妈发疯了）：Hero → 元信息 → 按钮 → 选集，玻璃收口无横带 |
| `p2j_2_warm_brown_top_2185.png` | 暖棕（多喜一家人）：同结构，整页偏棕 |
| `p2j_3_warm_brown_episodes_2185.png` | 暖棕：选集区与选中态、标题行右侧组 |
| `p2j_4_teal_top_2185.png` | 青绿（鲸口脱险）：Hero 与正文青绿过渡 |
| `p2j_5_teal_scroll_mid_2185.png` | 青绿：滚动中段（Hero 正在退出） |
| `p2j_6_teal_scroll_body_2185.png` | 青绿：纯正文（演员/公司/详细信息） |
| `p2j_7_dark_mode_detail_2185.png` | 系统深色：深棕页面 + 可读文字 + 动态描边 |
| `p2j_8_switch_a_to_b_2185.mp4` | 真机 `screenrecord` 14s：从青绿作品返回并打开暖棕作品 |

## 4. 结论

| 验收项 | 结论 | 依据 |
| --- | --- | --- |
| 背景层级（底色 → 玻璃 → 内容） | PASS | 三处同源，玻璃末段=页面底色 |
| 页面连续性 | PASS | 前三成视口同色；`p2j_1`–`p2j_4` 无横向割裂线 |
| 毛玻璃 | PARTIAL | 已收敛到页面底色、无矩形硬边；但「玻璃带位置」仍是 Hero 内的一条纵向带，未做成全屏玻璃层 |
| 动态颜色覆盖 | PASS（代码层 + 三样本视觉） | 见接入清单 |
| 海报切换同步 | PARTIAL | 录屏 `p2j_8` 记录切换过程；快速连续切换（连点两次）未单独录制 |
| 滚动效果 | PARTIAL | `p2j_5/6` 覆盖中段与正文；顶部与反向回滚未逐帧 |
| 深色主题 | PASS | `p2j_7` |
| 横向选集/点击播放/选中态 | PASS | 保留 P2I 实现，未改播放链路 |
| 站源与季 | PASS | 无季两段、多季三段（P2I `p2i_6` 仍有效） |
| 回归 | PASS | `flutter test --no-pub` 1097 passed / 18 failed（与基线一致）；`dart analyze lib --no-pub` 0 error / 300 issues（基线 298，新增为 unused 提示） |
| 工作区 | PASS | `git status --porcelain` 0 行 |

## 5. APK

| 项 | 值 |
| --- | --- |
| versionCode | 2185 |
| 大小 | 待 `build/app/outputs/flutter-apk/app-release.apk` 复测（2184 = 37,780,510 B） |
| SHA256 | 见交付报告（2185 实测值） |
| 装机 | SM-W9025 内屏 1856×2160 / 420dpi，`adb install -r` Success |

## 6. 未完成 / 风险

- 玻璃带仍是 Hero 区域内的一条纵向带，不是「整页玻璃层」；若要真正的全屏玻璃舞台，需要把 `BackdropFilter`
  提到页面根部并对内容层做半透明，改动面更大，本轮未做。
- 快速连续切换作品的旧色覆盖只在代码层做了 key 丢弃（`_accentKey`），没有专门的连点录屏。
- 评分徽标仍是 TMDB 单源（多平台 BLOCKED 状态未变）。
