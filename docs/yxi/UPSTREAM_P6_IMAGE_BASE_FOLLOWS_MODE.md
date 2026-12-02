# P6 图片基址跟随连接方式（含诊断探针的 HEAD 误报）

> 本文记录 2026-12-03 的两处修复：① 「图片域名」留空时不再恒等官方域名，而是跟随连接方式；
> ② 诊断探针遇到服务端禁用 HEAD（405/501）时改用 Range GET 复测，避免把正常链路报成失败。

## 1. 现场

真机（APK 2323 → 2326，我的 → 影视资料来源 → TMDB 影视资料）：

- 「连接方式」选的是 **内置反代**：API 域名 `https://t.coolmarket.eu.org/3`；
- 「图片域名」**空白**，说明文字写着「留空走 TMDB 官方图片域名」；
- 打开发现页，诊断日志（`files/tmdb_net_probe.jsonl`）里图片请求全是
  `https://image.tmdb.org/t/p/w300/…`。

也就是说：元数据已经走反代，**海报仍在直连官方 CDN**。在官方图片域名不可达的网络里，
这正是「API 通、海报灰」，而诊断里看不出原因 —— 两件事（API 与图片）用的是不同基址。

反代本身是能代理图片的（PC 侧实测）：

| 请求 | 结果 |
|---|---|
| `GET https://t.coolmarket.eu.org/t/p/w185/ajNaPmXVVMJFg9GWmu6MJzTaXdV.jpg` | 200，13490 B |
| `GET https://t.coolmarket.eu.org/3/configuration?api_key=test` | 200，1084 B |
| `HEAD https://t.coolmarket.eu.org/t/p/w185/3qZ09UE7lN6AtorfXFRYpEtSY93.jpg` | **405 Method Not Allowed** |

## 2. 修法一：留空跟随连接方式

`lib/metadata/tmdb_endpoint.dart` 新增纯函数（与 `tmdbApiBaseFor` / `tmdbImageBaseFor` 并列）：

```dart
/// 实际生效的图片基址：**先用户、后连接方式**。
///
/// 上游 FongMi 的 `TmdbEndpoint.image` 是跟着 root 走的；这里保持一致：
/// 用户显式填了就用用户的，留空则按当前连接方式推 `/t/p`。
String tmdbResolveImageBase({
  required TmdbConnectionMode mode,
  required String customRoot,
  required String configuredImageBase,
}) {
  final String configured = configuredImageBase.trim();
  if (configured.isNotEmpty) {
    return configured;
  }
  return tmdbImageBaseFor(mode, customRoot);
}
```

`lib/providers/tmdb_image_providers.dart` 的 `tmdbImageBaseProvider` 改为
「偏好 → 连接方式 → `/t/p`」三段推导，并新增共享的前置函数：

```dart
/// 让 `TmdbImageService.activeImageBase` 与当前连接方式保持一致。
///
/// **解析 TMDB JSON 之前必须 await 它**：卡片 / 详情的图片 URL 是在解析阶段
/// 拼好的（`TmdbImageService.active` + `activeImageBase`），基址晚到就再也改
/// 不回来 —— 现象就是「连接方式配了内置反代，发现页仍在打官方 image.tmdb.org」。
Future<void> ensureTmdbImageBase(Ref ref) async {
  final String base = await ref.watch(tmdbImageBaseProvider.future);
  TmdbImageService.activeImageBase = normalizeTmdbImageBase(base);
}
```

`lib/providers/tmdb_providers.dart` 里所有**会解析出图片 URL** 的 provider 在解析前都等它：
`tmdbInfoProvider`（详情匹配）、`tmdbSeasonProvider`（资料季）、`tmdbFeedProvider`（趋势列表，发现页）、
`tmdbDetailProvider`（发现页 Hero 直取详情）。此前只有前两个等了基址，发现页那一批没等，
于是卡片 URL 用官方域名烘死。

顺带修掉 `lib/metadata/tmdb_image_base.dart` 的尾斜杠只削一层的问题：

