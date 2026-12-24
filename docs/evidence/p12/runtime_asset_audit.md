# MAZHA P12 Stage 3 — Runtime Asset Audit

- Audit date: 2026-12-24
- Target repo: `D:\Programs\DeepSeek Harness\ANDMD3\M3CatVod`
- Mode: read-only audit. No source files were edited and no commit was made. The full test suite was not rerun; this report relies on checked-in code and existing Fold6/test evidence.
- Paths below are relative to `M3CatVod` unless prefixed with `_p11/`.

## Verdict matrix

| Runtime | Verdict | Upstream / version | Repo + Gradle asset | APK + Android ABI | Real execution evidence |
|---|---|---|---|---|---|
| **QuickJS** | **PARTIAL** | Legacy `quickjs-android 1.4.6`; Dart `flutter_js ^0.8.7`; external FongMi contract `fongmi-quickjs-ng-0.17-v13`, while current upstream docs describe QuickJS-NG 0.18.0 | Three tracks. Legacy engine via Maven dependency; Dart engine + two JS libs in app/Gradle; `kernel-quickjs/libs/runtime-release.aar` and `wrapper-java.jar` exist, but Gradle wires only `wrapper-java.jar`; external runtime AAR unwired | APK has `libquickjs.so`, `libquickjs-android.so`, `libfastdev_quickjs_runtime.so` for `arm64-v8a`, `armeabi-v7a`, `x86_64`; no `libquickjs-wrapper.so`, no `runtime.json`. External AAR itself has wrapper only for arm64 + armv7 | Real Fold6 sweep: 3 JS sites complete home/cat/detail/play (harness 2527). Real external module: installed 112 on Fold6 passed an earlier synthetic FongMi-contract test; local drpy2 case still missed `pdfh`. Full FongMi host API and production external-module wiring remain incomplete |
| **Python** | **BLOCKED** | Upstream FongMi Chaquopy `17.2.0`; no Python runtime in M3 | No Chaquopy/Python dependency, no runtime AAR/APK in repo tree, no call site; only `RuntimeModule.PYTHON` and `PythonRuntime` interface; capability reports `python_runtime_missing` | None | None. All indications are explicit reporting of absence, not execution |
| **Node.js** | **NOT_SUPPORTED** | Upstream FongMi `nodejs` module exists; Node.js semantic version not pinned in inspected M3 evidence; upstream ABI set arm64 + armv7 | No Node module, asset, Gradle dependency, capability route, or call site; only `RuntimeModule.NODEJS` and `NodeRuntimeApi` declarations | None | None |
| **Thunder** (note) | **NOT_SUPPORTED** | Upstream FongMi `thunder` module exists; SDK license/redistribution basis not established in repo | No Thunder asset, Gradle dependency, or call site; only `RuntimeModule.THUNDER` and `ThunderRuntime` declarations | None | None |

Status definitions used here: **PASS** = shipped assets and end-to-end real execution verified; **PARTIAL** = real execution exists but material compatibility/distribution path is incomplete; **BLOCKED** = product intent/seam is present but mandatory runtime integration/assets are missing; **NOT_SUPPORTED** = no implemented product path, only low-level declarations or upstream reference.

## 1. QuickJS: three distinct tracks

### A. Bundled legacy native engine — real execution, but limited host API

- `android/app/build.gradle.kts:78-79` depends on `:kernel` and `:kernel-quickjs`; `:101` adds `io.github.taoweiji.quickjs:quickjs-android:1.4.6`.
- `android/app/build.gradle.kts:52-57` compiles `../catvod/src/main/java` directly into the app and makes its `jniLibs` part of the app.
- `android/catvod/src/main/java/com/m3catvod/catvod/JsSpider.java:44` is the real `Spider` implementation; `:52` uses jsoup for DOM parsing; `:158-161` registers real `pdfh`/`pdfa`/`pd`/`pdfl`; `:355-385` invokes real `init`; `:784`, `:817`, `:850`, `:880` call script entry points through `executeFunction2`.
- This is an actively referenced path, not dead code: `android/app/src/main/kotlin/com/m3catvod/CatVodBridge.kt:7,34-35` and `LegacyBridgeImpl.kt:28` use `CatVodEngine`; `ActivityHolderScan.kt:46-47` explicitly lists `CatVodEngine`/`JsSpider`.
- Known limits recorded by the P10 source audit: synchronous calls, no promise/async wait, only a small global host API, `req` lacking full FongMi options, `detail` honoring only the first id, `vipFlags` dropped, proxy host returning empty (`docs/MAZHA-P10-FONGMI-KERNEL-AUDIT.md:176,252-253`). This is **not** a complete FongMi QuickJS host.

