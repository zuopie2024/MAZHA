# SOURCE-P2-07 / 48 站源真实 HLS 能力与播放链路只读审计

- 审计日期：2026-11-11
- 审计性质：只读（未改生产代码、未改测试代码、未构建 APK、未安装 APK、未提交代码）
- 审计对象：当前有效订阅配置中的 **48 个点播站源 + 6 个直播源**（直播源不计入 48）
- 报告版本：v1（首轮，含观测上限说明与可复现证据清单）

---

## 1. 基线与审计环境

| 项 | 值 |
|---|---|
| 分支 | `main` |
| HEAD | `d639a368890aa2e67502e06956ff6b26b75adf95`（= 代码 `7935ad3` + 文档 `d639a36`） |
| 工作区 | `git status --porcelain` 为空（审计开始时） |
| 祖先提交 | `7935ad3` / `d639a36` / `87466b4` / `02a1390` 均 `git merge-base --is-ancestor` = 0 |
| APK | `17,069,663 B` / `6CA5FEDFCB4870AEEE5C183DCE4AD3BAFEF79465647E38CEFB6B549BFE844BCB` |
| 设备 | SM-W9025 / Android 15 / `versionName=0.1.0` / `lastUpdateTime=2026-11-11 11:09:27` |
| 宿主机 | Windows，JDK 17，Python 3，`curl.exe` |
| 探测方式 | ① 应用自带的启动探针（`CatVodEngine.probeSites`，只在冷启动跑一次）② 真机 UI 播放 ③ 宿主机/设备 `curl` 直取清单与分片 |

### 1.1 当前有效订阅的确认（不是沿用旧 CSV）

订阅入口已从 `http://www.xn--sss604efuw.cc/tv` 变为**导航页**（200 / `text/html` / 13,379 B），不再是 JPEG 伪装订阅。该页给出的备用地址中
`https://cdn09022024.gitlink.org.cn/api/v1/repos/xxooo/in/raw/in.bmp` 返回 **19,951 B、`FF D8 FF E0`（JPEG）**，
与设备当前配置同源；EOI（`FF D9`）位于偏移 **2399**，其后为 base64 载荷。

解码结果（`tools/decode_current_subscription.py`）：

```
source=sub_raw.bin bytes=19951
decoded_chars=12245 dropped_comment_lines=3
sites=48 lives=6 parses=0
searchable=1 count=31   quick_search=1 count=24   filterable=1 count=0   has_ext=30
distinct_api=38 shared_api=4
  csp_BiliGuard x7 | drpy2.min.js x3 | csp_T4Guard x2 | csp_S_zpsGuard x2
```

**指纹双证**（`tools/config_probe.dart` 调真实实现 `fingerprintOf(config, disabledSites: {'seed'})`）：

```
fp_all      = fp2:caa8f73927f82eec8974a3ad47428ecd
fp_effective= fp2:caa8f73927f82eec8974a3ad47428ecd.9032d8ac0dc3b8187ef620096ed412b0
enabled_sites=47   same_content=true
```

设备日志 `AGG config ver=fp2:caa8f73927f82eec8974a3ad47428ecd.9032d8ac0dc3b8187ef620096ed412b0 sites=48 enabled_sites=47`
与本轮重新解码的配置**完全一致** → 本报告描述的 48 站就是设备当前生效的 48 站。

---

## 2. 48 个站源完整清单

字段来源：当前配置文件（`sub_sites.csv`）+ 本轮启动探针（`probe_sites.csv`）+ 手工取证（`EVIDENCE`）。
`type` 全部为 3（点播），无 type 0/1 混入；6 个直播源（`lives`）单列，不计入 48。

