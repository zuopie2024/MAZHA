# SOURCE-P2-04-R1 摘要

| 任务 | 结论 | 状态 |
| --- | --- | --- |
| 1. Dm84 A 类依据复核 | 依据不足：P2-04 探针里 Dm84 的 search 从未执行（home 8 s 超时），A 来自聚合会话偶发命中；R1 用 `八仙！` 复测 quickSearch 返回 0 条。**A → C** | PASS（结论为降级） |
| 2. E 类拆分 | **E1=10 / E2=5 / 合计 15**；原始 21 站中 6 站本轮恢复响应（ZPan、多多、少儿教育、JPan、Biliych、海绵）转 C/F；5 站连续两轮 8 s 超时保留 E2 | PASS |
| 3. configVersion 差异 | 根因是**输入集合不同**：设备禁用 `seed` → 47 站输入（1247 字符）→ `497e334e`；宿主 48 站（1271 字符）→ `60775829`。算法/位宽/字段完全一致 | PASS |
| 4. Dm84 搜索→播放补验 | 实例化/初始化/详情 PASS（`vod_id=6343.html`，521 B 可解析）；search 0 命中；player `PLAY_URL_RETURNED=false`；选集/UI 播放 NOT_TESTED | PARTIAL |

## 最终分类（互斥，合计 48）

| A | B | C | D | E1 | E2 | F |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 4 | 4 | 14 | 0 | 10 | 5 | 11 |

调整前（P2-04）：A5 / B4 / C8 / D0 / E21 / F10。

## 关键证据

- 复测探针：`probe_rerun.log`，`PROBE_SUMMARY tested=48 pass=23 partial=9 blocked=12 fail=4 elapsed_ms=142625`
- 首轮对比：`../source_p2_04/probe_and_search.log`，`pass=20 partial=11 blocked=13 fail=4 elapsed_ms=155647`
- 站点级对照：`e1_e2_recheck.csv`（`old_*` / `new_*` 双列，原始超时未被覆盖）
- Dm84：`dm84_recheck.log`（7 条阶段记录）
- configVersion：`config_version_inputs/`（两端原始输入）+ `config_version_comparison.md`

## 需用户确认

- 夸克授权：玩偶播放仍 `BLOCKED`（`errno=11003 用户未确认授权`），需在设备上手动确认后才能继续验播放。
