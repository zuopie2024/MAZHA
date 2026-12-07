# P8.2 — 播放器姿态/方向自适应重构 + 播放源 Logo 链路

基线 `60a024e`（APK 2386）→ 本轮。设备 Samsung SM-W9025 / Galaxy Z Fold6 / Android 15 /
Flutter 3.47.8 / Dart 3.13.7。

结论先写：**布局决策器与方向解锁已落地并有真机日志；五种形态里只有「展开竖屏」拿到本轮
真机截图，其余四态需要物理折叠/外屏，本轮未复现 → NOT TESTED。播放源 Logo 不显示的真因
是订阅里的 Logo 域名被解析到 `127.0.0.1`（死链），不是 UI 缺陷；本轮补了失败留痕与
「Logo 取色失败 → 退回海报取色」。**

---

## 1. 审计（先查清再改）

### 1.1 方向锁

| 位置 | 原行为 |
|---|---|
| `lib/ui/player/player_view.dart:241-242` | `setPreferredOrientations(const <DeviceOrientation>[])`（空列表=交系统），但只在 `preferLandscape` 分支之外 |
| `lib/ui/player/player_view.dart:253-254` | error 路径恢复方向 |
| `lib/ui/player/player_orientation.dart:111-127` | `preferLandscape ? landscape : portraitUp`；`release` 恢复空列表 |
| `lib/ui/player/widgets/player_stage.dart:880-881` | `dispose()` 里 `setPreferredOrientations([portraitUp])` |

结论：播放器**并未全局锁竖屏**，但 `player_orientation.dart` 在非 `preferLandscape` 时会主动
锁 `portraitUp`，且舞台 `dispose` 会把整机拉回竖屏 —— 这就是「转了方向又弹回竖屏」的来源。

### 1.2 姿态数据来源

- Flutter 侧只有 `MediaQuery` 与窗口约束；本轮实测折叠机在 HALF_OPENED 时**不提供**
  `displayFeatures` 的铰链 bounds（见 §3 日志）。
- 系统侧：`dumpsys window displays` 的 `mDeviceState/mFoldState=HALF_FOLDED` 可读，但
  `mLastHingeAngleEventTime=0`（角度从未上报）；`com.samsung.sensor.folding_angle` 与
  `lid_angle_fusion` 对 shell 是 masked，需要系统签名权限。
- 因此本项目**不新增原生 PlatformChannel**：拿不到就按「未知」降级，绝不伪造铰链。

### 1.3 PlayerWindowInfo 字段（改前）

`size / orientation / layout / fold / posture / postureSource / postureNote / layoutSource /
hingeAxis / hingeBounds / leftPaneWidth / rightPaneWidth / railWidth / railOnRight /
fallbackReason / hingeNote / source / physicalSize`，`PostureSource { windowManager, none }`。

问题：这些字段是「窗口事实」，但**没有统一的布局结论**，所以每个 widget 各自 `if`，导致
「半折叠 = 拿 layout == foldedCinema 判断」这类跨层假设。

### 1.4 Logo 数据链路（改前）

`TvBoxConfig.logo`（`lib/config/tvbox_config.dart:31`，来自订阅 JSON 的 `logo` 字段）
→ `_logoUrl()` 直接 `trim()` 返回（**不解析相对路径**）
→ `_logoWidget()` = `Image.network(fit: contain, errorBuilder: SizedBox.shrink)`
→ `RefPlayerStage` 底部左角 92×20。

漏项：相对 URL、加载失败留痕、失败回退取色、订阅切换后的 key 刷新。

---

## 2. 统一布局决策器

新增 `lib/ui/player/player_layout_decision.dart`：

```dart
enum PlayerForm { expandedPortrait, expandedLandscape, halfFoldHorizontal,
                  halfFoldVertical, coverPortrait, coverLandscape }
enum PlayerControlLayout { portrait, landscape, splitBottom, splitSide }

class PlayerLayoutDecision {
  final PlayerForm form;
  final Size availableSize;
  final PlayerControlLayout controls;
  final bool showMirror;      // 只有半折叠为真
  final Axis mirrorAxis;      // 水平铰链→上下分区(Row 左右? 见下)
  final double splitRatio;
  final String reason;        // 判定依据，写进日志
  final bool hingeAssumed;    // 系统没给铰链时的降级标记
}
```

