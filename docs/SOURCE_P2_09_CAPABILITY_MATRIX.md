# MAZHA — SOURCE-P2-09：全站源真实能力复核

本阶段只做**能力盘点**，不做修复：代码零改动、不扩聚合白名单、不动健康度/配置指纹/调度器、不改播放器与代理底层、不删除或改写历史诊断日志。

---

## 1. 基线（执行前实测）

```
branch            main
head              c9ac5df13565d84aac9e2422c3182b86bceb7c12
worktree          clean（git status --porcelain 为空）
ancestors         c9ac5df / cff34f5 / 0697973 / be254e3  exit=0
apk               17,125,639 B
                  CDCFA38825790A67850E433251A584936E5F194821874BEA3F514F348C6BF04B
device            SM-W9025 / Android 15 / versionName 0.1.0
lastUpdateTime    2026-11-11 18:04:17
diag(pre-probe)   /storage/emulated/0/Android/data/com.m3catvod/files/playback_diag.jsonl  35 行
```

设备在线、诊断功能正常（探针期间事件持续写入、真机播放时 `playback_diag.jsonl` 正常增长）。

---

## 2. 方法与证据分级

**数据来源**

1. 设备冷启动探针：`adb shell am force-stop` → `logcat -c` → 启动 → 等待 250 s → `logcat -d -s M3CatVod:V`，得到 48 站 × 7 阶段共 338 条 `PROBE` JSON（`p09_probe.log`，206 KB）。
2. 真机播放路径：搜索 → 来源面板选站 → 详情 → 立即观看 / 观看记录续播，同时采集 `playback_diag.jsonl` 与 `logcat`。
3. 历史证据（已在库）：P2-07 清单/分片抓取（`docs/evidence/source_p2_07/`）、P2-08B1/B2-1 事件链。

**证据分级**（沿用 P2-07 定义，本轮细化 E2）

| 级别 | 含义 |
| --- | --- |
| E0 | 无任何可验证证据（未测试/未观测） |
| E1 | 探针阶段证据（配置/init/home/category/search/detail/player 状态） |
| E2 | 取得播放 URL（探针 `PLAY_URL_RETURNED=true`，未做真机起播） |
| E3 | 取得清单/分片（HLS master/variant/segment 或 MP4 直链 206 + Range） |
| E4 | 真机播放器初始化且真实起播（`player_initialized` + 画面） |

**探针状态语义**（严格区分，不互相替代）

- `PASS` = 已证实成功（该阶段返回了可用结构）
- `PARTIAL` = 部分成功（有返回但字段/线路不完整）
- `FAIL` = 已证实失败（空返回、接口异常、解析异常）
- `BLOCKED` = 被阻断（8 s 无响应，**不等于站源不支持**）
- `BUSY` = 被阻断（上一次请求仍在执行）
- `NOT_APPLICABLE` = 该阶段不适用（如首页无分类参数、详情无线路）
- `NOT_TESTED` = 未测试

**探针原始摘要**

```
sites=48
11-11 18:33:14.103 24323 24607 I M3CatVod: PROBE_SUMMARY tested=48 pass=24 partial=11 blocked=9 fail=4 busy=0 busy_stages=2 elapsed_ms=129866
instantiate total=48 PASS=47 FAIL=1
init        total=48 PASS=47 NOT_TESTED=1
home        total=48 PASS=24 PARTIAL=11 BLOCKED=9 FAIL=3 NOT_TESTED=1
category    total=48 NOT_APPLICABLE=26 PASS=13 FAIL=4 PARTIAL=3 BLOCKED=1 NOT_TESTED=1
search      total=48 NOT_APPLICABLE=32 PARTIAL=9 FAIL=3 PASS=2 BUSY=1 NOT_TESTED=1
detail      total=48 NOT_APPLICABLE=34 PASS=9 FAIL=2 BUSY=1 PARTIAL=1 NOT_TESTED=1
player      total=48 NOT_APPLICABLE=37 PARTIAL=8 FAIL=2 NOT_TESTED=1
play_url_returned_sites=dr_兔小贝,视界,新6V,AiDj
```

---

## 3. 48 站能力矩阵

