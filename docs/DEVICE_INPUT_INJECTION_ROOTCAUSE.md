# W25 ADB 输入注入失效：根因诊断（五层取证）

设备：`SM_W9025`（`RFCX61NMQQM`，Android 15，折叠双屏）
结论：**不是系统吞事件、不是锁屏拦截、不是错屏注入**；本次全部「点了没反应」都落在
**应用层**——页面处于模态弹层（半透明遮罩 + 「我知道了」）或坐标取自过期截图。
其中「FocusedWindows 为空」是我此前用 `Select-String -Context` 截断输出的**测量错误**，
不是设备状态。

## 1. ADB 命令层：正常

| 命令 | 结果 |
| --- | --- |
| `adb devices -l` | `RFCX61NMQQM device product:q6qzcx model:SM_W9025 device:q6q transport_id:1`（单设备在线） |
| `adb shell input help` | 打印 `Usage: input [<source>] [-d DISPLAY_ID] <command> [<arg>...]`，`exit=0` |
| `adb shell input tap 1726 1132` | 无 stderr，`exit=0` |

命令确实执行，没有被 shell 超时/断连中断。

## 2. 显示与坐标层：默认 display 0，与截图一致

`adb shell dumpsys display`（摘）：

```
DisplayDeviceInfo{"内置屏幕": 1856 x 2160, density 420, rotation 0, state ON, committedState ON, FLAG_ALLOWED_TO_BE_DEFAULT_DISPLAY}
DisplayDeviceInfo{"内置屏幕": 968 x 2376, density 420, state OFF, committedState OFF, FLAG_PRESENTATION}
```

- display 0 = 1856×2160（内屏，ON）；display 1 = 968×2376（外屏，当前 OFF）。
- `adb shell wm size` → `Physical size: 1856x2160`；`wm density` → `420`。
- `screencap` 每次提示 `Multiple displays were found… Defaulting to the first display found`，
  即截图取 display 0；`dumpsys input` 里 `FocusedDisplayId: 0`，注入默认也是 display 0。
- 显式对比：`input -d 0 tap 1726 1290` 生效；`input -d 1 tap …` 对 display 0 无可见影响
  （display 1 处于 OFF，无窗口可命中）。

结论：坐标与显示设备一致，不存在「点到另一块屏」。

## 3. 焦点层：焦点窗口存在

`adb shell dumpsys input`（完整 1414 行）中的 Input Dispatcher State：

```
DispatchEnabled: true
DispatchFrozen: false
FocusedDisplayId: 0
FocusedApplications:
  displayId=0, name='ActivityRecord{… com.sec.android.app.launcher/.activities.LauncherActivity …}'
FocusedWindows:
  displayId=0, name='1af1e5 com.sec.android.app.launcher/com.sec.android.app.launcher.activities.LauncherActivity'
FocusRequests:
  displayId=0, name='1af1e5 …' result='OK'
TouchStates: <no displays touched>
```

→ `FocusedWindows` 非空、`FocusRequests result='OK'`、没有卡住的 touch。
此前报告里的「FocusedWindows 为空」来自我用的
`Select-String "FocusedWindows" -Context 0,3 | Select-Object -First 12`：
只匹配到标题行，后续子项不带关键字被过滤掉了。该结论作废。

## 4. 分发层：看似挡路的系统窗口全部没有 surface

`Bouncer`（`ty=KEYGUARD_DIALOG`）实测属性：

```
mViewVisibility=0x4        // INVISIBLE
mHasSurface=false
mDrawState=NO_SURFACE
isReadyForDisplay()=false
dimAmount=0.0
```

`dumpsys window policy`：

```
showing=false
mIsShowing=false
screenState=SCREEN_STATE_ON
interactiveState=INTERACTIVE_STATE_AWAKE
mKeyguardOccluded=false
```

`NotificationShade` 同样 `mViewVisibility=0x4`、`mHasSurface=false`、`isVisible=false`。
`dumpsys power` → `mWakefulness=Awake`；`settings get global stay_on_while_plugged_in` = `15`。

