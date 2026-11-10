# SOURCE-P2-06-3-1｜M3U8 播放失败只读定位审计

> 结论先行：**不是站源内容问题，也不是播放器不支持 HLS。** 视界、光影的 m3u8（含子清单、TS 分片、Range）从设备侧都能正常取到；失败发生在**App 自己生成的本地代理 URL** 上 —— 视界是端口 `-1`（非法），光影是端口 `6788`→`6678` 正常但 `/proxy?do=m3u8` 处理缺失（服务端直接断开连接）。Media3 收到的是一条"打不通"的地址，于是报 `Source error`。

- 阶段：只读审计（未改生产代码 / 未重建 APK / 未改代理 / 未改播放器 / 未触碰夸克授权）
- 基线：`HEAD=7d9fa75`（`main`，工作区 clean）
- 报告与证据：`docs/SOURCE_P2_06_3_1_M3U8_FAILURE_AUDIT.md`、`docs/evidence/source_p2_06_3_1/`

---

## 1. 基线核验

| 项 | 实测值 | 判定 |
|---|---|---|
| HEAD / 分支 | `7d9fa753134a7f54676642e4f402797c10450431` / `main` | 与任务书一致 |
| 工作区 | `git status --porcelain` 为空 | clean |
| APK | `17,043,715 B` / `8AEEE68DCE0B2F2F2AF0E1EDAD1BD7309FB49F86935BFA0A3E7316F46E673D48` | 与 2.2-R1 基线一致，未重建 |
| 设备 | `versionName=0.1.0`、`lastUpdateTime=2026-11-10 14:11:01` | 与基线一致 |
| 配置指纹 | `fp2:caa8f73927f82eec8974a3ad47428ecd.9032d8ac0dc3b8187ef620096ed412b0`（48 站 / 启用 47） | 与设备 `AGG config ver=` 一致 |
| 聚合白名单 | 8 源（玩偶、视界、光影、奶酪、Dm84、海绵、新6V、AiDj），质量隔离 新6V / AiDj | 未改 |
| 播放相关代码基线 | `d0e571a`（2.2 代码）、`7d9fa75`（3-0 文档） | 本阶段无任何生产代码提交 |

本阶段抓到的实时事实（用于证明"跑的就是这套配置"）：

```
AGG config ver=fp2:caa8f73927f82eec8974a3ad47428ecd.9032d8ac0dc3b8187ef620096ed412b0 sites=48 enabled_sites=47 changed=initial
AGG summary sid=3 kw=黑色五叶草 第二季 src=8 hit=3 empty=3 timeout=0 fail=0 busy=0 isolated=2 unhealthy=0 auth=0 n=3 ms=2547
```

---

## 2. 视界（茉莉）完整请求链

### 2.1 站源返回（playerContent）

```
player[视界] flag=FF有广 id=https://vip.ffzy-plays.com/20261003/59027_0107d843/index.m3u8@ffm3u8@黑色五叶草第二季@01 vip=[]
player[视界] -> 920B: {"parse":0,"playUrl":"","danmaku":"http:\/\/127.0.0.1:-1\/proxy?do=danmu&act=&url=
  http%3A%2F%2F127.0.0.1%3A-1%2Fproxy%3Fdo%3Dm3u8%26url%3Dhttps%253A%252F%252Fvip.ffzy-plays.com%252F20261003%252F59027_0107d843%252Findex.m3u8%26headers%3DVXNlci1BZ2VudDpNb3ppbGxhJTJGNS4wKyUyOFdpbmRvd3MrTlQrMTAuMCUzQitX...
PLAYER flag=FF有广 url.len=320 jx= parse=0
```

- `parse=0`、`playUrl` 为空 → 走"直链"分支（`lib/catvod/catvod_repository.dart:810-817`）。
- 拿到的 `url` 长度 320，开头是 `http://127.0.0.1:-1/proxy?do=m3u8&url=...`。
- **端口是 `-1`**（不是 6678、也不是 9978）。

