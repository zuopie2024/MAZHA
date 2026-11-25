# MAZHA 唯一能力台账（MASTER CAPABILITY LEDGER）

> 生成依据：`docs/MAZHA_EXISTING_CAPABILITY_GAP_MATRIX.md`（`0ba6a26`）的 138 行逐项矩阵 + 本轮仓库实测证据。
> 规则：**本台账不改写矩阵历史统计**；矩阵列 `矩阵状态` 原样保留，台账列 `台账层级` 是新的 12 级判定，`判定` 是证据强度结论。

## 0. 台账层级定义（12 级）

| 层级 | 含义 | 判定门槛 |
|---|---|---|
| `NOT_DESIGNED` | 无设计无实现 | 仓内无实现 |
| `DESIGNED` | 有设计文档/接口约定，无实现 | 设计文档存在 |
| `MODEL_ONLY` | 只有数据模型 | 模型存在但无调用方 |
| `CORE_ONLY` | 只有底层能力 | 底层可调用，生产入口未接 |
| `UI_ONLY` | 只有界面 | 页面存在，底层未接 |
| `WIRED` | 生产入口已接线 | UI→服务→底层链路存在 |
| `AUTOMATED_TESTED` | 自动化业务测试通过 | `flutter test` 覆盖该链路 |
| `DEVICE_TESTED` | 目标设备验证通过 | SM-W9025 真机截图/日志 |
| `REAL_SERVICE_TESTED` | 真实第三方服务验证通过 | 真实 WebDAV/CDN/网盘响应 |
| `END_TO_END_PASS` | 完整真实用户链路通过 | 从点击到首帧/数据写入全通 |
| `BLOCKED` | 外部条件阻塞 | 缺账号/样本/第二台设备，已登记 |
| `DEPRECATED` | 确认废弃 | 不作为目标能力 |

**证据五级不可互替**：代码存在 / 生产调用链 / 自动化测试 / 真机 / 真实服务。

## 1. 逐项台账（138 项，按域）

### 4.1 首页与导航（8 项）

| 编号 | 能力 | 矩阵状态 | 台账层级 | 判定 | 判定依据 |
|---|---|---|---|---|---|
| 2.1-1 | 首页 Hero 推荐位 | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.1-2 | 首页分类书架 + 筛选条 | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.1-3 | 侧边/顶部导航 rail（7 项可配位置） | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.1-4 | 手机壳 5 Tab | 已完整实现 | `AUTOMATED_TESTED` | PASS(矩阵) | 实现+自动化测试；真机/真实服务未经本轮复核 |
| 2.1-5 | 多端同仓（同一 repo 出多端产品） | 平台不适用 | `DEPRECATED` | N/A | 平台不适用，不作为目标能力 |
| 2.1-6 | 启动品牌动效（无解码器） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.1-7 | 壁纸 / 主题色 / 动态取色 | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.1-8 | 私密空间（2.5s 内 5 连击解锁） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |

### 4.2 分类/列表/筛选（6 项）

| 编号 | 能力 | 矩阵状态 | 台账层级 | 判定 | 判定依据 |
|---|---|---|---|---|---|
| 2.2-1 | 分类列表 + 分页 | 待验证 | `WIRED` | OPEN | 实现与调用链齐，缺真机/真实服务证据 |
| 2.2-2 | 站源自带筛选器（filters） | 只有底层 | `CORE_ONLY` | OPEN | 只有底层能力，无生产入口 |
| 2.2-3 | 筛选值编码（type4 `ext=base64url`、type1 `f=extend`） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.2-4 | 分页翻页 + 条目聚焦预览 | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.2-5 | 分类与搜索共用网格（"EXPLORE THE LIBRARY"） | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.2-6 | 观看历史页（续播 / 删除 / 清空） | 已完整实现 | `AUTOMATED_TESTED` | PASS(矩阵) | 实现+自动化测试；真机/真实服务未经本轮复核 |

### 4.3 搜索（8 项）

