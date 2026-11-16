# SOURCE-P6-F 第 5 项 · 场景 B 第二轮（直链站源真实播放）

基线 `main @ 8fae6e9`；设备 SM-W9025 / `RFCX61NMQQM`；APK 0.1.0 `D5B81716599783348B11BEE66CFE1CAB1AFDC47148C3C3C9C79AACD6A59C196F`；本轮**零代码改动**。

## 1. 测试资源（无需网盘授权）

聚合搜索 `friends` 后按来源筛选，逐条核对是否走网盘：

| 候选 | 结果 |
| --- | --- |
| 玩偶哥哥 ｜ 4K弹幕 | 全部线路走夸克转存/分享/代理 → `quark_error, not logged in` |
| 巴士 ｜ 动漫（Dm84） | 直链 HLS，`PLAY probe … 200 type=application/vnd.apple.mpegurl` ✅ 采用 |
| AI剧 ｜ 弹幕 / 优汐 ｜ 搜搜 / 抠抠 ｜ 抠搜 | 未逐一播测（本轮窗口优先跑通一条直链） |

选定作品：**「一周的朋友」（2014，12 集，巴士 ｜ 动漫，线路1）**。

## 2. 分阶段证据（严格区分）

| 阶段 | 证据 |
| --- | --- |
| ① 点击事件 | 详情页选集胶囊 `1` 点按后 `ROUTECTX stage=UNIFIED site=Dm84 flag=线路1 resolver=NONE` |
| ② Flutter 页面创建 | `PLAYER page create site=Dm84 flag=线路1 vod.len=5 ep.len=1` + `PLAYER stage create …` |
| ③ 地址解析成功 | `PLAY probe cibn-edge-5g.1ljx.com status=200 type=application/vnd.apple.mpegurl; charset=utf-8`，`PLAYER flag=线路1 url.len=216 jx=0 parse=0` |
| ④ 播放器收到地址 | `ROUTECTX stage=PLAY … url.len=216 parse=0` |
| ⑤ 开始加载 | 首屏 spinner → `PLAYER state[t10s] … init=true buffering=false` |
| ⑥ 首帧/真实播放 | `PLAYER state[t16s] pos=15364 dur=6368130 init=true playing=true buffering=false`，截图见 `p6f_b2_play_ep1.png`（00:16 / 1:46:08，双语字幕） |

## 3. 选集抽屉与切集

1. 底栏唯一入口「选集 · 线路 · 12」→ 抽屉打开，标题「选集 共12集」，右上「正在播放 第1集」，chip 1 高亮。
2. 抽屉可上拖至 ~92%（`p6f_b2_sheet.png`），松手停住，播放不中断。
3. 点第 2 集：`PLAY probe … 200`（新一轮解析）→ `PLAYER flag=线路1 url.len=216` → 播放器重建后
   `PLAYER state[t16s] pos=15405 dur=1439917 init=true playing=true` —— **时长 6368130ms → 1439917ms**，与第 1 集不同，证明拿到的是新地址并真实换了内容（`p6f_b2_play_ep2.png`，02:21 / 23:59）。
4. 切集瞬间 jar 又弹出「选择任意网盘扫码后即可播放」原生对话框，取消后不影响已开始的播放（该站部分线路仍指向网盘，属站源行为）。

## 4. 12 项矩阵

| # | 项 | 结果 | 依据 |
| --- | --- | --- | --- |
| 1 | 详情 → 播放页上下文 | **PASS** | `ROUTECTX stage=UNIFIED` + `PLAYER page create`，标题/线路/选集数一致 |
| 2 | 默认竖屏 | **PASS** | `PLAYER window … orient=portrait`、`PLAYER orient apply=portrait policy=lockPortrait` |
| 3 | 主动全屏 → 横屏 | **NOT_TESTED** | 播放器「屏幕」chip 点击后未产生 `PLAYER orient apply=landscape`，显示仍 `mDisplayRotation=ROTATION_0`；未取得横屏 |
| 4 | 退出全屏 → 竖屏 | **NOT_TESTED** | 未进入横屏，无法验证回退 |
| 5 | 抽屉展开/收起/拖动 | **PASS** | 打开、上拖至 92%、内容与高亮正确（截图） |
| 6 | 当前集与高亮一致 | **PASS** | 抽屉显示「正在播放 第1集」、chip 1 高亮；切集后标题变「2 · 线路1」 |
| 7 | 切线路后集数来自新线路 | **PARTIAL** | 本作品在此源仅 1 条线路；跨线路由单测覆盖（顺序相反、缺集回落） |
| 8 | 新集真实更新播放地址 | **PASS** | 新 `PLAY probe 200` + 时长由 6368130ms 变 1439917ms + `playing=true` + 画面变化 |
| 9 | 数量/顺序不同不错位 | **PASS（单测）** | `player_episode_logic_test` 8 例 |
| 10 | 音轨/画质/字幕/倍速 | **PARTIAL** | 1.0x 倍速 chip 与双语字幕可见；音轨/画质菜单未逐一打开验证 |
| 11 | 无重复选集入口 | **PASS** | 仅底栏「选集 · 线路 · 12」一处（详情页入口不计） |
| 12 | 动态色随作品 | **PARTIAL** | 取色链路已接，播放页截图未单独比对色值 |

## 5. 夸克授权（单独登记，未修改逻辑）

保留原始证据：`QUARK play failed: PlatformException(quark_error, not logged in, null, null)`（玩偶哥哥 ｜ 4K弹幕，转存/分享/代理线路均命中）。夸克登录与 UC 扫码授权并入 DOCX 第 7 项网盘接口工作处理。

## 6. 脱敏

日志只保留事件名、状态码、MIME、字节长度与**host**（`cibn-edge-5g.1ljx.com`）；未记录完整 URL、Query、Token、Cookie、签名参数。

## 7. 结论

直链站源下第 5 项主链路（详情 → 播放页 → 真实首帧 → 底部抽屉 → 切集换地址）已跑通；未通过项集中在**全屏横屏**（#3/#4）与音轨/画质菜单（#10 部分），需在可交互窗口里补测，未伪造。