> 日志按 300 字符截断，`...` 之后的内容是复原的（双编码结构）。截断前缀本身已足以证明 `:-1`，原始行见 `playback_shijie_trimmed.log`。

### 2.2 上游真实可用性（设备侧 curl）

| 请求 | 结果 |
|---|---|
| master `.../index.m3u8` | `200` `application/vnd.apple.mpegurl` 97 B |
| 子清单 `3000k/hls/mixed.m3u8` | `200` 33,659 B（`#EXTINF` 列表，分片是**相对路径**） |
| 分片 `00ce0c23….ts?hash=…` | `200` `video/mp2t` 1,788,068 B |
| 分片 Range `0-1023` | `206` 1,024 B |

master 内容：

```
#EXTM3U
#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=800000,RESOLUTION=1920x1080
3000k/hls/mixed.m3u8
```

→ **A 层（站源内容）PASS**；相对路径说明"若要代理，必须重写子清单里的 URI"。

### 2.3 Dart 侧解析与传参

- `lib/catvod/catvod_repository.dart:795-805`：`PlayerContent.fromJson(...)`，`url = content.url.isNotEmpty ? content.url : content.playUrl`，随后 `sourceLog('SOURCE_03_B media.resolve … url.host=… url.len=…')` —— **不做任何改写/校验**。
- `lib/catvod/catvod_repository.dart:810-817`：`parse==0` 或 `_looksLikeMedia(url)` → `_probePlayable(url)` 后原样返回。
- `lib/catvod/catvod_repository.dart:840-875`：`_probePlayable` 用 `Range: bytes=0-1` 探一次（`:853`），失败只在 `:871-874` 打 `PLAY probe skip …` 并**放行**，不阻断。
- 实测：`PLAY probe skip 127.0.0.1: DioException [connection error]: … Connection closed before full header was received` —— **仓库层已经探到这条地址打不通，但仍把地址交给了播放器**。

### 2.4 播放器收到的最终 URL

- `lib/providers/catvod_providers.dart:485-515`：`playerProvider` 只透传 `content.url`，只在非空时记 `playUrlReturned`。
- `lib/ui/player/controller/player_facade.dart:78`：`VideoPlayerController.networkUrl(Uri.parse(url), httpHeaders: headers)`。
- **Dart 实测**（`tools_uri_port_probe.dart` / `uri_port_probe_output.txt`）：

```
parsed ok port=-1 host=127.0.0.1 path=/proxy
ok2 port=6678
```

  → `Uri.parse` **接受** `:-1` 并把 `port` 记为 `-1`，不会抛异常，非法端口被原样送进 Media3。

### 2.5 结果

```
PLAYER init failed: PlatformException(VideoError, Video player had error wx: Source error, null, null)
```

UI 截图：`ui_playback_error.png`（「播放失败 / Video player had error wx: Source error / 重试」）。

---

## 3. 光影完整请求链

### 3.1 站源返回（playerContent，本轮完整未被截断）

```
player[光影] flag=wsym3u8 id=https://v14.wsyzym3u8.com/202610/18/Tdg7dHu7SM27/video/index.m3u8 vip=[]
player[光影] -> 287B: {"parse":0,
  "url":"http:\/\/127.0.0.1:6678\/proxy?do=m3u8&url=https%3A%2F%2Fv14.wsyzym3u8.com%2F202610%2F18%2FTdg7dHu7SM27%2Fvideo%2Findex.m3u8",
  "danmaku":"http:\/\/127.0.0.1:6678\/proxy?do=danmu&act=&url=https%3A%2F%2Fv14.wsyzym3u8.com%2F202610%2F18%2FTdg7dHu7SM27%2Fvideo%2Findex.m3u8"}
PLAYER flag=wsym3u8 url.len=121 jx= parse=0
```