> 单元格取值：已证实成功 / 部分成功 / 已证实失败 / 被阻断 / 被阻断(忙) / 不适用 / 未测试 / 未观测 / 未取得 / 已取得。
> 「-」表示该媒体形态不存在此层级（如 MP4 无 master/variant/segment）。

| # | 站源 | api | 配置/init | 首页 | 分类 | 搜索 | 详情 | 播放URL | 选集 | 媒体类型 | master | variant | segment | 播放器初始化 | 证据 | 失败分类 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 🚀荐影┃预告片 | `csp_YGPGuard` | 已证实成功 | 已证实失败 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 站源自身失效（返回为空/接口异常） |
| 2 | 🐻剧圈┃多线 | `csp_AppSxGuard` | 已证实成功 | 已证实成功 | 被阻断 | 被阻断(忙) | 被阻断(忙) | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 公共运行时问题（8s 超时判 BLOCKED） |
| 3 | 🎶明星┃MV | `csp_BiliGuard` | 已证实成功 | 被阻断 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 公共运行时问题（8s 超时判 BLOCKED） |
| 4 | 🌈优汐┃搜搜 | `csp_UuSsGuard` | 已证实成功 | 被阻断 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 公共运行时问题（8s 超时判 BLOCKED） |
| 5 | ☁️风云┃多线 | `csp_FyGuard` | 已证实成功 | 部分成功 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 站源适配问题（首页结构不完整） |
| 6 | 🐌盘她┃夸父 | `csp_YpanSoGuard` | 已证实成功 | 部分成功 | 部分成功 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 站源适配问题（首页结构不完整） |
| 7 | 📚高中┃课堂 | `csp_BiliGuard` | 已证实成功 | 部分成功 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 站源适配问题（首页结构不完整） |
| 8 | 🛴手机┃推送 | `csp_PushGuard` | 已证实成功 | 已证实成功 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 未验证 |
| 9 | 🚑急救┃教学 | `csp_FirstAidGuard` | 已证实成功 | 部分成功 | 已证实成功 | 部分成功 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 站源适配问题（首页结构不完整） |
| 10 | 🐞盘他┃嘟嘟 | `csp_BpanSoGuard` | 已证实成功 | 部分成功 | 部分成功 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 站源适配问题（首页结构不完整） |
| 11 | 🎮一直播┃直播 | `csp_AllliveGuard` | 已证实成功 | 已证实成功 | 已证实失败 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 未验证 |
| 12 | 🎧有声┃小说 | `csp_YueTingGuard` | 已证实成功 | 已证实成功 | 已证实成功 | 已证实失败 | 已证实成功 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 部分成功 | E1 | 证据不足（探针仅到 player 阶段，未起播） |
| 13 | 🎙️易听┃音乐 | `csp_MusicGuard` | 已证实成功 | 已证实成功 | 已证实成功 | 部分成功 | 已证实成功 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 部分成功 | E1 | 证据不足（探针仅到 player 阶段，未起播） |
| 14 | 🍄比特┃不卡 | `csp_BttwooGuard` | 已证实成功 | 部分成功 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 站源适配问题（首页结构不完整） |
| 15 | 💮文采┃秒播 | `csp_JpysGuard` | 已证实成功 | 被阻断 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 公共运行时问题（8s 超时判 BLOCKED） |
| 16 | 🏐吃瓜┃看球 | `csp_LiveGzGuard` | 已证实成功 | 被阻断 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 公共运行时问题（8s 超时判 BLOCKED） |
| 17 | 📔厂长┃不卡 | `csp_NewCzGuard` | 已证实成功 | 被阻断 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 公共运行时问题（8s 超时判 BLOCKED） |
| 18 | 🐟斗鱼┃直播 | `https://ghproxy.net/https://raw.githubusercontent.com/fantaiying7/EXT/refs/heads/main/drpy2.min.js` | 已证实成功 | 已证实成功 | 已证实失败 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 未验证 |
| 19 | 🅱哔哔合集┃弹幕 | `csp_BiliGuard` | 已证实成功 | 部分成功 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 站源适配问题（首页结构不完整） |
| 20 | 🧀奶酪┃秒播 | `csp_T4Guard` | 已证实成功 | 已证实成功 | 不适用 | 已证实成功 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 未验证 |
| 21 | 🏝奥特┃多线 | `csp_AueteGuard` | 已证实成功 | 被阻断 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 公共运行时问题（8s 超时判 BLOCKED） |
| 22 | 🌞光影┃不卡 | `csp_T4Guard` | 已证实成功 | 被阻断 | 不适用 | 不适用 | 不适用 | 未取得 | NOT_OBSERVED | HLS(TS, 跨 Host) | OBSERVED | - | OBSERVED | NOT_OBSERVED | E3 | 公共运行时问题（8s 超时判 BLOCKED） |
| 23 | 📚儿童┃启蒙 | `https://ghproxy.net/https://raw.githubusercontent.com/fantaiying7/EXT/refs/heads/main/drpy2.min.js` | 已证实成功 | 已证实成功 | 已证实成功 | 部分成功 | 已证实成功 | 已取得 | NOT_OBSERVED | UNKNOWN | NOT_OBSERVED | NOT_OBSERVED | NOT_OBSERVED | NOT_OBSERVED | E2 | 未验证 |
| 24 | 💡聚剧┃四盘 | `csp_SeedhubGuard` | 已证实成功 | 已证实成功 | 已证实成功 | 部分成功 | 已证实失败 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 未验证 |
| 25 | 🚌巴士┃动漫 | `csp_Dm84Guard` | 已证实成功 | 已证实成功 | 已证实成功 | 部分成功 | 已证实成功 | 未取得 | OBSERVED | MP4 | - | - | - | OBSERVED | E4 | 证据不足（探针仅到 player 阶段，未起播） |
| 26 | 🎈盘搜┃四盘 | `csp_S_zpsGuard` | 已证实成功 | 已证实成功 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 未验证 |
| 27 | 🏀多多┃回放 | `csp_DoubaoGuard` | 已证实成功 | 已证实成功 | 已证实成功 | 部分成功 | 已证实成功 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 已证实失败 | E1 | 证据不足（探针仅到 player 阶段，未起播） |
| 28 | 🌟立播┃不卡 | `csp_LibvioGuard` | 已证实成功 | 被阻断 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 公共运行时问题（8s 超时判 BLOCKED） |
| 29 | 📚少儿┃教育 | `csp_BiliGuard` | 已证实成功 | 部分成功 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 站源适配问题（首页结构不完整） |
| 30 | 🦋易搜┃四盘 | `csp_S_zpsGuard` | 已证实成功 | 已证实成功 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 未验证 |
| 31 | 🅱哔哔演唱会┃弹幕 | `csp_BiliGuard` | 已证实成功 | 部分成功 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 站源适配问题（首页结构不完整） |
| 32 | 🐬海绵┃不卡 | `csp_HmysGuard` | 已证实成功 | 已证实成功 | 已证实成功 | 部分成功 | 已证实成功 | 未取得 | NOT_OBSERVED | QUARK 直链 | - | - | - | OBSERVED(历史) | E4(历史) | 证据不足（探针仅到 player 阶段，未起播） |
| 33 | ⚽八八┃看球 | `csp_KanqiuGuard` | 已证实成功 | 已证实成功 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 未验证 |
| 34 | 🌸茉莉┃多线 | `csp_App99Guard` | 已证实成功 | 已证实成功 | 已证实成功 | 已证实成功 | 已证实成功 | 已取得 | OBSERVED | HLS(TS) | OBSERVED | OBSERVED | OBSERVED | OBSERVED | E4 | 未验证 |
| 35 | 豆豆┃片单 <兼容安卓4> | `csp_DouDouGuard` | 已证实成功 | 已证实成功 | 已证实成功 | 部分成功 | 已证实失败 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 未验证 |
| 36 | 请勿信视频中任何广告 | `csp_XPathGuard` | 已证实成功 | 已证实失败 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 站源自身失效（返回为空/接口异常） |
| 37 | 👽玩偶哥哥┃4K弹幕 | `csp_WoGGGuard` | 已证实成功 | 已证实成功 | 已证实成功 | 部分成功 | 部分成功 | 未取得 | OBSERVED | QUARK(网盘) | - | - | - | BLOCKED | E4(历史)/本轮回退 | 证据不足（探针仅到 player 阶段，未起播） |
| 38 | 🗂我的云盘┃配置 | `csp_MyDriveGuard` | 已证实成功 | 被阻断 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 公共运行时问题（8s 超时判 BLOCKED） |
| 39 | 🥝荐片┃多线 | `csp_JPJGuard` | 已证实成功 | 已证实成功 | 已证实失败 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 未验证 |
| 40 | 🍓糯米┃秒播 | `csp_NmyswvGuard` | 未测试 | 未测试 | 未测试 | 未测试 | 未测试 | 未测试 | 未观测 | - | 未观测 | 未观测 | 未观测 | 未测试 | E0 | 公共运行时问题（实例化失败） |
| 41 | 🧲新6V┃磁力 | `csp_SixVGuard` | 已证实成功 | 已证实成功 | 已证实成功 | 已证实失败 | 已证实成功 | 已取得 | NOT_OBSERVED | UNKNOWN | NOT_OBSERVED | NOT_OBSERVED | NOT_OBSERVED | NOT_OBSERVED | E2 | 未验证 |
| 42 | 📺热播┃多线 | `csp_AppTTGuard` | 已证实成功 | 已证实失败 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 站源自身失效（返回为空/接口异常） |
| 43 | 🐯虎牙┃直播 | `https://ghproxy.net/https://raw.githubusercontent.com/fantaiying7/EXT/refs/heads/main/drpy2.min.js` | 已证实成功 | 已证实成功 | 已证实失败 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 未验证 |
| 44 | 🌶️抠抠┃搜搜 | `csp_KkSsGuard` | 已证实成功 | 已证实成功 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 未验证 |
| 45 | ❤️AI剧┃弹幕 | `csp_AiDjGuard` | 已证实成功 | 已证实成功 | 已证实成功 | 已证实失败 | 已证实成功 | 已取得 | NOT_OBSERVED | UNKNOWN | NOT_OBSERVED | NOT_OBSERVED | NOT_OBSERVED | NOT_OBSERVED | E2 | 未验证 |
| 46 | 👀瓜子┃不卡 | `csp_AppgzGuard` | 已证实成功 | 已证实成功 | 部分成功 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 未验证 |
| 47 | 📚小学┃课堂 | `csp_BiliGuard` | 已证实成功 | 部分成功 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 站源适配问题（首页结构不完整） |
| 48 | 📚初中┃课堂 | `csp_BiliGuard` | 已证实成功 | 部分成功 | 不适用 | 不适用 | 不适用 | 未取得 | 未观测 | - | 未观测 | 未观测 | 未观测 | 不适用 | E1 | 站源适配问题（首页结构不完整） |

