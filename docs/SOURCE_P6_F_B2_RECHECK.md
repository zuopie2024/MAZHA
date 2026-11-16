# SOURCE-P6-F 第 5 项补验：播放入口与真机链路

基线 `main @ df5933b`。

## 1. 入口定位

- `_EpisodeChip.onTap` -> `playSourceEpisode(siteKey, vod, group, episode)`；该函数确实 `Navigator.push(PlayerView(...))`，参数齐全、无提前 return。
- 真机现象是点击未命中：胶囊命中高度仅约 26-28dp，坐标稍偏即落空；另一次为系统 Settings/VPN 弹窗抢前台。

## 2. 修复

`_EpisodeChip` 外包 `ConstrainedBox(minWidth: 44, minHeight: 40)` + 居中，视觉不变，仅扩大触控区。未新增测试专用入口。

## 3. 验收

| 项 | 结果 |
| --- | --- |
| 1 详情->播放上下文 | PARTIAL（链路核对完整，缺现场截图） |
| 2 默认竖屏 | PARTIAL（initState 强制 portraitUp，未改） |
| 3/4 全屏进出 | NOT_TESTED |
| 5 抽屉交互 | NOT_TESTED |
| 6 当前集高亮 | PASS（单测） |
| 7 切线路集数刷新 | PASS（单测） |
| 8 新集地址更新 | NOT_TESTED（provider 换 key 重取地址的路径已就位） |
| 9 索引不错位 | PASS（8 例单测） |
| 10 音轨/画质/字幕/倍速 | NOT_TESTED（相关文件零改动） |
| 11 无重复选集入口 | PASS |
| 12 动态色 | PARTIAL（链路已接，缺截图） |

## 4. 构建

APK 17,360,435 B / `D5B81716599783348B11BEE66CFE1CAB1AFDC47148C3C3C9C79AACD6A59C196F`；analyze 220 issues / 0 error；测试 15 passed。
