# B2 主 Isolate 性能审计：52 s 输入延迟从哪来

- 现象（B 阶段真机）：点击搜索热词后界面长时间无反应；`AGG plan` 日志与点击时刻相差 **约 52 s**（tap 08:20:13.955 → plan 08:21:05.894）。
- 目标：定位「输入 → 会话建立」之间的阻塞点，区分 CPU 计算 / 同步等待 / 事件队列拥堵 / UI 帧阻塞，不是先调并发。

## 1. 采样手段

1. `PerfProbe.instance.startWatchdog()`：50 ms 周期定时器测「实际触发时刻 − 期望时刻」，累计 `lag_max` / `lag_avg` / `late_ticks`（late = 超过 25 ms 的次数）。
2. `PerfProbe.measure('parse.config')` / `measure('kernel.applyConfig')` / `measureSync('search.decode.inline')` / `measure('search.decode.isolate')` / `measureSync('search.vodFromJson')`。
3. 每次聚合搜索结束 `PerfProbe.instance.flush('agg sid=…')` 落一行 `PERF agg …` 到诊断日志（200 ms 批量写，见 `lib/diag/diag_log.dart` 改造）。
4. 点击时刻与 `AGG plan sid=…` 时间戳直接相减（同一设备时钟）。

## 2. 发现（改前）

| 环节 | 事实 | 是否阻塞主线程 |
|---|---|---|
| 订阅解析合并 | `parsedConfigProvider` 启动时最多解析 **8 条**订阅并 `TvBoxConfig.merge()`；280 站多仓单次 `parse.config` 可达 **13 s** | 是（`jsonDecode` + 合并 + 站点映射全在主 isolate） |
| 站点映射 | `Vod.fromJson`/站点表构建在搜索返回后同步跑 | 是 |
| 诊断日志 | 每行 `writeAsStringSync(..., flush: true)` + `existsSync`/`lengthSync`；搜索期 `SPIDER`/`AGG` 行密集 | 是（同步文件 IO，M3 上单行 1–5 ms，几百行即数百 ms） |
| 搜索会话 | 协调器 6 并发 × 20 s 单源 / 45 s 总预算，本身不阻塞；但会话建立前的 UI 事件要先被处理 | 否（异步），但被上面的同步段挤占 |
| 输入事件 | 点击落进 Flutter 引擎后需主 isolate 空闲才派发 | 是（表现为「点了没反应」） |

**结论**：52 s 不是「事件被系统吞掉」，而是**主 isolate 被「多源合并解析 + 同步日志 IO + 站点映射」长时间占用**，输入事件排在队列后面。这也解释了为什么同一时刻 `mCurrentFocus` 正常、`FocusedWindows` 有窗口、却没有 UI 响应。

## 3. 改动

| 改动 | 机理 |
|---|---|
| 启动只解析当前源（B2 隔离） | 把 8 条合并解析降为 1 条；280 站场景从「8 次解析 + 合并」降为 1 次 |
| `diag_log` 改 200 ms 批量缓冲 | 去掉每行同步 fsync；搜索期数百行日志合并成几次写 |
| `PerfProbe` 全链路埋点 | 让「谁慢」可量化，而不是靠体感 |
| > 64 KB 搜索结果改 `Isolate.run(decodeKernelJson)` | 大 JSON 解码移出主 isolate |
| 协调器汇总后 flush 指标 | 把一次搜索的性能画像落盘，便于回归对比 |

**明确没做**：没有提高并发 6、没有降低搜索站点数、没有隐藏结果、没有给 UI 加假 loading 掩盖。

## 4. 改后数据（W25，`docs/evidence/source_p7_b2_isolation/device_perf_agg.txt`）

| sid | lag_max | lag_avg | late/ticks | 主要耗时项 |
|---|---|---|---|---|
| 1（11:00，280 站首次解析） | 99 ms | 0 ms | 251/2781 | `parse.config` n=2 total=8794 ms（max 8121）· `kernel.applyConfig` n=2 max=1495 ms |
| 2（11:02，切换后搜索） | **3 ms** | 0 ms | 236/2112 | 仅解码/映射（均 < 1 ms/条） |
| 3（11:03，49 站源） | 21 ms | 0 ms | 128/1300 | `parse.config` 611 ms · `kernel.applyConfig` 502 ms |
| 1（19:41，280 站重启） | 60 ms | 0 ms | 255/3337 | `parse.config` n=3 total=23051 ms（max 13072） |
| 2（19:48） | **4745 ms** | 3 ms | 836/7321 | 解析高峰（280 站）仍出现一次 4.7 s 停顿 |
| 3（19:49，49 站） | 17 ms | 0 ms | 107/1407 | `parse.config` 1435 ms |

点击 → `AGG plan` 延迟：**≈268–280 ms**（改前 52 s）。

## 5. 仍未解决

1. **280 站源解析仍会停顿 4.7 s**（19:48 样本）：`parse.config` 的最大值 13 s 说明「单源大配置」的 JSON 解析与站点构建仍在主 isolate。下一步方向是把 `TvBoxConfig.fromJson` + 站点表构建整体下沉 isolate（需要模型可序列化，属阶段 B 范围）。
2. **`search.decode.isolate` 分支未被真实样本触发**：本批所有单源结果 < 64 KB，日志全是 `search.decode.inline`；该分支只有单测覆盖，真机 **NOT TESTED**。
3. `late_ticks` 基数大（每次搜索 1300–7300 tick）说明 50 ms 采样下仍有零星超时，属可接受范围（`lag_avg` 0–3 ms）。
