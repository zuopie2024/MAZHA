# YINGXIA-CLOUD-REFERENCE：映匣多网盘架构借鉴与适配审计

- 参考项目：<https://github.com/jo32/tvbox-silicon>（Yingxia 映匣，SwiftUI + AVKit，GPL-3.0-only）
- 审计对象：M3CatVod（Flutter + Media3/video_player + 原生 QuarkTvAuth）
- 审计时基线：`16aa6a5`（P2 诊断代码 `55b8553` / 文档 `f20f7bf`）
- 性质：**只读研究**。本文件不授权任何生产代码修改。

> 证据来源只有两类：① 参考仓库 main 分支的公开源码与文档（下文均给文件路径与常量）；② M3CatVod 现有实现（给文件:行）。凡未实测的推断，一律标注「未证实」。

---

## 1. 映匣公开架构事实

### 1.1 定位与栈

- README：SwiftUI 前端 + AVKit/AVPlayer 播放；tvOS 17 / iOS 18 / macOS 15；插件运行 JSON、JavaScript、JAR（macOS 另有 Python）。
- Cloud Files 明确覆盖四类来源：**Quark、UC、AList、OpenList**（README「Cloud Files」条目）。
- 许可：**GPL-3.0-only**（README License 段）。

### 1.2 账号模型（`Sources/TVCore/CloudDriveAccounts.swift`）

结构体 `CloudDriveAccounts: Codable` 的字段直接暴露了它支持的网盘与各自的凭据形态：

| 字段 | 含义 |
| --- | --- |
| `quarkCookie` + `quarkServiceTicket` | 夸克网页 Cookie，外加**移动端 service ticket**（注释：与 web cookie 不同，旧存档没有它） |
| `ucCookie` + `ucToken` | UC 双凭据 |
| `token` | 阿里云盘 refresh token（32 字符，插件按 `token` 读） |
| `baiduCookie` | 百度 `BDUSS/PTOKEN/STOKEN` |
| `pan115Cookie` | 115 `UID/CID/SEID/KID` |

关键设计：

- `static func adopt(_ offered:) -> Bool` / `mutating func take(_ offered:)`：把**插件自己扫码拿到的凭据收养为应用级凭据**（注释：「Keeps a sign-in a plugin made through its own QR code as the app's」）。
- `public enum CloudDriveLoginRequired: String` 只有 `quark / uc / baidu / aliyun` 四值，并带登录引导文案；其中注释写明：**夸克与 UC 由 App 自己出登录界面，百度与阿里在插件内登录**（`PluginSignIn`）。

→ 结论：映匣不是「统一 OAuth」，而是**按网盘分别建模 + 统一存储 + 插件反向收养**。

### 1.3 直链获取与「CDN 直连 vs 代理回退」（核心）

`Runtime/JavaHost/src/main/java/tvbox/runtime/CloudDriveBridge.java` 的 `directMedia(String address)`：

1. 站源插件给的播放地址通常是**插件自己的本地 HTTP 代理**（`/media`、`/drive/...`）。
2. 先做 **2 字节 Range 探针**：`Range: bytes=<first>-<first+1>`（`first=0`，第二次探测取 `total/2`）。
3. 要求 `status == 206` 且响应头 `Content-Range: bytes a-b/total` 能解析出总长；否则打印 `CLOUD_DIRECT_MEDIA not a ranged file` 并返回 `null`（**不直连，走代理**）。
4. 同时开启 `HttpDiagnostics.captureMedia(true)`：**抓插件代理向真实 CDN 发出的那个上游请求**（URL + headers + length）。
5. 若 `media.length == total` → 返回 `{url, headers, length}` 给播放器，**绕过插件代理直连 CDN**；否则 `CLOUD_DIRECT_MEDIA unavailable` 回退代理。
6. 源码注释还记录了两个真实坑：FTY 的夸克代理在 range 起点跳 8 字节、`sx.jar` 把请求头（Cookie/Range/UA）当响应回显 —— 因此 relay 侧对 `range/cookie/connection/transfer-encoding` 做了清洗。

### 1.4 播放调度（`Sources/TVCore/CloudStreams.swift`）

README 之外的硬常量（源码原文）：

```swift
static let chunkSize = 2 << 20      // 2 MB
static let parallel = 6             // 最多 6 路
static let cacheChunks = 24         // 有界预读窗口 = 48 MB
configuration.httpMaximumConnectionsPerHost = parallel + 2
```

注释里的动机（最值得注意的三句）：

