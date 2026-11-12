# TMDB 真实数据加载故障定位与修复（P3-3-FIX）

## 1. 结论（根因两条，均已实测）

### 根因 A：凭据被存成了「标签 + token」的脏串

旧版设置只有一个输入框（`tmdb_api_key_v1`）。设备上实际存下的值是：

```
API读访问令牌eyJhbGciOiJIUzI1NiJ9.eyJhdWQiOiI2OWY2…
```

（即把说明文字「API 读访问令牌」连同 v4 Token 一起粘进去了。）

旧逻辑只判断 `startsWith('eyJ')`：该值以「API」开头 → 判为 v3 key → 发成
`?api_key=API读访问令牌eyJ…` → 服务端 401 → 客户端 catch 成空列表 → 界面显示「暂无数据」。
**这才是「填了 Key 仍然没有数据」的直接原因。**

### 根因 B：设备根本连不上 api.themoviedb.org

- 设备 `ping api.themoviedb.org` → 解析到 `111.243.214.169`，**2 发 0 收，100% 丢包**；
- 应用内请求 → `The request connection took longer than 0:00:06.000000 and it was aborted`（connect timeout）；
- 同一时刻从主机请求 `https://api.themoviedb.org/3/configuration` → **HTTP 401**（服务可达、无凭据），说明 TMDB 服务本身正常。

因此即便把凭据修对，设备侧仍只会得到 NETWORK 超时；而旧代码把所有异常吞成空列表，用户看到的永远是「暂无数据」。

## 2. 逐层验证（设备实请求，分类结果）

| 接口 | 结果 | 说明 |
|---|---|---|
| `GET /3/configuration` | **NETWORK** | connect timeout 6 s，无 HTTP 状态码 |
| `GET /3/trending/movie/day` | **NETWORK** | 同上 |
| `GET /3/trending/tv/day` | **NETWORK** | 同上 |
| `GET /3/movie/550` | **NETWORK** | 同上 |
| 主机侧 `/3/configuration`（无凭据） | **HTTP 401** | 证明主机网络与服务端正常 |

> AUTH 分支的判定逻辑由单元测试覆盖（401 → AUTH）；本轮设备侧在到达 HTTP 之前就超时，属 NETWORK。

## 3. 改动

| 文件 | 改动 |
|---|---|
| `lib/metadata/tmdb_settings.dart` | 双键存储（`tmdb_api_key_v3` / `tmdb_read_token_v4`）；旧键 `tmdb_api_key_v1` 迁移；`sanitize()` 去标签文字、`Bearer `、引号、空白，并用正则抽出 `eyJ…` JWT 或 32 位十六进制 key；token 误填进 Key 字段时自动归位；新增 `baseUrl` 持久化与 `normalizeBaseUrl()` |
| `lib/metadata/tmdb_client.dart` | token → `Authorization: Bearer`，key → `api_key`，**互斥不叠加**；`validateStatus` 自判；新增 `probe()`（四接口逐条 status/耗时/分类）；`trendingFeed()` 返回失败分类；`baseUrl` 可配置 |
| `lib/metadata/tmdb_diag.dart`（新增） | `TmdbFailureKind{ok,notConfigured,auth,network,http,parse,match,ui,unknown}`、`TmdbProbeStep/Report`、`TmdbFeed`、`tmdbRedact()` |
| `lib/providers/tmdb_providers.dart` | `tmdbCredentialsProvider`、`tmdbFeedProvider`、`tmdbProbeProvider`，client 注入 baseUrl |
| `lib/ui/settings/tmdb_section.dart` | 两个凭据输入框 + 「API 域名（可选）」+「测试连接」（逐条显示 `路径 → HTTP 状态 / 耗时 / 脱敏错误`）；掩码只显示前 4 位 |
| `lib/ui/discover/discover_view.dart` | 空态按失败类显示：未配置 / AUTH 401 / NETWORK / HTTP / PARSE / MATCH，不再统一「暂无数据」 |

## 4. 测试

- 新增 `test/tmdb_settings_test.dart`：9 例全通过（标签清洗、Bearer/引号、32 位 key 抽取、空值、base URL 规范化、掩码不泄露、脱敏）。
- `flutter analyze` 相关文件：0 error。
- APK：**`17,216,211 B`** / `0733E39D6F2AA0933E13D85B21795696263DFE01CEE224D3D5E598D39BE1BB09`，装机 `lastUpdateTime=2026-11-12 10:40`。

## 5. 验收结果

| 项目 | 结果 | 依据 |
|---|---|---|
| 脏凭据自动修复（标签剥离、字段归位） | **PASS** | 设备上对话框已显示 Key 框空、Token 框为 `eyJhbGci…`，卡片显示 `Token eyJhb…` |
| 凭据分离与认证方式互斥 | **PASS** | 单测 + 代码路径 |
| 失败不再一律显示「暂无数据」 | **PASS** | 发现页显示 `TMDB 网络不可达 NETWORK: The request connection took longer than 0:00:06…` |
| 四接口逐条状态记录 | **PASS（设备侧）** | 均为 NETWORK 超时；主机侧 401 |
| 发现页真实加载电影/剧集/人物/平台 | **FAIL（环境）** | 设备无法访问 api.themoviedb.org，需可访问网络或镜像 |
| 点击作品进 UnifiedDetailView | **NOT_TESTED** | 依赖真实条目 |
| 不影响站源搜索/详情/播放 | **PASS** | 本轮未改这些链路，搜索测试 31/31 |

## 6. 你需要做的（一次性，不用重复填凭据）

凭据已经修好并保存。现在只差网络：在「我的 → 外观 → TMDB 影视资料」的 **API 域名** 里填一个设备能访问的 TMDB 兼容地址（例如自建反代 `https://你的域名/3`，或公司/机场代理的前缀），保存后点「测试连接」，四条应显示 `HTTP 200`，发现页即出真实数据。

若设备本身能上外网（代理/VPN），留空即用官方地址 `https://api.themoviedb.org/3`。