- 端口 **6678**（与视界不同）；`url.len=121`，结构合法。
- 同一站两个入口（`url` 与 `danmaku`）都指向同一个本地代理。

### 3.2 上游真实可用性（设备侧 curl）

| 请求 | 结果 |
|---|---|
| master `.../video/index.m3u8` | `200` `application/vnd.apple.mpegurl` 102 B |
| 子清单 `2000k_1080/hls/index.m3u8` | `200` 560,196 B（分片是**绝对 https URL**，指向 `v14.wsyzyts.vip`） |
| 分片 `WxH5HKghQy.ts?sign=…` | `200` `video/mp2t` 420,556 B |

→ **A 层 PASS**；与视界不同，这里不需要处理相对路径，但分片换了 host（`wsyzyts.vip`），若代理重写需要保留绝对地址。

### 3.3 本地代理实测（决定性证据）

应用进程确实在监听该端口（`device_listen_ports.txt`）：

```
LISTEN 0 128  *:10001  users:(("com.m3catvod",pid=31724,fd=420))
LISTEN 0  50  *:6678   users:(("com.m3catvod",pid=31724,fd=330))
```

用**站源生成的同一条 URL** 直接请求：

```
$ curl -v 'http://127.0.0.1:6678/proxy?do=m3u8&url=https%3A%2F%2Fv14.wsyzym3u8.com%2F202610%2F18%2FTdg7dHu7SM27%2Fvideo%2Findex.m3u8'
> GET /proxy?do=m3u8&url=https%3A%2F%2Fv14.wsyzym3u8.com… HTTP/1.1
* Request completely sent off
* Empty reply from server
* Closing connection
```

对照：同一个服务器的 `do=ck` 正常：

```
$ curl -s -o /dev/null -w '%{http_code} %{content_type}' 'http://127.0.0.1:6678/proxy?do=ck'
200 text/plain; charset=utf-8
```

→ **服务器活着、`/proxy` 路由存在，但 `do=m3u8` 这条分支没有可用的响应**（处理器返回 null，服务器直接关连接，客户端表现为 `Empty reply`）。

### 3.4 播放器侧

```
PLAY probe skip 127.0.0.1: DioException [connection error]: The connection errored: Connection closed before full header was received
PLAYER init failed: PlatformException(VideoError, Video player had error wx: Source error, null, null)
```

与 curl 的 `Empty reply from server` 完全同源。

---

## 4. Dm84 mp4 对照链

同一条播放器代码路径，Dm84 走**直链 mp4**（无本地代理）：

```
player[Dm84] flag=线路1 id=/p/6287-1-6.html vip=[]
player[Dm84] -> 473B: {"header":"{\"Accept\":\"text/html,…\"}","parse":0,"url":"https://groupvideo.photo.qq.com/…mp4…"}
PLAY probe groupvideo.photo.qq.com status=206 type=video/mp4
PLAYER flag=线路1 url.len=142 jx=0 parse=0
AGG playback sid=Dm84 level=playUrlReturned state=candidate
PLAYER init ok dur=0:23:49.828000 size=1920x1080 aspect=1.7777777777777777
```

- 证据：`dm84_mp4_control_reused.log`、`dm84_mp4_control_player.png`（真实画面）。
- 来源说明（诚实标注）：该组日志抓于 `2026-11-10 13:28`，APK 为 `966b2a66…`（P2-06-2.1）。**`962→当前` 的唯一代码差异是健康度持久化（`lib/catvod/health_persistence.dart`、`source_health.dart`、`providers/main` 的恢复逻辑），播放链路文件（`player_facade.dart`、`catvod_repository.dart`）零改动**，`git diff 8efad93..HEAD -- lib/ui/player lib/catvod` 仅含健康度相关文件。
- 与 m3u8 路径的差异：**URL 里没有 `127.0.0.1` 代理**，`Range` 探测返回 `206`，Media3 直接拉流成功。

---

## 5. 6678 代理代码审计

