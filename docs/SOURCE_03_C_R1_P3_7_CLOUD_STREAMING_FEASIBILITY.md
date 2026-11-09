# SOURCE-03-C-R1-P3.7：映匣 CloudStreams 流式机制可行性验证

- 阶段：SOURCE-03-C-R1-P3.7
- 基线：`main` @ `3374479`（P3.6-A 报告）
- 设备：Samsung SM-W9025（`RFCX61NMQQM`）
- 测试影片：《杀戮屋》 fid `880e4181d10b41e2a276f7d2acb270ad`
- 结论：**判定 B —— 多路 Range 有真实提升（约 2.0–2.6×），但达不到该片实时播放需求，不批准实施流式读取层。**
- 本阶段只做实验、源码审计、只读架构分析；生产代码零改动（实验用补丁已在 §7 撤销并校验）。

---

## 1. 测试对象与硬指标

| 项 | 值 | 来源 |
| --- | --- | --- |
| 精确文件大小 | **7,881,017,653 B**（7.34 GiB） | 设备端 `curl -I` 返回 `Content-Length` |
| 播放时长 | **9,120,834 ms** | 应用日志 `media3.ready dur=9120834` |
| 容器平均码率 | **6.91 Mbit/s ≈ 864 KB/s** | 上两项相除 |
| 每次 Range 大小 | 1 MB（burst 组）/ 4 MB（steady 组） | 实验脚本 |
| 区间起点 | **160,532,802**（P3.6-A 定位的主体媒体 DataSpec） | P3.6-A `net.start id=4 pos=160532802` |
| 并发区间隔离 | 每条连接偏移 `+ i × 步长`（burst 2 MB / steady 4 MB），互不重叠 | 脚本 |

> 关于「实际码率」：本机没有 ffprobe，`ffmpeg -i` 对该 7.3 GB 远端文件探测失败（旧版 + 远端 seek 不可用）。因此码率取**精确容器大小 ÷ 精确时长**这一硬算法。这是全片平均码率而非流级瞬时码率；该片为单视频轨 MP4，平均码率足以判断「能否实时」，但在报告 §4 明确标注了口径差异。

---

## 2. 第一项：精确区间 Range 对照（设备端 curl 实测）

设备端 `/system/bin/curl`，带 `User-Agent` 与 `Referer: https://pan.quark.cn/`，同一直链、同一区间起点。**全部请求返回 `206`，无失败、无 4xx/5xx。**

### 2.1 burst 组：每连接 1 MB，3 次重复

| 并发 | rep1 总吞吐 | rep2 | rep3 | 平均 | 相对单连接 |
| --- | --- | --- | --- | --- | --- |
| 1 路 | 167 KB/s | 298 KB/s | 250 KB/s | **238 KB/s** | 1.00× |
| 4 路 | 507 KB/s | 337 KB/s | 342 KB/s | **395 KB/s** | 1.66× |
| 6 路 | 309 KB/s | 306 KB/s | 306 KB/s | **307 KB/s** | 1.29× |
| 8 路 | 285 KB/s | 329 KB/s | 328 KB/s | **314 KB/s** | 1.32× |

（总吞吐 = 并发×1 MB ÷ 该组最慢连接的 `time_total`）

### 2.2 steady 组：每连接 4 MB（排除 1 MB 突发的乐观偏差）

| 并发 | rep1 | rep2 | 单连接代表值 |
| --- | --- | --- | --- |
| 1 路 | 153.7 KB/s（27.29 s / 4 MB） | 154.1 KB/s（27.22 s） | **154 KB/s**，两次几乎相同 |
| 8 路 | 总 280 KB/s（最慢 117.2 s） | 总 494 KB/s（最慢 66.3 s） | 单连接 35.8–263.7 KB/s |

### 2.3 观察到的关键现象