| 编号 | 能力 | 矩阵状态 | 台账层级 | 判定 | 判定依据 |
|---|---|---|---|---|---|
| 2.3-1 | 跨源并发搜索 + 结果汇总 | 已完整实现 | `AUTOMATED_TESTED` | PASS(矩阵) | 实现+自动化测试；真机/真实服务未经本轮复核 |
| 2.3-2 | 关键词按站点语言翻译 | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.3-3 | 搜索线路筛选 + 搜索历史 | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.3-4 | 手机扫码输入搜索词（局域网网页） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.3-5 | 音乐 / 字幕 / TMDB 目录检索 | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.3-6 | 搜索线程数 / 超时可配 | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.3-7 | 单站失败跳过（聚合韧性） | 已完整实现 | `AUTOMATED_TESTED` | PASS(矩阵) | 实现+自动化测试；真机/真实服务未经本轮复核 |
| 2.3-8 | 车机 / 无 UI 搜索（BrowseSearch） | 平台不适用 | `DEPRECATED` | N/A | 平台不适用，不作为目标能力 |

### 4.4 详情/线路/选集（9 项）

| 编号 | 能力 | 矩阵状态 | 台账层级 | 判定 | 判定依据 |
|---|---|---|---|---|---|
| 2.4-1 | 详情页 + 多线路（flag） | 已完整实现 | `DEVICE_TESTED` | PARTIAL | 2067 真机线路显示 夸父原·1/夸父智·1/嘟嘟无限·1，3 条顺序与站源一致（e_w1b_line_names_2067.png）；选集点击两次复现无响应→D-013 |
| 2.4-2 | 选集网格 + 倒序 | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.4-3 | 换源保持同名剧集（seamless） | 待验证 | `WIRED` | OPEN | 实现与调用链齐，缺真机/真实服务证据 |
| 2.4-4 | 详情空 → 同名搜索兜底 | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.4-5 | 播放中返回显示迷你详情 | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.4-6 | 原源缺失自动全网搜索 | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.4-7 | 详情页选集下载入口 | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.4-8 | 剧中剧链接协议 `[a=cr:{…}/]` | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.4-9 | 磁力播放页（jlibtorrent） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |

### 4.5 播放器核心（18 项）

| 编号 | 能力 | 矩阵状态 | 台账层级 | 判定 | 判定依据 |
|---|---|---|---|---|---|
| 2.5-1 | 双播放引擎可切换 ↔播放器 | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.5-2 | 定制 media3 + 自定义 RenderersFactory | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.5-3 | 硬解 / 软解 / 解码模式 ↔播放器 | 只有UI | `UI_ONLY` | OPEN | 只有界面，无底层 |
| 2.5-4 | 原生解码器包（ffmpeg / av1 / vp9） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.5-5 | 4K HDR 隧道模式 ↔播放器 | 只有UI | `UI_ONLY` | OPEN | 只有界面，无底层 |
| 2.5-6 | 倍速（含长按临时倍速）↔播放器 | 待验证 | `WIRED` | OPEN | 实现与调用链齐，缺真机/真实服务证据 |
| 2.5-7 | 音轨切换 ↔播放器 | 待验证 | `WIRED` | OPEN | 实现与调用链齐，缺真机/真实服务证据 |
| 2.5-8 | 字幕（内嵌 / 外挂 / 样式 / 字体 / 在线搜索）↔播放器 | 只有UI | `UI_ONLY` | OPEN | 只有界面，无底层 |
| 2.5-9 | 次字幕 + 主/次字幕独立毫秒偏移 | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.5-10 | 字幕全文 / 转写 | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.5-11 | 画面比例 / 缩放 ↔播放器 | 待验证 | `WIRED` | NOT TESTED | 比例四档切换存在；真机未验证 |
| 2.5-12 | 画质特效 / 音效（EQ、预设） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.5-13 | 运动补偿 / 插帧 | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.5-14 | 蓝光原盘菜单（ISO / BD-J / 章节 / 版本） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.5-15 | 弹幕显示（含设置项 30+） ↔播放器 | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.5-16 | DRM（ClearKey 本地 + 远程 license） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.5-17 | 网页内播放回退 + Cloudflare 验证 ↔播放器 | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.5-18 | TVBus P2P 直播源 | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |

### 4.6 播放周边（13 项）

