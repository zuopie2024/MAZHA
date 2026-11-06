# SOURCE-03-C-R1 实施与验收报告（R1-2）

- 基线：`0444d92`
- 代码提交：`16aa6a5`
- 审计报告：`1af6c97`（[SOURCE_03_C_R1_AUDIT.md](SOURCE_03_C_R1_AUDIT.md)）
- APK：16,933,687 B / `2F0D5241D2E0932BF176572A8E9FA2CDC3ADA32BB7AEBE23B67DFDC43EB48A9C`
- 设备：SM-W9025（`RFCX61NMQQM`），已安装上述构建

## 一、改动（3 个源文件 + 2 个测试）

| 文件 | 改动 |
| --- | --- |
| `lib/catvod/pan_identity.dart` | 新增。`panCanonicalId` / `panFileId` / `isPanResource` / `isCanonicalPanId`，把 `quark://<pwdId>/<fid>` 与 `quarkown://<fid>` 归一为 `quark:file:<fid>`；空串、缺 pwdId、fid 为空、fid 非法、任何 http(s) 地址一律返回 `null` |
| `lib/providers/history_providers.dart` | `WatchRecord.key` 对夸克资源改用规范身份；`upsert` 合并同键记录时保留原来源字段（siteKey/vodId/flag/片名），且 0 进度不覆盖有效进度 |
| `lib/ui/player/player_view.dart` | 续播位置键：夸克资源用 `quark|quark:file:<fid>`，其余维持旧键；读位置时规范键未命中则回退旧键 |
| `test/pan_identity_test.dart` | 5 个用例：两个 scheme 归一一致、HTTP 不误判、异常输入返回 null、查询串剥离、非法规范值 |
| `test/history_identity_test.dart` | 4 个用例：两入口合并为一条且进度双向可读、零进度不覆盖、旧记录可读且能被规范身份命中、普通站源行为不变 |

**未改动**：`_expandPanShare`、`saveSharePlayByFid`、夸克授权、转存、文件定位、直链获取、Media3 播放、订阅与站源解析、播放器 UI、`WatchRecord` 的 JSON 结构。

## 二、静态检查与单元测试

- `flutter analyze lib`：**169 issues，0 error**，与基线一致（本次改动文件 0 告警）
- `flutter test test/pan_identity_test.dart test/history_identity_test.dart`：**9 / 9 通过**

覆盖点对应任务书 §四要求的 1–6 项：归一一致、HTTP 不误判、双向可读、旧记录可读、零进度不覆盖、普通站源不退化。

## 三、真机验收矩阵

| 项 | 结论 | 说明 |
| --- | --- | --- |
| P1 设备 A（详情页播放 ≥60 s） | **BLOCKED** | 重启后夸克原生授权态丢失（`tv=false`），播放触发 `QuarkAuthRequired`，弹出原生扫码浮层；未经真人扫码无法进入转存与播放 |
| P1 设备 B（网盘页读同一进度） | **BLOCKED** | 同上；自有盘入口同样需要 TV token |
| P1 设备 C（回详情页续播） | **BLOCKED** | 同上 |
| P1 设备 D（冷启动后续播） | **BLOCKED** | 同上 |
| P1 代码 + 单测 | **PASS** | 见上节 |
| P2 缓冲诊断 | **NOT_TESTED** | 按指令本轮只做 R1-2 |
| P3 直链生命周期 | **NOT_TESTED** | 同上 |
| P4 真人扫码 | **BLOCKED** | 需要用户本人扫码；二维码已能正常展示（本轮截图可见） |
| P5 容量核查 | **NOT_TESTED** | 未做写操作，避免重复转存 |
| H1/H2 回归 | **NOT_TESTED** | 沿用 SOURCE-03-B-H 结论，本轮未复测 |

## 四、阻塞点

唯一阻塞是**夸克原生授权态缺失**：`QuarkTvCredential` 里已无 TV token，`pan.play.begin ... tv=false`，播放入口只会弹出扫码浮层。

这不是代码缺陷，也不允许用旧 token 冒充扫码结果。需要用户在本机完成一次扫码确认，之后 A/B/C/D 四步才能继续。

## 五、下一步（待批准）

1. 由你扫码完成一次授权（或告知已有其他设备可用的授权态）；
2. 我重跑 P1 的 A/B/C/D/E 五步，重点验证：两条记录合并为一条、进度双向可读、冷启动仍能续播；
3. 之后再开 P2（缓冲诊断：Range/Content-Length/bufferedPosition/playbackState 采样），本轮不动播放器架构。

按纪律停在 R1-2，未进入 P2，也未进入 SOURCE-03-D。
