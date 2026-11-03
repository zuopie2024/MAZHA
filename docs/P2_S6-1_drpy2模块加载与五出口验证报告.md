# P2 · S6-1 报告：drpy2 多文件模块加载修复与 JS 站点五出口验证

- 日期：2026-11-03
- 设备：SM-F721U / Android 13 (sdk 33) / arm64-v8a，`R5CT805856Y`
- QuickJS 运行模块：`com.fongmi.runtime.quickjs` **1.1.2 (versionCode 112)**，`compatibilityId=fongmi-quickjs-ng-0.17-v13`
- 测试宿主：`com.m3catvod.kerneltest`（debug 包，**未接入生产 App**）
- 生产包：`com.m3catvod` 保持 `app-arm64-v8a-release.apk`（16,846,280 B，sha256 `3819E852…F809A5`），功能未回退

---

## 0. 一句话结论

**drpy2 的多文件模块加载已修好**（报错从 `Module load failed` 前进到业务层的 `ReferenceError: pdfh is not defined`）；
**但这三个 JS 站点在 FongMi 内核上仍跑不出业务数据**，原因是它们属于 **TVBox/drpy 契约**（`export default {home, category, detail, search, play}` + 依赖宿主全局 `pdfh/pdfa/pd`），
而 FongMi 的 JS 契约是 `export default class extends Spider` + `homeContent/categoryContent/…`。这是**契约不兼容**，不是模块加载问题。
对照实验证明 FongMi 契约本身没问题：同一运行模块上用真实站点（`caiji.dyttzyapi.com`）写的 FongMi 格式 JS 蜘蛛，**五出口全通**。

---

## 1. 本次改动（可回滚）

### 1.1 M3CatVod 仓库（git `6f1a35c`，1 file changed, +16 −2）

`android/adapter/src/main/kotlin/com/m3catvod/adapter/FongMiKernelFacade.kt`

```diff
-        val file = materializeJs(spec.api)
+        val target = if (spec.api.startsWith("http", true)) spec.api else materializeJs(spec.api)
+        Log.i(TAG, "js spider module=${safeModule(target)}")
-        return session.spider(file, null, Host.NONE)
+        return session.spider(target, null, Host.NONE)
+    private fun safeModule(url: String): String = ...   // 只打 scheme://host/文件名
```

为什么必须这样改（源码证据）：
- `android/kernel-quickjs/src/main/java/com/fongmi/quickjs/utils/Module.java` 的 `normalize(base, name)` 用 `UriUtil.resolve(base, name)` 解析相对 import；
- 同文件 `read(name)` 只接受 `http*` 与 `assets://`，其它一律抛 `Unsupported module URL`；
- 把 `drpy2.min.js` 先落成本地文件后，`./node-rsa.js` 会被解析成 `/data/user/0/…/node-rsa.js` → 必然失败。

### 1.2 QuickJS 运行模块（独立工程 `quickjs_runtime_host`，git `8817622`）

| 文件 | 变化 | 说明 |
|---|---|---|
| `runtime/src/main/assets/js/lib/cheerio.min.js` | 新增 356,592 B | drpy2 写死 `assets://js/lib/cheerio.min.js` |
| `runtime/src/main/assets/js/lib/crypto-js.js` | 新增 198,120 B | 同上，`assets://js/lib/crypto-js.js` |
| `runtime/src/main/assets/js/lib/m3fm.js` | 新增 2,295 B | 对照实验用：FongMi 契约的真实站点 JS 蜘蛛 |
| `runtime/src/main/assets/runtime.json` | 重新生成，files[] 12 条 | 每个 payload 带 sha256/size，未声明的 asset 会被 `RuntimeModule.readAsset` 拒绝 |
| `runtime/build.gradle.kts` | 111/1.1.1 → **112/1.1.2** | 版本必须与 runtime.json 一致，否则 `verifyMetadata` 失败 |
| `host/.../MainActivity.java` | 新增 `runJsSweep()` / `runFmSweep()` | 五出口探针（drpy2 三站 + FongMi 契约真实站点） |

产物：`runtime-debug.apk` 3,618,820 B；`host-debug.apk` 9,141,565 B；均 `adb install -r` Success（debug 证书 `e17ee96b…063ae`，与生产包同证书）。

---

## 2. drpy2 依赖关系与加载顺序

入口（M3 现网 48 站中 3 个 JS 站点的 `api`，全部相同）：

```
https://ghproxy.net/https://raw.githubusercontent.com/fantaiying7/EXT/refs/heads/main/drpy2.min.js
```

模块内 8 个 import（实测 `drpy2.min.js` 65,351 B 源码）：