CSV 版本：`docs/evidence/source_p2_09/p09_site_matrix.csv`（48 行 × 20 列，含 `api / evidence_source / note`）。

---

## 4. 统计与覆盖率

```
sites=48
level_E0=1
level_E1=39
level_E2=3
level_E3=1
level_E4=2
level_E4(历史)=1
level_E4(历史)/本轮回退=1
E4_sites=Dm84,海绵,视界,玩偶
E3_sites=光影
E2_sites=dr_兔小贝,新6V,AiDj
```

| 指标 | 数值 |
| --- | --- |
| 配置内站源总数 | 48 |
| 探针实际测试 | 48（100%） |
| 探针 PASS / PARTIAL / BLOCKED / FAIL | 24 / 11 / 9 / 4 |
| 探针尝试 player 阶段 | 10（8 PARTIAL + 2 FAIL；另有 37 NOT_APPLICABLE、1 NOT_TESTED） |
| 探针 `PLAY_URL_RETURNED=true` | 4（视界、dr_兔小贝、新6V、AiDj） |
| 本轮真机真实起播（E4） | 2（视界 HLS、Dm84 MP4） |
| 历史轮次 E4（引用 P2-07） | 2（玩偶、海绵） |
| 取得清单/分片（E3） | 1（光影） |
| 仅取得播放 URL（E2） | 3（dr_兔小贝、新6V、AiDj） |
| 仅探针阶段证据（E1） | 39 |
| 无证据（E0） | 1（糯米：实例化失败，探针未进入任何阶段） |

