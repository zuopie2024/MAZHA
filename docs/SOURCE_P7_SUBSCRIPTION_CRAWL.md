# 订阅发现层：格式识别 + 递归展开 + 来源保留

日期：2026-11-17　基线：`ea39cea` + 本批改动

## 一、为什么做这一层

原来的 `CatVodRepository.parse()` 只能处理三种输入：
一条配置地址、一段贴进来的 JSON、一篇列链接的网页（**只抽第一个能解析的链接**）。
实际订阅生态里常见的是：

- 配置里带 `urls`（多仓索引）或 `proxy`，子配置在下一层；
- 配置被 base64 塞进网页/图片正文（饭太硬一类）；
- 导航页给十几个链接，需要挑出真正的配置；
- 同一份配置被多个入口引用，不能重复抓。

这些都在 `lib/config/subscription_crawl.dart` 里统一处理，业务层（内核）拿到仍然是
一份合并后的 `TvBoxConfig`。

## 二、结构

```
输入地址
  └─ SubscriptionCrawler.crawl()
       ├─ 抓取（注入的 fetch，仓库传 _getText：okhttp/3.15 UA + 一次重试）
       ├─ detect(body)
       │    ├─ tvboxJson      → 交给注入的 parse（仓库的 _parseConfigText，含 spider/js 相对路径解析）
       │    ├─ urlsIndex      → 子地址入队（深一层）
       │    ├─ base64Json     → 解码后按 tvboxJson 处理
       │    ├─ htmlLinks      → 抽像配置的链接入队
       │    └─ jsonNoSites / unknown → 记错误节点
       ├─ 去重（visited，按绝对地址）
       ├─ 限深 maxDepth=2、限量 maxNodes=8（仓库侧）/12（默认）
       └─ 合并（TvBoxConfig.merge，key 冲突先到者胜）+ 来源 + 依赖
```

`SubscriptionCrawlResult` 给出四样东西：

| 字段 | 用途 |
| --- | --- |
| `config` | 合并后的站点表，直接给内核 |
| `nodes` | 每个地址的层号、识别格式、站点数、错误；单条失败不影响其它分支 |
| `siteSources` | 站点 key → 第一次出现的配置地址（排错/去重解释） |
| `dependencies` | spider jar（含 `a|b` 与 `;md5;` 拆分）、`js:` 库、解析器地址，去重保序 |

## 三、判定规则（可复核）

- **配置**：顶层 JSON 有非空 `sites`。
- **索引**：顶层有 `urls`（字符串数组或含 `url`/`api`/`name` 的对象数组）或 `proxy`（http 开头）。
- **base64**：先取不含空白的连续 base64 串（≥60），再取含空白的长串（≥200，去空白后解码）；
  解码结果必须含 `sites` 才认，避免把普通长串误判。
- **网页**：抽 `https?://` 链接，按「.json / tvbox / /tv / .txt/.js/.jar / github」打分，
  丢掉图片、备案、统计、网盘分享页；一次最多 6 条。
- **相对地址**：`./child.json` 按父配置地址解析成绝对地址。

## 四、接进现有链路

`lib/catvod/catvod_repository.dart`：

```dart
final crawl = await SubscriptionCrawler(
  fetch: _getText,
  parse: _parseConfigText,
  maxDepth: 2,
  maxNodes: 8,
).crawl(text);
if (crawl.isValid) { ... return _finish(crawl.config, first.url, watch); }
// 否则退回旧路径，错误信息不变
```

- 旧路径（直接解析 + 抽链接兜底）保留，发现层拿不到配置时行为与之前一致。
- 日志新增 `SOURCE_03_C crawl nodes=… fetched=… sites=… deps=…`，便于诊断「是网络失败、格式不支持，还是站源本身坏了」。

## 五、测试

`test/subscription_crawl_test.dart`，12 例全通过：

1. 单份配置直接解析，站点与来源都记下来
2. `urls` 递归合并，子配置站点带自己的来源
3. `maxDepth=0` 不展开
4. 环形引用（A→B→A）只抓一次
5. 重复子地址只抓一次
6. base64 藏在网页正文里能认出来
7. 导航页只抽像配置的链接，图片与网盘页丢掉
8. 子配置抓取失败只记节点，其它分支照常合并
9. `maxNodes` 限制总抓取数
10. spider / js / 解析器地址全部进依赖表（含 `|` 与 `;md5;`）
11. JSON 无 sites 无 urls 给出明确错误
12. 相对地址按父配置解析

`flutter analyze lib --no-pub`：**239 issues / 0 error**（新增 1 条 info）。

## 六、真机运行证据

装 2023 版后启动（14:27），设备上的真实订阅走的就是新链路。诊断日志
`/storage/emulated/0/Android/data/com.m3catvod/files/source_03_b.log`：

```
2026-11-17T14:27:46.420442 SOURCE_03_C crawl nodes=1 fetched=1 sites=100 deps=5
2026-11-17T14:27:47.523756 SOURCE_03_C crawl nodes=1 fetched=1 sites=49 deps=2
2026-11-17T14:28:19.177119 SOURCE_03_C crawl nodes=1 fetched=1 sites=100 deps=5
2026-11-17T14:28:20.085411 SOURCE_03_C crawl nodes=1 fetched=1 sites=49 deps=2
```

- 两条订阅都解析成功（100 站 / 49 站），首页正常出内容（`docs/evidence/source_p7_subscription_crawl/p7_crawl_app_2023.png`）。
- `nodes=1` 说明这两条订阅本身没有 `urls`/`proxy` 子配置，递归分支在真机上**未被触发**（`NOT_TESTED`，只有单测覆盖）。
- `deps` 分别为 5 / 2，说明 spider 与 js 依赖被识别并记下。

## 七、构建与其它

- APK（arm64 release，`--build-number=2023`）：`18,441,096 B`，SHA256 `4B3D2F2518BC57ED0BEBD6D55A890612C282CC6EC280FB1CA4E4517490905C90`，`versionCode=2023`，装机 `2026-11-17 14:28:03`（`adb install -r --user 0` → Success）。
- 相关测试：`test/subscription_crawl_test.dart`（12）+ `test/subscription_test.dart` + `test/config_fingerprint_test.dart` + `test/aggregate_search_coverage_test.dart` 全通过；`test/app_smoke_test.dart` 在**干净树**上同样失败（`webview_flutter_platform_interface` 在测试环境里没有平台实现），属既有问题，与本批无关。
- `git diff --stat 2692892 -- android spider pubspec.yaml` → `pubspec.yaml` 仅上一批的 `flutter_secure_storage` 1 行，`android/`、`spider/` 0 变更。

## 八、已知限制

- 未实现加密配置（AES/`**` 前缀一类）：识别为 `unknown` 并报错，不猜密钥。
- 依赖只做「收集」，不下载；jar/js 的下载与加载仍由内核负责。
- 真实外部订阅的端到端导入未在本批验证（**NOT_TESTED**），只做了离线单测。
- 抓取没有做域名级并发限速；深链很多时按 `maxNodes` 截断。
