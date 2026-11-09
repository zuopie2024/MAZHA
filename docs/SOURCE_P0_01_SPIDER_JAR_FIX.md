# SOURCE-P0-01：Spider JAR 加载修复

> 基线：`c55507d`（SOURCE-AUDIT-01 审计交付）；本阶段只修 JAR 加载链，未动业务逻辑。

## 1. 缺陷回顾

订阅 `spider` 字段是 TVBox 的复合格式：

```
https://…/937f5abf….jpg;md5;9d5f341aa5f3353b50cc3bc16b4f3e8a
```

旧实现（`CatVodEngine.installSpiderJar`）把整串交给 `new URL()`，`;md5;…` 被算进请求路径 → **HTTP 404**；方法内也没有 md5 校验，失败只 `catch` 后继续，`dexLoader` 永远为 null。复测前的日志：

```
W M3CatVod: spider jar failed: https://…937f5abf….jpg;md5;9d5f341aa5f3353b50cc3bc16b4f3e8a -> java.io.IOException: HTTP 404
```

## 2. 修复内容

### 2.1 新增 `SpiderJarSpec`（纯 JVM 逻辑，可单测）

`android/catvod/src/main/java/com/m3catvod/catvod/SpiderJarSpec.java`

| 能力 | 行为 |
| --- | --- |
| `parse(raw)` | 按 `;md5;` 拆分 URL 与 MD5；大小写不敏感；重复 `;md5;` 只取第一段 |
| 旧格式兼容 | 无 `;md5;` 时 `md5 == null`，URL 原样保留 |
| 非法输入 | `empty` / `empty-url` / `unsupported-scheme`（非 http(s)）/ `empty-md5` / `malformed-md5`（非 32 位十六进制） |
| `md5Of(File)` | 流式计算小写 MD5，文件不存在抛 `IOException` |
| `matches(expected, actual)` | 大小写不敏感，任一侧为 null 视为不匹配 |
| `cacheKey()` | `url;md5;<hash或->`，URL 或 MD5 变化都会重装 |

### 2.2 重写 `installSpiderJar`

1. `parse` 失败 → 打日志 `spider jar spec rejected: reason=…` 并**保持现状**（不破坏已有 jar）。
2. 只按**真实 URL** 下载到 `spider.jar.download`；非 2xx 抛 `IOException("HTTP <code>")`；写完 `flush + fd.sync`。
3. 下载后计算 MD5：与配置不一致 → `spider jar md5 mismatch: expected=… actual=… size=… url=…`，删除临时文件并 **return**，旧 jar 与旧 `dexLoader` 原封不动。
4. 校验通过 → 旧 jar 先改名 `spider.jar.bak`，再换入新文件（`rename` 失败退回拷贝 + 删除）。
5. 建 `DexClassLoader` 并跑 `Init` / `seedAllContextFields` / `seedStaticContext`；任何一步抛错 → **回滚**：删新 jar、还原 `.bak`、`dexLoader` 恢复到旧值、`spiderRef` 恢复，并打 `spider jar failed: url=… -> …`。
6. 成功 → `spider jar ready: url=… md5=… actual=… size=… bytes`，删除 `.bak`。

新增私有工具：`downloadJar`、`copyFile`、`deleteQuietly`。未改动 `loadBundledNativeLibs` / 类名解析 / 站点创建等其它逻辑。

## 3. 自动化测试

`android/catvod/src/test/java/com/m3catvod/catvod/SpiderJarSpecSelfTest.java`（不依赖 JUnit，直接 `javac` + `java` 运行，共 **21 条断言**）：

```
PASS valid spec parsed / url has no md5 suffix / md5 captured
PASS uppercase md5 lowercased
PASS legacy spec valid / legacy has no md5 / legacy url unchanged
PASS short md5 rejected / non-hex md5 rejected / empty md5 rejected
PASS null rejected / blank rejected / empty url rejected / file scheme rejected
PASS duplicate md5 keeps first / cacheKey differs on md5
PASS md5Of(hello) == 5d41402abc4b2a76b9719d911017c592
PASS matches is case insensitive / matches null is false / mismatch detected
PASS md5Of missing file throws
TOTAL passed=21 failed=0
```

