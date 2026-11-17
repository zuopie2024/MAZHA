# P7 阿里云扫码「双界面闪现」整改

日期：2026-11-17　版本：`versionCode 2019`
上一版：`17f591b`（代码）/ `e23f40f`（文档）

## 1. 根因

`lib/ui/pan/aliyun_qr_login_view.dart` 里，抽屉的码区在「还没拿到二维码数据」这一段时间是用**官方 WebView 本体重绘**的：

```dart
qrChild: _qrBytes != null
    ? null
    : (_qrUrl != null
        ? Image.network(...)
        : _rawViewport(window)),          // ← 真实 WebView，560 画布 + 裁切 + 位移
...
if (_qrBytes != null || _qrUrl != null)   // ← 只有拿到码之后才缩到 1×1
  Positioned(width: 1, height: 1, child: Opacity(0, child: WebViewWidget(...)))
```

也就是说：抽屉一打开就先显示一张被裁切过的官方网页画面（首页/登录页/标签栏都在里面），等 JS 把二维码数据取出来之后才换成原生绘制。两个界面先后出现，正是用户看到的「双界面闪现」。

另外那套「量二维码位置再裁切」（`_measureForCrop` + `_crop` + `Transform.translate` + `OverflowBox` + `ClipRect`）本身就是把网页当界面，即使调准了也仍然是网页可见。

## 2. 改后结构

```
showAliyunQrLoginDrawer()
  └─ PanQrDrawerSheet（与夸克同一个抽屉：尺寸/圆角/标题/关闭/动画全复用）
       └─ AliyunQrLoginDrawer
            ├─ PanQrLoginBody   ← 唯一可见层
            │    ├─ PanQrStage(qr: _qrBytes)          原生二维码 / 无码时原生 loading
            │    ├─ status / error 文案（原生）
            │    └─ 重新获取二维码 / 取消
            └─ Positioned(0,0,1×1) + IgnorePointer + Opacity(0)
                 └─ WebViewWidget(官方 login 页)        ← 从第一帧起就不可见
```

关键点：

1. **删掉** `_canvas`、`_crop`、`_fallbackCrop`、`_measureForCrop()`、`_rawViewport()`、`getBoundingClientRect` 测量脚本、`LinearProgressIndicator` 网页进度条；
2. WebView 的挂载点从「有码之后」提前到 **State 第一次 build 就存在**，尺寸 1×1、`IgnorePointer`、`Opacity(0)`，并且只有这一个挂载点——不存在「先可见、后缩小」的窗口期；
3. `qrChild` 只剩一种可能：官方图片直链（`Image.network`，同样是原生绘制）；取不到就 `null`，让 `PanQrStage` 显示 MAZHA 自己的加载圈；
4. 取码失败（6 次重试后仍空）不再回落网页，而是 `_extractFailed = true` → 状态区显示新增文案 `pan.qrExtractFailed`（七语），用户可点「重新获取二维码」；
5. `dispose()` 里 `_web.loadRequest(Uri.parse('about:blank'))`，关抽屉即让官方页停止轮询，控制器随 State 释放。

`_inspect()`（Cookie 名字判定）、`_extract()`（`toDataURL` / `img src`）、6 次重试、`_unwrapJsString`、`showAliyunQrLoginDrawer` 全部保留；夸克一行未动。

## 3. WebView 不可见的证据

- 源码：全文件已无 `Transform.translate` / `OverflowBox` / `ClipRect` / `_rawViewport` / `getBoundingClientRect`（`test/pan_qr_shell_test.dart` 里逐个断言为 `false`）；
- 唯一挂载点被 `width: 1, height: 1` + `IgnorePointer` + `Opacity(0)` 包住，且不再带条件；
- `PanQrStage` 在 `qr == null && child == null` 时渲染 MAZHA 的 `CommonCircleLoading`，正是录屏里看到的那一圈原生加载动画。

## 4. 真机录屏（W25 / SM-W9025，内屏）