**证据完整性说明**：E1 覆盖 48/48（探针必跑），但 E3/E4 只覆盖 6/48。剩余 42 站未做深挖的原因不是"没有能力"，而是：①聚合白名单只包含 12 键，多数站源在 UI 上无法通过搜索命中；②探针不真正起播；③逐站真机起播需要人工点击，单站成本约 2–3 分钟。

---

## 5. 已证实可用的站源与能力边界

| 站源 | 证据 | 媒体形态 | 已证实能力 | 边界/限制 |
| --- | --- | --- | --- | --- |
| 视界（FF有广） | E4（本轮） | HLS / TS | 搜索 PASS、详情 PASS、取 URL、master（97 B）→ variant（33,743 B / 363 段）→ TS（`ct_class=ts`）、`player_initialized` 1920×1080、播放后可拖动、退出记录 `playback_released(stage_dispose)` | 走本地代理（`127.0.0.1:9978`）；分片为 TS，无 fMP4/AES 证据 |
| Dm84（线路1） | E4（本轮） | MP4 直链 | 详情 PASS、取 URL（`ext=mp4`、`host_domain=qq.com`）、`PLAY probe 206 video/mp4`、`player_initialized` 1920×1080 / 23:49 | 直链不经代理；无清单层级 |
| 玩偶（4K弹幕） | E4（历史）/本轮回退 | Quark 网盘 | P2-07 曾 4K 起播（`PLAYER flag=own`） | **本轮被账户配额阻断**：`夸克网盘空间不足，这集转存不进去`（10.9G/10G）；非站源问题 |
| 海绵 | E4（历史） | Quark 直链 | P2-07：`url.len=0` → `dl-c-zb-u.drive.quark.cn`，3840×2160 / 32:59 | 依赖网盘直链，未在本轮复测 |
| 光影 | E3 | HLS / TS（跨 Host） | media playlist 560,196 B、3,374 个跨 Host `.ts`（带 `sign`）、分片 206 + Range | 无 master；探针 home=BLOCKED（8 s 超时）但真实可播——**BLOCKED ≠ 不支持** 的典型例证 |
| dr_兔小贝 / 新6V / AiDj | E2 | 未定 | 探针 `PLAY_URL_RETURNED=true` | 未做真机起播；新6V/AiDj 的 search 阶段在探针关键字下 FAIL |

