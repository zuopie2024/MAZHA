# source_p2_06_2_2_r1 证据索引

只读审计（SOURCE-P2-06-2.2-R1）的真机与被测代码证据。设备 `SM-W9025` / Android 15 / `0.1.0`，
APK SHA256 `8aeee68dce0b2f2f2af0e1edad1bd7309fb49f86935bfa0a3e7316f46e673d48`（未重建）。
日志采集：`adb logcat -v time -s flutter:V`（AGG 全部走 `flutter` tag）。

| 文件 | 覆盖时序 | 内容 | 关键结论 |
| --- | --- | --- | --- |
| `t1_boot_order_timestamps.log` | T1/T2 | 冷启动带毫秒时间戳的 5 行 | `restore` 三行同毫秒 `16:20:54.563`；`config` `16:20:55.771` → 假设指纹窗口 1,208 ms；无 `AGG health rebind`（同指纹早退） |
| `t5_immediate_search.log` | T5 | 启动后 1.2 s 内点搜索 dock + 历史词 | 日志顺序 `restore → config → isolate → AGG request`；首个会话 `sid=1 ver=fp2:… src=8 hit=3 ms=5136`，零空版本请求 |
| `t4_parse_failed.log` | T4 | 断网冷启动 + 立即搜索 | 9× `SUB merge skip … Failed host lookup`；零 `AGG config`/`request`/`summary` |
| `t4_parse_failed_search.png` | T4 | 同上截图 | UI 显示「还没有可搜索的源 / 先去「我的」→ 订阅源添加一条」 |
| `t3_coldstart_mismatch_attempt.log` | T3 | 长按站点行后立刻强杀，尝试制造"变更没写盘" | **未触发**：长按未命中行，`enabled_sites` 仍 47、指纹未变；设备状态已确认复原 |
| `ui_source_sheet.png` | — | 「切换播放源」面板现状 | 说明长按坐标随滚动变化，导致 T3 尝试落空 |

复现：

```powershell
adb shell am force-stop com.m3catvod; adb shell logcat -c
adb shell am start -n com.m3catvod/.MainActivity
# T5：启动后 1.2 s 内 `input tap 1730 1710` + `input tap 230 590`
# T4：`svc wifi disable` + `svc data disable`，完成后必须 `svc wifi enable` / `svc data enable`
adb logcat -d -v time -s flutter:V
```

T3 的等价证据：`test/source_health_persistence_test.dart` 第 25/26 例 + `docs/evidence/source_p2_06_2/config_change_rebind.log`。