`docs/evidence/source_p7_aliyun_no_flash/open_sequence.mp4`（12fps / 440×512，约 120 KB）、
`open_frames_1_8.png`、`open_frames_9_24.png`：

| 帧 | 内容 |
| --- | --- |
| `open_frame_01_list.png` | 点击前：网盘账号列表 |
| 帧 2~11 | 抽屉从底部滑入，码区是**原生加载圈**（没有任何网页画面） |
| `open_frame_04_drawer_loading.png` | 滑动结束后的加载态 |
| 帧 ~16 起 | 官方二维码数据到手，**同一个舞台**直接换成二维码 |
| `open_frame_18_native_qr.png` | 等待扫码态：二维码 + 说明 + 刷新 |

关闭过程 `close_frames_1_8.png`：帧 1~3 仍是原生二维码抽屉 → 帧 4 抽屉消失回列表，全程没有网页闪现。

结论：**51 帧逐一检查，没有任何一帧出现官方网页、官方标题栏、登录标签或白屏。**

## 5. 连续开关 5 次

用「截图尺寸判定 + 后退键关闭」的确定性循环（不用坐标点关闭）：

| 轮次 | 打开 | 关闭后尺寸 | 是否回到列表 |
| --- | --- | --- | --- |
| 1 | 是 | 210,621 B | 是 |
| 2 | 是 | 210,621 B | 是 |
| 3 | 是 | 210,621 B | 是 |
| 4 | 是 | 211,062 B | 是 |
| 5 | 是 | 211,062 B | 是 |

`logcat` 计数（5 轮全程）：`ALIYUNQR page=` **5**、`qr from canvas` **5**、`extract failed` **0**、`Exception` **0**。

每次打开只产生一次页面加载与一次取码 → 没有旧页面在后台反复加载；关闭后再打开也没有叠加。内存：`dumpsys meminfo com.m3catvod` → `TOTAL PSS 576,790 KB`（5 轮开关之后，未出现逐轮爬升）。

## 6. 夸克回归

`quark_regression.png`：抽屉外观、码区尺寸、光晕、状态文案、刷新按钮与整改前完全一致，二维码正常生成；夸克侧本次零改动。

## 7. 自动化与静态检查

- `flutter test test/pan_qr_shell_test.dart test/pan_qr_drawer_parity_test.dart test/aliyun_web_login_test.dart test/l10n_keys_test.dart test/aliyun_auth_test.dart` → **53 passed**
- `flutter analyze lib --no-pub` → **238 issues / 0 error**
- `pan_qr_shell_test` 新增/改写断言：无 `Transform.translate`/`OverflowBox`/`ClipRect`/`_rawViewport`/`getBoundingClientRect`；有 `toDataURL`、`width: 1`、`height: 1`、`Opacity(`、`pan.qrExtractFailed`；仍禁 `.style`/`innerHTML`/`document.cookie =`/`localStorage.setItem`。

## 8. 构建与提交

- APK：`18,414,160 B`
- SHA256：`19E4B367A5601D337B5E2931AACF28AA28B5760BBC39F2CEE207B315A4EF39CF`
- `versionName 0.1.0` / `versionCode 2019`
- 装机：`adb install -r --user 0` → Success（2026-11-17 13:00 前后）

## 9. 未完成 / 如实标注

| 项目 | 状态 |
| --- | --- |
| 扫码成功后的凭据交付 | 仍 **BLOCKED**（官方网页只下发 Cookie，不给 refresh_token），本批未改判 |
| 外屏（合盖）实测 | **NOT_TESTED** —— 合盖后无法注入点击，需要人工操作；未用改系统设置绕过 |
| 「过期后自动换码」真机 | NOT_TESTED（需要真实扫码后等待过期） |
| 刷新按钮真机点击 | 录屏与截图未覆盖刷新后重新出码（按钮存在、逻辑为 `_reload()` 重载官方页并重新取码） |