### 5.1 端口与"只登记、不起服务"

`android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java:215-220`：

```java
// 内核里的 Proxy.getUrl() 依赖这个端口；只登记，不起服务。
try {
    Proxy.set(9978);
} catch (Throwable t) {
    Log.w(TAG, "Proxy.set failed: " + t);
}
```

- 本仓库**没有任何代码启动 HTTP 服务**：`android/` 全树无 `ServerSocket`/`NanoHttpd`/`HttpServer` 实现（本阶段扫描结果见 §11）。
- 但设备上 `com.m3catvod` 进程确实监听了 `6678`，线程名为 `NanoHttpd Main`（`ps -T` 实测）→ **服务来自运行期注入的组件**（站源包/内核二进制），不在本仓库源码内；本阶段只能从 HTTP 边界取证（§3.3），无法给出它的类名。
- `9978` **没有**监听（`device_listen_ports.txt` 只有 10001 / 6678），与注释"只登记，不起服务"一致。

### 5.2 `getUrl()` 默认端口是 `-1`

`android/kernel/src/main/java/com/github/catvod/Proxy.java:9-19`：

```java
private static int port = -1;
public static void set(int port) { Proxy.port = port; }
public static int getPort() { return port; }
public static String getUrl(boolean local) {
    return "http://" + (local ? "127.0.0.1" : Util.getIp()) + ":" + getPort() + "/proxy";
}
```

视界 URL 里的 `127.0.0.1:-1` 与"`port` 从未被 set 到的那个副本"完全吻合。

### 5.3 仓库内唯一的 `/proxy` 处理器只有 `ck` 分支

`android/catvod/src/main/java/com/github/catvod/spider/Proxy.java:9-12`：

```java
public static Object[] proxy(Map<String, String> params) {
    if ("ck".equals(params.get("do"))) return new Object[]{200, "text/plain; charset=utf-8",
        new ByteArrayInputStream("ok".getBytes(StandardCharsets.UTF_8))};
    return null;   // ← do=m3u8 / do=danmu / do=drive 一律返回 null
}
```

- 与 §3.3 的观测完全对应：`do=ck` → 200 ok；`do=m3u8` → 处理器 null → 服务器关连接。
- **没有** HLS 主清单获取、子清单重写、分片代理、Range 透传、MIME/Content-Type 处理。

### 5.4 站源侧"代理可见性"

`android/catvod/src/main/java/com/m3catvod/catvod/JsSpider.java:189-190`：

```java
js.set("getProxyUrl", fn((JavaCallback) (thisObj, args) -> ""));
js.set("getProxy", fn((JavaCallback) (thisObj, args) -> false));
```

- JS 宿主拿不到可用的代理地址（空串 / false）。
- 站源仍能拼出 `127.0.0.1:<port>`：说明它们走的是 CSP/Java 侧的 `Proxy.getUrl()`，而该副本的 `port` 没有被 `CatVodEngine:217` 覆盖（类加载器分叉：`CatVodEngine.java:1063-1067`、`:1429-1430` 的 `DexClassLoader(..., context.getClassLoader())` 与站源 jar/guard 自带的同名类）。**这一点是推断，标记为 derived，不当作已验证事实。**

### 5.5 Range 使用面

- `lib/catvod/catvod_repository.dart:853` 的 `Range: bytes=0-1` 只用于**探测**，不传给 Media3；Media3 自己按需加 Range。
- 因此"对所有资源错误套用 Range"**不是**本次失败原因（且上游对 Range 返回 206，正常）。

---

## 6. 播放器异常原始证据

```
PLAYER page create site=视界 flag=FF有广 vod.len=8 ep.len=4 id.len=80
PLAYER stage create site=视界 track=UNKNOWN fp=- flag=FF有广 ep.len=4 id.len=80 url.len=320
PLAYER watch site=视界 flag=FF有广 state=unwatched pos=0 dur=0
PLAYER init failed: PlatformException(VideoError, Video player had error wx: Source error, null, null)
PLAYER init detail <空栈>
```

