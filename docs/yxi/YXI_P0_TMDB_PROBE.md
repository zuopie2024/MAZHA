# TMDB 应用内诊断探针（YXI-P0 补充验收第二阶段）

基线提交：`d614787`。目标：让 **MAZHA 自己**的 TMDB 请求在设备上留下可核对证据，
不再依赖外部 `curl` / `nc` 推断。

## 1. 覆盖范围

| 链路 | 记录点 | 触发条件 |
|---|---|---|
| TMDB API `/3/**` | `TmdbClient` 的 Dio 拦截器（`onRequest`/`onResponse`/`onError`） | 探针开启 |
| 图片 CDN | `TmdbPicture`（详情页 Hero/海报/剧照）+ `TmdbPicture.network`（发现页海报/人物/平台 Logo） | 探针开启，且同一 URL 只探测一次 |

图片侧不复用组件自身的加载结果：组件走 `cached_network_image`（命中缓存时**没有任何网络请求**），
拿不到状态码。因此探针额外发一次 **HEAD**，用 `dart:io` 的 `HttpClient` 取真实响应。

## 2. 每条记录包含

`at` / `channel`(api|image) / `layer`(ok|dns|tcp|tls|http|parse|unknown) /
`status`（连接层失败为 null）/ `elapsedMs` / `url`（已脱敏）/ `finalUrl`（已脱敏）/
`errorType` / `errorText`（截断 240 字）/ `label`。

分层规则（`TmdbNetProbe.layerFor`）：

- `dns`：`Failed host lookup` / `No address associated` / `Name resolution`
- `tcp`：`Connection timed out|refused|reset|closed` / `Network is unreachable`
- `tls`：`HandshakeException` / `CERTIFICATE_VERIFY_FAILED` / 含 `tls|ssl`
- `http`：拿到状态码且 `>= 400`
- `parse`：`FormatException` 等解析错误
- 其余归 `unknown`

脱敏（`TmdbNetProbe.sanitize`）：只保留 `scheme://host[:port]/path`；查询串里
`api_key` `apikey` `token` `access_token` `refresh_token` `request_token`
`session_id` `auth` `authorization` `signature` `sig` `password` 的值一律替换成 `***`。
`https://api.themoviedb.org/3/movie/550?api_key=xxx&language=zh-CN`
→ `https://api.themoviedb.org/3/movie/550?api_key=***&language=zh-CN`。

## 3. 不改什么（硬约束逐条对照）

| 约束 | 实现 |
|---|---|
| 不改请求行为 | 拦截器只读 `options.extra['tmdbProbeStart']`（仅时间戳），不加头、不改 body、不改 URL |
| 不改超时/重试 | `connectTimeout 6s` / `receiveTimeout 8s` / `.timeout(8s)` 原样；无重试逻辑新增 |
| 不改缓存 | `cached_network_image` 仍按 URL 命中；探针不写、不清缓存 |
| 不改 fallback | `TmdbPicture` 的「用途档 → original → 站源海报」链路原样；探针失败不改变界面 |
| 不强制图片走代理 | 探针直连 URL 本身（HEAD），不重写域名、不加代理参数 |
| 不做 VPN 自动切换 | 无 VPN/网络切换代码 |

关闭时：`TmdbNetProbe.enabled == false` → 记录函数首行即返回，
`shouldProbeImage` 直接 `false`，**零记录、零额外请求**。

## 4. 开关

- 设置页：我的 → 影视资料来源（TMDB）→「网络诊断日志」开关，持久化键 `tmdb_net_probe_v1`。
- 取证构建：`--dart-define=TMDB_PROBE_DEFAULT=true` 让偏好未写入时默认开启，
  便于在不动设置页的情况下从设备抓日志（正常构建默认仍是关闭）。
- 落盘：`Android/data/com.m3catvod/files/tmdb_net_probe.jsonl`，一行一条 JSON。
- 内存另有最近 600 条环形缓冲（`TmdbNetProbe.entries`），供测试与调试读取。

## 5. 单元测试

`test/tmdb_net_probe_test.dart` —— 14 条，全过：

- 脱敏 4 条（api_key 抹除、多个敏感键、无查询串、带端口）
- 分层 5 条（DNS / TCP / TLS / 状态码 / 未知）
- 记录行为 5 条（关闭零记录、开启记状态与耗时且脱敏、缓冲上限丢最旧、图片 URL 只探测一次、错误文本截断）

## 6. 设备取证（SM-W9025 / Android 15 / 420dpi）

构建 **2124**（`--dart-define=TMDB_PROBE_DEFAULT=true`），
`37,635,430 B` / SHA256 `E4F6FA7626D2C70B57E5CD39AE742F71831EC71002BEF56C1F2A9D966097FEFB`。

**VPN 开启轮**（`tun0` 在默认路由表，TMDB 两域解析为 `198.18.1.235/236`）：

- API：16 条记录，全部 `layer=ok`、`status=200`，`elapsedMs` 分布 **205–1030 ms**
  （例：`/3/trending/movie/week` 821 ms、`/3/movie/1003596?append_to_response=…` 211 ms）。
- 图片：23 条记录，全部 `layer=ok`、`status=200`，`elapsedMs` **778–833 ms**
  （例：`https://image.tmdb.org/t/p/w185/ajNaPmXVVMJFg9GWmu6MJzTaXdV.jpg` 778 ms）。
- 结论：VPN 开启时，**应用自身**请求 TMDB API 与图片 CDN 均成功，不是外部探针的推测。

**VPN 关闭轮**：见下节"待补"，需在设备上关闭 VPN 后再采一轮（本轮通过 HEAD 与 API 各自的
失败/成功分层验证），不得用上一轮的 `curl` 数值冒充。

## 7. 已知限制（如实记录）

1. 图片状态码来自**额外 HEAD**，与组件实际那次 GET 不是同一个 TCP 连接；
   两者同域同路径，状态应一致，但耗时不可互相替换。
2. 组件命中磁盘缓存时不会发 GET，探针 HEAD 仍会发一次——这是**观测代价**，仅在开启时发生。
3. `logcat` 在 Release 看不到 `debugPrint`；取证一律以 `tmdb_net_probe.jsonl` 为准。
4. 设置页里该开关所在的 TMDB 对话框在本机 Release 上渲染异常（正文空白，见
   `C:\pt\p0\t6.png`，该截图取自 **未含本次改动** 的 2121，属既有缺陷），
   因此本轮取证改用 `--dart-define` 默认开启。
