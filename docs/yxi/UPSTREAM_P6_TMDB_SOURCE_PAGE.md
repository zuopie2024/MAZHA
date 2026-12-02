# P6：影视资料来源页（TMDB）补成正常页面（APK 2280）

> 承接 `docs/yxi/UPSTREAM_P6_TMDB_ENDPOINT.md`（连接三档与规则对照）与
> `docs/yxi/UPSTREAM_P6_TMDB_RETRY_CACHE.md`（超时/重试/缓存）。
> 本文只解决「入口长什么样」这一层：同一份 `TmdbSection`，换成一个能看懂、能返回的页面。

## 1. 问题（真机可见）

`lib/ui/mine/mine_view.dart:199` 原来是：

```dart
builder: (_) => const Scaffold(body: TmdbSection()),
```

`TmdbSection`（`lib/ui/settings/tmdb_section.dart:347` 的 `build`）只是一个可点的 tile：

- 左侧 info 图标 + 标题「TMDB 影视资料」；
- 副标题是掩码后的 Token（`eyJh••••`）或「未配置（不影响站源资源与播放）」；
- 右侧 chevron。

所以整页只有一张卡片贴在状态栏下面，**没有标题栏、没有返回按钮、没有任何说明**。
真机（1856×2160 / 420dpi）上看起来就是「点进来一个空白页」，用户不知道要先点那张卡才开始配置。

## 2. 修法

新增 `lib/ui/settings/tmdb_source_view.dart`：

| 组成 | 内容 |
| --- | --- |
| `AppBar` | 标题「影视资料来源」，自带返回箭头 |
| `TmdbSection()` | 原样复用；点开仍是原来的 `TMDB 资料` 对话框（三档 + Key/Token + 两个域名 + 诊断开关 + 测试连接 + 取消/清除/保存），本轮没改它 |
| `_NoteCard('连接方式')` | 直连官方 `api.themoviedb.org / image.tmdb.org`；内置反代是第三方公共服务 `t.coolmarket.eu.org`，**可用性不由本项目控制**；自定义填自己的反代根域（可带子路径），API 与图片基址一起跟着改 |
| `_NoteCard('诊断')` | 「测试连接」会同时打一次 API 与图片，结果显示在对话框里；网络诊断日志默认关闭，只写状态码/耗时/URL，不含凭据 |

`lib/ui/mine/mine_view.dart` 的入口改成 `builder: (_) => const TmdbSourceView()`，
import 从 `tmdb_section.dart` 换成 `tmdb_source_view.dart`。

页面 `padding: EdgeInsets.fromLTRB(16, 12, 16, 24 + context.bottomInset)`，
底部按 P11 的浮条让位约定留白（与首页/我的页同一套 `context.bottomInset`）。

## 3. 测试

`test/p6_tmdb_source_view_test.dart` **3 passed**：

1. 页面有标题栏与返回键，不再是一张孤零零的卡片（`影视资料来源` + `BackButton` + `TMDB 影视资料`）；
2. 三档连接方式与诊断说明齐全（`连接方式` / 直连官方 / 内置反代 / 自定义 / `诊断`）；
3. 未配置凭据时如实显示「不影响站源资源与播放」。

踩坑：`MaterialApp(home: TmdbSourceView())` 时没有上一页，`BackButton` 根本不存在 ——
测试要 `initialRoute: '/tmdb'` + `routes` 把页面 push 上去；另外 `Override` 不是
`flutter_riverpod` 导出的类型，`overrides: <Override>[...]` 会编译失败，写成普通列表即可。

## 4. 真机（APK 2280）

| 项 | 值 |
| --- | --- |
| 体积 | `40,085,432 B` |
| SHA256 | `8C493AEF4CA6F1508B767FA48BF5B37B5478B77DEA8E5CCA62E651E29310D790` |

| 步 | 结果 |
| --- | --- |
| 打开页面 | AppBar「影视资料来源」+ TMDB 卡 + 连接方式 + 诊断三块完整 |
| 打开对话框 | 当前档位是「内置反代」（历史设置），Token 已填，API 域名 `https://t.coolmarket.eu.org/3` |
| 测试连接（内置反代） | `认证方式：bearer · Token eyJh•••` + `/configuration → HTTP 200 · 2729ms` |
| 切「直连官方」再测 | `/configuration → HTTP 200 · 1285ms` —— **没有 VPN，直连官方也通** |
| 保存 | 落盘后回到页面，档位随保存写入 |

## 5. 结论

| 项 | 结论 |
| --- | --- |
| 页面结构（标题栏 / 返回 / 说明） | **PASS** |
| 三档连接方式可选、对话框结果即时显示 | **PASS** |
| 无 VPN 直连官方可达 | **PASS**（`/configuration` 200，1285 ms） |
| 图片域名 / 自定义根域在真机上改一遍 | **PARTIAL**（本轮未改，沿用 11-30 旧证据） |
| 密钥不出本机 | **PASS**（仍走 `TmdbSettings` 本地存储，页面只显示掩码） |

## 6. 证据

- `docs/evidence/upstream_p6/p6_8_tmdb_source_page_2280.png`
- `docs/evidence/upstream_p6/p6_9_tmdb_dialog_modes_2280.png`
- `docs/evidence/upstream_p6/p6_10_probe_builtin_relay_http200_2280.png`
- `docs/evidence/upstream_p6/p6_11_probe_direct_http200_2280.png`
- `docs/evidence/upstream_p6/p6_12_page_after_saving_direct_2280.png`