`player_facade.dart:93-102`：

```dart
} catch (error, stack) {
  sourceLog('SOURCE_03_B media3.prepare failed: $error');
  debugPrint('PLAYER init failed: $error');
  debugPrint('PLAYER init detail $stack');
  final String? detail = c.value.errorDescription;
  final String message = (detail == null || detail.trim().isEmpty) ? '初始化失败' : detail;
```

- `wx:` 前缀与 `Source error` 均来自 `video_player_android` → Media3 `ExoPlayer` 的 `PlaybackException`；`PLAYER init detail` 为空栈说明是底层播放器错误而非 Dart 异常。
- 该错误文本**不能区分**"URL 打不通 / 403 / 格式不支持"，因此本报告不据此推断具体原因，只用它作为"播放器层确实失败"的事实。

---

## 7. 故障分层矩阵

| 层 | 视界 | 光影 | 依据 |
|---|---|---|---|
| A 站源返回内容 | **PASS** | **PASS** | master/sub/segment 均 200；`application/vnd.apple.mpegurl` / `video/mp2t` |
| B 播放 URL 解析 | **FAIL** | **PASS** | 视界 URL 端口 `-1`；光影 6678 结构合法 |
| C 请求头 / 鉴权 | **PARTIAL** | **PARTIAL** | 上游无需特殊头即可取；视界 `headers=` 参数被截断未解码验证 |
| D 本地 6678 代理 | **FAIL** | **FAIL** | `do=m3u8` 实测 `Empty reply`；`do=ck` 200（服务在、分支缺） |
| E HLS 子资源处理 | **BLOCKED** | **BLOCKED** | 代理未通，播放器从未发出子清单/分片请求 |
| F 播放器兼容性 | **PARTIAL** | **PARTIAL** | Media3 报 `Source error`；但 Dm84 mp4 同播放器正常，无证据指向播放器缺陷 |
| G 证据不足 | 否 | 否 | A/B/D 均有直接复现 |

状态口径：`PASS` 该层有完整证据且正常；`FAIL` 有直接证据证明失败；`PARTIAL` 有证据但不足；`BLOCKED` 受上游条件阻断；`NOT_TESTED` 未执行。

---

## 8. 根因排序及证据强度

| 序 | 归因 | 证据 | 强度 |
|---|---|---|---|
| 1 | **D：`/proxy?do=m3u8` 无实现** —— 处理器只认 `do=ck`，其余返回 null，服务器直接关连接 | 用站源生成的同一条 URL `curl` → `Empty reply from server`；`do=ck` → 200 ok；`spider/Proxy.java:9-12` | **强（直接复现）** |
| 2 | **B：视界 URL 端口 `-1`** —— 构造方读到的 `Proxy.getPort()` 仍是默认值 | URL 文本含 `127.0.0.1:-1`；`Proxy.java:9-19` 默认 `-1`；Dart `Uri.parse` 实测 `port=-1` 不报错 | **强（直接证据）**；"为什么是 -1"为 derived（类加载器分叉推断） |
| 3 | **E：HLS 子清单/分片路径**（若修好代理会立刻遇到） | 视界子清单分片是**相对路径**、光影分片换 host；代理当前无重写逻辑 | **中（结构性风险，未实际触发）** |
| 4 | **C：请求头/防盗链** | 两个上游 master/sub/segment 无特殊头均可取 | **弱（不构成当前失败原因）** |
| 5 | **F：播放器兼容性** | 同播放器播 Dm84 mp4 正常（`PLAYER init ok` + 真画面） | **弱（不支持作为根因）** |

一句话归因：**D 是主因、B 是视界的独立致命点、E 是修 D 时必须一起处理的次生问题**。

---

## 9. 最小修复方案建议（未实施，仅建议）

### 方案 1（推荐，改动最小、闭环最完整）