---

## 6. 失败分类、证据来源与可复现步骤

| 分类 | 站数 | 站源 | 证据 | 复现步骤 |
| --- | --- | --- | --- | --- |
| 公共运行时问题：8 s 硬超时判 BLOCKED | 10 | 剧圈(category/search/detail BUSY)、MTV、UC、文采、吃瓜、厂长、奥特、光影、立播、MDrive | `exception_type=java.lang.IllegalStateException`、`exception_message=源站 8 秒没有响应（站点可能已宕机或换域名）`、`duration_ms≈8000` | 冷启动 App → `logcat -s M3CatVod:V | grep PROBE` → 观察该站 `stage=home,status=BLOCKED,duration_ms=8000` |
| 公共运行时问题：实例化失败 | 1 | 糯米 | `stage=instantiate,status=FAIL`，其余阶段 NOT_TESTED | 同上，观察 `stage=instantiate` |
| 站源自身失效：返回为空/接口异常 | 3 | YGP、cc、热播 | `status=FAIL,return_length=0,note=返回为空` | 同上 |
| 站源适配问题：首页结构不完整 | 11 | 风云、YpanSo、高中教育、Aid、BpanSo、比特、Bili、少儿教育、Biliych、小学课堂、初中课堂 | `status=PARTIAL`（有返回但 class/list/vod_id 缺失） | 同上，观察 `has_class/has_list/has_vod_id` |
| 阶段级异常（站源返回结构变更） | 2 | alllive（category）、有声小说（search） | `org.json.JSONException`（`End of input at character 0`、非法字节串） | 同上，观察 `exception_type`；注：站点级分类仍按上表（alllive=未验证、有声小说=证据不足） |
| 证据不足：探针到 player 但未起播 | 6 | 有声小说、MTV1、Dm84、多多、海绵、玩偶 | `status=PARTIAL/FAIL`、`PLAY_URL_RETURNED=false`、`PLAYER_PREPARED=NOT_TESTED` | 探针 player 阶段 note |
| 未验证（首页 PASS / PARTIAL 但无深挖） | 17 | push_agent、ZPan、JPan、斗鱼js、看球、荐片、虎牙js、抠搜、瓜子、奶酪、点我切源、seed 等 | 仅 home 阶段 PASS | 需人工进入该站浏览/搜索 |
| 账户/配额阻断 | 1（本轮实测） | 玩偶 | `QUARK play fid-save ok=false … 夸克网盘空间不足`、`QUARK play failed` | 进入播放 → 观察 logcat `QUARK play` 行 |

