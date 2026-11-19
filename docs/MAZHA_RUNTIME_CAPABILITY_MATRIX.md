# MAZHA 运行时能力矩阵（阶段 B · B-2）

> 目的：导入一份配置后，能**不跑搜索**就说出「这里面每个站源需要什么运行时、当前到底能不能跑、不能跑的原因是什么」。
> 这份文档说明判定规则、代码位置、以及 W25 真机上真实产出的矩阵。所有数字都来自真机日志，不是推算。

---

## 1. 代码位置与入口

| 项 | 位置 |
| --- | --- |
| 判定与聚合 | `lib/catvod/runtime_capability.dart` |
| 站点模型 | `lib/config/tvbox_config.dart` 的 `TvBoxSite` |
| 打点位置 | `lib/catvod/catvod_repository.dart` 的 `_finish()`（配置解析完成、`isValid` 通过之后） |
| 日志标签 | `SOURCE_03_D RUNTIME_MATRIX …` |

每次解析出一份配置就无条件打一行，格式固定：

```
SOURCE_03_D RUNTIME_MATRIX total=234 java=165 js=51 py=3 cms=15 live=0 unknown=0 runnable=231 blocked=3 jar=yes why=no-python-runtime:3
```

字段含义：

- `total`：本配置的站点总数（含单文件站源合并进来的）。
- `java/js/py/cms/live/unknown`：六类运行时各自站点数。
- `runnable`：**当前内核真的能执行**的站点数。
- `blocked`：当前内核缺运行时、明确跑不起来的站点数。
- `jar`：配置是否声明了 `spider` 字段（Java spider 聚合 jar）。
- `why=…`：阻塞原因直方图；`why=none` 表示没有阻塞项。

---

## 2. 判定规则（`capabilityOf`）

判定的依据只有三样：`site.api`、`site.type`、配置里有没有 `spider`。**不看站点名字、不按站白名单硬编码**——加固壳站点不会因为名字被"猜"成可用。

| 条件 | 运行时 | runnable | reason |
| --- | --- | --- | --- |
| `api` 以 `csp_` 开头 | `javaJar` | 有 `spider` 才 true | 无 jar → `jar-missing` |
| `api` 以 `js_` 开头，或路径以 `.js` / `.js?` 结尾 | `javascript` | true | — |
| `api` 以 `.py` 结尾，或以 `py_` / `python` 开头 | `pythonMissing` | **false** | `no-python-runtime` |
| `type == 3` 且非 `csp_` | `liveStream` | true | — |
| `api` 是 `http(s)://` 普通地址 | `cmsHttp` | true | — |
| 其它形状 | `unknown` | false | `unknown-api-shape` |

补充说明：

- **Python 是不做假的**：配置里带 `.py` 站源时矩阵会把它计入 `blocked`，UI 的导入入口也直接拒绝并提示「不支持 Python 站源运行（当前内核没有 Python 运行时）」，不引入 Python 运行时（见阶段 A A5）。
- **JS 判定只看形状**：`.js` 结尾就认为 QuickJS 可执行；至于这个 JS 是 drpy 站点脚本、还是普通 npm 库，矩阵不做区分——它只回答"运行时在不在"，不回答"这个脚本是不是合法站点"。
- **不按站打补丁**：加固壳导致 `Didn't find class` 的站点，矩阵里仍然是 `javaJar/runnable=true`（jar 在、类该在），真实的加载失败由搜索期的失败分类（B-3）承担，二者不混。

---

## 3. W25 真机实测（APK 2050，SM_W9025 / RFCX61NMQQM）

### 3.1 单文件站源（饭太硬 49 站 + 1 个已导入 JS）

```
SOURCE_03_D RUNTIME_MATRIX total=49 java=46 js=3 py=0 cms=0 live=0 unknown=0 runnable=49 blocked=0 jar=yes
SOURCE_03_B site.initialize sites=50 lives=5 parses=0
SOURCE_02_ACTIVE ready key=src_c60b454b sites=50 gen=1 parse=931ms total=1367ms
```

耗时（`site.initialize` 前后口径）：配置解析 931 ms，整轮 1367 ms。

### 3.2 多仓聚合配置（`https://cdn.jsdelivr.net/gh/liu673cn/box@main/m.json`）