| # | site_key | 名称 | api | 聚合 | home | search | detail | player | 等级 | 资源形态 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 点我切源 | 豆豆┃片单 <兼容安卓4> | csp_DouDouGuard | - | PASS | PARTIAL | FAIL | NOT_APPLICABLE | E0 | 未取得 |
| 2 | MDrive | 🗂我的云盘┃配置 | csp_MyDriveGuard | Y | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 3 | 玩偶 | 👽玩偶哥哥┃4K弹幕 | csp_WoGGGuard | Y | PASS | PASS | PARTIAL | FAIL | E4 | HLS/TS (+cloud-drive dependency) |
| 4 | YGP | 🚀荐影┃预告片 | csp_YGPGuard | - | FAIL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 5 | MTV1 | 🎙️易听┃音乐 | csp_MusicGuard | - | PASS | PARTIAL | PASS | PARTIAL | E0 | 未取得 |
| 6 | seed | 💡聚剧┃四盘 | csp_SeedhubGuard | Y | PASS | PARTIAL | FAIL | NOT_APPLICABLE | E0 | 未取得 |
| 7 | 光影 | 🌞光影┃不卡 | csp_T4Guard | Y | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E3 | HLS/TS |
| 8 | 厂长 | 📔厂长┃不卡 | csp_NewCzGuard | Y | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 9 | 海绵 | 🐬海绵┃不卡 | csp_HmysGuard | Y | PASS | PARTIAL | PASS | PARTIAL | E4 | cloud-drive direct (not HLS via proxy) |
| 10 | 立播 | 🌟立播┃不卡 | csp_LibvioGuard | Y | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 11 | 瓜子 | 👀瓜子┃不卡 | csp_AppgzGuard | Y | PASS | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 12 | 比特 | 🍄比特┃不卡 | csp_BttwooGuard | Y | PARTIAL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 13 | 糯米 | 🍓糯米┃秒播 | csp_NmyswvGuard | Y | NOT_TESTED | NOT_TESTED | NOT_TESTED | NOT_TESTED | E0 | 未取得 |
| 14 | 文采 | 💮文采┃秒播 | csp_JpysGuard | Y | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 15 | 奶酪 | 🧀奶酪┃秒播 | csp_T4Guard | Y | PASS | PASS | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 16 | 热播 | 📺热播┃多线 | csp_AppTTGuard | Y | FAIL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 17 | 风云 | ☁️风云┃多线 | csp_FyGuard | Y | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 18 | 视界 | 🌸茉莉┃多线 | csp_App99Guard | Y | PASS | PASS | PASS | PARTIAL | E4 | HLS/TS |
| 19 | 剧圈 | 🐻剧圈┃多线 | csp_AppSxGuard | Y | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 20 | 荐片 | 🥝荐片┃多线 | csp_JPJGuard | Y | PASS | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 21 | 奥特 | 🏝奥特┃多线 | csp_AueteGuard | Y | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 22 | 新6V | 🧲新6V┃磁力 | csp_SixVGuard | Y | PASS | FAIL | PASS | PARTIAL | E0 | 未取得 |
| 23 | AiDj | ❤️AI剧┃弹幕 | csp_AiDjGuard | Y | PASS | FAIL | PASS | PARTIAL | E0 | 未取得 |
| 24 | Dm84 | 🚌巴士┃动漫 | csp_Dm84Guard | Y | PASS | PARTIAL | PASS | PARTIAL | E4 | MP4 direct (progressive) |
| 25 | 看球 | ⚽八八┃看球 | csp_KanqiuGuard | - | PASS | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 26 | 多多 | 🏀多多┃回放 | csp_DoubaoGuard | - | PASS | PARTIAL | PASS | FAIL | E0 | 未取得 |
| 27 | 吃瓜 | 🏐吃瓜┃看球 | csp_LiveGzGuard | - | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 28 | alllive | 🎮一直播┃直播 | csp_AllliveGuard | - | PASS | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 29 | MTV | 🎶明星┃MV | csp_BiliGuard | - | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 30 | 有声小说 | 🎧有声┃小说 | csp_YueTingGuard | - | PASS | FAIL | PASS | PARTIAL | E0 | 未取得 |
| 31 | Aid | 🚑急救┃教学 | csp_FirstAidGuard | - | PARTIAL | PARTIAL | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 32 | 虎牙js | 🐯虎牙┃直播 | drpy2.min.js | Y | PASS | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 33 | 斗鱼js | 🐟斗鱼┃直播 | drpy2.min.js | Y | PASS | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 34 | ZPan | 🎈盘搜┃四盘 | csp_S_zpsGuard | Y | PASS | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 35 | JPan | 🦋易搜┃四盘 | csp_S_zpsGuard | Y | PASS | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 36 | YpanSo | 🐌盘她┃夸父 | csp_YpanSoGuard | Y | PARTIAL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 37 | BpanSo | 🐞盘他┃嘟嘟 | csp_BpanSoGuard | Y | PARTIAL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 38 | 抠搜 | 🌶️抠抠┃搜搜 | csp_KkSsGuard | Y | PASS | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 39 | UC | 🌈优汐┃搜搜 | csp_UuSsGuard | Y | BLOCKED | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 40 | Bili | 🅱哔哔合集┃弹幕 | csp_BiliGuard | Y | PARTIAL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 41 | Biliych | 🅱哔哔演唱会┃弹幕 | csp_BiliGuard | - | PARTIAL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 42 | dr_兔小贝 | 📚儿童┃启蒙 | drpy2.min.js | - | PASS | PARTIAL | PASS | PARTIAL | E0 | 未取得 |
| 43 | 少儿教育 | 📚少儿┃教育 | csp_BiliGuard | - | PARTIAL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 44 | 小学课堂 | 📚小学┃课堂 | csp_BiliGuard | - | PARTIAL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 45 | 初中课堂 | 📚初中┃课堂 | csp_BiliGuard | - | PARTIAL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 46 | 高中教育 | 📚高中┃课堂 | csp_BiliGuard | - | PARTIAL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 47 | push_agent | 🛴手机┃推送 | csp_PushGuard | - | PASS | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |
| 48 | cc | 请勿信视频中任何广告 | csp_XPathGuard | Y | FAIL | NOT_APPLICABLE | NOT_APPLICABLE | NOT_APPLICABLE | E0 | 未取得 |