**关键区分**：
- `BLOCKED` 与 `NOT_APPLICABLE` 都**不是**"站源不支持"。光影即证据：探针 home 8 s 超时，但 P2-07 抓到了完整 media playlist 并成功起播。
- `search FAIL` 不必然等于搜索能力缺失：新6V、AiDj 的 search 在单关键字下 FAIL，但 detail PASS 且 `PLAY_URL_RETURNED=true`。

---

## 7. 未验证项目与阻断原因

| 未验证项 | 涉及站源 | 阻断原因 |
| --- | --- | --- |
| 真机起播（E4） | 42 站 | 聚合白名单仅 12 键，多数站源无法通过 UI 搜索命中；逐站人工点击成本高 |
| 清单/分片（E3） | 42 站 | 同上；且需先取得播放 URL |
| 选集（episode） | 除视界/Dm84/玩偶外的全部 | 探针 detail 阶段只判定 `vod_play_url` 结构，不展开选集 |
| 分类浏览 | 26 站 | 探针 `category=NOT_APPLICABLE`（首页未提供分类参数） |
| 媒体类型判定 | 39 站 | 未取得播放 URL，无法判定 HLS/MP4/网盘 |

---

## 8. 公共问题与单站问题（优先级建议）

**公共问题（影响面大，建议优先处理）**

1. **P1 · 探针 8 s 硬超时把慢站判成 BLOCKED**：影响 10 站，其中光影已证实可播。建议探针区分「软阻断（可重试/慢）」与「硬失败」，或对 home 阶段放宽到 15–20 s 并记录 `elapsed`；否则能力矩阵会系统性低估。
2. **P1 · 探针 player 阶段不真正起播**：11 站停在 `PLAYER_PREPARED=NOT_TESTED`；`PLAY_URL_RETURNED=true` 的 4 站也未被验证能否解码。建议增加「打开内置播放器并等待 `player_initialized`」的可选阶段，或把真机起播纳入人工抽检清单。
3. **P2 · 单一关键字搜索**：`search FAIL` 与站源真实搜索能力相关性弱（新6V/AiDj 为例）。建议每站用 2–3 个关键字（热词 + 英文 + 长尾）取并集。
4. **P2 · Quark 账户配额**：10.9G/10G 已满，导致 玩偶/海绵 等转存类站点本轮回退；这是账户状态而非站源能力。建议把「配额/鉴权」单列为一类阻断，并在复测前清理网盘。

**单站问题（不建议本阶段处理）**

| 优先级 | 站源 | 问题 | 建议 |
| --- | --- | --- | --- |
| P2 | YGP、cc、热播 | 首页返回为空 | 站源侧接口变更，等上游修复 |
| P2 | 糯米 | 实例化失败 | 站源脚本/依赖缺失；后续单独排查 |
| P3 | MDrive | 仅返回分类（1 个），无 vod_id | 站源适配 |
| P3 | alllive、有声小说 | JSON 解析异常 | 站源返回结构变更 |

---

## 9. 保护范围与工作区状态

本阶段代码零改动（`git status --porcelain` 为空；本轮仅新增 `docs/SOURCE_P2_09_CAPABILITY_MATRIX.md` 与 `docs/evidence/source_p2_09/`）。

```
git diff --stat c9ac5df..HEAD -- lib android pubspec.yaml test spider android/kernel   # 提交后复核为空
```

- 未修改聚合白名单、健康度、配置指纹、`SpiderTaskScheduler`、播放器、代理底层。
- 未删除/改写历史诊断日志；`p09_diag_before_probe.jsonl` 为探针前快照，保留原始内容。

**设备与诊断摘要**

- 设备：SM-W9025 / Android 15 / `versionName 0.1.0`。
- 探针：`tested=48 pass=24 partial=11 blocked=9 fail=4 busy=0 busy_stages=2 elapsed_ms=129866`。
- 真机诊断：视界 `sid=100464fc`（master→variant→segment→init→release）、Dm84 `sid=93bbc504`（file/mp4→init→release）、玩偶（Quark 配额阻断，`QUARK play failed`）。
