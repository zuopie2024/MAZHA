# SOURCE-P2-03｜Spider 运行时调度与前台搜索保护

- 基线：代码 `d0655b4`、文档 `f63d354`、基线 APK `CA9FDF4C2A1560D569B5AE73D18342EBCFAA1150E3C2C2E26135F1E1C3138235`
- 设备：SM-W9025（`RFCX61NMQQM`），内屏 1856×2160，`versionName=0.1.0`
- 范围：只做调度与隔离，**不扩站源**；站源 JAR / Spider / 订阅 / 授权 / 播放器 / 导航 / TMDB 全部未动

## 1. 原始线程结构（P2-02 及以前）

| 环节 | 代码位置 | 行为 |
| --- | --- | --- |
| 探针启动 | `CatVodEngine.setConfig(...)` 末尾 | 每次订阅加载后 **自动** `new Thread(this::probeSites, "catvod-probe").start()`，48 站 × 7 阶段，实测 270–310 s |
| 单次调用 | `withTimeout(Callable, seconds)`（旧实现） | **每次调用 `new HandlerThread("catvod-call")` + `Handler.post`**，即"一次调用一条线程" |
| 超时 | 同上 `future.get(seconds)` | `TimeoutException` 后 `future.cancel(true)` **只取消 Future**，跑着的 Spider 不会停，线程靠任务自己 `quitSafely()` |
| 实例创建 | `private synchronized Spider spider(String key)` | 类级锁内 `create(site)` + `net = new Net()` + `init(context, ext)` + `spiders.put` |
| JS 源 | `JsSpider`：`newSingleThreadExecutor()` + `onJsThread(...).get()` | JS 源天然按实例串行 |
| Java 源（`csp_*`） | 无任何按实例串行 | 探针与前台可能同时进入同一个 Spider |
| 搜索预算 | `search(key, kw, quick)`：25 s，空结果再 `quick=false` 25 s | 单站最坏 50 s，而 Dart 协调器 9 s 就放弃 |

结论：所谓"唯一 Spider 执行线程"并不存在（`spiderThread` 只是给加固壳 `new Handler()` 用的 Looper 兜底，业务调用不跑在上面）。

## 2. 争用原因（实测复现）

链路：**订阅加载 → 探针自动全量跑 → 每阶段各起一条线程且超时不中断 → 探针与前台并发进入同一个 Spider（Java 源无实例串行）→ 前台调用排在探针遗留调用与 `synchronized spider(key)` 建实例之后 → 8 个搜索源全部 9 s 超时**。

P2-02 现场证据（修复前）：`AGG search … dur=9001–9003ms status=timeout` × 8、`AGG budget sid=2 … timeout=BudgetExceeded`，重启应用（探针重新开始前）同一关键词恢复正常。

补充观测（本轮）：探针同一站点连续 `start` 是串行的（`start → done → start`），但一次 8 s 预算超时后，**后续阶段仍会排在该 key 上并各自超时**，说明"超时不释放 key"会让一个卡死站点把整站后续阶段全部耗光，这是设计使然（不允许并发进入同一 Spider），需要用调度缓解而不是放开并发。

## 3. 最终调度方案

新增 `M3CatVod/android/catvod/src/main/java/com/m3catvod/catvod/SpiderTaskScheduler.java`（纯 Java，无 Android 依赖）：

- **统一排队 + 限并发**：`maxRunning=6`，**后台最多 1 条**（`backgroundLimit=1`），其余槽位留给前台。
- **按 key 串行**：`runningKeys` 集合保证同一站点同一时刻只有一个调用在跑；任务超时只让调用方放弃等待，key 保持占用直到任务真正结束（`orphan=1` 标记）。
- **前台插队**：`foregroundQueue` 永远先于 `backgroundQueue` 出队。
- **探针分阶段让路**：`yieldToForeground()`（前台排队中或 1.5 s 内刚有前台调用）→ 探针在每站/每阶段前 `awaitBackgroundIdle(8000)` 等后台在跑的调用收尾再继续。
- **不伪造取消**：`cancelBackground()` 只清空**尚未开始**的后台任务，已在跑的调用不受影响（日志 `SPIDER bg cancel dropped=N`）。
- **可观测**：每个任务打 `SPIDER queue/start/done/timeout/yield`，线程名 `spider-<key>-<slot>`，可据此核对前后台排队与执行时间。