1. **单连接速率落在固定档位**：35.8 / 42.2 / 51.6 / 63.4 / 85.3 / 130 / 153.7 / 258.9 / 263.7 KB/s，耗时集中在 15.9 / 16.2 / 20.3 / 25.5 / 27.2 / 32.2 / 48–49 / 66 / 81 / 99 / 117 s。**像按连接限速的离散档**，不像带宽随机波动。
2. **总量有天花板**：8 路叠加后总吞吐 280–494 KB/s，远低于「8 × 154 = 1.23 MB/s」。说明限制不在客户端并发能力，而在**账号/边缘节点的总量**。
3. **并发收益在 4 路后不再增长**（1.66× → 1.29× → 1.32×），并随并发升高出现长尾连接（117 s 才拉完 4 MB）。
4. 与 P3.6-A 应用内 50 KB/s 的差异：本轮是独立 curl（无播放器、无 moov 索引请求竞争），单连接能稳定到 154 KB/s。**P3.6-A 的 50 KB/s 是「播放器在同时抢 moov 索引 + 媒体流」时的实测值**，两者不矛盾——播放器并不是被 CDN 单独针对，而是它在同一份配额里还要付索引的账。

---

## 3. 第二项：映匣 CloudStreams 源码审计（逐项给路径与关键方法）

审计对象：`https://github.com/jo32/tvbox-silicon`，`main` 分支。以下均为**读源码所得**，非 README 推断。

主文件：`Sources/TVCore/CloudStreams.swift`（`enum CloudStreams` + `actor CloudByteStream` + `CloudResourceLoader` + `CloudStreamStore`）。
Java 侧：`Runtime/JavaHost/src/main/java/tvbox/runtime/CloudDriveBridge.java`。

### 3.1 2 MB 分块

- `actor CloudByteStream`：`static let chunkSize = 2 << 20`（2 MiB）。
- `func read(at offset: Int, count: Int) async throws -> Data` 用 `let index = offset / Self.chunkSize` 把任意偏移折算成块号，只保证「不越过该块」。
- `private func download(_ index: Int) async throws -> Data`：`let first = index * Self.chunkSize, last = min(source.length, first + Self.chunkSize) - 1`，请求头 `bytes=from-last`。
- 大块的作用：一条 HTTP 连接一次吃满 2 MB，把「每连接限速」摊薄成更少次数的握手与更长的有效传输。

### 3.2 6 路并发调度

- `static let parallel = 6`；`init(... parallel: Int = CloudByteStream.parallel ...)` 里 `connections = max(1, parallel)`。
- `private func prefetch(after index: Int)`：在 `index+1 ... index+readAheadChunks` 范围内，`guard inflight.count < connections else { break }` 后 `start(next)`——**并发上限就是 `connections`，靠 `inflight` 计数硬约束**。
- 调度不是线程池，而是 `actor` 内的 `Task` 字典：`inflight[index] = Task { try await self.download(index) }`，同一块只会有一个 Task（`inflight[index] ?? start(index)`）。

### 3.3 24 块缓存管理

- `static let cacheChunks = 24`；实际值可被 `CloudBufferPlan` 覆盖（见 3.10）。
- 缓存是 `private var cache: [Int: Data]` + `private var recent: [Int]`（LRU 顺序表）：命中时 `recent.removeAll { $0 == index }; recent.append(index)`；写入后 `while recent.count > cacheLimit { cache[recent.removeFirst()] = nil }`。
- `cacheChunks = 24 × 2 MiB = 48 MiB` 的读缓存上限。

### 3.4 多 Reader 如何共享下载块

- `private var readers: [Int]` 记录「播放器正在读的块位置」（视频与音频可能相距很远，所以是数组）。
- `read(:count:)` 里 `let near = { (reader: Int) in index >= reader - ahead && index <= reader + ahead + 1 }`：落在任一 reader 窗口内的读，更新该 reader 位置而不是新增 reader。
- 所有 reader 共享同一份 `cache` 与 `inflight`：**同一块被两个 reader 需要时只下载一次**。

### 3.5 seek 时如何保留其他 Reader 的有效数据

- 新增 reader 时若 `readers.count > 2`：`readers.removeFirst(readers.count - 2)` 只保留最近两个位置（视频/音频），并算出两个窗口 `windows`。
- 取消条件：`for (key, task) in inflight where waiting[key, default: 0] == 0 && !windows.contains(where: { $0.contains(key) }) { task.cancel(); inflight[key] = nil }`。
- **`waiting` 引用计数是安全绳**：`chunk(_:)` 进入时 `waiting[index, default: 0] += 1`，`defer` 里递减——**还有人在等的块绝不取消**，避免 seek 把正在被视频轨读的块砍掉。