```
SOURCE_03_C node depth=0 fmt=tvboxJson ok=true sites=234 child=0 url=https://cdn.jsdelivr.net/gh/liu673cn/box@main/m.json
SOURCE_03_C nodes=1 fetched=1 sites=234 deps=113 index=0 child=0 child_ok=0 child_fail=0 skipped=0
SOURCE_03_D RUNTIME_MATRIX total=234 java=165 js=51 py=3 cms=15 live=0 unknown=0 runnable=231 blocked=3 jar=yes why=no-python-runtime:3
SOURCE_03_B site.initialize sites=235 lives=3 parses=27
SOURCE_02_ACTIVE ready key=src_e828cad2 sites=229 gen=3 parse=1031ms total=2129ms
```

- 234 站里 **231 站当前内核可执行**，3 站是 Python（明确阻塞，`why=no-python-runtime:3`）。
- `unknown=0`：没有出现"既不是 jar、也不是 js/py、也不是普通 http"的畸形站点，说明判定规则覆盖到了这套配置的全部分支。
- `sites=235`（234 + 1 个单文件 JS）与 `SOURCE_02_ACTIVE sites=229`（去掉 6 个禁用/无 api 的条目）差 6，属于配置内 `searchable=0` 一类被过滤掉的站点，不是丢站。

### 3.3 JS（drpy）站点的真实执行深度

`dr_*` 共 13 个 drpy 站点、3 轮探测合计 38 条站点级记录，按阶段统计：

| 阶段 | PASS | PARTIAL | FAIL | NOT_APPLICABLE | 结论 |
| --- | --- | --- | --- | --- | --- |
| instantiate | 38 | 0 | 0 | 0 | 类加载 + 实例化全通 |
| init | 38 | 0 | 0 | 0 | 初始化全通 |
| home | 38 | 0 | 0 | 0 | 首页分类全通（最多的返回 4 个分类） |
| category | 7 | 0 | 28 | 3 | 7 个能取到列表并带 `vod_id` |
| search | 0 | 38 | 0 | 0 | **全部 `hits=0`**（PARTIAL：能跑，但返回空） |
| detail | 4 | 0 | 3 | 31 | 只有拿到 `vod_id` 的才进详情 |
| player | 0 | 4 | 0 | 34 | 有详情才有播放，播放解析未拿到 PASS |

代表站点 `dr_360影视`（`api=https://cdn.jsdelivr.net/gh/liu673cn/box@main/libs/js/drpy2.min.js`）逐阶段原文见
`docs/evidence/source_p7_phase_b/device_drpy_dr_360_stages.txt`：

```
init     PASS     0 ms
home     PASS     3 ms     4 个分类
category PASS     183 ms   list_count=1 has_vod_id=true
search   PARTIAL  3 ms     kw=无数据/电影/naruto 三次均 hits=0
detail   FAIL     33 ms    vod_id=no_data
player   NOT_APPLICABLE    详情没有可用的播放线路
```

**这说明的是运行时能力，不是站点能力**：QuickJS 把 drpy 站点脚本跑起来了（否则 init/home 不会 PASS），站点自己的搜索接口在这套配置下返回空，属于内容侧问题。

### 3.4 drpy 资源可达性

| URL | 结果 |
| --- | --- |
| `https://cdn.jsdelivr.net/gh/liu673cn/box@main/libs/js/drpy2.min.js` | HTTP 200，43,377 B |
| `https://cdn.jsdelivr.net/gh/liu673cn/box@main/lib/drpy2.min.js` | HTTP **404**（配置里少数站点写的是这个路径，脚本取不到，运行期表现为"能实例化但没有数据"） |

---

## 4. 怎么读这份矩阵（给后续排障用）

1. `blocked>0` 且 `why=no-python-runtime:N` → 配置里有 N 个 Python 站点，除非接 Python 运行时，否则永远跑不起来；不要在搜索期把它们算成"站点失败"。
2. `jar=no` → 配置声明了 `csp_` 站点但没给 `spider` 地址，这类站点会在搜索期统一报 `jar-missing`，不是站点坏。
3. `unknown>0` → 出现了解析规则没覆盖的 `api` 形状，属于**判定规则要扩**，不是站点要打补丁。
4. `js` 很大而 `hit` 很小 → 先看 drpy 脚本地址是否 404（3.4），再看站点自身是否返回空（3.3），最后才怀疑运行时。

---

## 5. 边界（本轮不做）

- 不做 Python 运行时，不伪装支持。
- 不按站点名做兼容白名单/黑名单。
- 不在矩阵里承诺"站点一定有内容"——矩阵只描述运行时。
- 矩阵是**配置级**结论，搜索期的真实失败由 `AGG summary` 的 `kinds=` 负责（见 `MAZHA_PHASE_B_RUNTIME_AND_SCHEDULER_REPORT.md`）。