### B. Dart `flutter_js` engine — real engine, synthetic-network unit evidence

- `pubspec.yaml:42` declares `flutter_js: ^0.8.7`; `:68-73` supplies only `assets/js_lib/cheerio.min.js` and `assets/js_lib/crypto-js.js` (plus the asset directory), not Python/Node runtimes.
- `lib/catvod/js/js_spider_engine.dart:3-4` imports the plugin; `:316` calls `getJavascriptRuntime()`; `:70-107` loads host JS libraries from assets/DSL; `:117-168` evaluates and invokes real JS; `:208-250` performs real HTTP request/replay; `:325-335` returns an explicit error for an unloaded `require()` module; `:487-492` turns JS/bootstrap failures into `__error` rather than a fake success.
- `lib/catvod/js/js_host_libs.dart:79-299` supplies Cheerio/CryptoJS plus TVBox selectors `pdfh`/`pd`/`pdfa`/`pdfla`. It is a compatibility DSL, not the complete FongMi `net`/`cache`/`stream`/`socket`/`htmlQuery`/`dialog` host surface. P11 comparison states this gap (`docs/migration/MAZHA_P11_FONGMI_COMPARISON_R1.md:51`).
- Android route selection: `lib/catvod/catvod_repository.dart:99` defaults `_preferNativeJs` to `Platform.isAndroid`; `:2357` skips this Dart path for native JS sites when the flag is set. Dart remains a non-Android/fallback implementation. The Fold6 sweep log does not tag which bundled QuickJS engine served each site, so its result proves the **bundled JS path**, not the external runtime module.
- Tests are genuine-engine tests but not device/product tests:
  - `test/p4_js_http_replay_test.dart:8-15` explicitly requires real QuickJS plus synthetic script and fake HTTP fetcher.
  - `test/p4_js_site_client_test.dart:11-15` uses real QuickJS with fixture HTTP and `loadHostLibs:false` at `:76-78`.
  - `test/p4_js_engine_test.dart:4-7` is static bootstrap/code text checking, with no native engine execution.
  - `test/runtime_capability_test.dart:40-54,64-73` only asserts classification; it is not a runtime test.

### C. FongMi external QuickJS RuntimeModule — not packaged/connected

- `android/kernel/src/main/java/com/github/catvod/runtime/RuntimeModule.java:63-69` makes the runtime modules external; `:71-84` declares package/compatibility IDs, including `fongmi-quickjs-ng-0.17-v13` at `:79`; `:400-411` reads module `assets/runtime.json`; `:451-461` enforces the module signature; `:538-543` lists required native payloads; `:660-666` resolves an installed external package. Missing module/payload is a fail-closed error, not a silent built-in fallback.
- `android/kernel-quickjs/build.gradle:23-33` wires only `libs/wrapper-java.jar` (`api`, `:31`); it does **not** wire `libs/runtime-release.aar`. Both files exist:
  - `android/kernel-quickjs/libs/runtime-release.aar` (contains `libquickjs-wrapper.so` for arm64-v8a + armeabi-v7a only).
  - `android/kernel-quickjs/libs/wrapper-java.jar` (license P10-C3: Apache-2.0, with `META-INF/licenses/` notices; `docs/migration/MAZHA_P10_C3_KERNEL_DEPENDENCY_AUDIT.md:22`).