### 3.6 直链失效后重新解析

- `private func renew() async -> Bool`：10 秒内只刷一次（`lastRefresh` 记忆），调用注入的 `refresh` 闭包，且要求 `next.length == source.length` 才接受（**长度变了就不是同一个文件，拒绝**）；成功后 `source = next; served = false`。
- 触发点：`if [401, 403, 404, 410].contains(status), attempt <= 2, await renew() { continue }`；以及 loopback 代理换端口时的 `URLError.cannotConnectToHost` + `127.0.0.1/localhost` 分支。
- `CloudStreams.register(_:parallel:refresh:)` 的 `refresh: @escaping @Sendable () async -> Source?` 就是给上层「重新签发直链」的钩子。

### 3.7 Range 是否校验 206 与 Content-Range

**校验，而且是硬门槛**：

```swift
let range = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Range")?
    .firstMatch(of: /^bytes (\d+)-(\d+)\/(\d+)$/)
guard status == 206, let range, Int(range.1) == from, let end, end <= last,
      !data.isEmpty, data.count == end - from + 1 else { ... throw TVError.http(status == 200 ? 416 : status) }
```

- 必须 `206`、必须解析出 `Content-Range`、**起始字节必须等于请求的 `from`**、结束不超过请求末字节、**实收字节数必须等于区间长度**。
- 三种补救：`206` 但字节偏短 → `cut < 2` 时退避重试；被限流（403/429/503 且此前已服务过）→ `refused()` 降并发 + 250 ms×n 退避；`end < last` → 继续请求剩余部分（`attempt = 0; continue`）。

### 3.8 directMedia 如何判断直链可用

`CloudDriveBridge.directMedia(String address)`：

1. 先 `recoverProxy(address)` 换成当前可用的 loopback 地址，路径必须是 `/drive/` 或 `/media`，否则直接 `null`。
2. **两字节 Range 探针**：`setRequestProperty("Range", "bytes=" + first + "-" + (first+1))`，要求 `status == 206` 且能从 `Content-Range` 解析出总长 `total`；否则 `CLOUD_DIRECT_MEDIA not a ranged file` 返回 `null`。
3. 探针同时开 `HttpDiagnostics.captureMedia(true)`，抓插件自己向上游发的那个请求（URL + headers + length）。
4. 命中条件：`media != null && (total < 0 || media.length == total)` ——**长度必须与总长一致**，否则换第二次探针（第二次从 `total / 2` 开始，避免命中插件缓存）。
5. 成功返回 `{"url","headers","length"}` JSON；两次都不成返回 `null`。

### 3.9 直链不可用时如何回退代理

- `directMedia` 返回 `null` → 上层保留 `tvbox-cloud://<uuid>/video` 这条本地流地址，由 `CloudResourceLoader` 走插件代理。
- 代理路径在 `CloudDriveBridge.relay(...)`：把请求转给 `proxy.invoke` / `driveProxy.invoke`，并把答案**规范化**：
  - 状态码修正：`if (status == 206 || status == 200 && range != null)` 时按请求区间重算 `Content-Range` 与 `Content-Length`，把 `200` 改成 `206`；
  - `misanswered(...)` 检测「206 但 Content-Range 起点不对/长度未知」，命中就关掉流、换成开放区间 `bytes=from-` 重发（注释说明 FTY 的夸克代理会吃掉 8 字节前缀）；
  - 过滤掉代理回显的 `connection / transfer-encoding / range / cookie` 头。

### 3.10 如何避免下载线程无限增长

四层限制：

1. **并发**：`inflight.count < connections`，`connections` 初值 6，上限 `ceiling = max(connections, CloudDevice.maxConnections)`。
2. **自适应降级**：`refused(_:status:body:)` 里 `connections = max(1, min(connections - 1, inflight.count - 1))`，并 `refusedEver = true`（此后不再增长）。
3. **自适应增长有闸**：`considerMoreConnections()` 要求 `speed < 2 * bytesPerSecond` 才试加一路，试完 `if speed < earlier.speed * 1.15 { connections = earlier.from; mostConnections = earlier.from; settled = true }`——**加完不涨就退回并永久封顶**。
4. **流数量上限**：`CloudStreamStore.add` 里 `while order.count > 3 { ... }` 只保留最近 3 条流，淘汰时 `CloudResourceLoader.cancel(old)` + `await stream.clear()`；`clear()` 取消所有 `inflight`、清空 cache/readers/waiting。
5. HTTP 层：`URLSessionConfiguration.httpMaximumConnectionsPerHost = max(parallel, CloudDevice.maxConnections) + 2`。
6. Java 代理层：`Executors.newFixedThreadPool(4, ... "cloud-proxy")`，`HttpServer.create(..., 16)` 固定 backlog。

