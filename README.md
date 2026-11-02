# M3CatVod

FlClash 的 UI（Material You + M3 Expressive + 液态玻璃）+ FongMi CatVodSpider 内核 =
纯视频订阅点播客户端。

- UI：`lib/ui/**` 从 chen08209/FlClash `7fd417f` 原样搬运（102 个 dart，零删改），
  只把 `package:fl_clash/` 改成 `package:m3_catvod/`。
- 内核：`android/catvod/src/main/java/com/github/catvod/**` 从 FongMi/CatVodSpider
  `50aa890` 原样搬运（44 个 java，零删改），宿主适配层在 `com/m3catvod/catvod/`。
- 订阅：硬编码 `https://www.cnblogs.com/MaelDNM/p/18264145`，运行时抓页面抽播放源。

## 本机实测状态（2026-10-27）

| 项 | 结果 |
| --- | --- |
| `flutter analyze --no-fatal-infos` | 0 error / 0 warning |
| `flutter test` | 7/7 通过（含整壳 widget 冒烟） |
| `flutter build apk --release` | ✅ 28.3 MB，含 3 个 ABI 的 `libflutter.so` / `libapp.so` |
| `flutter build apk --debug` | ✅ 105.3 MB |
| R8 后内核类 | ✅ `com.github.catvod.spider.*` 原名保留；dex 内有 `com.m3catvod/catvod` 通道名 |

## 快速开始（本机路径已固定）

```powershell
$env:JAVA_HOME='D:\dev\jdk21'                      # 必须 21：catvod-api.jar 是 class 65
$env:ANDROID_HOME='D:\dev\android-sdk'
$env:PATH="D:\dev\flutter\bin;$env:ANDROID_HOME\platform-tools;$env:JAVA_HOME\bin;$env:PATH"

flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter build apk --release
```

一键脚本：`pwsh -File scripts/build.ps1 -Mode release`
（pub get → analyze → test → apk，并打印产物与安装命令）。

安装到手机：

```powershell
adb install -r build\app\outputs\flutter-apk\app-release.apk     # com.m3catvod
adb shell am start -n com.m3catvod/com.m3catvod.MainActivity
adb logcat -s M3CatVod flutter
```

## 已知边界

1. `libquickjs.so` 未落位 → `js:` 源暂不可用（`csp_` 源正常，加载时会抛明确异常）；
2. 裸 JSON API / xml 源属于 TVBox 宿主能力，不在 CatVodSpider 内核范围；
3. 本机 `dl.google.com` 的 jar 下载被拦，Gradle 已配置国内镜像（`~/.gradle/init.gradle` + 工程 settings）；
4. 详细改造清单与踩坑记录见 [`docs/PART1-结构与改造清单.md`](docs/PART1-结构与改造清单.md) §7。
