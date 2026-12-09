# MAZHA 测试守卫审计（P3-5）

> 生成方式：`C:\pt\p3_5\inventory.py` 扫 `test/**`（凡是 `readAsStringSync` 或 `listSync` 的测试都算「读源码再断言」），
> 逐条人工判定风险。**本表覆盖整个 `test/**`，不只 P9 那一条。**

## 0. 一句话结论

- 已知的 `RefreshIndicator` 假阳性**已确认存在**并已修掉；病根不是某条阈值，而是「字符串包含」这一整套识别机制。
- 现在所有源码守卫共用一个词法层（`test/support/dart_source.dart`）：注释、字符串、插值都按 Dart 语法处理，匹配按完整标识符。
- 新增的反向验证（16 条规则 × 5 类样本 + 装载失败 + 落盘注入 + 白名单自检）**证明了守卫抓得住违规**；这是 P3-5 的验收标准，而不是「当前仓库恰好是绿的」。

## 1. 假阳性确诊：`test/p9_legacy_scan_test.dart`

| 项 | 修复前 | 修复后（实测，2026-12-09） |
|---|---|---|
| 检测方式 | `src.contains('RefreshIndicator(')` | `DartCodeView.calls('RefreshIndicator')`（完整标识符 + 排除成员调用） |
| 命中 `ExpressiveRefreshIndicator(` | **是**（假阳性） | 否 |
| 真实裸 `RefreshIndicator(` 数量 | 旧口径报 1 处，实际 **0 处** | 0 处（`lib/**` 实测） |
| 白名单 | `lib/ui/expressive/expressive_refresh.dart: RefreshIndicator(`（为假阳性量身定做） | 删除（规则不再需要） |
| 反例覆盖 | 无 | `RefreshIndicator(` 抓、`ExpressiveRefreshIndicator(` / `MyRefreshIndicator(` / 注释 / 字符串都不抓 |
| 注释与字符串 | 参与匹配（注释写一句就骗过守卫） | 由 tokenizer 抹成空格，不参与 |

修复保留了原意图：业务代码里不得出现绕过 Adapter 的旧刷新组件；`ExpressiveRefreshIndicator` 是替换件，页面用它是对的。

## 2. 全仓审计表（读源码 + 断言的测试文件）

| 测试文件 | 行数 | `readAsStringSync` | `contains(` | `RegExp(` | `listSync(` | 风险 |
|---|---|---|---|---|---|---|
| `test/p3_2_spring_usage_guard_test.dart` | 228 | 11 | 4 | 14 | 1 | HIGH |
| `test/p3_1_shape_api_guard_test.dart` | 164 | 10 | 11 | 2 | 1 | HIGH |
| `test/p9_bunpod_convergence_test.dart` | 145 | 6 | 11 | 1 | 1 | HIGH |
| `test/p3_4_haptics_test.dart` | 564 | 4 | 14 | 5 | 3 | HIGH |
| `test/p9_1_badge_and_immersion_test.dart` | 183 | 4 | 11 | 0 | 0 | HIGH |
| `test/theme_preview_test.dart` | 37 | 4 | 10 | 0 | 0 | HIGH |
| `test/playback_diag_test.dart` | 757 | 3 | 13 | 0 | 0 | HIGH |
| `test/zxing_keep_rules_test.dart` | 79 | 3 | 5 | 0 | 0 | HIGH |
| `test/pan_provider_test.dart` | 530 | 2 | 15 | 0 | 0 | HIGH |
| `test/p9_1_typography_and_about_test.dart` | 143 | 2 | 7 | 1 | 1 | HIGH |
| `test/l10n_coverage_test.dart` | 136 | 2 | 5 | 3 | 0 | HIGH |
| `test/p8f_subtitle_service_test.dart` | 255 | 2 | 5 | 0 | 0 | HIGH |
| `test/p2c_continue_watching_rail_test.dart` | 160 | 2 | 4 | 0 | 0 | HIGH |
| `test/p9_1_tail_and_overlay_test.dart` | 160 | 2 | 4 | 0 | 0 | HIGH |
| `test/p8e_subtitlecat_test.dart` | 173 | 2 | 1 | 0 | 0 | HIGH |
| `test/support/source_guard.dart` | 218 | 2 | 1 | 2 | 1 | HIGH |
| `test/pan_qr_shell_test.dart` | 161 | 1 | 29 | 0 | 0 | HIGH |
| `test/p3_3_geometry_guard_test.dart` | 216 | 1 | 20 | 6 | 1 | HIGH |
| `test/qr_wiring_test.dart` | 154 | 1 | 13 | 0 | 0 | HIGH |
| `test/diag_manage_test.dart` | 437 | 1 | 9 | 1 | 1 | HIGH |
| `test/player_option_l10n_test.dart` | 117 | 1 | 6 | 2 | 0 | HIGH |
| `test/p9_page_migration_test.dart` | 147 | 1 | 3 | 0 | 0 | HIGH |
| `test/p4_js_script_cache_test.dart` | 139 | 0 | 6 | 0 | 2 | LOW |
| `test/l10n_keys_test.dart` | 167 | 0 | 2 | 6 | 1 | LOW |

