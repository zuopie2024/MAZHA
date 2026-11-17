# P7 · 阿里云盘会话的安全存储（Keystore）

日期：2026-11-17
基线：`cda0d63`（阿里云盘协议层移植）、`5031c73`（移植报告）

## 一、依赖与 Android 改动清单

| 项 | 改动 |
|---|---|
| `pubspec.yaml` | **+1 行**：`flutter_secure_storage: ^11.2.0` |
| `pubspec.lock` | 由 `flutter pub get` 生成（插件及其传递依赖） |
| `android/` | **0 个文件**（minSdk 24 已满足插件要求，不需要改 gradle / manifest） |
| `spider/` | 0 个文件 |
| 其它依赖 | 未升级、未降级 |

`pubspec.yaml` 的 diff 只有一行插入，未触碰文件编码与既有注释（第一次用 PowerShell 改过一版，出现 BOM 与中文注释乱码，已 `git checkout` 回退后改用字节级 Python 插入，最终 diff 仅 `+  flutter_secure_storage: ^11.2.0`）。

## 二、实现

### 1. 存储层（新增 `lib/catvod/secure_store.dart`）

```dart
abstract class SecureKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
  bool get isHardwareBacked;
}
```

- 正式实现 `KeystoreSecureStore`：`FlutterSecureStorage(aOptions: AndroidOptions(resetOnError: false))`。
- v11 的默认 Android 算法就是 **AES-GCM 数据加密 + RSA-OAEP 密钥包裹，密钥由 Android Keystore 托管**；旧文档里的 `encryptedSharedPreferences: true` 在 v11 已不存在（实测编译报 `No named parameter`）。
- `resetOnError: false`：读失败**不静默清空**，交给上层降级为「需要重新导入」，避免悄悄丢令牌后继续用旧状态。
- 异常统一收敛为 `SecureStoreException(reason, detail)`，`detail` 只放异常**类型名**，不放消息原文（插件消息里可能带 key 名甚至值）。

### 2. 会话层（重写 `lib/catvod/aliyun_token_store.dart`）

- **单键原子写**：会话存成一个 JSON 键 `aliyun.session.v1` = `{refresh_token, expires_at}`。刷新时整键替换，一次写入即生效，不会出现「token 换了、过期时间还是旧的」。
- **不落 access_token**：只持久化 refresh_token 与过期时间；启动时用它重换，避免陈旧令牌被复用（测试断言落盘内容里不含 access_token 字符串）。
- **原子轮换**：`saveSession()` 是唯一写盘入口；`_openShare()` / `_playFile()` 在 `ensureFresh()` 之后只要会话发生变化就立刻 `saveSession()` —— 服务端轮换出来的新 refresh_token 不会丢。
- **退出**：`clear()` 删除会话键、昵称键，并顺带清掉旧版残留键。
- **降级**：`loadSession()` 不抛异常；安全存储读失败时返回空会话并把 `lastFailureWasSecureStore` 置真，UI 提示「系统安全存储暂不可用，请重新导入」。
- **迁移**：旧版把 Base64 混淆值放在 SharedPreferences 的 `aliyun_refresh_token`。启动时 `migrateLegacy()` 解出明文 → 写入 Keystore → 删除三个旧键；旧值损坏则直接删除旧键，避免反复尝试。Base64 混淆类 `ObfuscatedSecretBox` 已从代码中删除，不再作为任何正式路径。

### 3. UI（`lib/ui/pan/aliyun_view.dart`）

- 启动顺序改为「先迁移旧值 → 再读会话 → 再换 token」。
- 安全存储提示：`isHardwareBacked` 为真时显示 `pan.yunKeystore`（「refresh_token 已加密保存在系统安全存储（Keystore）中」），否则退回旧的 `pan.yunObfuscated` 文案。
- 新增错误分支：`SecureStoreException` → 「系统安全存储写入失败，令牌未保存，请重试」。
- 页面结构、导入入口、播放链路均未改动。

## 三、测试（9 例存储 + 5 例授权 = 14 例，全绿）

| 用例 | 覆盖点 |
|---|---|
| 首次写入即可读回，且不落 access_token | 首次写/读、access_token 不持久化 |
| 重启后（新实例、同一存储）仍能读到会话 | 应用重启后读取 |
| 令牌轮换后原子覆盖：只保留新 refresh_token | refresh_token 轮换、单键原子替换 |
| 退出登录删除会话与昵称键，并清掉旧版残留键 | 主动退出并彻底清除 |
| 空令牌不写入 | 空令牌 |
| 存储内容损坏时按未登录处理，不抛异常 | 损坏数据 |
| Keystore 读失败时安全降级 | Keystore 不可用/读失败 |
| 写失败抛安全存储异常，且消息里不含令牌 | 异常处理 + 日志/异常脱敏 |
| 旧版混淆令牌一次性迁移，并删除旧键 | 迁移与幂等 |

补充：`AliyunAuth` 的 5 例继续覆盖 access_token 过期自动刷新、轮换后新值保留、刷新失败 → `needsReimport`。`AliyunSession.toString()` 有断言保证不含令牌。

命令与结果：

```
flutter test test/aliyun_auth_test.dart test/aliyun_pan_test.dart \
             test/aliyun_pan_session_test.dart test/l10n_keys_test.dart
→ 47 passed
flutter analyze lib --no-pub
→ 239 issues / 0 error
```

## 四、构建与安装

| 项 | 值 |
|---|---|
| APK | `18,407,256 B` |
| SHA256 | `8F45A732F470CC59129834CFB690AB979E8A309AE9BAD1204D5F38968E9221B3` |
| versionName / versionCode | `0.1.0` / `2009` |
| 安装 | `adb install -r --user 0` → `Success`，2026-11-17 10:36:46 |
| 启动 | 正常进入首页，`logcat -s flutter:V` 无 secure-storage / MissingPluginException |

## 五、如实标注：以下为 NOT_TESTED

平台级加密写入与重启读回**尚未在真机上验证**，原因是不允许由执行侧读取或索取用户凭据：

- 设备上的首次写入 / 重启读回 / 轮换落盘 / 退出清除，都要等用户本人在 MAZHA 里导入自己的 refresh_token 后才能观察；
- 届时判定方法：导入后 `adb shell run-as` 不可用（release），因此以「重启后仍显示已登录」「退出后重启显示未登录」两条行为证据判断，另可对比 `shared_prefs` 目录下**不出现** `aliyun.session.v1` 明文；
- 在此之前，本节不写 PASS。

## 六、提交

- 代码：`feat(pan): keystore-backed aliyun session storage`（下一条提交）
- 文档：本文件
- 工作区：clean
- 保护范围相对 `2692892`：`android/` 0 文件、`spider/` 0 文件、`pubspec.yaml` 仅 1 行新增