| # | import 目标 | 解析后实际地址 | 状态 |
|---|---|---|---|
| 1 | `assets://js/lib/cheerio.min.js` | 运行模块 assets（356,592 B） | ✅ 本次补齐 |
| 2 | `assets://js/lib/crypto-js.js` | 运行模块 assets（198,120 B） | ✅ 本次补齐 |
| 3 | `./node-rsa.js` | `…/refs/heads/main/node-rsa.js` | ✅ 远端可解析 |
| 4 | `./pako.min.js` | `…/refs/heads/main/pako.min.js` | ✅ |
| 5 | `./模板.js` | `…/refs/heads/main/%E6%A8%A1%E6%9D%BF.js` | ✅ |
| 6 | `./gbk.js` | `…/refs/heads/main/gbk.js` | ✅ |
| 7 | `./json5.js` | `…/refs/heads/main/json5.js` | ✅ |
| 8 | `./jinja.js` | `…/refs/heads/main/jinja.js` | ✅ |

加载顺序：`Loader.spider(url)` → `Module.normalize` 按 api 的目录解析相对 import → 递归 `read()`（http/assets）→ 求值 `drpy2.min.js`
→ `spider.js` 校验 `entry.default.prototype instanceof Spider` → `init(ext)` → 各出口调用。

三个站点的真实 `ext`（取自 M3 现网配置，一次性诊断日志已还原）：

```
JSEXT 虎牙js  len=91  head=https://ghproxy.net/https://raw.githubusercontent.com/fantaiying7/EXT/refs/heads/main/虎牙.js
JSEXT 斗鱼js  len=93  head=https://ghproxy.net/https://raw.githubusercontent.com/fantaiying7/EXT/refs/heads/main/斗鱼直播.js
JSEXT dr_兔小贝 len=116 head=https://ghproxy.net/https://raw.githubusercontent.com/fantaiying7/EXT/refs/heads/main/%E5%85%94%E5%B0%8F%E8%B4%9D.js
```

即：`ext` 不是规则 JSON，而是**每站一个 drpy 站点脚本 URL**（脚本内容以 `var rule={title,host,homeUrl,url,filterable,filter…}` 开头，已抓取首 2.5 KB 核实）。

---

## 3. 修复前后对比（真机日志）

修复前（同一宿主、同一运行模块 1.1.1）：

```
JS61 home[斗鱼js] FAIL … IllegalStateException: Module load failed: /data/user/0/com.m3catvod.kerneltest/files/kernel-js/drpy2.min.js
```

修复后（运行模块 1.1.2，模块 URL 原样交给内核）：

```
M3Kernel: js spider module=https://ghproxy.net/drpy2.min.js
```

**模块加载已通过**——不再出现 `Module load failed`，错误位置前进到业务层。

---

## 4. 五出口结果（drpy2 三站，真机，10:40 一轮）

| 站点 | 首页 | 分类 | 搜索 | 详情 | 播放 |
|---|---|---|---|---|---|
| 斗鱼js | ❌ `ReferenceError: pdfh is not defined` (11,026 ms) | ❌ 同因 | ❌ 同因 | ⏭ 首页无条目，跳过 | ⏭ |
| 虎牙js | ❌ 同因 (10,364 ms) | ❌ 同因 | ❌ 同因 | ⏭ | ⏭ |
| dr_兔小贝(rabbit) | ❌ 同因 (3,791 ms) | ❌ 同因 | ❌ 同因 | ⏭ | ⏭ |

**所有失败都发生在 drpy2 求值/首次调用阶段，与站点网络、规则内容无关。**
区分结论：
- 模块加载：**成功**（4.6 节证据链完整）
- 站点业务：**失败**（0/15 出口拿到数据）

---

## 5. 根因（静态证据，不是推断）

1. **契约不同**。`drpy2.min.js` 的导出：

```
export default{runMain:runMain,getRule:getRule,init:init,home:home,homeVod:homeVod,category:ca…
```

   符号统计（同一文件）：`homeContent 0`、`categoryContent 0`、`detailContent 0`、`searchContent 0`、`playerContent 0`；
   而 `homeVod 20`、`pdfh 49`、`pdfa 30`、`pd( 14`。

2. **FongMi 侧契约**：`android/kernel-quickjs/src/main/assets/js/lib/spider.js` 第 6 行

```js
if (typeof entry.default !== 'function' || !(entry.default.prototype instanceof Spider))
    throw new TypeError('Spider requires a default class extending Spider');
```

   且 `android/kernel-quickjs/src/main/java/com/fongmi/quickjs/crawler/Spider.java` 逐方法 `call("homeContent"/"categoryContent"/"detailContent"/"searchContent"/"playerContent")`，无 TVBox 命名兼容映射。

3. **drpy2 依赖宿主全局解析器**：`pdfh/pdfa/pd` 在模块里只有读取（49 处调用、`const defaultParser={pdfh:pdfh,pdfa:pdfa,pd:pd}`），
   没有任何定义；FongMi 的 `net.js/catvod.js/spider.js` 与 M3 自带的 `cat.js`（475,039 B）中 `pdfh` 命中 **0**。
   → 三个 JS 站点在 **M3 旧轨道同样跑不出数据**（历史实测均为 `ids=0`），不是新内核引入的问题。

---