| 编号 | 能力 | 矩阵状态 | 台账层级 | 判定 | 判定依据 |
|---|---|---|---|---|---|
| 2.6-1 | 播放记录 / 续播 ↔播放器 | 待验证 | `WIRED` | NOT TESTED | 续播接线（player_view.dart:520-527）；阶段 C 无一次成功起播，真机证据缺 |
| 2.6-2 | 记录随源地址迁移（换地址整体搬） | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.6-3 | 自动下一集 ↔播放器 | 待验证 | `WIRED` | OPEN | 实现与调用链齐，缺真机/真实服务证据 |
| 2.6-4 | 预加载 / 无缝换集（含解码器预热） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.6-5 | 播放错误重试 / 自动换源 / 换解析器 ↔播放器 | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.6-6 | 画中画 / 后台播放（0/1/2 三态） ↔播放器 | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.6-7 | 投屏接收（DLNA DMR） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.6-8 | 投屏发送 + 扫码网页直投（`/cast/<token>`） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.6-9 | 锁屏 / 返回拦截（播放页）↔播放器 | 已完整实现 | `AUTOMATED_TESTED` | PASS(矩阵) | 实现+自动化测试；真机/真实服务未经本轮复核 |
| 2.6-10 | 片头片尾跳过（记忆 + 上限） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.6-11 | 播放状态快照跨引擎迁移（mpv↔EXO） | 平台不适用 | `DEPRECATED` | N/A | 平台不适用，不作为目标能力 |
| 2.6-12 | 触控手势（seek / 亮度 / 音量） ↔播放器 | 已完整实现 | `AUTOMATED_TESTED` | PASS(矩阵) | 实现+自动化测试；真机/真实服务未经本轮复核 |
| 2.6-13 | 离线下载（Range 续传 + HLS 分片合成 + AES-128） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |

### 4.7 直播（11 项）

| 编号 | 能力 | 矩阵状态 | 台账层级 | 判定 | 判定依据 |
|---|---|---|---|---|---|
| 2.7-1 | 直播源解析（JSON / M3U / TXT） | 只有底层 | `CORE_ONLY` | OPEN | 只有底层能力，无生产入口 |
| 2.7-2 | Kodi / VLC 兼容字段 + `#KODIPROP:inputstream.adaptive.*` | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.7-3 | 分组 / 收藏组置顶 | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.7-4 | 数字键换台（含频道号环绕） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.7-5 | EPG 节目单（XMLTV / 6h 缓存 / gzip / 别名匹配） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.7-6 | 回看 / Catchup 模板引擎（PLTV 7 天预设） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.7-7 | 时移（直播伪造成 1s 滑动窗口 + 重取直链） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.7-8 | 直播弹幕实时订阅 | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.7-9 | 直播插件运行时（登录 jar / Cookie 注入 / 重定向） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.7-10 | 直播 Tab 内搜索 / 加载态 / 失败提示 | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.7-11 | 播完自动下一节目 | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |

### 4.8 订阅与站源导入（13 项）

| 编号 | 能力 | 矩阵状态 | 台账层级 | 判定 | 判定依据 |
|---|---|---|---|---|---|
| 2.8-1 | 订阅加载（Base64 / 加密 JSON / 2423 解密） | 已完整实现 | `AUTOMATED_TESTED` | PASS(矩阵) | 实现+自动化测试；真机/真实服务未经本轮复核 |
| 2.8-2 | 图片马（image envelope：`**` 标记 + 尾部 base64） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.8-3 | HTML 错误页识别（明确报错"返回网页不是配置"） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.8-4 | BOM 剥离 / 控制字符转义 / normalize | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.8-5 | 多仓 `urls` 目录递归 | 已完整实现 | `AUTOMATED_TESTED` | PASS(矩阵) | 实现+自动化测试；真机/真实服务未经本轮复核 |
| 2.8-6 | 站源去重 | 已完整实现 | `AUTOMATED_TESTED` | PASS(矩阵) | 实现+自动化测试；真机/真实服务未经本轮复核 |
| 2.8-7 | 订阅身份指纹（origin + spider + 声明 md5） | 已完整实现 | `AUTOMATED_TESTED` | PASS(矩阵) | 实现+自动化测试；真机/真实服务未经本轮复核 |
| 2.8-8 | 单文件站源（导入 / 读取 / 移除） | 已完整实现 | `AUTOMATED_TESTED` | PASS(矩阵) | 实现+自动化测试；真机/真实服务未经本轮复核 |
| 2.8-9 | 订阅地址变更迁移（收藏/历史跟着搬） | 待验证 | `AUTOMATED_TESTED` | PASS | D-REPAIR-3: subscription_ids 稳定 id + rebind/detach + 15 例真实 store 测试；订阅页改绑入口 5df297a |
| 2.8-10 | 局域网配置投送（手机推配置给电视） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.8-11 | 自建地址识别（防自引用递归） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.8-12 | 剪贴板导入 / 文本导入 | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.8-13 | 远程刷新触发（`/action?do=refresh`） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |

