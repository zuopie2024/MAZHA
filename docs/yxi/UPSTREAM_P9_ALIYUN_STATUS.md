# P9 网盘账号：阿里云盘的「状态位」不再被当成动作位

> 2026-12-03。修的是网盘账号页上一张卡的状态口径不一致：夸克/百度/UC 三张卡都从凭据存储读真实
> 登录态，只有阿里云盘把状态写死成「打开网盘 / 已登录」，任何机器上都显示成已登录。

## 1. 现场

真机（APK 2323，我的 → 网盘账号）：

| 卡片 | 右上状态位 | 按钮 |
|---|---|---|
| 夸克网盘 | 未登录 | 扫码登录 |
| **阿里云盘** | **打开网盘**（配一个对勾图标，`statusOk: true`） | 扫码登录 + **打开网盘**（两处「打开网盘」） |
| 百度网盘 | 未登录 | 扫码登录 |
| UC 网盘 | 未登录 | 扫码登录 |

源码位置 `lib/ui/pan/pan_accounts_view.dart`：

```dart
_PanAccountCard(
  title: s.id('pan.aliyun'),
  statusText: s.id('pan.manage'),   // ← 「打开网盘」被当成状态
  statusOk: true,                   // ← 恒为真：永远显示「已登录」样式
  detail: s.id('pan.yunTokenHint'),
  actions: <Widget>[
    FilledButton.icon(onPressed: () => showAliyunQrLoginDrawer(context), ...), // 扫码登录
    TextButton(onPressed: ...AliyunView..., child: Text(s.id('pan.manage'))),  // 又一处「打开网盘」
  ],
)
```

后果：用户没登录也看到「已登录」；真登录之后也没有「重新授权 / 打开网盘」的两态区分；
同一张卡里「打开网盘」出现两次（一次当状态、一次当动作）。

## 2. 修法

与夸克 / 百度 / UC 对齐：新读一个真实登录态 provider，状态与动作分开。

```dart
/// 阿里云盘的登录态。
///
/// 修的是「状态位被当成动作位」：这一卡以前把 `statusText` 硬编码成「打开网盘」
/// 且 `statusOk: true`，于是**任何机器上都显示成已登录**，也没有未登录/已登录
/// 两态；而夸克、百度、UC 都是从各自的凭据存储读真实状态。
/// 这里与它们对齐：读 Keystore 里的 refresh_token（`AliyunTokenStore.hasSession`）。
class AliyunAccountState {
  const AliyunAccountState({this.loggedIn = false, this.nickname = ''});

  final bool loggedIn;
  final String nickname;
}

final FutureProvider<AliyunAccountState> aliyunAccountProvider =
    FutureProvider<AliyunAccountState>((Ref ref) async {
      final AliyunTokenStore store = AliyunTokenStore();
      final bool loggedIn = await store.hasSession();
      final String nick = loggedIn ? await store.loadNickName() : '';
      return AliyunAccountState(loggedIn: loggedIn, nickname: nick);
    });
```

卡片改成两态（文案与夸克卡同口径）：

| 状态 | 右上 | 副标题 | 按钮 |
|---|---|---|---|
| 未登录 | 未登录 | 「粘贴你自己的 refresh_token…」 | 扫码登录 |
| 已登录 | 已登录 | 昵称（空则仍显示 token 说明） | **重新授权** + 打开网盘 |

扫码抽屉返回后 `ref.invalidate(aliyunAccountProvider)`，登录成功立刻反映到状态位。

## 3. 测试

`test/p9_pan_aliyun_status_test.dart` **2 passed**（`ProviderScope` 里覆盖
`aliyunAccountProvider` 与一个不联网的 `QuarkTvStatusNotifier` 假实现）：

1. 未登录：阿里卡内出现「未登录」、不出现「打开网盘」；按钮是「扫码登录」。
2. 已登录（`nickname: '阿栗'`）：出现「已登录」「重新授权」「打开网盘」，昵称作为副标题出现。

`flutter analyze lib --no-pub` errors=0。

## 4. 真机

APK **2327** `40,149,332 B` / `SHA256 1E58D1782A74270FFE793306F9A17376135021E2D0D92B0884307AD30FBD32FF`：

| 检查 | 结果 |
|---|---|
| 阿里卡状态位（改前） | 「打开网盘」+ 对勾（`p9_7_aliyun_status_hardcoded_before_2323.png`） |
| 阿里卡状态位（改后） | 「未登录」，副标题仍是 token 说明，只有一个「扫码登录」（`p9_8_aliyun_status_real_2327.png`） |
| 点「扫码登录」 | 抽屉正常打开，出官方二维码（`p9_9_aliyun_drawer_blocked_2327.png`） |

顺带核实到这条链路的**真实阻断点**（抽屉里自己写着，不是我们编的）：

> 官方页面已登录，但未向第三方客户端交付 refresh_token
> 阻断点：官方 OAuth 换令牌需要已注册的客户端应用；网页会话只存在于浏览器 Cookie 中。
> 若要继续，需申请自有应用，或使用「高级 · 导入 refresh_token」。

## 5. 结论

- **PASS**：阿里云盘的状态位与动作位分开；未登录/已登录两态与另外三家一致；已登录时才有「打开网盘」，
  且按钮变「重新授权」；状态来源是 Keystore 里的真实 `refresh_token`。
- **BLOCKED（诚实标注，非本次代码问题）**：阿里官方 OAuth 换令牌需要已注册客户端应用，
  当前只能引导用户「导入 refresh_token」；要闭环必须先有自有应用登记。
- **NOT TESTED**：已登录态的**真机**两态渲染（本机没有阿里账号，只有 widget 测试覆盖）；
  优汐 / 嘟嘟两家仍是「未接入」占位。