### 2.1 运行依赖分类

| 依赖 | 站源数 | 说明 |
|---|---|---|
| Java Guard（`csp_*Guard` / `*Guard`，跑在 `spider.jar`/guard 里） | 40 | 主流形态 |
| drpy2 JS（`drpy2.min.js`） | 3 | 虎牙js、斗鱼js、dr_兔小贝 |
| 子类/特殊（`csp_XPathGuard`、`csp_KkSsGuard` 等） | 5 | 抠搜、cc、瓜子等 |
| 网盘类（`ext` 含 `Cloud-drive`） | 5 | UC、YpanSo、BpanSo、MDrive、立播 → 需登录态 |

### 2.2 声明能力

- `searchable=1`：31 站；其中**同时**在聚合白名单 `kAggregateFirstBatch`（12 键）里的只有 12 站，扣除质量隔离（`新6V`、`AiDj`）后**实际参与聚合搜索 = 8–10 站**。
- `quickSearch=1`：24 站；`filterable=1`：**0 站**（全部不支持筛选）。
- 有 `ext` 自定义参数：30 站；其中 19 站 `ext` 为 JSON。

> **关键结构性事实**：普通用户的"聚合搜索 → 播放"链路只能触达白名单内的 8–10 站；
> 其余 38+ 站只有在"换源 / 分站浏览"里才能被点到。这直接决定了本轮能拿到的真实证据上限。

---

## 3. 各站源运行与播放 URL 获取情况

### 3.1 应用自带探针（唯一可以不额外加压的全站探测）

冷启动一次，`PROBE_SUMMARY tested=48 pass=23 partial=10 blocked=11 fail=4 busy=0 busy_stages=0 elapsed_ms=123812`。

| 阶段 | PASS | PARTIAL | BLOCKED | FAIL | NOT_APPLICABLE | NOT_TESTED |
|---|---|---|---|---|---|---|
| home | 23 | 10 | 11 | 3 | 0 | 1 |
| category | 13 | 3 | 0 | 4 | 27 | 1 |
| search | 3 | 8 | 0 | 3 | 33 | 1 |
| detail | 9 | 1 | 0 | 2 | 35 | 1 |
| player | 0 | 8 | 0 | 2 | 37 | 1 |

`player` 阶段的 8 个 PARTIAL 里，只有 **4 站**带 `PLAY_URL_RETURNED=true`：
`视界`、`dr_兔小贝`、`新6V`、`AiDj`；其余 `PLAY_URL_RETURNED=false`（返回了 playerContent 但没有可播 URL）。

- `home` 的 11 个 BLOCKED **不是"站源已死"**，而是探针的 8 s 预算到点（`exception_type` 为超时类，`note` 为空）；`光影` 本轮 home 被判 BLOCKED，但同一构建下真实播放是通的（见 §5）——**探针 BLOCKED ≠ 不可用**。
- `糯米` 全阶段 `NOT_TESTED`，`exception_message` 为 `实例化失败`（整站不可用，非网络问题）。