- P11's actual APK contains none of: `libquickjs-wrapper.so`, `assets/runtime.json`, external module APK files. The unbundled AAR therefore cannot satisfy the external RuntimeModule contract. P11 comparison says the AAR is not wired and QuickJS is `BLOCKED_UPSTREAM` (`docs/migration/MAZHA_P11_FONGMI_COMPARISON_R1.md:17`); P11 report marks external runtime blocked (`docs/migration/MAZHA_P11_CORE_RECONSTRUCTION_R1.md:156`).
- Fold6 **has** a locally built debug module `com.fongmi.runtime.quickjs` versionCode 112 / 1.1.2. It is based on the local experiment `ANDMD3/quickjs_runtime_host` (git HEAD 8817622, no remote), is debug-only and explicitly not a distributable artifact (`docs/migration/MAZHA_P10_C3_KERNEL_DEPENDENCY_AUDIT.md:24,38,40`). It matched the debug signer `f075bf18`; the current app release build also uses the debug signing config (`android/app/build.gradle.kts:41-49`, especially `:44`).
- Real prior observation: the S11 self-test package on the same Fold6 (device identity documented in `docs/P2_S12_0_Fold6真机基线报告.md:8-20`) had a QuickJS five-exit result; current production was NOT TESTED for that module (`docs/P2_S12_0_Fold6真机基线报告.md:133`). The older test report records a synthetic FongMi-contract site 5/5, while drpy2 failed with `pdfh is not defined` (`docs/P2_S6-1_drpy2模块加载与五出口验证报告.md:13-14,152-176`).
- ABI limitation: the external AAR at 2 ABIs would still leave `x86_64` uncovered even if wired. The installed test module is arm64-v8a only (P10-C3:24).

**QuickJS verdict: PARTIAL.** Real scripts execute on the bundled Android JS path and on the test package's non-production external module route; the shipped FongMi external RuntimeModule path is unwired/unpackaged and the host API is incomplete.

## 2. Python, Node.js, Thunder

### Python — BLOCKED

- Upstream FongMi has a Chaquopy `17.2.0` runtime module; M3 has neither that dependency nor its runtime APK/assets. No `libpython*` or Chaquopy library appears in the P11 APK.
- M3 retains only the generic external-module seam: `RuntimeModule.PYTHON` plus `PythonRuntime` (`initialize`/`format`/`spider`), with Python payload expectations. There is no host caller that loads or executes a Python spider.
- The Dart capability layer explicitly reports Python as non-runnable with `python_runtime_missing`; this is a truthful blocked result, not runtime support (`lib/catvod/runtime_capability.dart:6-19`; `test/runtime_capability_test.dart:64-73`).
- Therefore Python remains **BLOCKED**: the intended seam exists, but no Python runtime, assets, Gradle wiring, ABI choice, call path, or real execution evidence exists.

### Node.js — NOT_SUPPORTED

- Upstream `_p11/upstream/FongMi-TV/nodejs` exists and declares arm64-v8a + armeabi-v7a native builds, but M3 ships no Node module, dependency, runtime JSON, `libnode*`, or call site.
- M3 only declares `RuntimeModule.NODEJS` and `NodeRuntimeApi`; no Dart capability/feature uses it. The upstream reference is not a product integration.
- Node.js source/runtime network/error handling and ABI behavior therefore have no M3 evidence. Status is **NOT_SUPPORTED**.

### Thunder — NOT_SUPPORTED

- Upstream `_p11/upstream/FongMi-TV/thunder` exists; M3 has only `RuntimeModule.THUNDER` and `ThunderRuntime` declarations.
- No SDK payload, Gradle dependency, license file, ABI evidence, network behavior, or execution exists in M3. Upstream has no established redistribution license in the inspected snapshot. Status is **NOT_SUPPORTED**.

### Shared external-runtime behavior

- All these module IDs are external (`RuntimeModule.java:63-69`), require the package/ABI/signature/metadata checks, and fail closed when missing. That error behavior exists for all IDs; **actual script/network execution exists only for QuickJS on its bundled paths**.
- Installing an external APK alone does not create an M3 Python/Node/Thunder caller. Only QuickJS has a production-relevant caller (`android/kernel/src/main/java/com/github/catvod/utils/Js.java:38` calls `RuntimeModule.QUICKJS.entry(QuickJsRuntime.class).evaluate(...)`).

## 3. Real execution vs fixtures/mocks

