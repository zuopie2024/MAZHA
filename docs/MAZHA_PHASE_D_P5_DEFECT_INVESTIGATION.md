# MAZHA 阶段 D · P5 两个产品缺陷的调查结论

> 只读调查 + 一个回归用例；**未修改 Dock（保护面）、未修改探针调度**。
> 结论与早前口头判断不完全一致：**Dock「横向命中带吞点击」假设被证伪**，真因是点击坐标落在行与行的缝隙上。

## 0. 待查的两个现象（来自上一批真机取证）

| 编号 | 现象 | 原始记录 |
|---|---|---|
| A | 探针扫站期间整页交互无响应 | `我的` 页「数据与同步」连点无反应；同时刻 `外观` 行也点不开；`logcat` 持续 `PROBE_RECHECK` |
| B | 液态 Dock 横向命中区域吞点击 | 同一行在 y≈1040 / y≈1137 单点无效，滚到 y≈717 单击即开；`网盘账号`（y≈813）正常 |

## 1. 结论（先给答案）

1. **B 不成立**：Dock 没有横向全宽命中带。竖排 Dock 的命中盒就是药丸本身（`_HitSlop` 只外扩 8 px，见 `lib/ui/navigation_dock.dart:25 const double _hitSlop = 8;`、`:664-679 hitTest`），并且在「页面在左、药丸在右」的真实布局里，**药丸纵向带内、x=24 的点击能正常到达页面**（回归用例 `test/navigation_dock_hit_band_test.dart` 通过）。
2. **B 的真因是坐标精度**：把截图（预览 1191×1386）按 ×1.558 换算后，1140/1137 实际落在「数据与同步」行下沿与「偏好」标题之间的缝隙、以及「外观」行的上沿，属于**行外/边沿**，本来就点不到；同一行滚到中心 y≈717 就命中。
3. **A 同样未复现**：探针在独立的 Java 线程里跑（`android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java:294 new Thread(this::probeSites, "catvod-probe").start();`），方法通道的业务调用走 8 线程池（`android/app/src/main/kotlin/com/m3catvod/CatVodBridge.kt:31 private val executor = Executors.newFixedThreadPool(8)`），**真机上探针仍在跑时，点 `网盘账号` 行是能打开的**（12:00 那次取证）。
4. 两处现象背后确实有一个共性诱因：**点击落点不准 + 页面处于忙碌期时的输入延迟**。前者已用「先读界面、再按行中心点击」纠正；后者仍是待量化项（见 §4）。

## 2. 证据

### 2.1 代码层面

| 位置 | 事实 |
|---|---|
| `lib/ui/navigation_dock.dart:25` | `const double _hitSlop = 8;` —— 命中外扩只有 8 px |
| `lib/ui/navigation_dock.dart:664-679` | `_RenderHitSlop.hitTest`：点在盒内走 `super.hitTest`；点在盒外 8 px 内才映射到药丸脊柱（`_onSpine`）后判命中 |
| `lib/ui/navigation_dock.dart:1652-1657` | `Listener(behavior: HitTestBehavior.opaque, …)` 只包在 `_DockSurface` 的 `Material` 里，随药丸尺寸走 |
| `lib/ui/shell/app_shell.dart:230-234` | 内屏：`PositionedDirectional(bottom: cornerMarginOf, end: 0, child: _dock(index, inner: true))` —— 只锚右下角，宽度由 Dock 自己决定，**不是全宽** |
| `android/catvod/…/CatVodEngine.java:294` | 探针在 `catvod-probe` 后台线程启动 |
| `android/catvod/…/CatVodEngine.java:380-394` | 每站开始前检查 `scheduler.isBackgroundCancelled()` 与 `yieldToForeground()`，让路时 `awaitBackgroundIdle(8000L)` + `Thread.sleep(300)` |
| `android/app/…/CatVodBridge.kt:25/31/37` | 主线程 `Handler` 只做结果回投，重活下发到 8 线程池 |

### 2.2 测量层面

- 回归用例（新增）：`test/navigation_dock_hit_band_test.dart` —— 412×915 视口，页面内容铺满，右下角竖排 Dock；在**药丸纵向带内**、x=24 处 `tapAt`，断言页面按钮 `onPressed` 被触发。**结果：PASS**（`P5B-1`）。
- 真机（SM_W9025 / `RFCX61NMQQM`）：
  - 11:58 点 (700,1040) 与 (700,1137) → 无反应；`dumpsys` 显示输入已投递（`I/InputDispatcher: Delivering touch to (29781)`）。
  - 11:59 滚到 (700,717) → **单击即开**；12:00 点 (700,813) 的 `网盘账号` → 打开「网盘账号」页。
  - 12:00–12:06 是探针仍在推进的时段，`数据与同步` 页内导出/恢复/SYNC 全部可点。

## 3. 建议（未实施，等批准）

| 优先级 | 事项 | 说明 |
|---|---|---|
| 低 | 无需改 Dock | 命中盒与药丸一致；把它放大或缩小都会引出新问题（保护面） |
| 中 | 给自动化脚本加「行中心点击」辅助 | 读数 → 找行矩形 → 点中心，可彻底消灭边沿误点（本轮已手工按此执行） |
| 中 | 为「忙碌期输入延迟」加可观测指标 | 在 `player`/`shell` 侧打 `frame jank` 或 `input→响应` 时间戳，下次真机直接量，而不是靠手感 |
| 低 | 探针让路窗口再收紧 | `yieldToForeground()` 现在是「每站前检查一次」，若把 `PROBE_RECHECK` 的 15 s 睡眠也纳入让路判断，可减少长尾 |

## 4. 仍未量化的部分（如实标注）

- 探针高峰期（约 4 分钟、235 站）内的**输入延迟数值**没有测到：缺少输入到响应的埋点，只有「点不动 / 点得动」的二元观察。
- 折叠屏内屏/外屏切换、横竖屏切换下的 Dock 命中未做矩阵（本轮只有竖屏内屏一种姿态）。

## 5. 边界

- 没有改 `lib/ui/navigation_dock.dart`、`lib/ui/shell/app_shell.dart`、`CatVodEngine.java`、`CatVodBridge.kt`。
- 新增只有 1 个测试文件，用于把「药丸带内点击可达」钉住。