### 3.2 真机播放（唯一能拿到"真实播放 URL 与容器"的路径）

本轮在设备上实际起播的站源：

| 站源 | 结果 | 证据 |
|---|---|---|
| 视界（App99Guard / 茉莉多线） | **起播成功**，1920×1080，连续播放 5 分钟以上，拖动后继续 | `play_1.log`、`playback_*.log`、`ui_*.png` |
| 玩偶（WoGGGuard） | **起播成功**（TS 分片 328 KB–2.1 MB 经代理）；另一部片 `Source error`（依赖网盘/授权） | `play_2.log`、`play_guangying.log` |
| 海绵（HmysGuard） | **起播成功**，3840×2160 / 32:59，`host=dl-c-zb-u.drive.quark.cn`（网盘直链，非 HLS 代理） | `play_3.log` |
| Dm84（Dm84Guard / 巴士动漫） | **起播成功**，MP4 直链 206，1920×1080 / 23:49 | `b22a_playback_dm84_mp4.log`（同日 S1 构建回归） |
| 光影（T4Guard） | 清单与分片取证完成（E3），本轮**未再上机起播** | `m_guangying_*.m3u8`、`seg_guangying_*` |

其余 43 站在本轮**没有取得播放 URL**，原因见 §9。

### 3.3 **观测上限（必须明说）**

当前 release 构建**不打印播放 URL**：

- Dart 侧只有 `PLAYER page create site=… id.len=…`、`PLAYER flag=… url.len=…`，**没有 URL 本体**；
- 代理侧只打印 `PROXY hls status=… in=… out=… base=<host>`、`PROXY media status=… ct=… len=…`，**只有主机名与字节数**；
- `SOURCE_03_B` 这类明细日志在 release 里被 `debugPrint` 过滤，不出现在 logcat。

因此："48 站每站都取出 master/variant/分片标签"在本构建下**做不到**——
除非改代码加日志（本轮禁止）或开 debug 构建（本轮禁止）。
本报告对做不到的部分一律标 `E0`，**不用 200 冒充 E2，不用清单冒充起播**。

---

## 4. HLS 形态分布（已测资源）

| 形态 | 站源 | 证据 |
|---|---|---|
| Master + 单 Variant + Media（相对 URI） | 视界 | master 97 B / 1 条 `EXT-X-STREAM-INF`（`BANDWIDTH=800000,RESOLUTION=1920x1080`）→ `3000k/hls/mixed.m3u8`（相对路径）27,002 B / 496 个 `.ts` |
| 单 Media Playlist（无 master） | 光影 | 560,196 B / 3,374 个 `.ts`（2.0 s），**绝对 URL 且跨 Host**（`v14.wsyzym3u8.com` → `v14.wsyzyts.vip`，带 `?sign=`） |
| Media Playlist（分片经代理流式） | 玩偶 | `PROXY media … ct=video/mp2t len=328812…2111052`，无 master 观测（release 不打印 URL） |
| 非 HLS（MP4 直链） | Dm84 | `PLAY probe … 206 video/mp4` → `PLAYER init ok 1920x1080` |
| 非 HLS（网盘直链） | 海绵 | `url.len=0` → 播放器解析出 `drive.quark.cn` 直链，4K 起播 |

- **多码率**：视界 master 只声明 1 条 variant（800 kbps），**没有多码率自适应**；光影无 master。
- **独立音轨 / 字幕轨**：三份清单里 **`EXT-X-MEDIA` 出现 0 次**（我的解析器早期版本把 `EXT-X-MEDIA-SEQUENCE` 误计入，已修正；修正后为 0）。
- **直播清单**：6 个直播源不在本轮 48 站内；48 站全部是 VOD（`EXT-X-PLAYLIST-TYPE:VOD` + `EXT-X-ENDLIST`）。

---

## 5. TS / fMP4 / AES-128 / SAMPLE-AES 实际出现情况

