# SOURCE-P3-3-FIX-2：内置 TMDB 凭据与真实接口验收

本轮目标：把已申请的 TMDB **v4 Read Access Token** 作为应用内置默认凭据，普通用户无需填写即可看到发现页真实数据；用户自定义凭据优先；不新造客户端、不改站源聚合/资源中心/播放器。

## 1. 改动

| 文件 | 改动 |
| --- | --- |
| `lib/metadata/tmdb_default_credentials.dart`（新增） | `kDefaultTmdbReadToken` 常量；注释写明「编译进 APK，可被提取，不是秘密存储，不得写入日志/界面」 |
| `lib/metadata/tmdb_settings.dart` | `TmdbCredentials.usingDefault`；`load()` 在无用户凭据时回落到内置 Token；`masked` 在内置态返回「内置凭据（可在下方填自己的 Key/Token 覆盖）」；新增 `kOfficialBaseUrl`、`kDefaultBaseUrl`（支持 `--dart-define=TMDB_BASE_URL` 覆盖，用于镜像/内网验收） |
| `lib/ui/about/about_view.dart` | 增加 TMDB 署名与免责声明：「影视资料来自 TMDB。本产品使用 TMDB 提供的资料，但未经 TMDB 认可或认证。」 |

认证路径保持既有实现：v4 Token → `Authorization: Bearer`；v3 Key → `api_key` 查询参数；两者互斥，用户填写时不再使用内置值。

**安全说明**：内置 Token 随 APK 分发，任何拿到安装包的人都可以提取。它只适用于「只读公开资料」的低风险场景，**不构成秘密存储**；如需保护配额，应改为自建服务端代理（本轮未做）。

## 2. 接口实测（主机直连，Bearer 认证）

以内置 Token 请求 TMDB 官方端点（未打印 Token 明文）：

| 端点 | 状态 | 耗时 | 响应体 |
| --- | --- | --- | --- |
| `/3/configuration` | 200 | 1.033 s | 1,084 B |
| `/3/trending/movie/day` | 200 | 1.198 s | 12,888 B |
| `/3/trending/tv/day` | 200 | 0.812 s | 12,512 B |
| `/3/movie/27205` | 200 | 0.755 s | 1,707 B |
| `/3/tv/1399` | 200 | 0.737 s | 7,166 B |

结论：内置 Token 有效，五个端点全部 200。

## 3. 真机验收（Samsung SM-W9025，Android 15）

设备本身**无法直连** `api.themoviedb.org`：

- `ping api.themoviedb.org` → 解析到 `111.243.214.169`，2 发 0 收（100% 丢包）；
- 应用内报错：`The request connection took longer than 0:00:06.000000 and it was aborted`。

为验证「Token + 渲染链路」，用本机临时转发代理（`_tmdb_proxy2.py`，`/3/*` → `https://api.themoviedb.org/3/*`）配合 `adb reverse tcp:8099 tcp:8099`，并构建带 `--dart-define=TMDB_BASE_URL=http://127.0.0.1:8099/3` 的验收包。

| 验收项 | 结果 | 说明 |
| --- | --- | --- |
| 凭据拆分与自愈 | PASS | 旧版脏串 `API读访问令牌eyJ…` 被拆成「Key 空 + Token `eyJ…`」 |
| 内置凭据生效 | PASS | 未填写任何凭据时 `masked` 显示「内置凭据…」，请求带 `Authorization: Bearer` |
| 主机五端点 | PASS | 见上表，全部 200 |
| 设备直连 TMDB | FAIL（环境） | 运营商/DNS 侧不可达，非应用缺陷 |
| 设备经代理取数 | PARTIAL | 代理链路成立（`/3/trending/movie/day` 401→200），但设备上仍存着早期测试写入的**失效旧 Token**，用户凭据优先级导致返回 `AUTH 401: Invalid API key`；清除该旧凭据后即回落到内置 Token |
| 发现页真实渲染 | NOT_TESTED | 受上一条阻断 |
| 关于页 TMDB 署名 | PASS | 见 `docs/evidence/source_p3_3_fix/tmdb_attribution.png` |

## 4. 测试与构建

- `flutter test test/tmdb_settings_test.dart` → **9 passed**（脏串抽取、Bearer 前缀、32 位 Key、空值、baseUrl 归一、掩码不泄露、`tmdbRedact`）。
- `flutter analyze lib/metadata lib/ui/about` → 0 error（仅 1 条既有 `unnecessary_const` info）。
- 正式 APK：`app-arm64-v8a-release.apk`，**17,216,295 B**，SHA256 `E4A13E1B1CB0C5C2A73AB4FE355F7A224C61A52EC4EBB50922157B338FAE63FA`，装机 `2026-11-12 11:11:19`。
- 验收包（带 baseUrl 覆盖）：`17,216,171 B`，SHA256 `4EBC87D0DF3BD2F8EB87FA4AD3E7D1D74D09F686C680E4EE433402E4F7D58164`。

## 5. 合规自查

- TMDB 条款要求署名，并明确「本产品使用 TMDB 提供的资料，但未经 TMDB 认可或认证」——已加入关于页。
- TMDB Developer API 面向**非商业**用途；若 MAZHA 以营收为主要目的（付费、广告、订阅），需先向 TMDB 申请商业许可。免责声明不能替代授权。本轮不做商业判断，仅记录结论。

## 6. 已知限制与下一步

1. 设备上残留的失效旧 Token 需要用户点一次「清除」（或在下一版做「401 自动回落内置凭据」）。
2. 大陆网络环境无法直连 TMDB；要稳定可用，需要可访问的镜像/代理，并在「API 域名」里填写，或后续做服务端中转。
3. 下一步（第二项任务）：`/3/configuration` 图片配置系统 + `TmdbImageService` 统一图片 URL 生成，尚未开工。
