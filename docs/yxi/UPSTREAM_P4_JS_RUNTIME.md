# P4 · 站源兼容运行时（第一块：JS 蜘蛛执行层）

## 1. 上游依据

| 项 | 值 |
| --- | --- |
| 仓库 | `yagami-hue/MisaTV`（GPL-3.0，与 MAZHA 同协议） |
| 文件 | `lib/services/js_spider/esm_transform.dart`（6.2KB，纯 Dart）、`lib/services/js_spider/js_spider_worker.dart`（24KB，QuickJS 执行器）、`lib/services/js_spider/js_spider.dart`（18KB，动作层 `home/category/detail/search/play/live`）、`assets/js_lib/{crypto-js,gbk,net,similarity,utils,模板}.js` |
| 关键依赖 | `flutter_js: ^0.8.7`（QuickJS，FFI） |
| 移植方式 | `esm_transform.dart` **逐字移植**（仅加归属头）；执行约定**轻量适配**成 MAZHA 的 `JsSpiderEngine` |

## 2. 为什么先做这一层

MAZHA 的配置层（`lib/config/tvbox_config.dart`）早已完整解析 TVBox 站点：`type` 0=xml / 1=json / 3=`csp_` 内置 / 4=js，`api`、`ext`、`spider`、`parses` 都在读，`ext` 原样透传。**缺的从来不是配置解析，而是运行时**——type=4 的站点目前没有 JS 执行器，只能当无效源跳过。

上游把 JS 放在独立 isolate 里跑，理由写在注释里：`req()` 是同步的，放 UI isolate 会卡界面；且 QuickJS 原生调用无法安全打断（强杀会让 `quickjs_c_bridge` 直接 c0000409 崩）。这一条 MAZHA 后续接网络桥时必须照做。

## 3. 本轮落地

### 3.1 `lib/catvod/js/esm_transform.dart`（新增，逐字移植）

把 `export default {...}` / `export function` / `import x from 'y'` 这类 ESM 蜘蛛脚本改写成 `module.exports` 形态，供 QuickJS 的 CJS 包装器执行；`export * from` 抛 `EsmTransformException` 交由上层降级——与上游承诺一致。

### 3.2 `lib/catvod/js/js_spider_engine.dart`（新增，执行约定）

- `load(source, ext:)`：先 `transformToCjs`，再包进 `(function(module, exports, require){ ... })` 执行，取出 `module.exports`（优先 `default`），若导出 `init` 就 `init(ext)`。
- `invoke(action, args)`：`JSON.stringify(__m3Call("action", [...args]))`，返回值统一成字符串；`__error` 会被上层识别。
- 宿主桩 `require()`：未接入的模块返回 `{ __error: '宿主模块未接入：xxx' }`，**不静默返回 null**，便于上层判因（上游是接真实 `net.js`/`crypto-js.js`）。
- `joinUrl(base, path)` 桩：与 TVBox 蜘蛛生态里常见的同名函数语义一致。

### 3.3 构建链修复（真实踩坑，不是配置洁癖）

| 问题 | 现象 | 修法 |
| --- | --- | --- |
| `flutter_js` 插件写死 `compileSdk 34` | `Failed to find target with hash string 'android-34' in: D:\dev\android-sdk` | `sdkmanager --install "platforms;android-34"`（已装） |
| 该插件 Kotlin 任务 jvmTarget 1.8 vs Java 11 | `Inconsistent JVM Target Compatibility Between Java and Kotlin Tasks` | `android/build.gradle.kts` 里**只对 `flutter_js`** 把 Kotlin jvmTarget 抬到 11（全局抬会把 `package_info_plus`/`webview_flutter_android` 的 17 也拉低，反而全挂） |

## 4. 验证

| 项 | 结果 |
| --- | --- |
| `test/p4_esm_transform_test.dart`（9 条） | PASS：default/function/const 导出、默认与具名导入、侧效应导入、re-export、`export * from` 抛错、CJS 原文不动 |
| `test/p4_js_engine_test.dart`（8 条） | PASS：参数 JSON 编码（转义、嵌套对象/数组）、引导脚本（CJS 包装、`__m3Call`、`init(ext)`、空 ext）、宿主桩（`require` 返回可识别错误、`joinUrl`）、未加载即调用抛 `JsSpiderException` |
| `flutter analyze lib` | 0 error / 294 issues（与基线一致，无新增） |
| Release 构建 | 成功；APK 从 37.86MB → **39.17MB**（QuickJS 原生库约 +1.3MB） |
| 装机启动 | 成功，进程存活，首页正常加载 |

## 5. 未完成 / 如实标注

- **PARTIAL**：引擎只有「加载 + 调用」骨架，**没有接网络桥**（`req()`/`suggest()`/真实 `net.js`），所以现在还不能真正跑通一个线上 JS 源。
- **NOT TESTED**：真机上真正 eval 一段蜘蛛脚本——QuickJS 只在真机有原生库，单测跑不了，本轮没有把引擎挂到任何 UI 入口，因此没有真机执行证据。
- 未接入的部分：`--isolate 执行`（防 UI 卡死）、脚本落盘缓存（上游 6 小时 TTL）、`js_local.json` 本地存储、`node_cat_vod` 的 Node 兼容层、type=3 的 `csp_` 内置蜘蛛。

## 6. 产物

- 提交：见同批 `feat(p4)`。
- APK **2197**：`39,170,742 B`，SHA-256 `ED3292150A25D733272B3325A61469593C62379791439D993633065B4995FF39`，`versionCode=2197`，装机 Success。
- 依赖变更：`pubspec.yaml` 新增 `flutter_js: ^0.8.7`。