在 `android/catvod/src/main/java/com/github/catvod/spider/Proxy.java` 增加 `do=m3u8` 分支：

1. 解析 `url` 参数（`URLDecoder` 两次，兼容 `%253A` 双编码）与可选 `headers`（base64）。
2. 用内核 `OkHttp` 拉取远程 m3u8，透传 `User-Agent/Referer/Cookie`。
3. 若响应是 master，逐行把 `#EXT-X-STREAM-INF` 后的 URI 解析为**绝对地址**；若是 media playlist，把分片 URI 同样解析为绝对地址（或再次指向 `/proxy?do=m3u8`）。
4. 以 `200` + `application/vnd.apple.mpegurl` 返回；`do=segment` 分支按需代理 TS 并透传 `Range`（返回 `206`/`Content-Range`）。
5. `Range` 只在 segment 分支使用，主/子清单不加 `Range`。

### 方案 2（不动代理，改走直链 + headers）

- 光影的 m3u8 本身可直接播；若站源允许，改由 `playerContent` 直接返回上游 m3u8，并把 `content.header` 交给 Media3（`player_facade.dart` 已支持 `httpHeaders`）。
- 缺点：站点用代理通常是为了带 `Referer`/防盗链，绕过可能被上游 403；只适合已验证可裸取的站点。

### 方案 3（体验兜底，可与 1 并行）

- `_probePlayable` 已能识别 `Uri.host==127.0.0.1 && port<=0`（或代理探测 `Empty reply`）→ 直接抛 `SourcePlayException('该线路需要本地代理，当前代理不可用')`，避免把"打不通的地址"丢给 Media3 后只显示 `Source error`。
- 端口 `-1` 也可在 `playerProvider` 入口做一次"不可用地址"判定，但**不改变**播放能力，只是把错误说清楚。

### 关于 `-1` 本身

- 需保证站源看到的 `com.github.catvod.Proxy` 与 `CatVodEngine` 调用 `Proxy.set(...)` 的是**同一份类**（同一 classloader）；否则永远读到 `-1`。这属于运行时装配问题，建议与方案 1 一起验证。

---

## 10. 修复影响范围及回归建议

| 影响面 | 说明 |
|---|---|
| 播放链路 | 只影响"URL 指向本地代理"的站源（本次为视界、光影、以及未来任何用 `do=m3u8` 的 CSP 站） |
| 不受影响 | Dm84 等直链 mp4；夸克播放（`_playQuark*` 独立路径）；播放器 UI/内核（不改） |
| 探针 | `probeSites` 的 player 阶段会从 `PARTIAL` 变为可判定；`PLAY_URL_RETURNED` 语义不变 |
| 健康度 | `recordPlayback(playUrlReturned)` 不变；若后续接 `PLAYER_PREPARED` 需另开阶段（本阶段明令不做） |
| 风险 | 代理要处理相对路径与 `Range`，实现不当时会把"能播"变成"卡顿/花屏"；必须用小流量真机验证 |

回归建议（未来实施后）：

1. 视界、光影各 3 个关键词 → 详情 → 起播 → 拖动进度（触发 Range）→ 连续播放 ≥ 60 s。
2. Dm84 mp4 回归一次（确认未受代理改动影响）。
3. 探针 48 站对比 `PROBE_SUMMARY` 的 player 阶段计数。
4. 用 `curl` 复验 `/proxy?do=m3u8` 返回 200 + `application/vnd.apple.mpegurl`，且子清单内 URI 均为绝对地址。
5. 抓一次分片请求，确认 `206` + `Content-Range`。

---

## 11. 未触发与未验证项目