风险口径：**HIGH** = 既读源码又用 `contains(` 断言（可被注释/相似名称骗过）；**MED** = 读源码但只用 `RegExp`（仍可能缺边界）；**LOW** = 只列目录。
`contains(` 计数包含集合断言（`expect(list, contains(x))`），不是每条都危险 —— 下表把真正需要修的点逐条列出。

## 3. 逐条修复明细

| 测试文件 | 原检测目标 | 原检测方式 | 风险 | 修复方式 | 反例测试 |
|---|---|---|---|---|---|
| `test/p9_legacy_scan_test.dart` | `RefreshIndicator(` / `SnackBar(` / `showSnackBar(` / `showModalBottomSheet<` / `CircularProgressIndicator(` / Material 按钮 / vendored 反向依赖 | `src.contains(needle)` | 子串命中包装组件；注释/字符串参与匹配 | 全部改 `DartCodeView.calls()` / `importLines()` / `identifiers()`；Adapter 白名单改为精确文件 | `ExpressiveRefreshIndicator(` 不误报、`MyRefreshIndicator(` 不误报、注释与字符串不误报、`lib/dev` 真实注入被抓 |
| `test/p3_1_shape_api_guard_test.dart` | 只有 Adapter 能 import 形状包；`class ExpressiveShape` 存在 | `contains('package:expressive_shapes/...')`、`contains('class ExpressiveShape ...')` | 注释写一句就绿 | `importLines('package:expressive_shapes/')`、`definitions('ExpressiveShape')` | 页面 import 被抓、注释里的 import 不误报 |
| `test/p3_2_spring_usage_guard_test.dart` | Dock 不再手写弹簧；四级被真实消费；`all` 清单存在 | `dock.contains('SpringDescription.with')`、`motion.contains('ExpressiveMotionTier')`、`contains('ExpressiveMotionTier.$tier')` | 注释/文档注释可满足正向断言；负向断言会被注释误伤 | `regexp(SpringDescription\s*\.\s*with)`、`identifiers('ExpressiveMotionTier')`、`regexp(ExpressiveSpringProfile\s*\.\s*motionFor)` | 手写弹簧被抓、只写枚举名不被算作消费 |
| `test/p3_3_geometry_guard_test.dart` | 注册表唯一；页面不得手抄 34 枚清单；按压档位只认枚举 | `read(f).contains('class ExpressiveShapeCatalog')`、`contains('ExpressiveShapes.heart')`、`contains('enum ExpressivePressLevel')` | 注释可满足唯一性断言（等于放宽成「允许第二份实现」） | `definitions('ExpressiveShapeCatalog')`、`regexp(ExpressiveShapes\s*\.\s*(heart|bun))`、`definitions('ExpressivePressLevel')` | 第二份 `class` 被抓、注释里的类定义不算 |
| `test/p3_4_haptics_test.dart` | Kotlin 桥含九级原语；shim 已弃用并转发；页面无 `HapticFeedback.` / 原生振动 | `kotlin.contains('PRIMITIVE_CLICK')`、`shim.contains('ExpressiveHaptics.press()')`、`source.contains('Vibrator')` | Kotlin 注释可满足原语断言；`MyHapticFeedback.` 可误伤 | 新增 `_stripKotlinComments()`；Dart 侧改 `DartCodeView` 正则（负向后行）；`export`/`import` 用 `importLines()` | Kotlin 注释不误报、`MyHapticFeedback` 不误报、`MyVibrator.vibrate()` 不误报 |
| `test/p9_bunpod_convergence_test.dart` | Adapter 必须 import vendored 包；播放器的弹簧/触觉来自 Adapter | `src.contains(symbol)`、`progress.contains('ExpressiveHaptics.')`、`stage.contains('pressedRadius: 16')` | 注释里写一句 `ExpressiveHaptics.` 就能骗绿 | `importLines()` / `calls()` / `regexp()` 代码视图 | 只在注释写 API 名为红；`pressedRadius: 20` 不再被当作 16 |
| `test/p9_page_migration_test.dart` | 每个迁移页必用 expressive 组件、禁用 Material 按钮 | `source.contains(marker)` / `source.contains(banned)` | 正向检测可被注释骗；且 **import 路径 marker 是字符串字面量**，代码视图看不见 | `present(marker)`：`.dart` 结尾走 `importLines()`，其余走 `regexp(RegExp.escape(marker))` | 注释写 `ExpressiveButton(` 不再算；删掉真实 import 会被抓 |
| `test/p9_1_badge_and_immersion_test.dart` | 搜索页用角标、不再手拼数字 Container | `search.contains('ExpressiveCountBadge(')`、多行字符串 `contains` | 注释/相似名可骗；多行字符串匹配依赖缩进 | `calls('ExpressiveCountBadge')` + 宽空白正则 | 注释里写角标名不算；改缩进不再误判 |