判定（纯函数，同输入同输出）：

1. `posture == folded` → `coverPortrait/coverLandscape`（按可用宽高比），`showMirror=false`。
2. `posture == halfOpen` 且铰链几何已知：横向 → `halfFoldHorizontal`（上下分区），
   纵向 → `halfFoldVertical`（左右分区）。
3. `posture == halfOpen` 但**没有铰链几何**（本机真实情况）→ `halfFoldHorizontal` +
   `hingeAssumed=true`：这是「系统说半折叠」的最安全解释，倒影方向按上下分区。
4. 其余：按可用宽度分档 → `expandedLandscape`（宽>高）或 `expandedPortrait`。
5. 未知姿态：按 4 的几何判定，`reason` 里写明 `assumed`。

`availableSize` = 窗口尺寸扣掉 `MediaQuery.padding`（系统栏/手势区），**不含**任何产品层
人为避让（与 P2C 结论一致）。

接线：

- `lib/ui/player/widgets/player_stage.dart` 的 `_refStage`：
  `final decision = PlayerLayoutDecision.of(window, insets: MediaQuery.paddingOf(context));`
  `final bool split = decision.showMirror;`；把 `splitAxis: decision.mirrorAxis` 传给舞台。
- `lib/ui/player/stage_v2/ref_player_stage.dart`：新增 `final Axis splitAxis`，
  `_buildSplit` 改成 `panes` + `sideBySide ? Row : Column`，控件只挂在镜像分区。
- 方向：`player_view.dart` 与 `player_stage.dispose()` 都不再把整机拉回竖屏
  （`setPreferredOrientations(const [])` 交还系统）。

---

## 3. 真机日志（APK 2387，13:46）

```
PLAYER logo raw=https://bdcache1-f1.v3mh.com/image/25-12-16/6941612717007.gif
            base=www.%E9%A5%AD%E5%A4%AA%E7%A1%AC.cc
            resolved=https://bdcache1-f1.v3mh.com/image/25-12-16/6941612717007.gif
            source=config
PLAYERWIN posture=flat src=windowManager fold=unknown hinge=none
          layout=expandedPortrait form=expandedPortrait axis=horizontal
          controls=portrait assumed=false reason=posture=flat -> portrait mirror=false
          mq=707.0x822.9 padTop=0.0 padBottom=0.0 dpr=2.63
```

- 决策链贯通：`posture` → `form` → `controls` → `mirror` → `reason` 全部落盘。
- 早期一条 `posture=unknown ... reason=posture=unknown -> portrait`（首帧还没拿到 WindowManager
  数据），说明未知态降级正常，不会崩。

半折叠时的历史日志（APK 2385，12:57，用户手动折叠期间）：

```
PLAYERWIN posture=halfOpen src=windowManager fold=unknown hinge=none
          layout=expandedPortrait mirror=true mq=707.0x822.9
```

→ 本机半折叠**没有铰链 bounds**，`hingeAssumed` 路径就是为它准备的。

---

## 4. Logo 不显示：真因与修复

**真因（硬证据）**：订阅给的 Logo 是 `https://bdcache1-f1.v3mh.com/image/25-12-16/6941612717007.gif`，
该域名走 `bdydns` 被解析到 `127.0.0.1`：

```
$ adb shell ping -c 2 bdcache1-f1.v3mh.com
PING bdcache1-f1.v3mh.com.a.bdydns.com (127.0.0.1) ...
$ adb shell curl -sS -I --max-time 12 'https://bdcache1-f1.v3mh.com/...gif'
curl: (7) Failed to connect to bdcache1-f1.v3mh.com port 443
```

所以 `Image.network` 必然失败，旧代码的 `errorBuilder` 静默 `SizedBox.shrink()` → 「配了
Logo 却不显示」。这不是渲染/布局问题，也不是 `TvBoxConfig.logo` 读不到。

**本轮修复（最小）**：

