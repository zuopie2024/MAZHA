# P7 · Spider 故障可解释诊断（任务 A）

基线：`03a5f57`（jar 落地与缺类证据）→ 本批代码 `2326918`。
真机：W25 / Android 15，装机 `versionCode=2033`。

## 1. 已知根因（不重复调查）

| 事实 | 证据 |
| --- | --- |
| 订阅 JAR 可下载 | `http://oss4liview.moji.com/thd_file/2026/11/17/ff5af105e608d6389b89d59586515c70.jpg` → HTTP 200，`1,047,475 B` |
| MD5 与配置声明一致 | `5a934007fb34ec762c2e7d25dbdc865d` |
| 引擎安装成功 | `spider jar ready: url=… md5=5a934… actual=5a934… size=1047475 bytes` |
| dex 中没有目标 `csp_*` | 解包 `classes.dex`（40,024 B）后零命中，仅 `com/github/catvod/spider` 包名 |
| 存在加固资源 | `assets/wexguard_v7.so`、`wexguard_v8.so`、`wexshinidie.guard`（983,479 B） |

结论：这批失败属于 **加固壳 + 内核不支持**，不是下载失败、不是 MD5 不符、不是 ClassLoader 隔离。
按任务要求**未做解密/脱壳/绕过**，只记录可观测证据。

## 2. 故障分类（`lib/catvod/spider_failure.dart`）

11 类：`spider-class-missing`、`spider-md5-mismatch`、`spider-download-failed`、`spider-file-invalid`、
`spider-classloader-failed`、`spider-dependency-missing`、`spider-constructor-failed`、
`spider-initialize-failed`、`spider-runtime-failed`、`spider-timeout`、`spider-unknown`。

判定顺序（刻意从具体到笼统）：

```
class-missing → timeout → md5 → download → dependency
→ classloader → constructor → initialize → file-invalid → runtime → unknown
```

`DexClassLoader` 判定**先于**「初始化失败」：加载器报错文案里也常带这四个字，但根因是加载器而不是 `init()`。

同时把 `Didn't find class "X" on path: DexPathList[[zip file "Y"]]` 里的类名与 jar 路径抠出来，
`needsPackedRuntime` 让「加固壳缺类」与「普通缺类」在统计上分开。

## 3. 每条失败保留的诊断字段

`sourceKey`、`siteName`、`className`、`jarPath`、`exceptionType`、`message`、
`needsPackedRuntime`、`readableReason`，`toJson()` 输出 `source_key / kind / packed_runtime / reason`。

**已知缺口（如实记录）**：探针（PROBE JSON）本身不含 spider 的源地址与声明/实际 MD5，
因此 A4 的聚合维度只有「异常类型 + 类名 + 落地 jar 路径」，MD5 维度缺失。

## 4. A4：82 条的逐条归因与聚合

数据源 `C:\pt\p7\probe_lines.txt`（设备 logcat 1187 条），聚合产物
`docs/evidence/source_p7_spider_failure/a4_failure_aggregation.json`。

| 项 | 数量 |
| --- | --- |
| `instantiate=FAIL` 记录 | 83 |
| `java.lang.IllegalStateException` | 82 |
| `java.lang.NoSuchMethodError` | 1（无可解析类名） |
| 落到 `fallback-spider.jar` | 82 |
| 无 jar 路径 | 1 |
| 不同类名 | 62 |
| 聚合组（类型+类名+jar） | 62 |
| 最大单组 | 10（`csp_WexAppV7Guard`） |

归因结果：**82 条 = `spider-class-missing`（加固壳缺类）**；1 条 = 待查
（`NoSuchMethodError`，无类名，归 `spider-runtime-failed`）。
**没有任何一条属于下载失败或 MD5 不符。**

## 5. 真机验证（2033）

聚合搜索「走马上任」：

```
AGG summary sid=1 kw=走马上任 src=152 planned=152 hit=10 empty=12 timeout=5 fail=123
busy=1 auth=1 budget=ok max_dur=11509ms
kinds=busy:1,spider-class-missing:114,spider-runtime-failed:9,timeout:5 n=38 ms=28434
```

对比此前「一律 PlatformException / IllegalStateException」：

| 现在 | 数量 | 说明 |
| --- | --- | --- |
| `spider-class-missing` | 114 | 可直接判定为加固壳/内核不支持 |
| `spider-runtime-failed` | 9 | 站点自身逻辑异常，附原始类型 |
| `timeout` | 5 | 站源超时（Java 侧「源站 N 秒没有响应」） |
| `busy` | 1 | 调度排队 |
| 合计 | 129 | 与 `fail=123 + busy=1 + timeout=5` 对齐 |

样本行（截断类名，避免日志过长）：

```
AGG spider_failure sid=1 src=360_spider kind=spider-class-missing class=com.github.catvod.spider.csp_SP360 packed=true
AGG spider_failure sid=1 src=1905       kind=spider-class-missing class=com.github.catvod.spider.csp_Web1905 packed=true
```

证据：`docs/evidence/source_p7_spider_failure/device_agg_classification_2033.txt`。

## 6. 结论

| 项 | 结论 |
| --- | --- |
| 分类器 | PASS（单测 6 例 + 真机 152 源一轮） |
| A4 聚合 | PASS（62 组，82 条同根因，1 条待查） |
| 加固壳运行时 | **NOT_SUPPORTED**（内核无普通 DexClassLoader 之外的解密能力） |
| 逐站打补丁 | 未做（按任务要求） |

## 7. 测试

`test/spider_failure_test.dart` 6 例：缺类归类与类名/jar 提取、超时优先、md5/下载/依赖/构造/初始化/文件/ClassLoader
八类分别命中、runtime/unknown 兜底、A4 分组（同类才合并）、`toJson` 稳定字段。

`flutter test test/spider_failure_test.dart test/aggregate_search_coordinator_test.dart` → 34 passed；
`flutter analyze lib --no-pub` → 0 error。