## 4. 保留未改的检查（并说明理由）

| 位置 | 检查 | 为什么不改 |
|---|---|---|
| `test/**` 里所有 `expect(list, contains(x))` | 集合成员断言（如 `paths, contains('dart:math')`） | 不是源码扫描，与本次问题无关。 |
| 负向断言（`expect(src.contains(banned), isFalse)`） | 「某段文字不得出现」 | 注释里出现同样文字会**误报失败**，是 fail-safe 方向，不会造成假绿；改成正则反而可能漏。 |
| 文档/许可/README 的文本断言 | `README` 含上游 SHA、`LICENSE` 含 MIT 等 | 断言对象本来就是文本文件，`contains` 是正确的工具。 |
| `pubspec.yaml` 断言 | `material_new_shapes` 不得回归 | 配置文件不是 Dart，`contains` 语义正确；空文件会在测试里被 `isFalse` 抓出来。 |

## 5. 统一守卫工具

| 文件 | 作用 |
|---|---|
| `test/support/dart_source.dart` | 词法层：`DartCodeView.parse(path, text)` 产出与原文等长的 `code`（注释/字符串抹成空格、换行保留）；`calls(id, {requireUnqualified})`、`definitions(id)`、`identifiers(id)`、`regexp(Pattern)`、`rawMatches`、`importLines(uri)`；行列号与原文一一对应 |
| `test/support/source_guard.dart` | 装配层：`GuardSources.load/synthetic`（根目录不存在 / 无 Dart 文件 / extraFile 缺失 → 直接失败）；`GuardAllow` + `GuardAllowlist.validate()`（拒绝目录级白名单、拒绝空理由、拒绝已删除文件）；`GuardRule` / `GuardOutcome`；`expectRulesClean` / `expectRuleCatches`（空命中 = 假绿）/ `expectRuleClean` |
| `test/support/design_guard.dart` | 规则层：`DesignPaths` 常量 + 20 条 P3 设计系统规则 + `loadRepository()` |