1. 失败留痕：`errorBuilder` 落 `PLAYER logo.fail url=... error=...`，下次可一眼看出是死链。
2. 取色回退：`_ensurePalette()` 在 `palette.source == 'fallback'` 且来源是 logo 时，
   再用海报取一次色（`PLAYER logo.color fallback-to-poster url=...`）。进度条仍然有一份
   真实取色，而不是恒定的品牌回退色。
3. 区分三件事（沿用既有实现，文档明确）：播放源 Logo=`TvBoxConfig.logo`；
   影片海报=`Vod.vodPic`；MAZHA 应用 Logo=品牌资产。**禁止互相冒充**。

未做（本轮不扩范围）：Logo 加载超时的显式取消（`Image.network` 无 timeout 参数，需要
换成自管 `HttpClient` + `Image.memory`，属独立改动）。

**保留项的实测边界（必须写清）**：从「记录 → 直接续播」进入播放器时 `widget.vod` 为 null，
`_posterUrl()` 也是 null，因此没有海报可回退 —— 此时 `PLAYER logo.color fallback-to-poster`
**不会触发**，日志里只有 `logo.fail`。这不是回退逻辑失效，而是该入口没有海报；要验证回退
本身，需要从详情页（带 `Vod.vodPic`）进入播放器。**本轮未取到该证据 → NOT TESTED。**

---

## 5. 五种形态现状

| 形态 | 代码路径 | 真机证据 | 状态 |
|---|---|---|---|
| A 展开竖屏 | `expandedPortrait` + `controls=portrait`，无倒影 | `p8_2_a_expanded_portrait_2388.png`；日志 `mq=707.0x822.9 form=expandedPortrait controls=portrait` | PASS |
| B 展开横屏 | `expandedLandscape` + `controls=landscape`，无倒影 | 日志 `mq=822.9x707.0 form=expandedLandscape controls=landscape`（14:00:48 / 14:08:48 两次）；**没有截到该形态的整屏画面** | PARTIAL |
| C 半折叠桌面（水平铰链上下分区） | `halfFoldHorizontal` + `splitBottom` + 倒影 | 2385 有整屏画面（`docs/evidence/p8/fold/p8f_01_half_fold_controls.png`），但那是旧决策链；2387 之后需要用户再次折叠 | PARTIAL |
| D 半折叠横向持握（垂直铰链左右分区） | `halfFoldVertical` + `splitSide` | 本机不提供纵向铰链数据，`hingeAssumed` 只会给水平 | NOT TESTED |
| E 外屏竖/横 | `coverPortrait/coverLandscape`，无倒影 | 外屏 OFF 时 `screencap -d 1` 失败 | NOT TESTED |

补充证据：`docs/evidence/p8_2/p8_2_playerwin_and_logo.txt`（决策日志全文）、
`p8_2_logo_deadlink.txt`（DNS/curl/应用侧三重证据）。

---

## 6. 资源与生命周期（承接 P8.1）

- `_palette` 已补 `dispose()`（`60a024e`）；`_ensurePalette` 的异步回调用
  `mounted && _paletteKey == key` 挡掉过期写入。
- 舞台侧 `RefMirror` 复用同一个 `VideoPlayerController`（同一 textureId），不额外解码。
- **退出资源仍未定位**：端到端三轮进出需要能稳定进播放页的路径，本轮脚本点击多次落到
  别页 → 维持 **NOT TESTED**（不推测）。

---

## 7. 改动清单

| 文件 | 改动 |
|---|---|
| `lib/ui/player/player_layout_decision.dart` | 新增：`PlayerForm`/`PlayerControlLayout`/`PlayerLayoutDecision` |
| `lib/ui/player/stage_v2/ref_player_stage.dart` | 新增 `splitAxis`，`_buildSplit` 支持左右分区 |
| `lib/ui/player/widgets/player_stage.dart` | 接线决策器；日志补 `form/axis/controls/assumed/reason`；dispose 不再锁竖屏；Logo 失败留痕 + 取色回退 |
| `lib/ui/player/player_view.dart` | 不再锁 portraitUp |
| `test/player_layout_decision_test.dart` | 新增 12 条（五形态、未知降级、窄窗口≠半折叠、Insets 扣减、确定性、保比例） |
| `docs/player/P8_2_ADAPTIVE.md` | 本文档 |
