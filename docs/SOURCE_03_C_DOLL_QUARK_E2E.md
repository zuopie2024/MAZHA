# SOURCE-03-C 玩偶哥哥 × Quark 网盘端到端闭环

- 基线：`ef455da`（含 `3384b26`）
- 代码提交：`<CODE_SHA>`（`pan.*` 诊断日志）
- 文档提交：`<DOC_SHA>`
- 测试设备：SM-W9025（`RFCX61NMQQM`），`com.m3catvod` versionName `0.1.0`
- APK：16,933,067 B / `AF9B15B2ED5B6ECB7E4F83B5723EB44DA477947524F543D307450E5A90D70A5E`

## 一、阶段 0 前置检查

| 项 | 结果 |
| --- | --- |
| HEAD / 分支 / 工作区 | `ef455da` / `main` / clean |
| 三份前置文档 | `SOURCE_03_A_BUSINESS_CHAIN_AUDIT.md`(25,955 B)、`SOURCE_03_B_BUS_ANIME_E2E.md`(12,092 B)、`SOURCE_03_B_H_PLAYBACK_RELIABILITY.md`(7,735 B) 均在 |
| ADB | `RFCX61NMQQM device` 在线 |
| Quark 授权态 | `我的 → 夸克网盘` 显示「未登录」（TV token 已不在），网页 Cookie 仍在 |
| 网盘容量 | 首次转存仍回 `msg=夸克网盘空间不足…`；同一文件第二次提交成功（见 C3），容量处于边界状态 |

未删除任何网盘文件、未清应用数据、未退出/更换账号。

## 二、实际业务链

```
玩偶哥哥 详情(/voddetail/127612.html)
  → _expandPanShare 解析 pan.quark.cn/s/<pwdId>
  → QuarkWebApi.shareToken + listShare
  → Episode(url: quark://<pwdId>/<fid>)
  → player() → _playQuark
  → quarkTvApi.playUrl(fid)            （TV token 缺失 → src=null）
  → quarkTvApi.saveSharePlayByFid      （转存 + 定位 + 取直链）
  → PlayerContent(parse:0, url=<直链>, header{UA, Referer})
  → player_facade VideoPlayerController.networkUrl
  → Media3 READY → position → history.write
```

## 三、验收矩阵

| 项 | 结论 | 证据 |
| --- | --- | --- |
| C1 分享解析 | **PASS** | `pan.share.extract src=web pwdId.len=12 passcode.len=0 files=1 first.name=Killhouse.2026.1080p.双语字幕(1).mp4`；另一片 `files=16 first.name=나를 사랑한 스파이 -HU-EP12.mkv`；详情页选集为 `[7.3GB] …mp4 · 轉存原畫#01`（`C1_detail.png`） |
| C2 原生扫码授权 | **BLOCKED** | 需真人扫码确认；本轮仅验证入口与二维码，未取得 `confirmed → exchange → token 保存` 的真实扫码证据，不冒充通过 |
| C3 分享转存 | **PASS（二次提交）** | 首次 `pan.share.save.status ok=false msg=夸克网盘空间不足，这集转存不进去…`；同文件再次提交 `ok=true url.len=522 name=Killhouse…mp4`，任务完成且文件已落盘（C4 由 `name` 精确回读确认） |
| C4 文件定位 | **PASS** | 转存后按 `fid` 对应文件名回读，`name=Killhouse.2026.1080p.双语字幕(1).mp4` 与分享内文件一致，未误选同目录其它文件 |
| C5 直链获取 | **PASS** | `media3.prepare ok host=dl-c-zb-u.drive.quark.cn hdr=2`（UA + Referer），未记录完整 URL；无直链过期刷新能力 → 记为能力缺口 |
| C6 Media3 播放 | **PARTIAL** | `media3.ready dur=9120834`（2:32:00）+ 真实画面（`C6_play_60s.png`：片头 STF 标识，00:05 / 2:32:00）+ 位置单调递增 + 无 Source error；但 75 s 墙钟内媒体时间仅推进 ~12 s（`pos 91→15021` 区间频繁 `缓冲中…`），**不满足「连续播放 60 秒」的严格口径** |
| C7 记录与续播 | **FAIL（身份不一致）** | 写入正常：`history.write site=玩偶 vod=/voddetail/127612.html flag=轉存原畫#01 pos=5176 dur=9120834`；但转存后再次播放同一集，记录变成 `vod=quarkown://8e231c88… flag=own pos=15021`，从详情页重新进入时 `media3.ready pos=0` —— 同一集存在 `quark://<pwdId>/<fid>` 与 `quarkown://<fid>` 两套身份，续播匹配失败 |
| C8 H1/H2 回归 | **PARTIAL** | H2 闸门沿用（`history.skip reason=pos-zero` 仍在，本轮无 00:00 记录产生）；H1 未构造受控坏线路，仍依赖 SOURCE-03-B-H 的三跳取证 |

## 四、本轮代码改动

只加诊断，不改业务逻辑（`lib/catvod/catvod_repository.dart`）：

- `_expandPanShare` → `pan.share.extract src=web pwdId.len=… passcode.len=… files=… first.name=…`
- `_playQuark` 入口 → `pan.play.begin pwdId.len=… fid.len=… tv=…`
- 转存返回 → `pan.share.save.status ok=… needLogin=… url.len=… name=… msg=…`

日志不含 token / cookie / 完整直链（直链只记 `url.len` 与主机名）。

## 五、发现的问题

1. **C7 记录身份不一致（必修）**：转存成功的集在自有盘侧以 `quarkown://<fid>` 身份记录，详情页起播用 `quark://<pwdId>/<fid>`，两者不互通 → 续播回 0。
2. **容量边界**：同一文件首次 `capacity limit`、第二次成功，说明剩余空间极紧；后续自动化测试需先确认可用空间。
3. **Quark 链路带宽**：7.3 GB / 1 GB 级文件在本机网络下频繁缓冲，媒体时间推进远慢于墙钟，60 s 连续播放难以稳定达成。
4. **C2 真实扫码**：必须由人完成，本轮无法闭环。

## 六、对 SOURCE-03-D 的建议

- 统一 pan 集身份：以 `pwdId + fid` 为规范键，`quarkown://` 只作为解析结果，不参与历史键。
- 为 Quark 直链增加过期刷新与失败重取（本轮仅记为缺口）。
- 准备小体积 Quark 样本（≤300 MB）用于 60 s 连续播放验收。
- 授权验收改由真人扫码，脚本只负责取证与断言。
