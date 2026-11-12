# P0 导航黑屏修复 + 观看记录交互升级

## 1. 基线
- 分支 `main`，基线 HEAD `0e21fd7`，工作区干净；`a04e4b2`/`c155380`/`73e40f9`/`45d4c76`/`0e21fd7` 均在历史中。
- 设备 SM-W9025 / Android 15，应用 `com.m3catvod` 版本 0.1.0。

## 2. 第一阶段：横向导航黑屏（`5cae810`）

### 根因（logcat 真实堆栈）
```
flutter error: Unsupported operation: Infinity or NaN toInt
flutter stack: #0 _LiquidGlassHostLayer._place (ui/liquid_glass_capture.dart)
               #1 _LiquidGlassHostLayer._capture (…:423)
               #2 _LiquidGlassHostLayer.addToScene (…:392)
               … Layer.addToScene …
```
链路：`NavigationDock.build` 在横向分支里给外层 `SizedBox` 请求 `width: double.infinity`
→ dock 的 paint bounds 变成无限大 → 玻璃捕获层 `_place` 用该 bounds 计算纹理尺寸
→ `Infinity.toInt()` 抛异常 → 每帧重复抛出（约 24ms 一次）→ 该子树无法绘制，整块 shell 黑屏，
release 包不显示红屏，用户看到的就是黑屏；进程本身未退出（无 FATAL，`pidof` 存活）。

### 修复
1. `lib/ui/navigation_dock.dart`：横向不再声明无限宽（`width: null`），宽度交给父级
   `Positioned(left/right)` 约束，屏幕尺寸有限 → 捕获层可计算。
2. `lib/ui/liquid_glass_capture.dart`：`_place` 入口加非有限 bounds/device 守卫，
   任何 pane 遇到非有限几何时释放 hold 并跳过捕获（退化为普通绘制），不再抛异常。
3. `lib/main.dart`：`FlutterError.onError` 日志补上堆栈前 14 帧——此前只有一句
   `flutter error: …`，这正是本次一开始拿不到栈的原因。

### 真机验收（SM-W9025 内屏）
| 场景 | 结果 | 依据 |
| --- | --- | --- |
| 内屏默认进入 | PASS | 纵向 dock，Lens 在「ソース」 |
| 纵向 → 横向 | PASS | 底部横排 dock，无黑屏，`flutter error` 计数 0 |
| 横向 → 纵向 | PASS | 回到右侧纵向 dock |
| 连续快速切换 10 次 | PASS | 20 次点击切换后 `flutter error=0`，`pidof` 存活 |
| 切换后进入搜索 | PASS | 搜索页正常，Lens 落在「検索」 |
| 切换后进设置再返回 | PASS | 外观页正常返回，导航状态保持 |
| 强制结束重启 | PASS | 纵向重启后仍纵向；横向重启后仍横向，`flutter error=0` |
| 外屏折叠态 | NOT_TESTED | 设备为展开态，无外屏可测 |
| 展开态切换后折叠/再展开 | NOT_TESTED | 同上 |

## 3. 第二阶段：观看记录（`79d6177`）

### 变更
- 删除卡片上的 `LinearProgressIndicator` 细进度条。
- 进度改为卡片背景填充：`Stack` 底层按 `record.progress` 用 `FractionallySizedBox` 铺主题色
  淡填充，随卡片圆角裁切，`TweenAnimationBuilder` 260ms 过渡，刷新不闪。
- 进度数字移到卡片末端，26pt 加粗，`ShaderMask` 向右渐隐，不再与辅助文字同级。
- 左滑交互：卡片随拖动横向位移（实时跟手），松手按位移/速度决定停在展开或收回；
  删除区固定 88dp，仅点击后执行；删除前先滑出 120ms 再移除，列表按 key 复用补位。
- 删除按 `record.key` 精确匹配（`WatchHistoryNotifier.remove` 原有口径），不依赖下标，
  不触碰其它记录、播放引擎与影视元数据。
- 卡片底色改为不透明（`Color.alphaBlend(tint, surface)`），否则删除区会从半透明卡片里透出来
  —— 这是首轮真机截图发现的视觉问题，已修。

### 单元 / Widget 测试
`test/history_card_test.dart` 5 例全通过：无旧进度条、填充宽度=进度（0%/50%）、
末端百分比数字、左滑仅露出不删除（且关闭态点击落在卡片上）、点删除只触发一次。
组合跑 `history_card_test` + `aggregate_search_coverage_test` → **10 passed**。

### 真机验收（SM-W9025）
| 场景 | 结果 | 依据 |
| --- | --- | --- |
| 卡片无独立细进度条 | PASS | `p4_history_progress.png`，代码中已无 `LinearProgressIndicator` |
| 背景填充 + 末端百分比 | PASS | 记录「走马上任 7%」，填充与圆角一致（7% 填充很淡，属预期） |
| 左滑露出删除 | PASS | `p4_history_swipe.png`：卡片左移，右侧红色删除区完整可点 |
| 左滑不点击不删除 | PASS | 同上截图后记录仍在列表，Widget 测试同时覆盖 |
| 点击删除后消失 | PASS | `p4_history_deleted.png` → 空态 |
| 重新进入后删除持久化 | PASS | 强制结束重启再进「观看记录」仍为空（`p4_history_persisted_empty.png`） |
| 0/1/50/100% 显示 | PARTIAL | Widget 测试覆盖 0%/50%/99%；真机只有 7% 一条真实记录 |
| 多卡片、连续删除、滚动补位 | NOT_TESTED | 设备当前仅 1 条历史，未构造多卡片场景 |
| 删除不影响其它记录进度 | NOT_TESTED | 同上（代码按唯一 key 删除） |

## 4. 构建与仓库
- `flutter analyze lib --no-pub`：195 issues / **0 error**（全部为既有 info/warning，本次未新增 error）。
- APK：`app-arm64-v8a-release.apk`，**17,312,627 B**，
  SHA256 `7E9E38B13BD8A3A05056C00D2A53C71BB62A7415B5017403624D5E9893723120`，
  装机 `lastUpdateTime=2026-11-12 14:56:36`，versionName 0.1.0。
- 提交：`5cae810`（导航黑屏）、`79d6177`（观看记录）。
- 保护范围：`android/`、`pubspec.yaml`、`spider/` 无改动。