`CatVodEngine` 侧改动：

- `private final SpiderTaskScheduler scheduler = new SpiderTaskScheduler(6, 1, line -> Log.i(TAG, line));`
- 旧 `withTimeout` 整个删除，改为 `withTimeout(key, foreground, callable, seconds)` 转发给调度器。
- 探针 5 个阶段（home 8 s / category 8 s / search 8 s / detail 8 s / player 10 s）全部 `foreground=false`，并在每个阶段前调用 `yieldStage()`。
- 对外 5 个入口（home / category / detail / player / search 两段）全部 `foreground=true`，预算 25 s。
- `setConfig()` 启动探针前 `scheduler.resumeBackground()` + 打一次 `SPIDER snapshot`。

## 4. 线程安全依据

- 线程模型没变：仍是"一次调用一条线程"，Spider 实现跑在自己线程上；只是**入队、限并发、按 key 串行**由调度器统一裁决。
- 同一 Spider 实例永不被两个线程同时进入（`runningKeys`）；`JsSpider` 自带的单线程 executor 因此也不会被并发触发。
- 没有把"唯一 Spider 线程"改成多线程池——调度器管理的是调用级别，不是把某个 Spider 变成并行执行。
- 超时不强杀第三方代码（JVM 无法安全中断），改为"调用方放弃 + key 保持占用"，避免超时后同一站点被重复并发进入。

## 5. 前台 / 后台优先级规则

| 规则 | 体现 |
| --- | --- |
| 前台永远先派发 | `pollRunnableLocked()` 先取 `foregroundQueue` |
| 后台并发受限 | `runningBackground >= backgroundLimit(1)` 时不再派发后台 |
| 后台在阶段边界让路 | `yieldStage()` → `yieldToForeground()` + `awaitBackgroundIdle(8000)` |
| 前台不受后台影响地占满槽位 | `maxRunning=6`，后台最多占 1 |
| 已在跑的调用不打断 | 只有排队任务可被取消；跑着的等它自己结束 |

## 6. 真机测试矩阵

| 场景 | 结果 | 证据 |
| --- | --- | --- |
| A 无探针时搜索正常 | PASS | P2-02 已验；本轮 `AGG summary … timeout=0` |
| B 探针运行中发起搜索 | **PASS** | 修复前 8 源全部 `dur=9001ms timeout`；修复后 `AGG summary sid=1 src=8 hit=3 empty=3 timeout=0 fail=2 n=5 ms=5925`（`A_search_during_probe.png`） |
| C 搜索中探针进入下一阶段 | PASS | 探针侧日志 `SPIDER yield reason=fg-recent since_fg=266ms`、`SPIDER yield reason=fg-queued` |
| D 连续多关键词旧会话失效 | PARTIAL | 设备端第二次点击未触发新会话（坐标命中问题）；会话失效由单测 `新词作废旧会话` 覆盖 |
| E 部分成功部分超时 | PASS | 同一次会话：`hasResults` 3 源（玩偶 454 ms、视界 733 ms、光影 3918 ms）、`empty` 3、`failed` 2（AiDj/新6V PlatformException） |
| F 搜索结束后探针恢复 | PASS | 搜索完成后继续出现 `SPIDER start key=厂长 prio=bg`、`斗鱼js prio=bg` |
| G 详情回源不受影响 | PASS | `detail[玩偶] ids=[/voddetail/134272.html] -> 459B`（路径式 id 原样保留） |
| H 玩偶 / 巴士专项 | PARTIAL | 玩偶搜索有结果且详情正常；播放本次进入转存线路未取到 `player[...]` 日志，未复测 |
| I 同 vodId 不同源不串源 | PASS（P2-02 基线 + 本轮沿用） | 来源选择表按 `siteKey|vodId` 列出（玩偶 `/voddetail/134272.html`、视界 `93964`），详情各自带源 |
| J 多轮无死锁 / 泄漏 / 残留 | PASS | `SPIDER snapshot fg=0 bg=0 running=0 running_bg=0 keys=[]` 出现于空闲；连续多轮搜索 + 探针无卡死 |