| Evidence | What is real | What is synthetic/fixture | What it proves | What it does not prove |
|---|---|---|---|---|
| P11 Fold6 49-site sweep, harness versionCode 2527 | Real Fold6 SM-W9025, real subscription, network, catalog/detail/playback; 3 real JS sites complete home/cat/detail/play (one search returns EMPTY) | Compatibility-sweep harness build; not ordinary release 2528 | 3 JS sites finish and play (虎牙js, 斗鱼js, dr_兔小贝); 49-site run completes, no fatal | Does not prove external FongMi RuntimeModule; log does not identify Dart vs legacy QuickJS; ordinary release 2528 was only tested on MTV1; no Python/Node/Thunder (`docs/migration/MAZHA_P11_CORE_RECONSTRUCTION_R1.md:117-124,133`; `docs/evidence/p11/device_sweep.md`) |
| External QuickJS module 112 test package | Real module APK, real QuickJS native, real FongMi-contract script + network response | Synthetic/test site contract; test package, not current production | Earlier Fold6 QuickJS five-exit path worked; FongMi-contract 5/5 in P2-S6-1 | Not a distributed/packaged runtime asset; drpy2 `pdfh` failure remains; current production kernel path not wired (`docs/P2_S12_0_Fold6真机基线报告.md:133`; `docs/P2_S6-1_drpy2模块加载与五出口验证报告.md:13-14,152-176`) |
| P4 Dart JS tests | Real `flutter_js`/QuickJS engine; real host libs where enabled | Synthetic JS scripts and fake HTTP fetcher; site-client tests disable host libs | Engine evaluation/replay and error paths work at unit level | Not Fold6, not production, not real network, not full FongMi host |
| `p4_js_engine_test` | Static expected bootstrap/string assertions | No native runtime | Bootstrap shape/static invariants | Runtime execution |
| `runtime_capability_test` | Classification logic | No spider execution | Python reported blocked; JS marked runnable | Actual execution or network |
| P10/P11 source/audit docs | Code/config/APK inventories and past runs | Some are prior-state reports; no fresh rerun here | Wiring gaps, ABI/license facts, existing Fold6 evidence | Current build after 2026-12-24 was not rebuilt/reinstalled by this audit |

## 4. Network and error handling

- **Bundled legacy QuickJS**: synchronous calls; host API is limited (P10 audit above). It is not the full FongMi async network/session/cache host. Error handling exists at individual host functions, but there is no evidence of full script exception/timeout/FongMi API compatibility.
- **Dart QuickJS**: real HTTP result data is injected from Dart after the engine pauses; result replay carries real HTTP status/headers/body and errors are surfaced as `__error` rather than a fabricated 200 (`js_spider_engine.dart:208-250,487-492`; `docs/migration/MAZHA_P11_FONGMI_COMPARISON_R1.md:51`). It is capped at 6 replay rounds, is synchronous on the isolate, and a script that repeats non-idempotent side effects across rounds can repeat those effects. Only bundled Cheerio/CryptoJS + selector DSL are provided; loading an absent required module returns an explicit host-module error.
- **External RuntimeModule**: metadata/signature/package/payload validation is real and fail-closed (`RuntimeModule.java:400-411,451-461,538-543,660-666`). Once supplied, the module owns its network bridge; M3 currently has no packaged QuickJS module path to exercise it in production. Python/Node/Thunder never reach network setup because no runtime caller/assets exist.
- **Missing runtime behavior**: missing module/asset yields an explicit error or blocked capability, never silent success. This is the intended behavior and matches the evidence.

## 5. License and distribution constraints

