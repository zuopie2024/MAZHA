# SOURCE-03-C-R1-P2 诊断报告：夸克播放缓冲

- 基线代码：`16aa6a5`（诊断插桩另提一次提交）
- 基线报告：`ab94f9c`
- 设备：SM-W9025（`RFCX61NMQQM`）
- 测试对象：`Killhouse.2026.1080p.双语字幕(1).mp4`，fid `880e4181d10b41e2a276f7d2acb270ad`，7.3 GB / 2:32:00

## 一、P2-0 环境

| 项 | 结果 |
| --- | --- |
| HEAD | `ab94f9c`（含 `16aa6a5`） |
| 分支 / 工作区 | `main` / clean |
| 设备 | 在线 |
| 基线 APK | 16,933,687 B / `2F0D5241…48A9C`，与任务书一致 |
| 夸克授权 | 有效（账号 LIANGMINGQI，未重新扫码） |

## 二、播放链路（实测）

```
PlayerView → playerProvider → CatVodRepository.player()
  → 该 fid 已在自有盘 → _playQuarkOwn → quarkTvApi.playUrl(fid)
  → PlayerContent(parse:0, url=<直链>, header{UA, Referer})
  → player_facade: VideoPlayerController.networkUrl(url, httpHeaders)
  → Media3/ExoPlayer 默认 DataSource（video_player 插件，无自定义 DataSource）
```

- DataSource：`video_player` 内置 HTTP DataSource，未做任何自定义/替换。
- Header：`hdr=2`（User-Agent + Referer），由 `PlayerContent.header` 透传。
- 播放器实例：一次 `media3.prepare ok`、一次 `media3.ready`，130 s 内**没有**重复 prepare、没有重建、没有 release。

## 三、关键证据（原始日志）

```
13:51:35.182  media3.prepare ok host=dl-c-zb-u.drive.quark.cn hdr=2
13:51:35.182  media3.ready pos=0 dur=9120834
13:51:35.193  media3.buffered pos=4302 buf=0     buffering=true  playing=true
13:52:39.172  media3.buffered pos=4302 buf=4330  buffering=true  playing=true
13:52:46.171  media3.buffered pos=4302 buf=4608  buffering=true  playing=true
13:52:58.171  media3.buffered pos=4302 buf=5248  buffering=true  playing=true
```

统计（同一段 130 s）：

| 指标 | 数值 |
| --- | --- |
| 采样数 | 14 次（每 5 s 一次） |
| `currentPosition` 取值集合 | `{0, 4302}` —— 130 s 内**一次都没有前进** |
| `bufferedPosition` 增长 | 0 → 5248 ms；其中 19 s 内 4330 → 5248（+918 ms） |
| 缓冲水位增速 | 约 **0.05× 实时**（19 s 只缓冲出 0.9 s 媒体） |
| `buffering` 状态 | 全程 `true`，从未出现 `false` 段 |
| `playing` | 全程 `true`（playWhenReady 为真，不是暂停） |
| 错误 | 无 `onPlayerError`、无 Source error |

## 四、码率与吞吐换算

- 文件 7.3 GB / 9120 s ≈ **6.4 Mbit/s**（约 0.8 MB/s 才能实时）
- 缓冲增速 0.05× 实时 → 有效吞吐约 **0.32 Mbit/s ≈ 40 KB/s**

## 五、根因判定

### 已证实

1. **瓶颈在下载吞吐，不在播放器消费。**
   证据：`bufferedPosition` 单调增长（数据确实在进），但增速只有 0.05× 实时；`currentPosition` 全程停在 4302 未动，`buffering=true` 全程——这是典型的「等数据」而非「数据到了没渲染」。
2. **不是重复 prepare / 播放器重建 / 意外 release。**
   130 s 内仅一次 prepare、一次 ready。
3. **不是 Header 缺失。** `hdr=2`，UA 与 Referer 都在。
4. **不是身份/续播逻辑问题。** 起点 4302 正是上一轮保存的位置，续播本身正确。

### 高度怀疑（未证实）

- **单连接被 CDN 限速**：`dl-c-zb-u.drive.quark.cn` 单个 TCP 连接约 40 KB/s，符合网盘对免费/普通链路单线程限速的常见表现。未做「多连接 vs 单连接」对照，故不写成事实。
- 与账号权益（会员/非会员）相关；同样未对照。

### 尚未证实

- 是否所有 Quark CDN 节点都这么慢（本轮只命中一个 host）。
- 换 Wi-Fi / 换运营商是否复现（本轮只测当前网络）。

### 外部限制

本轮唯一测试网络下，该文件的可用吞吐比实时码率低约 **20 倍**。这属于网络/CDN 侧限制，不是应用能靠调参消除的。

## 六、修复方案与风险

| 方案 | 内容 | 风险 / 边界 |
| --- | --- | --- |
| A（推荐，本阶段结论） | 不改应用，按外部限制记录 PARTIAL，并给用户可读提示「当前网络下该片码率过高，换线路或换网络」 | 零风险；但 120 s×120 s 硬指标在该网络下必然不达标 |
| B | 站源侧优先选低码率线路（玩偶已有 `4K HDR` / `4K SDR` / 1080p 多线路） | 只是选片策略，不解决限速；属于站点适配，跨出本阶段 |
| C | 并行分段 Range 预取 + 本地合并（自建 DataSource） | 需要替换 DataSource、处理 seek/分片对齐，改造量大，且可能触发网盘风控；不在 P2 授权内 |
| D | 增大 buffer / 降分辨率 | 只会延长等待或牺牲画质，**掩盖问题**，明确不做 |

## 七、结论


- 本轮**不具备**达成「墙钟 120 s 且媒体时间增长 120 s」的客观条件：实测吞吐比所需码率低约 20 倍。
- 应用侧播放链路（直链 → Header → Media3 → 进度写入 → 续播）**没有发现缺陷**。
- 建议把 P2 标为 **PARTIAL（外部 CDN/网络吞吐限制）**，并在后续阶段决定是否投入方案 C。

未修改任何播放行为；本轮只新增两条只读诊断日志（`media3.buffered`、`pan.url.result`）。

## 八、映匣机制能否解释本问题（对照结论）

参考 `docs/YINGXIA_CLOUD_DRIVE_REFERENCE_AUDIT.md`（同批交付）：

- 映匣 `Sources/TVCore/CloudStreams.swift` 的注释直接写了动因：「drives throttle each connection」，并用 `chunkSize = 2 MB`、`parallel = 6`、`cacheChunks = 24` 的分块并发绕开单连接限速 —— 与本轮实测「单连接约 40 KB/s、约 0.05× 实时」的画像吻合，**属于高度吻合的旁证**。
- 但映匣的 `CloudDriveBridge.directMedia` 那一套（2 字节 Range 探针 + 抓上游 URL + 去插件代理）**对本项目不适用**：我们的夸克路径本来就是原生取 CDN 直链，没有插件代理层可去。
- 因此：映匣能解释「为什么单连接这么慢、为什么多连接值得试」，**不能**直接说明「应用侧有 bug」。P2 仍按外部吞吐限制判 PARTIAL。
- 三个必须先补的实测（P3 候选，本轮未做）：`curl -r 0-1` 是否 `206 + Content-Range`、1/4/8 路并发吞吐对比、Media3 播放时的原始 Range 请求。