> 说明：本机 Gradle 缓存里只有 junit 的 pom、没有 jar（离线），因此用等价的无依赖自测程序执行；覆盖点与任务书要求的 6 类场景一一对应。

## 4. 真机验证（SM-W9025 / RFCX61NMQQM）

### 4.1 JAR 安装

```
I M3CatVod: spider Init.init(application) ok: android.app.Application
I M3CatVod: spider jar ready: url=https://xiuxiu-pro-new.meitudata.com/posters/937f5abf1c7c4ff2f170d835c5c46c21.jpg
             md5=9d5f341aa5f3353b50cc3bc16b4f3e8a actual=9d5f341aa5f3353b50cc3bc16b4f3e8a size=1411181 bytes
```

- 下载地址不含 `;md5;`；MD5 与配置一致；文件 1,411,181 B 进入 `DexClassLoader`。
- 日志中**不再出现**旧的整串 URL 404。

### 4.2 探针复测（48 站全量，`probe done, tested=48`）

| 指标 | 修复前 | 修复后 |
| --- | --- | --- |
| 可实例化（init 成功） | 24 | **42** |
| 缺类（`Didn't find class`） | 17 | **0** |
| 首页有内容（ids>0） | 4 | **10** |
| 失败 | 23 | **6**（超时 4、NPE 1、方法签名 1） |

修复后有内容站点：

```
玩偶 ids=255 detail=525B play=yes
Dm84 ids=36 detail=521B play=yes
MTV1 ids=24 detail=2053B play=yes
多多 ids=24 detail=297B play=yes
seed ids=20 detail=0B play=no
吃瓜 ids=20 detail=316B play=yes
奶酪 ids=20 detail=79B play=no
光影 ids=20 detail=79B play=no
新6V ids=18 detail=1165B play=yes
点我切源 ids=1 detail=11B play=no
```

### 4.3 原 17 个被阻断站点的逐站结论

| 站点 | 修复后 | 说明 |
| --- | --- | --- |
| MTV1 | ✅ ids=24 | 类从订阅 jar 加载成功 |
| 吃瓜 | ✅ ids=20 | 同上 |
| 多多 | ✅ ids=24 | 同上 |
| 奶酪 | ✅ ids=20 | 详情仅 79 B |
| 光影 | ✅ ids=20 | 详情仅 79 B |
| seed | ✅ ids=20 | 详情 0 B，仍需上游确认 |
| 剧圈 | ⚠️ 超时 | 类已可加载，改为源站 8 s 无响应 |
| UC / 风云 / YpanSo / BpanSo / 有声小说 / 海绵 / 视界 / MDrive / AiDj / 瓜子 | ⚠️ ids=0 | 类已可实例化，`homeContent` 仍返回空 |

> 结论：**"JAR 是否装上"已闭环**（17 个缺类全部消失），但**不等于 17 站全部恢复**——6 站首页有内容，10 站仍需各自排查，1 站转为超时。

### 4.4 其余失败（与本次修复无关）

| 站点 | 结论 |
| --- | --- |
| 文采 / 奥特 / 立播 / 剧圈 | 源站 8 s 无响应（外部问题） |
| cc | `NullPointerException`（`XPath.homeContent`） |
| 糯米 | `NoSuchMethodError: No super method init(Context)`（实现签名不兼容） |

## 5. 构建

- APK **16,967,607 B / SHA-256 `99554523316475C03431A4BDA540E78923C9F10C10245622B9D9BCFB498C78BD`**
- `adb install -r` Success

## 6. 边界自查

- 未改夸克/玩偶/播放器/导航/历史/用户数据。
- 未补 category/search 探针，未做站源适配，未做聚合，未重构 CatVodEngine，未改订阅。
- 真机复测使用内核既有 `probeSites()`，未新增任何调试代码。
