# SOURCE-P2-06-3-4-B2-0 只读审计证据

本目录仅包含**只读**取证产物：真机日志、真机探针输出、curl 响应矩阵、media3 字节码摘录、插件/应用源码定位摘录。
未修改任何生产代码，未重建或安装 APK。

| 文件 | 用途 |
| --- | --- |
| `b20_baseline.txt` | 本轮实测基线：HEAD、分支、`git status --porcelain`、APK 大小/SHA256、设备 versionName/lastUpdateTime |
| `b20_playback_shijie.log` | 只读复现日志：App 内播放视界（`PROXY hls 200 in=97` 两次、无 variant、extractor 嗅探失败） |
| `b20_log_evidence.txt` | 从上一文件抽取的关键行（便于快速核对） |
| `b20_uri_probe.txt` | 真机 `android.net.Uri` 实测：`/proxy` 无扩展名、`/proxy.m3u8` 有扩展名（自建 dex 经 `app_process` 运行） |
| `b20_proxy_path_suffix.txt` | 9978 响应矩阵：`/proxy`、`/proxy.m3u8`、`/whatever.m3u8` 均 200；`.m3u8` 清单返回 `application/vnd.apple.mpegurl` |
| `b20_media3_infer.txt` | media3 1.9.2 字节码摘录：`createMediaSource` → `Util.inferContentTypeForUriAndMimeType`、mimeType 常量、扩展名分支、`HlsMediaSource$Factory` 反射 |
| `b20_plugin_chain.txt` | `video_player` 2.14.1 / `video_player_android` 2.12.2 实际版本与关键行号（formatHint → MediaItem.mimeType） |
| `b20_app_chain.txt` | 本项目播放链路：`player_view.dart:356` → `player_stage.dart:223` → `player_facade.dart:78`；kernel 侧 URL 生成位置 |

## 复现命令

```powershell
# 基线
git rev-parse HEAD; git status --porcelain
Get-Item build/app/outputs/flutter-apk/app-arm64-v8a-release.apk |
  Select-Object Length, @{n='SHA256';e={(Get-FileHash $_.FullName -Algorithm SHA256).Hash}}

# 真机 Uri 探针（自建 dex，仅依赖 android.net.Uri）
adb shell "CLASSPATH=/data/local/tmp/b20uri.dex app_process /system/bin UriProbe"

# 路径后缀矩阵（需 App 在前台，9978 已 READY）
adb shell "curl -s -m 8 -o /dev/null -w '%{http_code}' 'http://127.0.0.1:9978/proxy.m3u8?do=ck'"

# media3 字节码
javap -p -c -classpath <media3-exoplayer-1.9.2/classes.jar> androidx.media3.exoplayer.source.DefaultMediaSourceFactory
javap -p -c -classpath <media3-common-1.9.2/classes.jar> androidx.media3.common.util.Util
```

## 说明

- `playback_shijie_b1_full.log`（B1 目录）为空行文件，属 B1 采集脚本缺陷；本目录 `b20_playback_shijie.log` 为重新取证，替代其证据作用。
- 探针 `MediaSourceProbe`（直接调用 media3 `Util`）在真机不可用：release 包经 R8 混淆，`androidx.media3.common.util.Util` 已不在 dex 中；因此 media3 侧证据采用 **AAR 字节码 + 本机运行日志** 组合，而非真机反射调用。
