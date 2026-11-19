# MAZHA 实施路线（阶段 0 压缩版·5 综合阶段）

> 本文件替代 2026-11-19 之前的「13 批（A1→E1）」路线，改为 **阶段 0 + 5 个综合阶段（A–E）**。
> 原编号 A1–E1 **保留为内部追踪号**，逐条映射见 `MAZHA_PHASE0_REVIEW_AND_PRIORITY_DECISIONS.md` §6。
> 旧路线（`docs/marcomovie/MAZHA_IMPLEMENTATION_ROADMAP.md` 的 0–4 阶段与「明确不做」）仍然有效，本文件只做压缩与重排。
> 本轮不改代码、不加依赖、不 commit 业务代码。

## 0. 压缩原则

1. **一次实现不拆多轮**：同一文件、同一组样本的改动合成一个任务组。
2. **一阶段一次集成构建 + 一轮综合真机验收**：不允许每个子任务单独出包。
3. **同阶段能并行则并行**，但有接口/模型依赖的先统一设计再动手。
4. **同核心文件不并行写入**（冲突表见 §4）。
5. **阶段状态只用** PASS / PARTIAL / BLOCKED / NOT STARTED / DEFERRED；未完成子任务不得藏进阶段 PASS。

## 1. 阶段总表

| 阶段 | 主题 | 含原编号 | 系统归属 | 构建 | 真机 |
|---|---|---|---|---|---|
| 0 | 路线复核与优先级（本轮） | — | — | 否 | 否 |
| A | 订阅与兼容底座 | A1 A2 A3 A4(模型) A5 | 订阅 / 数据 | 1 次 | 1 轮 |
| B | 运行时与搜索调度 | P1-7（调度可解释性）、运行时能力探测（F4 前置） | 订阅 | 1 次 | 1 轮 |
| C | 播放与网络链路 | B1 B2 B3 E3 | 播放 | 1 次 | 1 轮 |
| D | 数据与账号能力 | C1 C2 C3 D1 D2 E1 E2 A4(迁移) | 数据与同步 / 账号与网盘 | 1 次 | 1 轮 |
| E | 整体验收收口 | 全量回归 + 反作弊核验 | 全部 | 1 次（终包） | ≥3 轮 |

## 2. 各阶段任务

### 阶段 A — 订阅与兼容底座（纯 Dart，1×）

| 编号 | 任务 | 依据 | 验收 |
|---|---|---|---|
| A1 | 图片马按**字节**识别（`**`+标记 → base64 信封） | 映匣 `SubscriptionDocument.swift:10-19/:65-72` | 真实 `Content-Type: image/jpeg` 样本导入成功，日志 `fmt=imageEnvelope` |
| A2 | CatVod `2423` AES-CBC 配置 | 映匣 `:30-46` | 解密成功且 `sites>0`；错 key 明确错误码 |
| A3 | HTML 错误页与「配置无效」分型 | 映匣 `:21-23` | 反代返回 HTML 时报「服务器返回网页」 |
| A4 | `WatchRecord.origin`（订阅地址）落模型 | 映匣 `PlaybackHistory.swift:45/:169` | 字段落库；老记录按 sourceKey 兼容；不影响现有 561 例 |
| A5 | 单文件站源导入（JS/Python 判别） | 映匣 `SingleSpider.swift:7-123` | `.js` 可导入可搜索；`.py` 明确「运行时未接入」 |

并行：A1+A2+A3（同文件串行）∥ A4（不同文件）∥ A5（新文件）。
串行：A1–A3 完成后再做 A5（复用格式探测）。

### 阶段 B — 运行时与搜索调度

| 编号 | 任务 | 依据 | 验收 |
|---|---|---|---|
| B-1 | 聚合搜索调度可解释性：按 api 类型/历史成功率分组统计，动态预算（不提高并发 6） | 现有 `AGG summary`/`kinds`/`inflight` 日志 | 同关键词 3 次，`hit+empty+timeout+fail+busy+auth+isolated+notpart = planned`；`inflight=0` |
| B-2 | 运行时能力探测：站源类型 → 可用运行时（JAR/JS/Python 未接入）判定表 | FongMi `cv/utils/RuntimeModule.java:36-43`（只读参照） | 导入配置后能列出「该源需要什么运行时、当前是否具备」 |
| B-3 | 失败原因可读化（class-missing / 加固壳 / 缺依赖 / 加载器隔离） | 既有 `spider_failure.dart` 分类 | 82 条 FAIL 全部归入 4 类，无「未知」 |

不做：提高并发上限、`catch Throwable` 掩盖、把 82 条算成 ZXing 成效。

### 阶段 C — 播放与网络链路（Kotlin 2×）

| 编号 | 任务 | 依据 | 验收 |
|---|---|---|---|
| B1 | 本地代理层：Range/206/Content-Range/HEAD | Marco `LocalProxy.java:199/:226`、映匣 `DownloadTransfer.swift:5-467` | `curl -r 0-1023` 返回 206 + 正确 `Content-Range`；拖动不卡死 |
| E3 | 云盘流注册表（parallel / needsRemux / stop） | 映匣 `CloudStreams.swift:28-95` | 为 B1 提供统一入口，两家网盘都注册进去 |
| B2 | 地址过期刷新 + 重试预算 + 401/403 与 404/410 分型 | 三家共有 | 过期后自动刷新一次并续播；分类错误文案；**用户取消后不自动恢复** |
| B3 | 线路择优（可用性探测 + 历史成功率） | 映匣 `PlaybackResolution`、Marco `SearchCoordinator.java:89` | 智能线路可选；探测失败不影响手选 |