- M3 is **GPL-3.0**: repository root `LICENSE:1-3`; FongMi/TV vendored baseline 5.8.7 commit `8626650ebcbc0d028e16d859e826fcf439720f3a` is recorded as GPL-3.0 (`docs/MAZHA_REFERENCE_DELTA_2026-11-25.md:11`; `docs/P2_S11_许可证与第三方依赖清单.md:1-10`). Distributing the app carries corresponding source/license obligations for the vendored GPL kernel.
- `wrapper-java.jar` is Apache-2.0 with third-party declarations under `META-INF/licenses/`; QuickJS-native is MIT per P10-C3 (`docs/migration/MAZHA_P10_C3_KERNEL_DEPENDENCY_AUDIT.md:22,83`). Preserve those notices and record versions/sources in distribution metadata.
- `quickjs-android 1.4.6` is listed as Apache-2.0 but explicitly marked **待核** in `docs/P2_S11_许可证与第三方依赖清单.md:33`; that license has not been independently confirmed in this audit.
- External runtime AAR licensing is not self-contained: P10-C3 records the local runtime package as debug-only and not a distributable artifact (`docs/migration/MAZHA_P10_C3_KERNEL_DEPENDENCY_AUDIT.md:24`). Before shipping any external module, verify the upstream module license and source-availability obligations, include all notices, and define the ABI/signature/distribution channel. The current release signing config is debug (`android/app/build.gradle.kts:44`), which matches the debug test module but is not a production-distribution signing setup.
- Python (CPython/Chaquopy), Node.js and Thunder runtimes are not currently redistributed. Adding any of them requires their own license/notice assessment, ABI packaging, and (for Thunder) vendor redistribution terms; no Thunder license evidence is present.
- The UI mention of “QuickJS MIT” (`lib/ui/settings/about_view.dart:423`) is not a substitute for shipping the required license texts/SBOM for each actual native artifact.

## 6. Bottom line for Stage 3

1. **QuickJS — PARTIAL.** Real bundled JS execution is proven, including three valid Fold6 JS-site flows in the P11 harness. Do not claim the FongMi QuickJS RuntimeModule path is shipped: its AAR is unwired/unpackaged, its host surface is incomplete, and Fold6's installed module 112 is a debug test artifact.
2. **Python — BLOCKED.** No runtime, dependency, assets, APK payload, call path, or real execution; capability reporting is explicit.
3. **Node.js — NOT_SUPPORTED.** Only seam declarations exist; no runtime asset/product path.
4. **Thunder — NOT_SUPPORTED.** Same absence, plus no established redistributable SDK license.
5. Required follow-up before upgrading any verdict: runtime asset packaging/integration (including ABI and signer), complete host/network compatibility regression, explicit license/SBOM records, and real Fold6 evidence on the intended release artifact. This audit did not modify those items.

### Primary source references

- `pubspec.yaml:42,68-73`
- `android/app/build.gradle.kts:41-57,78-79,101`
- `android/settings.gradle.kts:31-37`
- `android/kernel/src/main/java/com/github/catvod/runtime/RuntimeModule.java:63-84,400-411,451-461,538-543,660-666`
- `android/kernel/src/main/java/com/github/catvod/utils/Js.java:38`
- `android/kernel-quickjs/build.gradle:23-33`
- `android/catvod/src/main/java/com/m3catvod/catvod/JsSpider.java:44,52,158-161,355-385,784,817,850,880`
- `lib/catvod/js/js_spider_engine.dart:3-4,70-107,117-168,208-250,316,325-335,487-492`
- `lib/catvod/js/js_host_libs.dart:79-299`
- `lib/catvod/catvod_repository.dart:99,1113,2357`
- `lib/catvod/runtime_capability.dart:6-19`
- `test/p4_js_engine_test.dart:4-7`; `test/p4_js_http_replay_test.dart:8-15`; `test/p4_js_site_client_test.dart:11-15,76-78`; `test/runtime_capability_test.dart:40-54,64-73`
- `docs/migration/MAZHA_P11_CORE_RECONSTRUCTION_R1.md:117-124,133,156`
- `docs/migration/MAZHA_P11_FONGMI_COMPARISON_R1.md:17,37,51,76`
- `docs/evidence/p11/device_sweep.md`
- `docs/migration/MAZHA_P10_C3_KERNEL_DEPENDENCY_AUDIT.md:22,24,38,40,83,89`
- `docs/MAZHA-P10-FONGMI-KERNEL-AUDIT.md:176,222,252-253`
- `docs/P2_S11_许可证与第三方依赖清单.md:1-10,33`
- `docs/P2_S12_0_Fold6真机基线报告.md:8-20,133`
- `docs/P2_S6-1_drpy2模块加载与五出口验证报告.md:13-14,152-176`