```dart
// 旧：while (fallback.length > 1 && fallback.endsWith('/')) { return fallback.substring(0, fallback.length - 1); }
//     循环体直接 return，只削一层，`…/t/p//` 会拼出 `…/t/p//w500/…`。
final String trimmed = fallback.replaceAll(RegExp(r'/+$'), '');
```

界面上，说明文字改成实时显示生效值（`lib/ui/settings/tmdb_section.dart`）：

> 留空则跟随连接方式：按当前档位会用 `https://t.coolmarket.eu.org/t/p`。填代理或 CDN 时保留原始尺寸档与路径；加载失败会先降级到原图档，再回退站源海报。

## 3. 修法二：探针不再把 HEAD 405 当图片失败

修完基址后诊断里出现了新情况：图片**改走反代了**，但 25 条记录全是
`{"channel":"image","layer":"http","status":405,"url":"https://t.coolmarket.eu.org/t/p/w185/…"}`，
而海报其实正常显示 —— 反代禁用了 HEAD。

`lib/metadata/tmdb_net_probe.dart`：

```dart
/// HEAD 被服务端禁用时的状态码：405 Method Not Allowed / 501 Not Implemented。
///
/// 反代与部分 CDN 只允许 GET，HEAD 一律 405。把它当成「图片失败」会冤枉一条
/// 完全正常的图片链路（真机上表现为：海报正常显示，诊断日志却整排 405）。
bool tmdbHeadUnsupported(int status) => status == 405 || status == 501;
```

`probeImage` 在 HEAD 得到 405/501 时用一次 1 字节的 Range GET 复测（只读首字节，
不拉整图，异常退回原状态码）：

```dart
final HttpClientRequest request = await client.getUrl(uri);
request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-0');
final HttpClientResponse response = await request.close();
```

## 4. 测试

| 文件 | 条数 | 覆盖 |
|---|---|---|
| `test/p6_tmdb_image_follows_mode_test.dart`（新） | 6 | 用户填了优先 / direct 留空→官方 / builtin 留空→反代 `/t/p` 且不含 `image.tmdb.org` / custom 根域带 `//`→`/tmdb/t/p` / custom 空根域与 API 一致落内置反代 / 空白等同留空 |
| `test/p6_head_unsupported_test.dart`（新） | 2 | 405·501 判为 HEAD 不支持；200/204/302/403/404/429/503 不算 |
| `test/tmdb_image_base_test.dart`（+2） | 8 | `…/t/p//`、`…/t/p///` 尾斜杠全削；`applyTmdbImageBase` 结果不含 `//w500` |

`flutter analyze lib --no-pub` errors=0；P6 相关四文件合跑 **38 passed**。

## 5. 真机验证（APK 2326 `40,155,560 B` / `SHA256 05C17407595D97B32D2D530A183CDA6B91725F3AAFA16A1F128DB35C412CB94C`）

| 检查 | 结果 |
|---|---|
| 设置页说明行 | 「留空则跟随连接方式：按当前档位会用 https://t.coolmarket.eu.org/t/p」（`p6_42_image_base_follows_mode_2325.png`） |
| 发现页图片请求主机 | 25 条图片请求 **全部** `t.coolmarket.eu.org`，`image.tmdb.org` 计数 **0**（修前 523 条官方、16 条反代） |
| 图片请求状态 | 修基址后先出现 25×`405 layer=http`（HEAD 被禁）→ 探针加 Range GET 复测后 **25×(200, ok)**（`p6_43_probe_image_200_after_2326.txt`） |
| 发现页渲染 | Hero + 豆瓣栏正常出图（`p6_41_image_via_proxy_2326.png`） |

## 6. 结论

- **PASS**：图片基址跟随连接方式；用户显式填写仍然优先；尾斜杠不再拼出双斜杠；
  诊断探针不会再把「反代禁用 HEAD」误报成图片失败；真机上图片请求主机与状态码双向可证。
- **PARTIAL**：只在「内置反代」档做了端到端取证；「自定义根域 + 空图片域名」有单测但没在真机跑过；
  直连官方档未在无 VPN 网络下做 A/B（该档位行为与修前一致）。
- **NOT TESTED**：图片 CDN 的 `Accept` / `Referer` 差异；IPv6-only 网络；`Range` 请求被中间层改写的极端情况。
- **未做**：没有把「探针用的固定图片 URL」从官方域名改成跟随基址 —— 手动探针的 A/B 对照必须是同一目标，
  换了就失去可比性（这条保留评审意见，不改）。