---

## 4. 实时播放吞吐计算

| 项 | 值 |
| --- | --- |
| 需求（容器平均码率） | **864 KB/s**（6.91 Mbit/s） |
| 单连接 burst 均值 | 238 KB/s（27.5%） |
| 单连接 steady（4 MB） | **154 KB/s（17.8%）** |
| 4 路 burst 均值 | 395 KB/s（45.7%） |
| 6 路 burst 均值 | 307 KB/s（35.5%） |
| 8 路 burst 均值 | 314 KB/s（36.3%） |
| 8 路 steady 均值 | 387 KB/s（44.8%） |
| **最好的一次观测** | **507 KB/s（58.7%）** |
| 相对 steady 单连接的提升 | 4 路 2.6× / 6 路 2.0× / 8 路 2.0–2.5× |
| 波动余量 | **无**：最好情况也只有需求的 59%，且 8 路出现 117 s 长尾 |

**结论**：多路读取确实有 2–2.6× 提升，但这条直链的**总量天花板约 300–500 KB/s**，无论堆到 6 路还是 8 路都不会超过需求的 60%。要实时播放必须 ≥ 864 KB/s，**缺口至少 1.7×**，靠并发补不上。

---

## 5. M3CatVod 现状映射

| 映匣机制 | M3CatVod 当前状态 | 可否迁移 |
| --- | --- | --- |
| 2 MB 分块 | 未实现（`video_player_android` 用 `DefaultHttpDataSource` 顺序读） | 可实现，但**先看吞吐**：见 §4，不划算 |
| 多路 Range | 无实现；仅 P3 做过独立 curl 实验 | 可实现（`HttpDataSource` 子类 / 自研 `DataSource`） |
| 块缓存（LRU 24×2 MB） | 未实现 | 可实现，纯 Dart/Kotlin 层逻辑 |
| 多 Reader 共享 | 未实现（Media3 单一读取位置） | **需要自研 DataSource**；Media3 没有等价的「多 reader 窗口」概念 |
| seek 保留块 | 未实现（seek 后重新从 CDN 拉） | 同上，需自研 |
| 直链过期自动重解析 | **能力不足**：现在靠用户重新点播放，`_playQuark` 会重新走 `saveSharePlayByFid` 拿新直链 | 可实现：把 `saveSharePlayByFid` 包成 `refresh` 闭包，回调给 DataSource |
| 206 / Content-Range 校验 | **未做**：现有链路不校验，靠播放器报错 | 可直接迁移，且**与并发无关，值得单独做** |
| directMedia 判定与回退 | 未实现：我们直接信任 Quark API 给的 `url` | Quark 侧不需要「抓插件上游请求」，但**2 字节 206 探针**可复用 |
| 线程上限与自适应 | 未实现 | 只在自研 DataSource 时才需要 |

**映匣专属、不适合迁移的部分**：`AVAssetResourceLoaderDelegate`、`AVURLAsset` 的 HLS/`Remux` 分支、`playableSampleEntries`（`hev1→hvc1` 重打标签）、`CloudPlaylists` 的 HLS 头注入——全部是 Apple/AVFoundation 平台实现，Android 侧无对应物。

---

## 6. 是否值得开发自有流式读取层

**不值得（当前条件下）。** 理由按优先级：

