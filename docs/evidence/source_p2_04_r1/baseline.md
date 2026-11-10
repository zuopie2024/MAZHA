# SOURCE-P2-04-R1 基线（阶段 0 取证）

| 项目 | 值 | 取证方式 |
| --- | --- | --- |
| 仓库 | `M3CatVod` | — |
| 分支 | `main` | `git rev-parse --abbrev-ref HEAD` |
| HEAD | `3c1a7e631807f75f4448ca013794911a03d5c2af` | `git rev-parse HEAD` |
| 工作区 | 仅 `?? docs/evidence/source_p2_04_r1/`（本阶段新增证据目录） | `git status --porcelain` |
| 生产代码 | 零改动（本阶段只读） | 见提交前的 `git diff --stat` |
| 设备 | SM-W9025 / Android 15 | `getprop ro.product.model` / `ro.build.version.release` |
| App | `com.m3catvod`，`versionName=0.1.0`，`lastUpdateTime=2026-11-09 22:20:41` | `dumpsys package com.m3catvod` |
| 装机 APK | 17,013,535 B，SHA-256 `BAC20F3622A351C3D2DC636FB5B3950533A529A1DAF73515DDBAE342CF535E85` | 宿主 `Get-FileHash`，与 P2-03 基线一致 |
| 订阅 | `http://www.xn--sss604efuw.cc/tv`（`okhttp/3.15`），48 sites / 6 lives / 0 parses | 宿主拉取并解 base64 尾包 |
| 设备 configVersion | `497e334e` | `AGG summary ... ver=497e334e` |
| 宿主复算 configVersion | `60775829`（48 站） / `497e334e`（去掉被禁用的 `seed` 后 47 站） | `tools/` 复算，详见 `config_version_comparison.md` |

## 本轮真机探针（R1 复测）

- 触发方式：`am force-stop com.m3catvod` → `logcat -c` → `am start` → 等待 330 s → `adb logcat -d -s M3CatVod:V`
- 结果：`PROBE_SUMMARY tested=48 pass=23 partial=9 blocked=12 fail=4 elapsed_ms=142625`
- 原始日志：`probe_rerun.log`（775 行，本目录）
- 对比 P2-04 首轮：`pass=20 partial=11 blocked=13 fail=4 elapsed_ms=155647`

差异说明（写入 `e1_e2_recheck.csv`）：

- 由 `BLOCKED`（8 s 超时）转为有响应的站点：Dm84、ZPan、多多、少儿教育、JPan、Biliych、海绵。
- 仍为 `BLOCKED`：文采、吃瓜、厂长、奥特、立播、MDrive（MDrive 为 4 ms 即返回，属“仅返回分类”）。
- 首轮正常、本轮超时的站点（网络波动，不作分类依据）：剧圈、MTV、UC、风云、YpanSo、斗鱼js。

## 未采集项

- 巴士 Dm84 的 UI 级选集与播放未能取证：设备在多次点击后落到 Quark 网页视图、`uiautomator dump` 返回陈旧层级，
  本轮不做 UI 断言，相关项标 `NOT_TESTED`，只用 PROBE 阶段的 engine 级证据。
- 未对任何站点执行夸克重新授权。