| 项 | 出现次数（已测 5 站） | 证据 |
|---|---|---|
| MPEG-TS | **3**（视界、光影、玩偶） | 分片首字节 `0x47`；`Content-Type: video/mp2t`；`PROXY media … ct=video/mp2t` |
| fMP4 / `EXT-X-MAP` | **0** | 三份清单 `EXT-X-MAP` 计数 = 0；分片后缀全为 `.ts` |
| `EXT-X-BYTERANGE` | **0** | 三份清单计数 = 0 |
| AES-128（`EXT-X-KEY:METHOD=AES-128`） | **0** | 三份清单 `EXT-X-KEY` 计数 = 0 |
| SAMPLE-AES | **0** | 同上；`key_methods=[]` |
| `EXT-X-SESSION-KEY` | **0** | 计数 = 0 |
| `EXT-X-PART` / `PRELOAD-HINT` / `RENDITION-REPORT` | **0** | 计数 = 0 |
| `EXT-X-DISCONTINUITY` | 5（仅视界 variant） | 影响不大：分段不连续但仍是同一 TS 序列 |
| MP4（非 HLS） | 1（Dm84） | 直链 progressive |

**结论：在能拿到真实清单的样本里，没有任何 fMP4 / AES-128 / SAMPLE-AES。**
但这个样本只有 5 站，**不能**外推成"48 站都没有"——43 站没有取得播放 URL（§3.3）。

---

## 6. 特殊标签与请求头要求

| 能力 | 实测 | 说明 |
|---|---|---|
| 相对 URI | 视界（`3000k/hls/x.ts`） | 需要 base = 清单最终 URL（含重定向后） |
| 根相对 / 多级 `../` | 未观测 | 三份样本未出现 |
| 跨 Host 分片 | 光影（`wsyzyts.vip`） | 且不同 Host 带不同 `sign`；现有代理逐跳重算身份头已覆盖，**但站点级 `Referer` 仍跨 Host 透传**（R1 已记录的风险） |
| 查询参数签名 | 光影（`?sign=…`） | 必须原样保留，**不能二次解码**（B1 契约已保证） |
| Range | 视界 851,452 B、光影 420,556 B 均返回 `206` + `Content-Range` | 现有 `do=segment` 已实现 Range 透传 |
| gzip / br | 未观测到压缩清单或分片 | 代理统一 `Accept-Encoding: identity` |
| 请求头要求 | 视界/光影直接 `curl -A <UA>` 即可，无需 Referer/Cookie | 与「防盗链必需 Referer」的常见假设不符，本轮未见强制 Referer |
| 鉴权 Cookie / Authorization | 三个 HLS 样本**均不需要** | 网盘类（夸克）另说 |
| 直播窗口 | 无 | 全 VOD |

---

## 7. 证据等级（E0–E4）

| 等级 | 站源数 | 站源 |
|---|---|---|
| **E4**（真机起播 + 持续播放） | 4 | 视界、玩偶、海绵、Dm84 |
| **E3**（取得媒体分片 + 校验响应头/容器） | 1 | 光影 |
| E2（取得清单） | 0（光影同时具备 E3，不重复计） | — |
| E1（取得播放 URL，未取清单） | 0（探针 `PLAY_URL_RETURNED=true` 的 4 站里，视界已升 E4；`dr_兔小贝`/`新6V`/`AiDj` 仅有探针标记，未取得 URL 本体 → 归 E0） | — |
| **E0**（仅配置声明 / 探针状态，无 URL） | **43** | 其余全部 |

> 说明：`E4` 只给"画面真的在动"的站源；玩偶同时记录了失败样本（另一部片 `Source error`），所以它的 E4 附带条件写明"依赖网盘/授权状态"。

---

## 8. 与 MAZHA 现有代理能力的对照矩阵

| 站源实际需求 | MAZHA 现状 | 真机证据 | 判定 |
|---|---|---|---|
| Master + 相对 URI variant | `HlsManifest` 重写 + base=最终 URL | 视界 | ✅ 已支持且真机验证 |
| 单 Media Playlist（无 master） | 同一处理器按行重写 | 光影（E3） | ✅ 已实现，缺真机起播复验 |
| 跨 Host 绝对分片 + 签名参数 | 每分片独立安全校验；签名参数原样保留 | 光影 | ✅ 已支持（B1/B2-2a 真机 curl 验证过） |
| MPEG-TS 流式 + Range/206/416 | `MediaStreamProxy` 流式内核 | 视界（851,452 B / 206） | ✅ 已支持且真机验证 |
| gzip 清单 / 分片 | identity 优先 + 重发 + 流式解压 | 未观测到压缩 | ⚪ 已实现，缺真实样本 |
| fMP4（`EXT-X-MAP` + `m4s`） | **未实现** | 未观测到 | 🟡 缺需求证据 |
| AES-128（`EXT-X-KEY` + 密钥 URI） | **未实现**（密钥请求也需过安全校验） | 未观测到 | 🟡 缺需求证据 |
| SAMPLE-AES / DRM | 不实现（且不应绕过） | 未观测到 | ⛔ 不建议 |
| 网盘直链（夸克） | 不在代理范围（播放器直连） | 海绵、玩偶部分片 | ⚪ 依赖登录态，非 HLS 能力问题 |
| 直播（m3u8 滚动窗口） | 未针对直播验证 | 6 个直播源未测 | ⚪ 本轮不在 48 站内 |