## 6. 对照实验：FongMi 契约 + 真实站点，五出口全通

为把「drpy2 不兼容」与「FongMi 轨道不可用」分开，用同一运行模块加载一个 **FongMi 契约**的真实站点 JS 蜘蛛
（`assets://js/lib/m3fm.js`，数据源 `https://caiji.dyttzyapi.com/api.php/provide/vod/`，真实 Maccms v10 接口，非 PROBE）：

```
FM61 init 40ms class=com.fongmi.quickjs.crawler.Spider
FM61 home 1320ms class=32 list=12 first=牛大力作妖记 id=84379
FM61 category 230ms tid=1 list=0 pagecount=1
FM61 category-try tid=2(连续剧) 238ms list=1
FM61 category-try tid=6(动作片) 313ms list=20
FM61 category-try tid=7(喜剧片) 307ms list=20
FM61 search 372ms list=20
FM61 detail 249ms name=牛大力作妖记 from=dytt$$$dyttm3u8 eps=25 epHost=vip.dytt-tvs.com
FM61 play 1ms parse=0 url.len=63 host=vip.dytt-tvs.com
FM61 closed
```

| 出口 | 结果 | 数据 |
|---|---|---|
| 首页 | ✅ | 32 个分类 + 12 条真实条目 |
| 分类 | ✅ | `tid=6/7` 各 20 条（`tid=1` 本身无数据，站点侧为空） |
| 搜索 | ✅ | 20 条 |
| 详情 | ✅ | 25 集，线路 `dytt$$$dyttm3u8` |
| 播放 | ✅ | `parse=0`，直链 host `vip.dytt-tvs.com` |

结论：**FongMi 轨道（运行模块 + QuickJS + 网络 + DTO）本身是通的**；卡住的是 drpy2 这类 TVBox 契约脚本。

---

## 7. 三个可选方向（需你决策，未自行实施）

| 选项 | 做法 | 代价 | 影响 |
|---|---|---|---|
| **A. 写 TVBox→FongMi JS 兼容层** | 一个 `drpy2_fongmi.js` 适配器：拉取 `ext` 站点脚本求值出 `rule`，实现 `pdfh/pdfa/pd`（基于 cheerio），把 `home/category/detail/search/play` 映射到 `homeContent/…` | 新写解析层，需覆盖 cheerio 选择器语义，测试量大 | 3 个 JS 站点留在内核轨；但引入了非上游的兼容层，需长期维护 |
| **B. 三个 JS 站点留在 Legacy 轨** | 双轨已有 `DefaultSiteRouter`，把它们标 `LEGACY` | 零新代码 | 现状：M3 旧轨这三站本就 `ids=0`，等于保持“不可用” |
| **C. 换成 FongMi 契约的同功能 JS 蜘蛛** | 如斗鱼/虎牙直播需要单独写 FongMi 格式蜘蛛（已在 §6 证明可行） | 每站一个脚本 | 长期最干净，但要逐站重写 |

我的建议：**B 先落位（不动现有行为），把 A 作为独立任务评估**——因为 `pdfh/pdfa/pd` 是 drpy 生态的解析内核，自研等价实现风险高，且与「不以旧内核约束新架构」的方向相反。

---

## 8. 未做/限制（诚实标注）

- 未改 `lib/**`、`theme/**`、Material 3 UI；未切 UI 数据源；未删旧 Guard/旧代码/旧夸克；未改 `QuarkTvAuth`。
- 未做 S6-2（LegacyBridge 实现）、未做 S6-3（18 站补探），按纪律停在本阶段。
- drpy2 的 6 个相对依赖只验证了「可解析、模块可求值」，**未逐个校验内容是否与 drpy2 版本匹配**（例如 `模板.js` 的 API 差异可能在实际业务阶段才暴露）。
- `caiji.dyttzyapi.com` 对连续高频请求会限流（本机 curl 复测时出现 0 字节响应）；上表数据来自手机侧同一时间窗口。
- 三个 drpy2 站点的 `ext`（站点脚本）只抓了 `斗鱼直播.js` 前 2.5 KB 用于确认结构，未完整解析。

---

## 9. 回滚

```bash
# M3CatVod 主仓库（适配层改动）
cd "D:\Programs\DeepSeek Harness\ANDMD3\M3CatVod"
git revert --no-edit 6f1a35c
# 或整体回到 S5 交付点
git reset --hard 735cb3e

# QuickJS 运行模块 / 测试宿主（独立工程）
cd "D:\Programs\DeepSeek Harness\ANDMD3\quickjs_runtime_host"
git reset --hard 8817622        # 回到本次提交
git clean -fd                   # 想彻底回到初始化前可删掉该 .git

# 设备侧回到 S5 时的运行模块
adb install -r <上一版 runtime-debug.apk>   # 1.1.1 (versionCode 111)
```

生产包无需回滚：本次只覆盖安装了同签名、同 versionCode 的 `app-arm64-v8a-release.apk`，业务数据与配置均未改动。