### 4.9 站源运行时（12 项）

| 编号 | 能力 | 矩阵状态 | 台账层级 | 判定 | 判定依据 |
|---|---|---|---|---|---|
| 2.9-1 | JAR / DEX 站源（`csp_*`） | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.9-2 | JS / QuickJS 站源（`.js`） | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.9-3 | Python 站源（`.py`） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.9-4 | Node 站源（`node:` 前缀） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.9-5 | 运行时插件化（同签名 APK + sha256 + ABI + DEX 头校验） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.9-6 | 站源沙箱（sandbox profile 包裹外部进程） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.9-7 | Apple 侧 JVM + Android API 影子层（223 java） | 平台不适用 | `DEPRECATED` | N/A | 平台不适用，不作为目标能力 |
| 2.9-8 | 插件 Dialog 样式补偿层（反射改写第三方窗口） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.9-9 | 数据型插件适配器矩阵（`csp_*` → `*-v1`） | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.9-10 | 站源代理 / 反代（`proxy://`） | 已完整实现 | `CORE_ONLY` | OPEN | proxy:// 无分派：仅 _looksLikeUnsupportedPan（catvod_repository.dart:1380），矩阵原判「已完整实现」不成立 |
| 2.9-11 | JS crypto 桥（AES / MD5 / SHA） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.9-12 | Spider SPI 统一接口（home/category/detail/search/player/live/proxy/action/danmaku） | 已完整实现 | `AUTOMATED_TESTED` | PASS(矩阵) | 实现+自动化测试；真机/真实服务未经本轮复核 |

### 4.10 网盘与账号（8 项）

| 编号 | 能力 | 矩阵状态 | 台账层级 | 判定 | 判定依据 |
|---|---|---|---|---|---|
| 2.10-1 | 网盘 provider 覆盖（≥4 家） | 部分实现 | `CORE_ONLY` | BLOCKED | provider 识别+拒绝分派已实现（pan_provider.dart, 30 单测）；百度/UC 无真实 Provider；夸克缺账号 |
| 2.10-2 | 二维码登录统一抽象（start → poll → complete） | 只有底层 | `WIRED` | PARTIAL | quark_tv_login_view.dart:61 / aliyun_qr_login_view.dart:116 读 provider；2063 真机 startAuth ok qr.len=4860；扫码后授权闭环未验证 |
| 2.10-3 | 凭据安全存储 | 已完整实现 | `AUTOMATED_TESTED` | PASS(矩阵) | 实现+自动化测试；真机/真实服务未经本轮复核 |
| 2.10-4 | 云盘文件浏览（folder/video/audio/subtitle…） | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.10-5 | 云盘流播放（包装成本地 HTTP / 传输跟踪 + 按需 remux） | 待验证 | `CORE_ONLY` | BLOCKED | 无云盘流播放实现；_playQuark 仅接受 quark:// |
| 2.10-6 | 本地重封装（mkv → mp4 / HLS） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.10-7 | 直链 / Range / 反代取流 | 待验证 | `CORE_ONLY` | NOT TESTED | 仅 Range 探针 catvod_repository.dart:1084（bytes=0-1）；无真实 CDN 206 证据 |
| 2.10-8 | 账号 Cookie / Authorization 透传与复用 | 待验证 | `WIRED` | PARTIAL | Aliyun/OAuth 头在 aliyun_pan.dart:103-106；未贯通到播放器请求 |

### 4.11 数据（11 项）