分类统计（五类）：

1. **已支持且真机验证**：视界（HLS/TS）、Dm84（MP4 直链）。
2. **已实现但缺真机验证**：光影（跨 Host + 签名 + 单 media playlist）、玩偶（TS 流式，但内容依赖网盘）。
3. **上游资源本身异常**：糯米（实例化失败）、热播/YGP（home 返回为空）、cc（启动失败）、11 个 8 s 预算超时站点（需重测才能定性）。
4. **当前代理确实不支持**：fMP4、AES-128 —— **但本轮没有任何一个真实样本命中**。
5. **证据不足无法判断**：其余 43 站（release 构建不打印播放 URL）。

---

## 9. 失败分类与可复现证据

| 分类 | 站源 | 证据/复现 |
|---|---|---|
| 整站实例化失败 | 糯米 | 探针 `exception_message=实例化失败`，全阶段 NOT_TESTED |
| 首页返回空 | YGP、热播 | `home=FAIL`，`note=返回为空` |
| 启动即失败 | cc | `home=FAIL` |
| 探针 8 s 预算超时（**不代表不可用**） | 剧圈、MTV、UC、风云、文采、吃瓜、厂长、奥特、光影、立播、MDrive | `home=BLOCKED`；其中光影真实播放是通的（§5） |
| 需要登录态 / 网盘授权 | UC、YpanSo、BpanSo、MDrive、立播（`ext` 含 `Cloud-drive`）；玩偶部分片 | `b_class_auth.csv`（P2-06-3-0）+ 本轮玩偶 `Source error` |
| 无播放 URL | 玩法边界：探针 `PLAY_URL_RETURNED=false` 的 4 站（有声小说、MTV1、Dm84*、多多） | 探针 `note` 字段；Dm84 实际是 MP4 直链，走的是另一条判定 |
| 取不到 URL（观测上限） | 43 站 | §3.3：release 不打印 URL |

复现命令（只读）：

```powershell
adb shell am force-stop com.m3catvod; adb shell logcat -c
adb shell am start -n com.m3catvod/.MainActivity
Start-Sleep 210
adb shell logcat -d -s M3CatVod:V | Select-String 'PROBE' > probe.log
python docs/evidence/source_p2_07/tools/parse_probe.py
```

---

## 10. 对现有代理能力的实际缺口判断

1. **HLS/TS 主链路没有缺口**：本轮唯一"真起播且持续播放"的 HLS 站源（视界）在现有代理上跑通，包含 master→variant→496 分片→Range 206。
2. **跨 Host + 签名参数没有缺口**：光影 3,374 个绝对跨 Host 分片在 B1/B2-2a 已用真机 curl 验证改写正确、签名未被二次解码。
3. **真正的缺口是"不知道"**：43 站没有 URL 证据。当前构建的可观测性不足以支撑"要不要做 fMP4/AES"的决策——这不是代理能力问题，是**测量能力问题**。
4. **已知的小缺口（非本轮范围）**：`Referer`/`Origin` 跨 Host 仍透传（隐私面，R1 已挂账）；`writeRequest` 会同时写传输层 `Accept`/`UA` 与站点同名头（可能重复）。
5. **不建议**基于"技术上存在 fMP4/AES"就开工：本轮 5 个真实样本 **0 命中**。

---

## 11. 值得开发 / 暂时观察 / 不值得开发

**值得开发（但优先级低于可观测性）**

- 无。本轮没有拿到"必须有新能力才能播"的真实样本。

**暂时观察（等证据）**