→ 锁屏与通知栏都没有可命中的 surface，**无法拦截触摸**。

## 5. 应用层：真正的拦截者是应用自己的模态弹层

添加订阅成功后会弹出底部模态（半透明遮罩 + 大红勾 + 「已订阅 143 条 / 解析耗时 1495 ms ·
现在回首页看效果」+「我知道了」，截图 `r6`）。该状态下：

- 任何坐标的点击先被 `ModalBarrier` 吃掉（表现为「点了没反应」）；
- `input text` 无效，因为 `TextField` 已失焦（遮罩抢走焦点）。

点掉「我知道了」之后，同一坐标立即可用：
`(240,650)` 连续三次提交订阅均成功；`(900,430)` 聚焦输入框三次均成功。

## 6. 失败样本的可归因分析

| 尝试 | 坐标 | 实际控件区域 | 结果 | 归因 |
| --- | --- | --- | --- | --- |
| 添加订阅按钮 | `(330,580)` | `x 75–400, y 600–690` | 无反应 | y 差 20 px，落在按钮上方空白 |
| 搜索热词 chip | `(1177,412)` | 该位置已无 chip（最近搜索顺序变化） | 无反应 | 坐标过期 |
| 任意点击（弹层期间） | 多处 | 遮罩覆盖全屏 | 无反应 | 应用 ModalBarrier 吸收 |
| 添加订阅按钮（弹层已关） | `(240,650)` | 按钮中心 | 生效 | 正常 |

## 7. 验收矩阵

| 场景 | 结果 | 说明 |
| --- | --- | --- |
| 内屏点击 | PASS | dock 切换、按钮提交、输入框聚焦均生效 |
| 外屏点击 | NOT_TESTED | display 1 `state OFF`，无可用窗口 |
| 连续多次点击 | PASS | 同一按钮连续 3 次提交，3/3 成功 |
| 折叠/展开后重新注入 | NOT_TESTED | 未改变折叠状态（不改系统设置） |
| Activity 切换后重新注入 | PASS | `am start` / `monkey` 切换后坐标按新截图量取即生效 |
| 目标控件响应与截图一致 | PASS | 提交后「已保存的源（N）」递增、遮罩出现，截图可见 |

## 8. 修复建议（仅应用层，不动系统）

1. 成功弹层改为可点遮罩关闭（`barrierDismissible: true`），或改成非模态 `SnackBar`；
2. 自动化脚本在注入前先检测弹层文案（`已订阅`/`我知道了`）并 dismiss；
3. 自动化坐标必须从**当前**截图量取，禁止复用上一状态坐标；
4. 排查脚本的 `dumpsys` 解析不要用关键字 + `-Context` 截断，改为定位整段后读取子项。

## 9. 事故与恢复（如实记录）

诊断过程中一次盲点击命中列表行的删除按钮，把当时保存的 3 条订阅全部删除
（`已删除 …tvbox_multi.json`、`已保存的源（0）`）。已按原值逐条重新导入并恢复：

1. `http://www.xn--sss604efuw.cc/tv`（原显示为 `http://www.饭太硬.cc/tv` 的 punycode）
2. `http://tvbox.xn--4kq62z5rby2qupq9ub.top/`
3. `https://cdn.jsdelivr.net/gh/25175/tvyuan@master/tvbox_multi.json`

恢复后「已保存的源（3）」，第 1 条在恢复过程中被设为当前使用，第 2 条随后成为当前使用
（与事故前一致：`tvbox.xn--4kq…` 为当前源）。

## 10. 未解决 / 待补

- 折叠与展开状态下的注入未测（NOT_TESTED），需改变折叠形态后再验证坐标；
- 未取得 InputDispatcher 的 drop 计数（`dumpsys input` 未暴露本次窗口内的 drop 统计），
  因此「事件被丢弃」这一说法本次没有证据支持，按 UNKNOWN 处理，不作为结论。