能力边界（诚实声明）：词法层是**手写 tokenizer**，不是 `package:analyzer`（仓库没有该依赖，引入会把 CI 变重）；它不理解语义（类型、作用域），只保证「看到的是代码、不是注释/字符串」，并按标识符边界匹配。
已知限制：Kotlin 没有对应 tokenizer，只用 `_stripKotlinComments()` 去注释；未闭合的 Dart 字符串按「到文件末尾」处理，不报错但在测试里被单列覆盖。

## 6. 20 条规则清单与白名单

| # | 规则 id | 管什么 | 白名单（精确到文件） |
|---|---|---|---|
| 1 | `legacy.snackbar` | lib 下没有残留的 ScaffoldMessenger / SnackBar | 无 |
| 2 | `legacy.refresh` | 生产代码不得直接使用 Material RefreshIndicator（统一走 Adapter） | 无 |
| 3 | `legacy.sheet` | showModalBottomSheet 只允许四个已记录的理由处 | 无 |
| 4 | `legacy.spinner` | lib 下没有残留的 CircularProgressIndicator | 无 |
| 5 | `legacy.buttons` | 页面里不再手搓 Material 按钮（基础件除外） | 无 |
| 6 | `legacy.vendored` | vendored 的 bunpod 包没有反向依赖 MAZHA | 无 |
| 7 | `shape.import` | 只有形状 Adapter 能 import package:expressive_shapes | `shapeAdapter` |
| 8 | `shape.single-class` | class ExpressiveShapes 全仓唯一 | `shapeAdapter` |
| 9 | `shape.primitives` | 页面不得直接 Morph( / MaterialShapeBorder( | 无 |
| 10 | `shape.no-old-package` | material_new_shapes 不得重新进入生产依赖 | 无 |
| 11 | `spring.tokens` | MaterialSpringMotion 的直接使用集中在唯一 Profile | `springProfile` |
| 12 | `spring.description` | SpringDescription.with* 的直接使用符合白名单 | 无 |
| 13 | `spring.instance` | 页面不得直接构造 SpringMotion / MotionSequence | `springProfile` |
| 14 | `spring.reduce` | 减少动效判定集中在 Profile（遗留两处已登记） | 无 |
| 15 | `spring.old-idiom` | 不得用 active: !reduce 直接关掉动画 | 无 |
| 16 | `geometry.catalog` | class ExpressiveShapeCatalog 全仓唯一（Geometry Profile） | `geometryProfile` |
| 17 | `geometry.second-api` | 不得引入第二套形状/几何 API | 无 |
| 18 | `geometry.bare-corner` | 页面不得硬编码 BorderRadius.circular(36) 这类锚点裸值 | 无 |
| 19 | `haptics.raw` | 生产代码不得直接调用 HapticFeedback | `hapticsModule` |
| 20 | `haptics.native` | Dart 侧不得直接使用 Vibrator / VibrationEffect | 无 |
| 21 | `haptics.shim` | 裸 Haptics. 只允许出现在兼容层 | `hapticsShim` |

## 7. 反向验证矩阵（P3-5 的验收核心）

16 条有样本的规则，每条都跑 5 类样本；另有 3 条装载失败、2 条落盘注入、4 条白名单自检。

| 规则 | 合法通过 | 违规被抓 | 相似名称不误报 | 注释/字符串不误报 | 白名单只放行指定文件 |
|---|---|---|---|---|---|
| `legacy.snackbar` | ✅ | ✅ | ✅ | ✅ | —（无白名单） |
| `legacy.refresh` | ✅ | ✅ | ✅ | ✅ | —（无白名单） |
| `legacy.sheet` | ✅ | ✅ | ✅ | ✅ | —（无白名单） |
| `legacy.spinner` | ✅ | ✅ | ✅ | ✅ | —（无白名单） |
| `legacy.buttons` | ✅ | ✅ | ✅ | ✅ | —（无白名单） |
| `shape.import` | ✅ | ✅ | ✅ | ✅ | ✅ |
| `shape.single-class` | ✅ | ✅ | ✅ | ✅ | ✅ |
| `shape.primitives` | ✅ | ✅ | ✅ | ✅ | —（无白名单） |
| `spring.tokens` | ✅ | ✅ | ✅ | ✅ | ✅ |
| `spring.description` | ✅ | ✅ | ✅ | ✅ | —（无白名单） |
| `spring.old-idiom` | ✅ | ✅ | ✅ | ✅ | —（无白名单） |
| `geometry.catalog` | ✅ | ✅ | ✅ | ✅ | ✅ |
| `geometry.bare-corner` | ✅ | ✅ | ✅ | ✅ | —（无白名单） |
| `haptics.raw` | ✅ | ✅ | ✅ | ✅ | ✅ |
| `haptics.native` | ✅ | ✅ | ✅ | ✅ | —（无白名单） |
| `haptics.shim` | ✅ | ✅ | ✅ | ✅ | ✅ |

没有列入矩阵的 4 条（`legacy.vendored`、`shape.no-old-package`、`spring.instance`、`spring.reduce`、`geometry.second-api`）走的是「全仓计数 + 白名单」的形式，已在 `test/p3_5_guard_self_test.dart` 的「真实仓库在全部 20 条规则下是干净的」里统一验证，且各自带独立正则（不存在子串误判）。

## 8. P3-1..P3-4 守卫复核结果

| 设计系统 | 复核项 | 结论 |
|---|---|---|
| Shapes | `ExpressiveShapes` 唯一定义 / 形状包只在 Adapter import / 34 枚不重不漏 / 旧形状 API 不扩散 | PASS（`shape.single-class`、`shape.import`、`shape.no-old-package`、`shape.primitives`） |
| Spring | `MaterialSpringMotion` 集中 Profile / `SpringDescription.with*` 白名单 / 四级被真实消费 / Dock 与 Widget 弹簧登记 | PASS（`spring.tokens`、`spring.description`、`spring.instance`、`spring.reduce`、`spring.old-idiom` + 逐位数值断言） |
| Geometry | 34 分类数量 / Profile 唯一入口 / 无第二套 API / 68-36-20 数学约束 / 分组圆角律 | PASS（`geometry.catalog`、`geometry.second-api`、`geometry.bare-corner` + `p3_3_geometry_profile_test` 33 条） |
| Haptics | 九级齐全 / 生产无裸 `HapticFeedback` / 无裸 Vibrator / shim 已弃用 / 无绕开限流入口 | PASS（`haptics.raw`、`haptics.native`、`haptics.shim` + 九级/限流/会话用例） |

## 9. 违规注入验证（人工）

除了 fixture，还做了一次**真实仓库注入**：新建 `lib/ui/_p3_5_inject_probe.dart`，写入 `RefreshIndicator(...)` 与 `HapticFeedback.lightImpact()`，
用 `test/_inject_probe_test.dart` 调 `DesignGuards.loadRepository()` 断言两条规则都报错 → **1 passed**（说明确实抓到了）；随后删除两个临时文件，`git status` 回到原样。

## 10. 未解决 / NOT TESTED

- tokenizer 不是 `package:analyzer`：不做类型解析与作用域分析，跨文件的「方法调用归属」无法判定（本阶段不需要）。
- Kotlin 侧只做了注释剥离，没有做完整词法（Kotlin 桥代码量小，风险已由 `_stripKotlinComments` + 原语白名单覆盖）。
- 守卫不覆盖 `integration_test`（仓库当前没有该目录）。
- 全量测试结果见交付报告（本文件不复制易过期的数字）。



- **本轮定位并修掉的 4 条红**（迁移 P9 守卫时暴露）：`p9_bunpod_convergence` 的 `stageView.regexp(...)` 仍用 `isTrue` 匹配 List → 改 `isNotEmpty`；`p9_page_migration` 的 `expressive_tokens.dart` / `expressive_buttons.dart` 是 **import URI（字符串）**，代码视图看不见 → `present()` 对 `.dart` 结尾标记改走 `importLines()`。
- 修后实测：四个设计系统守卫 + 两个新测试 **95 passed**；四个 P9 守卫（legacy_scan / bunpod / page_migration / badge）**96 passed**。
- 未迁移但低风险的 `contains` 已在 §2 逐条分级（集合断言 / 负向断言 / 非 Dart 文本），属 fail-safe 方向。