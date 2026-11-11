# SOURCE-P3-1 真机证据说明

设备：SM-W9025（Android 15，1856×2160），APK `17,130,931 B / 739FDB6D2C72951DFCB6559DF20B2B304CA17CD38C94BD6C19021D147EF133AB`，装机 `lastUpdateTime=2026-11-11 20:12:32`。

## 复现命令

```
# 冷启动 + 抓日志（每轮搜索前）
adb shell am force-stop com.m3catvod
adb shell logcat -c
adb shell am start -n com.m3catvod/.MainActivity
# 搜索页输入关键词（或点最近搜索/热词 chip），等待 45 s
adb shell logcat -d -s flutter:V > p31_logcat_kw_<kw>.log
```

日志里可直接核对：

- `AGG config … sites=48 enabled_sites=47`：配置站源总数与启用数。
- `AGG plan sid=N kw=… src=30 conc=6 per_src_ms=20000 overall_ms=45000`：本轮参与源与预算。
- `AGG request sid=N src=<站源> kw=… budget_ms=20000`：**每个站源一条**，证明多源真实发起搜索。
- `AGG search sid=N src=<站源> … status=<hasResults|empty|failed|timeout|busy|needsAuth> n=<命中数>`：单源结果。
- `AGG summary sid=N … src=30 hit=… empty=… fail=… busy=… auth=… unhealthy=… n=… ms=…`：收口统计。
- `AGG detail sid=<站源> vod=<vodId> ok=true`：详情页打开结果。

## 文件对照

| 文件 | 对应步骤 |
| --- | --- |
| `p31_logcat_kw_naruto.log` | 关键词 1 `naruto`（冷启动首轮，30 条 request） |
| `p31_logcat_kw_jiaolong.log` | 关键词 2 `黑色五叶草 第二季`（点最近搜索 chip 触发） |
| `p31_logcat_kw_shanggongzhu.log` | 关键词 3 `尚公主（臻彩）` |
| `p31_logcat_final_naruto.log` | 最终构建复验（含 `AGG config sites=48`） |
| `p31_run_summary.txt` | 三轮统计、三站详情、两段播放的汇总表 |
| `ui_search_all_*.png` | 「全部」视图：去重分组、`全部 N` chip、年份+来源副标题 |
| `ui_search_all_jiaolong.png` | 同名不同年份保留为 3 组（保守去重的直观样本） |
| `ui_detail_moli.png` | 视界（界面标注「茉莉｜多线」）详情：电影《火影忍者剧场版：忍者之路》 |
| `ui_detail_wanou.png` | 玩偶详情：《火影忍者：忍者之路（普通话版）》 |
| `ui_detail_bus.png` | 巴士（Dm84）详情：番剧《火影忍者》，线路 1/2/3 |
| `ui_detail_bus_episodes.png` / `ui_episodes_bus.png` | 线路 1 的 578 集列表 |
| `ui_play_bus.png` | 第 1 集播放（`PLAYER init ok dur=0:23:24.608 1280x720`） |
| `ui_play_ep02.png` | 切到第 02 集播放（`dur=0:23:28.149 1920x1080`） |

## 隐私

日志与截图已扫描：无 `http(s)://`、无网盘分享链接、无 `pwd=`/`fid=`/`sign=`/`token=`、无 `Authorization`/`Cookie`；32+ 位十六进制仅为配置指纹两段（`caa8f739…`、`9032d8ac…`）。来源选择弹窗中的分享链接原文未截图入册（该问题记在报告 §9 N3）。