- 「they are served from aligned chunks fetched over a few parallel connections (**drives throttle each connection**), read a bounded window ahead.」
- 「The plugin's own proxy starts download threads for every range AVPlayer opens; **on a 4K file those exhausted the embedded JVM's threads and playback stalled at 0 bytes/s**.」
- 「a seek never cancels a chunk someone still needs」；并发被拒后「tries one more」的自适应；两次重叠读「newer starting a few chunks behind the older (issue #433)」。

另有 `register(_:parallel:refresh:)`：**`refresh` 闭包用于 CDN 链接过期后重新解析同一文件**。

→ 映匣的解法是：**不信任插件代理的吞吐与线程模型，自己用「分块 + 少并发 + 有界预读 + 过期重解析」接管字节流**。

---

## 2. M3CatVod 当前架构事实（逐项核对）

| 能力 | 当前位置 | 当前实现 |
| --- | --- | --- |
| 播放地址解析 | `lib/catvod/catvod_repository.dart` `_playQuark` / `_playQuarkOwn` | 站点 `quark://<pwdId>/<fid>` → 原生 `saveSharePlayByFid` → `playUrl(fid)` 取直链 |
| 直链来源 | `QuarkTvAuth.kt` `playUrl()` / `pcPlayUrl()` | 直接请求夸克 `file/play`、`file/download`，返回 **CDN 直链**（实测 host `dl-c-zb-u.drive.quark.cn`） |
| 播放器 | `lib/ui/player/controller/player_facade.dart:78` | `VideoPlayerController.networkUrl(url, httpHeaders: headers)`，**使用插件默认 DataSource** |
| Header | `PlayerContent.header` → `player_view.dart:251` → facade | 实测 `hdr=2`（UA + Referer） |
| 身份 | `lib/catvod/pan_identity.dart` | `quark:file:<fid>` 规范身份；`quark://`、`quarkown://` 归一 |
| 历史 | `lib/providers/history_providers.dart` | 规范键 + 来源保留 + `pos<=0` 不覆盖 |
| 网盘账号 | `android/.../QuarkTvAuth.kt`（13 个方法） + `lib/catvod/quark_pan.dart` | **只有夸克**；无账号抽象层 |
| 插件桥接 | `android/catvod/.../JsSpider.java`、`CatVodEngine.java` | 插件**拿不到**网盘凭据，也不参与网盘登录 |

**关键结论：M3CatVod 的夸克自有盘播放本来就是 CDN 直连**（没有插件代理层），因此映匣 1.3 那套「探针 + 抓包 + 去代理」在夸克自有盘路径上**没有可去掉的中间层**；它解决的是我们 P2 遇到的另一件事 —— **单连接吞吐**（1.4）。

---

## 3. 多网盘能力对照表

| 能力 | 夸克（映匣） | 夸克（本项目实测） | UC | 百度 | 阿里 | AList/OpenList |
| --- | --- | --- | --- | --- | --- | --- |
| 授权方式 | App 出二维码 | App 出二维码（`startAuth`/`poll`/`exchange`） | App 出二维码 | 插件内登录 | 插件内登录 + refresh token | 服务地址 + 账号密码/token |
| 凭据形态 | cookie + service ticket | cookie + `__puus` + TV token（Keystore） | cookie + token | 三项 cookie | 32 位 token | URL + 账号 |
| 列目录 | 插件/内置 | 原生 `listDir(fid)` | — | — | — | WebDAV/API |
| 分享解析 | 插件 | 原生 `probeShare` + `saveSharePlayByFid` | 未支持 | 未支持 | 未支持 | 不适用 |
| 转存 | 有 | 有（受账号容量限制） | 未支持 | 未支持 | 未支持 | 不适用 |
| 直链 | 插件代理→探针改直连 | **原生直接给 CDN 直链** | — | — | — | 服务端直出 |
| Range | 探针验证 206 | `未证实`（见 §7） | — | — | — | 取决于服务 |

（"—"＝本项目当前无实现；不是「不支持」的判断。）

---

## 4. 账号授权与凭据管理对照

- 映匣：**一个结构体管所有网盘**，字段按网盘平铺，插件可反向 `adopt`；登录入口按「谁出界面」分流（Quark/UC 归 App，Baidu/Aliyun 归插件）。
- 本项目：`QuarkTvAuth.kt` 单网盘、13 个方法、凭据进 Android Keystore；`quark_pan.dart` 是历史网页实现，与新原生实现并存（双实现）。
- 差异：**没有账号抽象，也没有「插件收养」通道**；多网盘时要复制粘贴 N 份 Kotlin。
- 值得借鉴：`CloudAccountManager` 的**字段建模 + adopt 语义 + 登录归属划分**。
- 风险：改账号层会碰已有授权链路（本阶段禁止）；`quark_pan.dart` 与新实现并存，先要决定谁留谁退。
- 结论：**需要**独立 `CloudAccountManager`，但排在 P2/P3 之后单独立项。

---

## 5. 分享解析与文件定位对照

- 映匣：分享信息由插件给，宿主只负责「拿到的地址能不能直连」。
- 本项目：`probeShare`/`saveSharePlayByFid` 原生做分享 token → 文件列表 → 按 fid 精确命中 → 转存 → 自有盘定位（`listDir` 模糊匹配 + 前 6 个文件名日志）。
- 差异：我们把「解析 + 定位」放进宿主，比映匣更靠前；好处是不依赖插件，坏处是每个网盘都要重写一遍。
- 值得借鉴：把 `parseShare / locateFile / saveShare` 收敛成 Provider 接口（能力可缺省）。
- 风险：现有 `quark://` / `quarkown://` 语义不能动（R1 已验收）。
- 结论：**值得**，但属于多网盘阶段。

---

## 6. CDN 直连与代理回退对照

| 维度 | 映匣 | M3CatVod |
| --- | --- | --- |
| 是否有插件代理层 | 有（JVM 内 HTTP 代理） | **无**（夸克路径原生取直链） |
| 直连判定 | 2 字节 Range 探针 + 206 + Content-Range + 抓上游 URL 长度比对 | 不判定，直接信 `playUrl` 返回 |
| 回退 | 探针失败 → 走代理 relay | 无回退（失败即报错让用户换线路） |
| 过期刷新 | `register(refresh:)` 重新解析 | **无**（P3 待做） |

→ 我们的差距在**「校验」与「刷新」**，不在「去代理」。可借鉴的最小件：**播放前做一次 206 探针**（成本 2 字节），把「拿到的是 HTML/错误页/不支持 Range 的地址」提前识别出来 —— 这正是 SOURCE-03-B-H 里 `Source error` 的同类问题。

---

## 7. Range / 并发 / 预读机制对照

- 映匣：AVPlayer 不走网络，改走**本地资源加载器**；加载器把请求翻译成 2 MB 对齐块，最多 6 路并发拉取，缓存 24 块（48 MB），seek 不取消他人需要的块，并发被拒自适应加一路。
- 本项目：Media3 默认 `DefaultHttpDataSource` 单连接顺序读；`video_player` 未配置缓冲参数；**没有分块、没有并发、没有本地缓存层**。
- 我们的 P2 实测：单连接有效吞吐 ≈ 40 KB/s（约 0.05× 实时），`bufferedPosition` 单调增长但极慢 → **与映匣注释「drives throttle each connection」完全吻合**。
- 但必须诚实：我们**没有**验证「多连接是否更快」；也没有验证服务端是否稳定返回 206（见下）。
- 待补的三条实测（P3 候选，不在本轮）：
  1. `curl -r 0-1` 看是否 `206` + `Content-Range`；
  2. 同一 URL 用 1/4/8 路并发各拉 10 MB，对比吞吐；
  3. 抓一次 Media3 播放的原始请求，确认 Range 头与状态码。
- 若 (2) 证实「多连接显著更快」，则**并行分块**就是对症的；若多连接也慢，则是账号/网络层面限速，映匣那套也救不了。

---

## 8. 直链过期刷新机制对照

- 映匣：`CloudStreams.register(source:parallel:refresh:)`，`refresh` 在链接失效时**重新解析同一文件**；到期判定靠播放失败重试路径（源码注释：「`refresh` resolves the file again when its CDN link expires」）。
- 本项目：`playUrl` 结果**一次性**交出去，`PlayerContent` 不携带「重新解析」能力；播放失败只提示换线路。
- 值得借鉴：给 `PlayerContent` 增加 `resolver`（可空），播放器在 403/404/410 时回调一次重解析并 `setMediaItem` 到新地址（**不重建播放器**）。
- 风险：Media3 的 `setMediaItem` 会触发重新 prepare；需要处理「同一集身份不变、只换 URL」的语义，避免污染历史。
- 结论：**需要**，独立阶段（P3）。

---

## 9. 插件与宿主账号桥接对照

- 映匣：插件可以发起登录，宿主 `adopt` 收养结果；宿主也能把凭据 seed 给插件（`CloudDriveBridge.seedWexCookies`）；登录缺失时用 `CloudDriveLoginRequired` 映射成可读错误。
- 本项目：`JsSpider`/`CatVodEngine` **不接触**网盘凭据；网盘能力全在宿主侧。
- 差异：映匣是「插件为主、宿主兜底」，我们是「宿主全包、插件无关」。我们的模型更简单、更安全（凭据不出宿主），代价是每个网盘都要自己实现。
- 值得借鉴的只有**错误契约**：插件/解析层抛「需要登录哪个网盘」，宿主统一映射成二维码入口 —— 我们已有 `QuarkAuthRequired`，可以泛化成 `CloudAuthRequired(provider)`。
- 结论：**不需要**把凭据交给插件；保持现状。

---

## 10. 建议的长期架构（研究目标，非本阶段授权）

```
M3CatVod UI（M3 Expressive）
        ↓
CloudAccountManager        ← 单例，按 provider 存凭据（Keystore）
        ↓
CloudProviderRegistry      ← quark / uc / baidu / aliyun / alist 各自实现，能力可缺省
        ↓
CloudResourceResolver      ← 分享解析 / 定位 / 转存 / 取直链（+ 206 探针）
        ↓
CloudStreamingCoordinator  ← 命名与职责对齐映匣，但参数由实测决定（暂不预设 2MB×6）
        ↓
Media3 DataSource（自定义，可选）
        ↓
Media3 Player
```

- 站源插件仍是**独立资源来源**，只产出「资源身份」，不碰凭据。
- 资源身份继续用 `quark:file:<fid>`；provider 维度放在 `CloudProviderRegistry` 的键里，不塞进身份串（否则破坏 R1）。

---

## 11. 分阶段迁移路线

| 阶段 | 内容 | 前置条件 | 风险 |
| --- | --- | --- | --- |
| P2（当前） | 已完成诊断：`docs/SOURCE_03_C_R1_P2_DIAGNOSIS.md` | — | — |
| P3 | 直链生命周期：`PlayerContent.resolver` + 过期重解析 + 播放前 206 探针 | P2 审核通过 | 中（改播放衔接） |
| P4 | `CloudStreamingCoordinator` 原型：仅在「实测多连接更快」时做，先离线对比，再灰度 | P3 完成 + 并发实测数据 | 高（换 DataSource） |
| P5 | `CloudAccountManager` + Provider 抽象，先抽 Quark，再谈第二个网盘 | P4 决策完成 | 中（碰授权） |
| P6 | 第二个网盘（建议 UC，凭据形态与夸克最接近） | P5 完成 | 中 |

---

## 12. 风险与 GPL-3.0 合规

1. **许可证**：映匣是 **GPL-3.0-only**。本文件只做**架构与机制层面的阅读总结**，不复制其源码。
2. 若将来真要移植其算法（例如分块预读的具体实现），需满足 GPL-3.0 的传染性要求 —— **M3CatVod 是否愿意整体以 GPL-3.0 发布，必须先由项目方决定**；在未决定前，只能「独立实现同类机制」，不抄代码、不抄常量命名与结构。
3. **参数不可照抄**：2 MB / 6 路 / 24 块是映匣在 Apple TV + AVPlayer + 自家代理下的结论；我们的瓶颈、内存、并发模型都不同，必须用 §7 的三条实测重定。
4. **不得为多网盘提前铺四套实现**：先抽象、后落地，一次只加一个 provider。
5. **不得动** `quark:file:<fid>` 与历史 JSON 结构（R1 已验收）。
6. **AList/OpenList 不是消费级网盘 Provider**：它是自建文件服务，授权模型（URL + 账号）与网盘完全不同，应单独一类 `FileServiceProvider`，不要混进 `CloudProvider`。

---

## 13. 对当前 P2 的直接回答

> 映匣的机制能否解释我们的缓冲问题？

- **能解释「为什么慢」的一半**：它明确写了「drives throttle each connection」，并用 6 路并发绕开单连接限速 —— 与我们实测 40 KB/s/连接的画像一致（高度吻合，但仍是**推断**）。
- **不能解释「为什么我们的 Media3 没吃到数据」**：我们的 `bufferedPosition` 在涨，说明 DataSource 工作正常，只是上游给得慢。
- **因此**：映匣的 `CloudStreams` 是 P4 的候选方案，不是 P2 的结论；P2 仍应判 **PARTIAL（外部吞吐限制）**，并先补 §7 的三条实测来定性。

---

## 14. 交付与状态

- 本文件：`docs/YINGXIA_CLOUD_DRIVE_REFERENCE_AUDIT.md`
- 参考事实来源：`README.md`、`Sources/TVCore/CloudDriveAccounts.swift`、`Sources/TVCore/CloudStreams.swift`、`Runtime/JavaHost/src/main/java/tvbox/runtime/CloudDriveBridge.java`（main 分支）
- 本轮**未修改任何生产代码**，未进入多网盘开发，未进入 SOURCE-03-D。