| 编号 | 能力 | 矩阵状态 | 台账层级 | 判定 | 判定依据 |
|---|---|---|---|---|---|
| 2.11-1 | 播放历史（写入 / 读取 / 过期 / 清理） | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.11-2 | 收藏（多类型条目） | 只有底层 | `DEVICE_TESTED` | PARTIAL | 11087ae 详情页收藏入口；真机 result=added/removed + scope=sub_mwn83zvk_1；但无用户可见反馈→D-014 |
| 2.11-3 | 备份（gzip `.tv` / 保留 7 份轮转） | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.11-4 | 备份 schema 兼容（v0/v1 + JSON 注释剥离） | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.11-5 | 局域网同步（mode 0/1/2 + force 覆盖） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.11-6 | WebDAV 云同步（含订阅同步） | 待验证 | `REAL_SERVICE_TESTED` | PARTIAL | PC 最小 WebDAV 真实 PROPFIND/MKCOL/PUT 通过（dav_requests.log）；双端并发冲突 BLOCKED |
| 2.11-7 | 键级云同步（注册 + 3s 去抖 + 账号 adopt） | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.11-8 | 删除 / 墓碑传播 | 部分实现 | `AUTOMATED_TESTED` | PARTIAL | dcade09 修复导入后重载；tombstone_cross_device_test 5 例；purgeConfirmed 需>1 设备且无双设备真机 |
| 2.11-9 | 本地 DB 结构（Room 7 表 / version 36） | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.11-10 | 配置原子写（单线程 writer + PointerSnapshot） | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.11-11 | 数据导入 / 导出入口集（12 个 link 动作，含清空与恢复） | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |

### 4.12 设置与工具（13 项）

| 编号 | 能力 | 矩阵状态 | 台账层级 | 判定 | 判定依据 |
|---|---|---|---|---|---|
| 2.12-1 | 全局设置持久化 + 范围校验 | 存在缺陷 | `AUTOMATED_TESTED` | PARTIAL | 2407b05 进度 clamp（时长/12h 上限）+ playback_position_range_test 7 例；真机未验证 |
| 2.12-2 | 设置项规模与备份白名单分离（70 键） | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.12-3 | 诊断日志环形缓冲 | 已完整实现 | `AUTOMATED_TESTED` | PASS(矩阵) | 实现+自动化测试；真机/真实服务未经本轮复核 |
| 2.12-4 | 远程日志（8 位 code + 游标增量分页） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.12-5 | 内置 HTTP 服务群（多处理器 + 端口自适应） | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.12-6 | 手机遥控（`/remote/key` + 实时进度） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.12-7 | 局域网扫码输入（token / TTL / CSRF 三重校验） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.12-8 | 更新系统（4 条 feed + APK 四重校验） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.12-9 | 应用内更新 / 更新中心 | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.12-10 | RFC 8484 DoH + 反 DNS 污染 | 只有底层 | `CORE_ONLY` | OPEN | 只有底层能力，无生产入口 |
| 2.12-11 | 广告过滤（下沉到 WebView 请求层） | 只有底层 | `CORE_ONLY` | OPEN | 只有底层能力，无生产入口 |
| 2.12-12 | 图片解码内存预算（像素上限 + targetWidth） | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.12-13 | 外置运行时模块管理页 | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |

### 4.13 自动化与智能辅助（8 项）

| 编号 | 能力 | 矩阵状态 | 台账层级 | 判定 | 判定依据 |
|---|---|---|---|---|---|
| 2.13-1 | 解析器并发竞速（type 4，先成功者胜） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.13-2 | 播放失败自动换源 / 换解析器 ↔播放器 | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.13-3 | 解码器预热 / 预加载调度 | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.13-4 | 单文件站源类型自动识别（JS / Python） | 已完整实现 | `AUTOMATED_TESTED` | PASS(矩阵) | 实现+自动化测试；真机/真实服务未经本轮复核 |
| 2.13-5 | 插件自动适配迁移（未知插件保留原宿主） | 部分实现 | `WIRED` | OPEN | 已接线但链路不完整 |
| 2.13-6 | 引擎降级链（mpv→EXO / DRM 失败回退） | 平台不适用 | `DEPRECATED` | N/A | 平台不适用，不作为目标能力 |
| 2.13-7 | 扫码导入（配置 / 站源 / 配对） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |
| 2.13-8 | 码率 / 缓冲自适应（`keepsUp` + 缓冲计划） | 尚未实现 | `NOT_DESIGNED` | OPEN | 无实现（矩阵判据） |

## 2. 台账层级统计（合计 = 138）

| 层级 | 数量 |
|---|---|
| `NOT_DESIGNED` | 63 |
| `WIRED` | 38 |
| `AUTOMATED_TESTED` | 18 |
| `CORE_ONLY` | 8 |
| `DEPRECATED` | 5 |
| `UI_ONLY` | 3 |
| `DEVICE_TESTED` | 2 |
| `REAL_SERVICE_TESTED` | 1 |
| **合计** | **138** |

