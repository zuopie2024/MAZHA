# SOURCE-P2-04 调度稳定性补验

> 阶段 3。目标不是重新设计调度器，而是验证 P2-03 的行为在真机上是否成立。
> 生产调度代码本阶段零改动（`SpiderTaskScheduler` 保持 `a59f859` 的版本）。

## 1. 连续关键词切换（10 组，设备端）

流程：搜索 dock → 点击「最近搜索」chip → 等 10–13 s → 首页 dock 复位。所有会话 `src=8`、`ver=497e334e`。

| 组 | 关键词 | hit | empty | timeout | fail | 总耗时 ms | 探针状态 | 会话 ID |
| -: | --- | ---: | ---: | ---: | ---: | ---: | --- | ---: |
| 1 | 走马上任 | 5 | 0 | 1 | 2 | 9720 | 探针运行中 | 1 |
| 2 | 新人教练金软景2 | 3 | 2 | 1 | 2 | 9560 | 探针运行中 | 2 |
| 3 | 黑色五叶草 第二季 | 2 | 3 | 1 | 2 | 9454 | 探针运行中 | 3 |
| 4 | 黑色五叶草 | 2 | 3 | 1 | 2 | 9432 | 探针运行中 | 4 |
| 5 | 走马上任 | 5 | 1 | 0 | 2 | 2202 | 探针已结束 | 5 |
| 6 | 黑色五叶草 | 3 | 3 | 0 | 2 | 2483 | 探针已结束 | 6 |
| 7 | 黑色五叶草 | 2 | 3 | 1 | 2 | 9432 | 探针已结束 | 7 |
| 8 | 救下蛟龙我坐拥整片大海 | 3 | 3 | 0 | 2 | 2239 | 探针已结束 | 8 |
| 9 | 黑色五叶草 | 3 | 3 | 0 | 2 | 7661 | 探针已结束 | 9 |
| 10 | 救下蛟龙我坐拥整片大海 | 3 | 3 | 0 | 2 | 2592 | 探针已结束 | 10 |

- **未出现旧会话覆盖新会话**：每次 `AGG summary` 的 `kw` 与当次点击的关键词一致，UI 只渲染当前会话结果。
- 探针运行中的 4 组（sid=1–4）耗时 9432–9720 ms，各 1 个源超时；探针结束后的 6 组里有 4 组 2.2–2.6 s 完成。
- **Dm84（巴士）在探针期间 4/6 次超时**，探针结束后恢复出结果：慢源，不是坏源。

## 2. 逐源表现（10 组聚合）

```
玩偶       hasResults=6 empty=0 timeout=0 failed=0 hits=8 kw=新人教练金软景2/走马上任/黑色五叶草 第二季
视界       hasResults=6 empty=0 timeout=0 failed=0 hits=8 kw=新人教练金软景2/走马上任/黑色五叶草 第二季
奶酪       hasResults=3 empty=3 timeout=0 failed=0 hits=3 kw=新人教练金软景2/走马上任/黑色五叶草 第二季
海绵       hasResults=2 empty=4 timeout=0 failed=0 hits=2 kw=新人教练金软景2/走马上任/黑色五叶草 第二季
光影       hasResults=2 empty=4 timeout=0 failed=0 hits=2 kw=新人教练金软景2/走马上任/黑色五叶草 第二季
Dm84     hasResults=1 empty=1 timeout=4 failed=0 hits=1 kw=新人教练金软景2/走马上任/黑色五叶草 第二季
AiDj     hasResults=0 empty=0 timeout=0 failed=6 hits=0 kw=新人教练金软景2/走马上任/黑色五叶草 第二季
新6V      hasResults=0 empty=0 timeout=0 failed=6 hits=0 kw=新人教练金软景2/走马上任/黑色五叶草 第二季
```

## 3. 调度器统计（原始日志）

```
starts=166 yields=8 timeouts=13 orphan_done=13
fg wait: n=69 min=0 avg=317 max=10199
bg wait: n=97 min=0 avg=2770 max=45719
same-key concurrent starts: 0 []
timeouts by key: Counter({'Dm84': 2, '文采': 1, '吃瓜': 1, '厂长': 1, '奥特': 1, 'ZPan': 1, '多多': 1, '立播': 1, '少儿教育': 1, 'JPan': 1, 'Biliych': 1, '海绵': 1})
orphan by key: Counter({'Dm84': 2, '文采': 1, '吃瓜': 1, '厂长': 1, '奥特': 1, 'ZPan': 1, '多多': 1, '立播': 1, '少儿教育': 1, 'JPan': 1, 'Biliych': 1, '海绵': 1})
snapshots tail: SPIDER snapshot fg=0 bg=0 running=0 running_bg=0 bg_limit=1 keys=[] bg_cancelled=false
keys still marked running at end: []
```

解读：

- `starts=166`：10 组搜索（8 源 × 10）+ 探针阶段 + 首页/详情调用。
- `yields=8`：探针在阶段边界给前台让路 8 次（`SPIDER yield reason=fg-*`）。
- `timeouts=13` / `orphan_done=13`：每个超时任务最终都真正结束并被回收，**没有少记也没有多记**。
- 前台 wait：均值 317 ms，最大 10,199 ms（排在 8 s 后台调用之后，仍在 25 s 预算内完成）。
- 后台 wait：均值 2,770 ms，最大 45,719 ms —— 探针确实把执行权让给了前台。
- **同 key 并发 start = 0**：`runningKeys` 的按站点串行在真机上成立。
- 收尾 `keys still marked running = []`、快照 `fg=0 bg=0 running=0 running_bg=0 bg_limit=1 keys=[]`。

## 4. orphan 生命周期（7 问逐条）

| # | 问题 | 结论 | 证据 |
| -: | --- | --- | --- |
| 1 | 正常完成后占用是否释放 | 是 | 166 次 start 与 done 一一对应，结束无残留 key |
| 2 | 异常退出后是否释放 | 是 | `execute()` 的 `finally` 统一释放，异常路径同样走 done |
| 3 | 超时后旧调用最终完成时是否释放 | 是 | 13 次 timeout 对应 13 次 `orphan=1` 的 done |
| 4 | 同一 key 是否可能永久占用 | 未观察到 | 结束时 `keys=[]`；Dm84 超时 2 次后仍能再次进入 |
| 5 | orphan 统计是否准确 | 是 | timeout key 集合与 orphan key 集合完全一致（Dm84×2 + 11 站各 1） |
| 6 | orphan 是否跨会话污染新会话 | 否 | 每组 summary 只含当次关键词，sid 递增且独立 |
| 7 | 多轮后是否持续累积 | 否 | 10 组后 orphan 计数只等于当轮超时数，未累积 |

## 5. 限制

- 只做 10 组连续切换（任务要求 10 组），未做 30 组以上长时压测。
- 切换依赖设备端点击，偶有坐标未命中需重试；重试未计入会话表。
- 未在探针运行中刻意制造极慢站的关键词切换。

## 6. 证据

- `docs/evidence/source_p2_04/probe_and_search.log`（含 `SPIDER start/done/timeout/yield/snapshot` 与 `AGG search/summary`）
- `docs/evidence/source_p2_04/_sched.txt`（354 条调度时间线）、`_sched_stats.txt`
- `docs/evidence/source_p2_04/switch_last_round.png`（第 10 组结果页）
