# Batch 2 最终真机补测：重新解析 · 页面级错误恢复

- 执行日期：2026-11-09
- 任务性质：Batch 2 最终补充验收（只验证，不改代码）
- 执行前基线：`main`、HEAD `d9dfd28`（含代码修复 `4337e32`）、工作区 clean、设备 `RFCX61NMQQM` 在线、已安装 APK `05C2E585…14FA`（安装时间 14:01:03）
- 测试源：固定 `🚌巴士 | 动漫 / Dm84`
- 测试片：《全民御兽：开局山海经，我横扫全球》`site=Dm84 vod=5333.html flag=线路1`（484 集，单集约 01:42）
- 本轮代码改动：**无**（只新增本文档）

## 一、测试一：重新解析完整链路 —— PASS

操作步骤（真机）：

1. 巴士源 → 该片详情 → 立即观看，进入播放。
2. 记录起始身份：`history.write site=Dm84 vod=5333.html flag=线路1 ep.len=18`，`media3.ready pos=0 dur=102293`。
3. 播放中打开「更多 → 播放会话 → 重新解析」。

原始日志（逐行摘录，`source_03_b.log`）：

```
14:31:19.799037 SOURCE_03_B player.reparse flag=线路1 ep.len=18
14:31:20.241008 SOURCE_03_B media.resolve site=Dm84 flag=线路1 parse=1 hdr=0 url.host=hhjx.hhplayer.com url.len=159
14:31:20.708082 SOURCE_03_B player.reparse ok url.len=342 parse=0 hdr=0
14:31:20.989929 SOURCE_03_B media3.prepare ok host=ltshwy.gtimg.com hdr=0
14:31:20.990150 SOURCE_03_B media3.ready pos=0 dur=102293
14:31:21.211812 SOURCE_03_B media3.ready pos=50514 dur=102293
```

逐项对照：

| 要求 | 证据 |
| --- | --- |
| 重新解析开始 | `player.reparse flag=线路1 ep.len=18` |
| 新的解析请求 | `media.resolve … url.len=159`（14:31:20，晚于 14:30:21 的首次播放解析） |
| 新解析结果 | `player.reparse ok url.len=342 parse=0`（直接可播地址，非旧值） |
| 进入新的 Media3 prepare | `media3.prepare ok host=ltshwy.gtimg.com`（紧接其后 0.28 s） |
| Media3 ready | `media3.ready pos=0 dur=102293`，随后 `pos=50514` 续播 |
| 影片/集/线路一致 | 前后均为 `vod=5333.html / flag=线路1 / ep.len=18`，时长 `102293` 未变 |
| 旧会话释放 | 该窗口只有一次 `media3.prepare`，无并行第二路 prepare、无旧会话 ready 回写 |
| 历史记录 | 重新解析前后所有写入均为同一键 `site=Dm84 vod=5333.html flag=线路1 ep.len=18`（共 25 条进度更新，无新键、无重复条目） |

结论：**PASS**。重新解析确实重新取地址，并且新地址进入了新的 Media3 会话。

## 二、测试二：错误恢复入口 —— 部分 PASS

### 2.1 播放器内错误卡（stage 层）—— PASS

复现方式：断开 Wi-Fi/移动数据后播放触发 `Source error`（未修改订阅源与用户数据）。

错误卡实际内容与按钮：

```
播放失败
源站没能提供可播放的视频流，换一条线路试试
诊断：Video player had error wx: Source error
[重新解析]  [重试]
```

**重试**点击结果：

```
14:34:17.335257 SOURCE_03_B player.retry attempt=1 flag=线路1 ep.len=18
14:34:17.733677 SOURCE_03_B media3.prepare ok host=ltshwy.gtimg.com hdr=0
14:34:17.733807 SOURCE_03_B media3.ready pos=0 dur=102293
```

**重新解析**点击结果（同一错误卡，恢复网络后）：

```
14:35:51.004338 SOURCE_03_B player.reparse flag=线路1 ep.len=18
14:35:52.049373 SOURCE_03_B media.resolve site=Dm84 flag=线路1 parse=1 hdr=0 url.host=hhjx.hhplayer.com url.len=159
14:35:52.582326 SOURCE_03_B player.reparse ok url.len=342 parse=0 hdr=0
14:35:52.889206 SOURCE_03_B media3.prepare ok host=ltshwy.gtimg.com hdr=0
14:35:52.889288 SOURCE_03_B media3.ready pos=0 dur=102293
```

- 两个入口语义不同：`重试` 只重建当前会话（`player.retry`），`重新解析` 走 `media.resolve` 重新取地址。
- 未出现页面级与 stage 级同时触发的重复恢复。
- 恢复后影片/集/线路不变；离线期间写入 `history.skip reason=pos-zero`，没有污染历史。

### 2.2 页面级 `该源要求解析器：N` 分支 —— NOT_TESTED

- 代码已按错误类型分流（`该源要求解析器：N` → `重新解析`；`这条线路没有直链` → `返回换线路`），但本轮**未能稳定复现该页面并点击验证**。
- 尝试过的复现路径：断网后重放、断网后重新解析、断网后切集——都先落到播放器内 stage 错误卡或停在旧内容，未进入 `content.url` 为空且 `content.jx` 非空的页面级分支。
- 按任务要求不破坏订阅源、不动用户数据，故不做更强制的构造。

## 三、历史记录检查

- 全程 `site=Dm84 vod=5333.html flag=线路1 ep.len=18`，重新解析、重试、错误恢复都没有产生新身份键。
- 离线失败时 `history.skip reason=pos-zero site=Dm84 ep.len=18 pos=0 dur=0`，未写入零进度记录。

## 四、是否发生代码修改

无。本轮只做真机验证与文档，`lib/`、`test/`、`pubspec.yaml`、`android/` 均未改动。

## 五、自动化测试

沿用收尾提交的结果（本轮未改代码，未重跑全量）：

- `flutter test`（顺序归一化 11 + sequencer 16 + 面板 3 + 轨道 + 错误文案）= **43 / 43 passed**
- `flutter analyze lib` = **169 issues / 0 error**

## 六、验收矩阵

| 项 | 结果 |
| --- | --- |
| 重新解析（修复后完整链路） | **PASS** |
| 播放器内错误卡：重试 | **PASS** |
| 播放器内错误卡：重新解析 | **PASS** |
| 页面级 `该源要求解析器：N` 恢复入口 | **NOT_TESTED** |
| 页面级 `这条线路没有直链` 分支 | **NOT_TESTED** |
| 恢复后身份/历史不被污染 | **PASS** |
| 不可恢复错误不无限重试 | **PARTIAL**（`_retryPlayback` 上限 3 次为代码约束，本轮未在真机打到第 3 次） |

## 七、APK 与 Git

- APK：`app-arm64-v8a-release.apk`，**16,959,239 B**，SHA-256 `05C2E585C44EFF73F66A2F7A5A4B420119DD9FB7A9C443DE95E4FAB1CB8314FA`（本轮未重建，设备安装时间 14:01:03）
- 代码提交（既有）：`4337e32`
- 文档提交：`docs(player): Batch 2 最终真机补测报告`（本文档）
- 工作区：提交后 clean

## 八、尚未验证

1. 页面级 `该源要求解析器：N` 与 `这条线路没有直链` 两个分支的真机点击（需要更可控的错误构造手段）。
2. 同集连续重试到第 3 次的上限提示（真机上未构造出连续 3 次失败）。
3. Quark 授权/身份保护回归（本轮未触碰，未做真机验证）。
4. Fold/W25 回归（本轮未触碰，未做真机验证）。