- **fMP4（`EXT-X-MAP` + `m4s`）**：需要至少 2–3 个真实站源样本命中再评估；实现成本中等（新增 MAP 代理 + init 分片语义）。
- **AES-128**：需要确认存在"密钥 URI 与分片同源、无需额外鉴权"的样本；实现成本中高（密钥请求要过 B0 安全校验、IV 处理、错误语义）。
- **直播清单**（6 个 lives）：滚动窗口 + `EXT-X-MEDIA-SEQUENCE` 递增，需要单独验证；不在 48 站范围。

**不值得开发**

- SAMPLE-AES / 任何 DRM 绕过：既无样本，也不该做。
- 分片缓存 / 预加载：与"最小改动、可回滚"的路线冲突，且当前带宽足够（视界 851 KB/6 s）。
- 多码率自适应：本轮样本里根本没有多码率 master。

---

## 12. 下一阶段最多三项建议

1. **先补可观测性（1 天，最小改动）**：在 `MediaStreamProxy`/`HlsProxy` 的成功路径上，把"上游 URL 的 host + path 末段 + 参数键名（值脱敏）"写进**已有**的 `PROXY hls`/`PROXY media` 日志（不新增日志通道、不改行为）。这样一次真实播放就能产出 E2 级证据，48 站的矩阵才有可能在一周内补齐。
2. **补一次"分站浏览"抽测（0.5 天）**：从 48 站里挑 8 站（光影、奶酪、多多、MTV1、吃瓜、dr_兔小贝、荐片、剧圈），用"换源 → 首页 → 播放"路径各跑一次，重点记录**容器类型**（`ct=`）与是否出现 `EXT-X-MAP`/`EXT-X-KEY`；这批数据足以判断 fMP4/AES 的真实占比。
3. **把探针 8 s 预算与真实可用性解耦（设计项，不立即改）**：11 个 BLOCKED 里至少 1 个（光影）实际可用。建议探针只做"存活 + 首页结构"判定，不再用 8 s 超时给站源贴 BLOCKED 标签，避免后续审计被误导。

---

## 附：统计（必须同时给出的口径）

| 指标 | 数值 |
|---|---|
| 48 站源总数 | **48**（另有 6 个直播源，单列不计） |
| 实际尝试数 | **48**（启动探针覆盖全部 48） |
| 成功取得播放 URL 数 | **5**（视界、玩偶、海绵、Dm84、光影；其中光影 URL 来自同日更早一次真机播放的日志/证据） |
| 取得 HLS 清单数 | **2**（视界 master+variant、光影 media） |
| 取得媒体分片数 | **2**（视界 851,452 B、光影 420,556 B，均 206） |
| 真机起播数 | **4**（视界、玩偶、海绵、Dm84） |
| 未测试及失败数 | **43**（E0；原因见 §9） |
| 线路数（同站多线路，单独计） | 视界 4 条 flag（`FF有广` 等）内可播 1；光影 1；玩偶 1；不计入站源数 |

## 附：证据文件（`docs/evidence/source_p2_07/`）

| 文件 | 内容 |
|---|---|
| `sub_config_redacted.json` | 当前订阅的脱敏配置（`ext`/长 api 已遮蔽）；原始载荷与解码文本含站点 `ext` 原文，**按脱敏策略不入库**，复现命令见 `README.md` |
| `sub_sites.csv` / `sub_decode_summary.txt` | 48 站字段表与解码统计 |
| `probe_p2_07.log` / `probe_sites.csv` / `probe_summary.txt` / `probe_sites.md` | 本轮冷启动探针全量（336 条记录）与汇总 |
| `play_1..3.log` / `play_guangying.log` / `row2_*.log` / `row3_*.log` | 真机播放日志（含 `PLAYER init ok`、`PROXY hls/media`） |
| `m_shijie_master.m3u8` / `m_shijie_variant.m3u8` / `m_guangying_master.m3u8` | 三份真实清单原文 |
| `m_*_headers.txt` / `seg_*_headers.txt` / `seg_*_head.bin` | 响应头与分片首 1 KiB（验证 206 / `video/mp2t` / `0x47`） |
| `site_hls_matrix.csv` / `site_hls_stats.txt` | 合并后的 48 站矩阵与统计 |
| `tools/` | `decode_current_subscription.py`、`config_probe.dart`、`parse_probe.py`、`analyze_manifest.py`、`build_matrix.py`、`play_rows*.ps1` |

**脱敏规则**：报告与 CSV 里只保留主机名、路径特征与参数**键名**；不写完整 URL、不写 `sign` 值、不写 Cookie/Authorization、不写密钥内容。