1. **物理上限不够**：目标 864 KB/s，8 路实测最好 507 KB/s。就算把映匣的分块/缓存/多 reader 全部 1:1 复刻，也只能拿到「多路叠加后的总量」，而总量已经被账号/边缘限速卡在 300–500 KB/s。
2. **收益/成本比差**：要拿到这 2× 提升，需要自研 `DataSource`（分块、LRU、多 reader、seek 保留、206 校验、失效重解析、自适应并发），等价于在播放内核旁再写一个流式层，而它改善的是「从 154 到 387 KB/s」——**仍然播不动**。
3. **失败模式更糟**：并发拉流会把同一份配额切得更碎，8 路已出现 117 s 长尾；在限速账户上做多路，用户看到的是「更长时间的缓冲 + 更高的流量消耗」。
4. **映匣自己也承认这条路的代价**：源码注释写明插件自带代理「为 AVPlayer 的每个 range 起下载线程，在 4K 文件上耗尽内嵌 JVM 线程、0 bytes/s 卡死」——多路是它为了绕开单连接限速付的代价，不是免费午餐。

**真正有效且成本低的两件事（本轮不实施，仅建议）**：

- **选低码率线路**：需求随码率线性下降。要落在已测 300–500 KB/s 之内，需要 ≤ 2.4–4.0 Mbit/s 的片源（1080p 常规码率通常 2–4 Mbit/s）。这是唯一能在当前链路下立刻见效的动作。
- **206 探针 + 失效重解析**：与并发无关，能改善「地址过期/不可 range」类失败的可诊断性与自愈率，属于小改动高价值。

---

## 7. 如果值得（假设前提），最小原型方案

> 下列方案的前提是「已有一条能提供 ≥ 1.5× 需求带宽的直链」。在《杀戮屋》这条链路上**不批准实施**，此处仅作为条件成立后的备选设计，避免下一阶段重复设计。

1. `QuarkHttpDataSource extends HttpDataSource.BaseFactory`：`open(DataSpec)` 按 2 MiB 对齐切块，`read()` 从块缓冲返回，内部维护 `inflight` 上限 = 4。
2. 通过 `ExoPlayer.Builder().setMediaSourceFactory(DefaultMediaSourceFactory(factory))` 注入（**不在 `video_player_android` 里 fork**，走 media3 官方扩展点）。
3. 校验：`206` + `Content-Range` 起始等于请求起点 + 实收字节数一致；不符抛 `HttpDataSource.InvalidResponseCodeException`。
4. 失效：`401/403/404/410` → 回调 `refresh()`（复用 `saveSharePlayByFid`）→ 换 URL 重试一次。
5. 自适应：起始 2 路；`speed < 2 × bitrate` 时 +1，加完 4 秒内提升 < 15% 则回退并永久封顶。
6. 缓存：LRU 24 块 × 2 MiB，`release()` 清空。
7. 验收前置条件（硬门槛）：**先用 curl 证明该源 4 路叠加 ≥ 1.2 MB/s**，达不到就不立项。

---

## 8. 停止原因与后续

- 停止原因：实测总量上限 300–500 KB/s < 需求 864 KB/s，**判定 B**，不批准直接实施。
- 不进入：`CloudStreamingDataSource` 开发、播放器缓冲参数调整、`video_player_android` 常驻 fork、多网盘。
- 后续建议顺序：①「选低码率线路」的产品策略；②`206` 探针与直链失效重解析（小改动）；③若将来出现高带宽源，再按 §7 重新评估。

---

## 9. 合规与清洁

- 映匣为 **GPL-3.0-only**：本报告只做**阅读与描述**，未复制任何源码进仓库。
- 生产代码零改动：实验用的临时取证补丁（`catvod_repository.dart` 里把直链写 `p37_url.txt`）已在 `diag/p3.7-range-exp` 分支完成后撤销；`main` 未受影响。
- 实验脚本 `p37_range.sh` / `p37_steady.sh` 只在本机与设备 `/data/local/tmp` 运行，未提交进仓库。
- 设备 APK 已恢复为生产基线 `C7F4F419…`（见提交说明）。

---

## 10. 附：原始数据摘录

```
# steady 1 路（4 MB）
206 4194304 27.287708 153706
206 4194304 27.215139 154116

# steady 8 路（每连接 4 MB，步长 4 MB）
rep1 最慢 117.244914 s → 总 280 KB/s
rep2 最慢  66.286178 s → 总 494 KB/s

# burst 8 路（每连接 1 MB，步长 2 MB）代表值
206 1048576 29.439312 35618
206 1048576  3.447822 304127
```