> 矩阵自身的 8 类统计（已完整实现 17 / 部分实现 31 / 只有UI 3 / 只有底层 6 / 尚未实现 63 / 存在缺陷 1 / 平台不适用 5 / 待验证 12 = 138）保持不变，见矩阵 §3。

## 3. 变更记录（本轮有证据的 14 条）

| 编号 | 矩阵状态 | 台账层级 | 判定 | 依据与出处 |
|---|---|---|---|---|
| 2.4-1 | 已完整实现 | `DEVICE_TESTED` | PARTIAL | 2067 真机线路显示 夸父原·1/夸父智·1/嘟嘟无限·1，3 条顺序与站源一致（e_w1b_line_names_2067.png）；选集点击两次复现无响应→D-013 |
| 2.10-1 | 部分实现 | `CORE_ONLY` | BLOCKED | provider 识别+拒绝分派已实现（pan_provider.dart, 30 单测）；百度/UC 无真实 Provider；夸克缺账号 |
| 2.10-2 | 只有底层 | `WIRED` | PARTIAL | quark_tv_login_view.dart:61 / aliyun_qr_login_view.dart:116 读 provider；2063 真机 startAuth ok qr.len=4860；扫码后授权闭环未验证 |
| 2.10-5 | 待验证 | `CORE_ONLY` | BLOCKED | 无云盘流播放实现；_playQuark 仅接受 quark:// |
| 2.10-7 | 待验证 | `CORE_ONLY` | NOT TESTED | 仅 Range 探针 catvod_repository.dart:1084（bytes=0-1）；无真实 CDN 206 证据 |
| 2.10-8 | 待验证 | `WIRED` | PARTIAL | Aliyun/OAuth 头在 aliyun_pan.dart:103-106；未贯通到播放器请求 |
| 2.11-2 | 只有底层 | `DEVICE_TESTED` | PARTIAL | 11087ae 详情页收藏入口；真机 result=added/removed + scope=sub_mwn83zvk_1；但无用户可见反馈→D-014 |
| 2.11-6 | 待验证 | `REAL_SERVICE_TESTED` | PARTIAL | PC 最小 WebDAV 真实 PROPFIND/MKCOL/PUT 通过（dav_requests.log）；双端并发冲突 BLOCKED |
| 2.11-8 | 部分实现 | `AUTOMATED_TESTED` | PARTIAL | dcade09 修复导入后重载；tombstone_cross_device_test 5 例；purgeConfirmed 需>1 设备且无双设备真机 |
| 2.8-9 | 待验证 | `AUTOMATED_TESTED` | PASS | D-REPAIR-3: subscription_ids 稳定 id + rebind/detach + 15 例真实 store 测试；订阅页改绑入口 5df297a |
| 2.9-10 | 已完整实现 | `CORE_ONLY` | OPEN | proxy:// 无分派：仅 _looksLikeUnsupportedPan（catvod_repository.dart:1380），矩阵原判「已完整实现」不成立 |
| 2.12-1 | 存在缺陷 | `AUTOMATED_TESTED` | PARTIAL | 2407b05 进度 clamp（时长/12h 上限）+ playback_position_range_test 7 例；真机未验证 |
| 2.6-1 | 待验证 | `WIRED` | NOT TESTED | 续播接线（player_view.dart:520-527）；阶段 C 无一次成功起播，真机证据缺 |
| 2.5-11 | 待验证 | `WIRED` | NOT TESTED | 比例四档切换存在；真机未验证 |

## 4. 与历史文档的关系

- 矩阵（`0ba6a26`）继续作为**历史统计与逐项证据的来源**，不修改其数字。
- 本台账是**唯一主记录**：其余阶段文档只通过 `2.x-y` 编号引用，不再各自形成统计口径。
- 与 `MAZHA_HISTORICAL_DEBT_REGISTER.md` 的对应：`OPEN/BLOCKED/NOT TESTED` 的条项在债务总账里都有 `D-xxx` 记录。
- 与 `MAZHA_BLOCKED_AND_UNVERIFIED_REGISTER.md` 的对应：`BLOCKED`/`NOT TESTED` 的验收条件在该文件里逐条写明。