修复前后对比（同一关键词「救下蛟龙我坐拥整片大海」，均在探针运行中）：

| 指标 | 修复前 | 修复后 |
| --- | --- | --- |
| 有结果源 | 0 | 3 |
| 超时源 | 8 | 0 |
| 失败源 | 0 | 2 |
| 总耗时 | 9001 ms（全部撞 9 s 上限） | 5925 ms |

## 7. 原始日志

`docs/evidence/source_p2_03/scheduler_run.log`（1857 行，`adb logcat -s M3CatVod:V` 原始输出），其中关键片段：

```
SPIDER queue key=YGP prio=bg fg=0 bg=1 running=0
SPIDER queue key=玩偶 prio=fg fg=1 bg=0 running=1
SPIDER start key=玩偶 prio=fg wait=970ms thread=spider-玩偶-7
SPIDER done  key=玩偶 prio=fg run=262ms slot=6 result=ok
SPIDER yield reason=fg-recent since_fg=266ms
SPIDER start key=导演 … prio=bg …
SPIDER snapshot fg=0 bg=0 running=0 running_bg=0 bg_limit=1 keys=[] bg_cancelled=false
AGG summary sid=1 kw=救下蛟龙我坐拥整片大海 ver=497e334e src=8 hit=3 empty=3 timeout=0 fail=2 auth=0 n=5 ms=5925
detail[玩偶] ids=[/voddetail/134272.html] -> 459B
```

## 8. 测试结果

- 新增 `SpiderTaskSchedulerSelfTest`（`android/catvod/src/test/java/com/m3catvod/catvod/`，无 JUnit，`javac` + `java` 直跑）：**17 条断言全过**
  - 前台插队、同 key 最大并发=1、超时不释放 key（`orphan=1`）、跨站并发上限、取消后台只清排队、前台在排队时探针让路、空闲 1.5 s 后恢复。
- Flutter：`flutter test` → **123 通过 / 1 失败**，唯一失败是既有 `test/app_smoke_test.dart`（测试环境 `WebViewPlatform.instance == null`，与本阶段无关，改动前即失败）。
- `flutter analyze lib` → **168 issues / 0 error / 0 warning**（与 P2-02 基线持平）。

## 9. APK

- 文件：`build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`
- 大小：**17,013,535 B**
- SHA-256：**`BAC20F3622A351C3D2DC636FB5B3950533A529A1DAF73515DDBAE342CF535E85`**
- 安装：`adb install -r` Success（设备已运行该版本）

## 10. Git

- 代码：`feat(catvod): Spider 调用统一调度，前台优先、探针分阶段让路`
- 文档：`docs(source): SOURCE-P2-03 运行时调度与前台搜索保护`
- 工作区：提交后 clean

## 11. 未完成 / 限制

1. 场景 D（连续两个关键词）设备端只完成一次搜索，会话失效由单测覆盖，标记 PARTIAL。
2. 场景 H 的播放段本轮未取到 `player[...]`（进入转存线路），只验证了搜索与详情。
3. 探针一个站点被卡住时，后续阶段仍会在该 key 上各自耗掉预算（这是"不并发进入同一 Spider"的代价）；本轮通过限制后台并发 + 阶段让路把影响压到最小，没有改变这一语义。
4. 调度器上限 6、后台 1 是经验值，未做 48 源全量压测。