串行：B1+E3 → B2 → B3。

### 阶段 D — 数据与账号能力

| 编号 | 任务 | 依据 | 验收 |
|---|---|---|---|
| C1 | 收藏（视频/剧集/网盘文件） | 映匣 `Favorites.swift:4-148` | 三类可跳转；与历史互转 |
| C2 | 导出/导入整包（历史+收藏+设置+订阅，含版本与校验） | Marco `ConfigTransferServer`、映匣键级云同步设计 | 另一设备导入逐项一致；损坏文件被拒；不含 token |
| C3 | 本地墓碑（先本地，不联网） | Marco `CloudSync.java:49 MAX_TOMBSTONES = 300` | 删除后不被复活；上限生效 |
| D1 | WebDAV 同步（单文件，手动触发） | Marco `CloudSync.java:240`、映匣 `CloudSync.swift:198-257` | 双设备合并正确；墓碑生效 |
| D2 | 去抖（3 s）与失败重试 | 映匣 `:198/:245` | 连写 10 次只上传 1 次 |
| E1 | QR provider 统一抽象（不改两家协议） | 映匣 `CloudDriveQRLogin.swift:35/:50/:89` | 夸克/阿里取码与轮询回归 PASS |
| E2 | 新增 1 家网盘（115/123/天翼 之一，需真实账号） | 同上 `:295/:385/:363` | 无账号时只交付接口 + 单测，状态 DEFERRED |
| A4' | `origin` 迁移（记录随地址搬） | 映匣 `PlaybackHistory.swift:45/:169` | 改订阅地址后记录仍在，续播位置不丢 |

串行：C1 → C2 → C3 → D1 → D2；E1 → E2 可与之并行。

### 阶段 E — 整体验收收口

1. 138 项中所有「已实现 / 部分实现」条目重跑验收动作（见 `MAZHA_REAL_ACCEPTANCE_MATRIX.md`）。
2. 反作弊十条逐条核对，任何一条命中即整阶段不得标 PASS。
3. 三次以上真机全流程：冷启 → 订阅 → 搜索 → 详情 → 播放 → 网盘 → 记录 → 重启恢复。
4. 终包 APK：SHA256 / 字节数 / versionCode / 安装时间全部记录。

## 3. F1–F5（不进 5 阶段承诺）

| 编号 | 内容 | 阻塞原因 | 重启条件 |
|---|---|---|---|
| F1 | 字幕 / 音轨 / 解码档位 / HDR | `video_player` 无 API（`player_facade.dart:73` 已如实标注） | Media3 原生通道立项并通过体积评审 |
| F2 | 弹幕 | 需时间轴接入 + 渲染层 | F1 落地后 |
| F3 | 直播 UI（频道/EPG/时移） | 只有 `TvBoxLive` 模型（`tvbox_config.dart:34`） | 编目 + 播放层立项 |
| F4 | Python / DRPY3 / XBPQ | 需新增运行时 | 体积与许可评审通过 |
| F5 | PiP / 投屏 / 睡眠定时 / 片头跳过 | 体验项，非阻塞 | 阶段 D 之后按需 |

## 4. 并行与冲突

**可并行**：A1–A3 ∥ A4 ∥ A5；C 的 Kotlin 代理 ∥ Dart 错误分类；D 的 C1 ∥ E1。
**必须串行**：B1+E3 → B2 → B3；A4 → C1 → C2 → C3 → D1 → D2；E1 → E2。

| 文件 | 涉及阶段 | 冲突处理 |
|---|---|---|
| `lib/catvod/catvod_repository.dart` | A1 A2 A3 A5、B-1 | A 阶段单人顺序改；B 只加日志字段 |
| `lib/config/subscription_crawl.dart` | A1 A2 A3、A5 | 同上 |
| `lib/providers/history_providers.dart` | A4、D（C1–C3） | A4 先冻结模型，D 只读 |
| `lib/providers/catvod_providers.dart` | B2（未提交）、B-1 | **开工前必须先提交 B2**，否则会混批 |
| `lib/ui/player/**` | C、F1 | C 只改错误提示组件，不碰布局与手势 |
| `android/`（Kotlin） | C（B1/E3）、F4 | 不同阶段，不同时开 |
| `lib/ui/pan/pan_qr_login_*` | D（E1/E2） | 只抽抽象，视觉零改动 |

## 5. 开工前必须满足的前置

1. **B2 的 9 个 dart 先落地提交**（当前仍在工作区，属于上一阶段 PARTIAL 收口）。
2. 准备阶段 A 的两份样本：真实图片马订阅、`2423` 加密配置（可用映匣测试样本或自建 fixture）。
3. 确认 ZXing 结论维持 PARTIAL，不因阶段 E 收口被改成 PASS。

## 6. 每个阶段的交付格式

原子任务清单 + 逐项状态（PASS/PARTIAL/BLOCKED/NOT STARTED/DEFERRED）、代码变更文件清单、架构/接口/模型变更、自动化测试（套件 + 通过数）、真机记录（设备/版本/操作/日志/截图）、已知问题（含外部约束）、APK（SHA256/字节数/versionCode/安装时间/设备）、Git commit（代码与文档分开）、工作区状态对照。
