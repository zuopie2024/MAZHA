# 发布构建与 ABI 策略（S4 结论）

## 硬约束（来自内核源码，不是偏好）

`android/kernel/src/main/java/com/github/catvod/utils/PackageAbi.java:20-29`：

```java
boolean arm64 = hasAbi(apk, "arm64-v8a");
boolean arm32 = hasAbi(apk, "armeabi-v7a");
if (arm64 == arm32) throw new IllegalStateException("Expected one packaged ARM ABI in " + file);
return arm64 ? "arm64-v8a" : "armeabi-v7a";
```

内核在 `Runtime` 初始化阶段会调用它读取宿主 APK 的 ABI，因此：

| 宿主 APK 的 lib 目录 | 结果 |
| --- | --- |
| 同时含 arm64-v8a + armeabi-v7a（universal） | 抛 `Expected one packaged ARM ABI`，应用无法启动内核 |
| 只含 arm64-v8a | 通过 |
| 只含 armeabi-v7a | 通过 |
| 只含 x86_64（模拟器） | 两个 ARM 都没有 → 同样抛异常，**x86_64 宿主不可用** |

这条规则来自 FongMi 上游设计（运行模块按宿主 ABI 选择动态库），**不是本项目引入的限制**，不能通过删 lib 目录绕过。

## 结论

1. **发布产物只能是 `--split-per-abi` 的单一 ARM ABI APK**；universal APK（`app-release.apk`）自 S1 起就是不可运行的产物，禁止分发。
2. 主发布 ABI = **arm64-v8a**（目标设备 SM-F721U / SM-W9025 均为 arm64-v8a）。
3. armeabi-v7a 产物保留（老 32 位设备），**尚未在真机验证**，不得宣称已验证。
4. x86_64 产物保留给模拟器调试 UI，但内核会抛异常，不可作为交付物。
5. 不用 product flavor 拆分：`flutter build` 的 ABI 过滤已经产出干净的单 ABI APK（实测每个 APK 只含一个 ABI），再加 flavor 只会让 `flutter build` 与 AGP splits 互相打架。

## 构建命令（唯一推荐方式）

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build_release_abi.ps1
```

脚本做三件事：

1. `flutter build apk --release --split-per-abi`（`JAVA_HOME=D:\dev\jdk21`）；
2. 逐个 APK 读 `lib/<abi>/` 目录，按上面规则给出 PASS/FAIL；
3. 打印字节数 + SHA-256。

`-SkipBuild` 只做校验不重编。

## 实测产物（2026-11-03 08:45，HEAD = ae1a196）

| APK | Bytes | lib ABIs | 判定 | SHA256 |
| --- | --- | --- | --- | --- |
| app-arm64-v8a-release.apk | 16,846,280 | arm64-v8a | PASS | 3819E852BF9AD4123C0B984E991A619F7A0DDD3760123CF9FC674B198BF809A5 |
| app-armeabi-v7a-release.apk | 16,147,388 | armeabi-v7a | PASS | CD63A1F81F1EC186408361F486DA88DB4006E5AFE1010FA0B0EF9DF01A4EC9AA |
| app-x86_64-release.apk | 17,009,327 | x86_64 | FAIL（不可用） | F22B2599FA1CC2C9C5117419E8098164486E1A08C5797F9411E9B6E089E572CE |

## 真机验证（arm64 产物）

SM-F721U / Android 13 / sdk 33 / arm64-v8a：

- `adb install -r app-arm64-v8a-release.apk` → Success（同签名覆盖，未卸载、未清数据）
- `dumpsys package com.m3catvod` → `primaryCpuAbi=arm64-v8a`、`versionCode=2001`、`versionName=0.1.0`
- 启动后 `mCurrentFocus=Window{… com.m3catvod/com.m3catvod.MainActivity}`
- logcat **无** `Expected one packaged ARM ABI`
- 首页 = 玩偶哥哥 4K弹幕，推荐/玩偶电影/玩偶剧集海报全部加载（远端真实数据），底栏与主题正常（见 `P2_s4_home.png`）

## 回滚

```powershell
adb install -r "D:\Programs\DeepSeek Harness\ANDMD3\P2_backup\installed_before_s4.apk"
```

该文件是从设备 `pm path com.m3catvod` 直接 pull 的迁移前产物：34,510,642 B，SHA256 `1D3F1FDFBB22C5F466828CA29703B212FF0B944198A6895BC2BDC366C0B944C1`。

## 已知遗留

- `PackageAbi.get()` 只在 Runtime 初始化时被调用；目前 `:app` 还没有通过 `KernelFacade` 调用内核，所以 arm64 验证只覆盖到「类和包装载／HTTP 栈无冲突」层面，ABI 规则的真实验证要等 S5 影子调用接上内核后复测。
- x86_64 若未来必须支持（模拟器跑内核），只能改 `PackageAbi`——属于对上游源码的修改，需登记到 `android/kernel/PATCHES.md` 并说明理由，不能悄悄改。