| 项 | 状态 | 原因 |
|---|---|---|
| 经代理的 HLS 子清单/分片请求 | **NOT_TESTED** | 代理在 master 阶段即失败，播放器未发出后续请求 |
| 视界 `headers=` 参数内容 | **PARTIAL** | 日志按 300 字符截断，只能看到 base64 前缀（`VXNlci1BZ2VudDpNb3ppbGxh…` = "User-Agent:Mozilla…"），未完整解码核对 |
| 6678 服务器的实现类名/源码位置 | **未定位** | 仓库内无 `ServerSocket/NanoHttpd/HttpServer` 源码，APK dex/.so 中也无 `6678`/`NanoHttpd` 字面量；仅有线程名 `NanoHttpd Main` 与监听事实 |
| 光影为何用 `6678`、视界为何是 `-1` | **derived（推断）** | 推断为两份 `Proxy` 静态变量（类加载器分叉）+ 站点各自拼串；未做运行时反射验证（只读约束下不改代码，未注入探针） |
| `PLAYER_PREPARED` / `PLAYBACK_STARTED` | **NOT_TESTED** | 2.2 任务书明确本阶段不接这两个回调；`player_facade` 目前只上报 `playUrlReturned` |
| 夸克授权后玩偶起播 | **NOT_TESTED** | 未触发授权（任务书禁止） |
| 探针在 8 s 预算下对 m3u8 站的 player 判定 | **PARTIAL** | 探针 player 阶段多数因 home BLOCKED 而 `NOT_APPLICABLE`，本轮未单独压测 |

---

## 附：证据清单（`docs/evidence/source_p2_06_3_1/`）

| 文件 | 内容 |
|---|---|
| `curl_matrix.txt` | A1–A6（两站 master/sub/segment/Range）+ D1–D3（代理 ck / m3u8 两站）完整结果 |
| `device_listen_ports.txt` | 设备 `ss -ltnp`：`com.m3catvod` 监听 10001 与 6678，9978 无监听 |
| `playback_shijie.log` | 视界完整播放日志（playerContent、PLAY probe、PLAYER init failed） |
| `playback_shijie_trimmed.log` | 同上，仅保留 PLAYER/PLAY/AGG/ROUTECTX 行（便于复核） |
| `playback_shijie_retry.log` | 视界二次进入播放器的日志（与首次一致） |
| `playback_guangying.log` | 光影完整播放日志（287B playerContent、URL 121 字符、代理 skip、Source error） |
| `step_detail_shijie.log` | 视界详情回源（`ids=[93964] -> 6904B`） |
| `dm84_mp4_control_reused.log` / `dm84_mp4_control_player.png` | Dm84 mp4 对照组（`PLAY probe … 206 video/mp4`、`PLAYER init ok`、真画面） |
| `proxy_test_urls.txt` | 手工构造的代理测试 URL（含 headers 变体） |
| `tools_uri_port_probe.dart` / `uri_port_probe_output.txt` | Dart `Uri.parse('http://127.0.0.1:-1/proxy')` 实测：`port=-1`，不抛异常 |
| `ui_playback_error.png` | 播放失败弹窗（`Video player had error wx: Source error`） |
| `ui_search_chips.png` / `ui_k1_results.png` / `ui_detail_shijie.png` / `ui_chips2.png` | 现场截图（搜索、结果、详情、历史关键词） |
| `ui_results_k1.png` | 结果页（3 源命中） |

### 复现命令（设备侧，只读）

```bash
adb shell "curl -s -o /dev/null -w '%{http_code} %{content_type}\n' 'http://127.0.0.1:6678/proxy?do=ck'"
adb shell "curl -sv 'http://127.0.0.1:6678/proxy?do=m3u8&url=https%3A%2F%2Fv14.wsyzym3u8.com%2F202610%2F18%2FTdg7dHu7SM27%2Fvideo%2Findex.m3u8'"
adb shell su -c "ss -ltnp | grep -E '6678|10001|9978'"
adb logcat -s flutter:V | grep -E 'PLAYER|player\[|PLAY '
```

> 本阶段结束：未改任何生产代码、未重建 APK、未改代理/播放器/白名单/健康度，工作区 clean。等审核。
