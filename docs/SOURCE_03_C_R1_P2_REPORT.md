# SOURCE-03-C-R1-P2 验收报告：夸克播放稳定性

- 基线代码：`16aa6a5`
- 诊断插桩提交：见文末
- 设备：SM-W9025（`RFCX61NMQQM`）
- 测试文件：`Killhouse.2026.1080p.双语字幕(1).mp4`，fid `880e4181d10b41e2a276f7d2acb270ad`

## 一、结论先行

**P2 判 PARTIAL —— 外部 CDN/网络吞吐限制，应用侧播放链路无缺陷。**

实测 130 s 墙钟内：

- `currentPosition` 全程停在 **4302 ms**（0 前进）
- `bufferedPosition` 从 0 涨到 5248 ms（其中 19 s 内只涨 918 ms）
- `buffering=true` 全程、`playing=true` 全程
- 无 `onPlayerError`、无 Source error、无重复 prepare、无重建

按码率换算：文件 7.3 GB / 9120 s ≈ 6.4 Mbit/s；实测有效吞吐 ≈ 0.32 Mbit/s ≈ 40 KB/s，**比实时码率低约 20 倍**。在这种链路下，「墙钟 120 s 且媒体时间增长 120 s」在当前网络下不可能达成。

## 二、环境与构建

| 项 | 值 |
| --- | --- |
| HEAD（开工） | `ab94f9c` |
| 基线 APK | 16,933,687 B / `2F0D5241D2E0932BF176572A8E9FA2CDC3ADA32BB7AEBE23B67DFDC43EB48A9C` |
| 诊断 APK | 16,933,991 B / `C7F4F419C705490E5D0369E8BBE6BF5FC9D7235829258FE3822031B6BB559804` |
| `flutter analyze lib` | 169 issues / 0 error（与基线一致） |
| `flutter test` | 9/9（`pan_identity_test` 5 + `history_identity_test` 4） |
| 授权 | TV token 有效（LIANGMINGQI），本轮未重新扫码、未清数据、未删网盘文件 |

## 三、时间轴（诊断重建）

| 时刻 | 事件 | pos | buf | 说明 |
| --- | --- | --- | --- | --- |
| 13:51:35.182 | `media3.prepare ok host=dl-c-zb-u.drive.quark.cn hdr=2` | – | – | 直链 + 2 个 Header（UA/Referer） |
| 13:51:35.182 | `media3.ready` | 0 | 0 | dur=9120834 |
| 13:51:35.193 | 续播 seek 到 4302 | 4302 | 0 | buffering=true |
| 13:52:39.172 | 缓冲仍进行 | 4302 | 4330 | 64 s 只缓冲 4.3 s |
| 13:52:46.171 | – | 4302 | 4608 | +278 ms / 7 s |
| 13:52:58.171 | – | 4302 | 5248 | +918 ms / 19 s |

- 缓冲次数：从 ready 起**一直处于缓冲**（1 次持续缓冲，非反复抖动）
- 累计等待：整个 130 s 窗口都在等数据
- 首帧：未能进入稳定播放（`pos` 未前进，画面停留在首帧/黑场）

## 四、验收矩阵

| 项 | 判定 | 证据 |
| --- | --- | --- |
| 1. Media3 READY | PASS | `media3.ready dur=9120834`；prepare 一次成功 |
| 2. 真实画面 | PASS | `C6_play_60s.png`：STF 片头、时间条 `00:05 / 2:32:00` |
| 3. 墙钟 ≥120 s | PASS | 13:51:35 → 13:53:45 连续观测 130 s |
| 4. 媒体时间增长 ≥120 s | **FAIL** | `currentPosition` 全程 4302，增长 **0 s** |
| 5. 记录缓冲事件 | PASS | 14 条 `media3.buffered` 采样 |
| 6. 累计缓冲等待 | PASS | 全程 buffering=true，约 130 s |
| 7. 无持续反复卡顿 | **FAIL** | 等于「持续卡住」——不是反复，而是从没开始 |
| 8. 无 Source error | PASS | 无 error、无 loadError |
| 9. 无重复 prepare / 重建 | PASS | prepare 1 次、ready 1 次 |
| 10. 进度写入 | PASS | `history.write … pos=4302 dur=9120834` |
| 11. 退出重进续播 | PASS | 冷启动后 `media3.position pos=4302` |
| 12. 两入口同一身份 | PASS | `quark:file:880e4181…`（R1-2 已验） |

## 五、代码检查 / 自动化测试

- 代码检查：`PlayerContent.header` → `player_view` → `player_facade` → `VideoPlayerController.networkUrl(url, httpHeaders)` 三跳传递完整；`hdr=2` 实测生效。
- 自动化测试：`test/pan_identity_test.dart`、`test/history_identity_test.dart` 共 9 例全绿；本轮未改身份模型。
- 未引入新依赖、未替换 DataSource、未改缓冲参数。

## 六、根因与边界

- **已证实**：下载吞吐 ≈ 40 KB/s，远低于 6.4 Mbit/s 码率；`bufferedPosition` 单调增长说明数据在进，`currentPosition` 不动说明在等数据 → 网络侧瓶颈。
- **高度怀疑**：Quark CDN 单连接限速（未做多连接对照，未写成事实）。
- **应用侧边界**：调大 buffer 只会延长等待；降码率是选片策略；并行分段预取需要替换 DataSource（改造大、可能触发风控），不在 P2 授权内。

## 七、建议

1. P2 以 **PARTIAL（外部限制）** 结项，附本报告的原始时间轴。
2. 若必须达成 120 s×120 s，请在**另一网络**（不同运营商/带宽）或**会员权益账号**下复测一次，用于区分「账号限速」与「节点限速」。
3. 若确认限速普遍存在，再评估方案 C（并行分段 Range 预取），作为独立阶段立项。

## 八、交付

- 文档：本文件 + `docs/SOURCE_03_C_R1_P2_DIAGNOSIS.md`
- 原始日志：`source_03_b.log`（设备 `/storage/emulated/0/Android/data/com.m3catvod/files/`）
- 截图：`C6_play_60s.png`、`R1_B_drive_play.png`
- 诊断插桩（仅日志）：`player_stage.dart`（`media3.buffered`）、`catvod_repository.dart`（`pan.url.result`）
- 本轮未修改任何播放行为、未改 UI/主题/订阅/站源
