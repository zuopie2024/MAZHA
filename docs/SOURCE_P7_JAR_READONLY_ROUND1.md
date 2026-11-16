# 第 7 项 · JAR 只读逆向（第一轮盘点与接口能力矩阵）

只读阶段：**未修改、未替换、未重打包任何 JAR**；仅做文件哈希、清单、DEX 字符串与域名扫描。

## 一、盘点（项目内 JAR）

| 文件 | 大小 | SHA256 前 16 位 | 结构 |
| --- | --- | --- | --- |
| `android/app/src/main/assets/spiders/fallback.jar` | 685,819 B | `9CD59EFECF1A83D8` | `classes.dex` 1,643,820 B + `META-INF/MANIFEST.MF` |
| `android/app/src/main/assets/spiders/gao.jar` | 266,777 B | `646C5449E06BCEEA` | `classes.dex` 1,156,116 B + `META-INF/MANIFEST.MF` |
| `android/app/src/main/assets/kernel-test/spider.jar` | 2,393 B | `BFE0B6A3A734CB34` | 测试壳 |
| `android/catvod/libs/catvod-api.jar` | 150,195 B | `22FF4C3BC857CEEB` | CatVod 接口定义 |
| `android/catvod/libs/catvod-api-fixed.jar` | 147,061 B | `3EBEE15E1645EE52` | 上述的修复版 |
| `android/catvod/libs/quickjs-api.jar` | 333,010 B | `4BB292CF5C598F2C` | QuickJS 桥 |
| `android/kernel-quickjs/libs/wrapper-java.jar` | 768,688 B | `F132C8F28B6663F5` | 内核包装 |
| `docs/evidence/source_p2_06_3_2/fallback_spider.jar` | 685,819 B | 同上（同哈希副本） | 证据副本 |
| `docs/evidence/source_p2_06_3_2/gao_device.jar` | 266,777 B | 同上（同哈希副本） | 证据副本 |
| `docs/evidence/source_p2_06_3_2/spider_dev.jar` | 1,411,181 B | `DA3F3A7AFCFCDED4` | `classes.dex` 37,704 B + `assets/ftyguard_v7.so`(85,616) + `ftyguard_v8.so`(102,440) + `ftyshinidie.guard`(1,288,188) |

> 说明：两个站源包是 **DEX 容器**（`classes.dex`），不是 `.class` 包；`spider_dev.jar` 带 `ftyguard` 原生壳与 `.guard` 资源，属加壳/校验方案，只读分析只能到字符串层。

## 二、DEX 字符串证据（域名与网盘标记）

`fallback.jar`（dex 1.64 MB）域名 Top：`www.slf4j.org`(7)、`www.dmmiku.com`(6)、`anime1.me`(3)、`imgsrc.baidu.com`(2)、`d1zquzjgwo9yb.cloudfront.net`(2)、`drive.uc.cn`(2)、`dm84.top`(2)、`v.anime1.me`(2)、`www.pansearch.me`(2)。
网盘标记：`quark` 2、`drive.uc.cn`/分享路径 2、`aliyun*` 3、`xunlei` 2。

`gao.jar`（dex 1.16 MB）域名 Top：`api.bilibili.com`(8)、`frodo.douban.com`(5)、`www.aliyundrive.com`(4)、`api2.rinhome.com`(4)、`jable.tv`(4)、`zhaoziyuan1.cc`(4)、`www.histar.tv`(3)、`www.xb6v.com`(3)。
网盘标记：`aliyundrive|alipan|aliyuncs` 16、`pan.baidu` 1、`115` 1、`xunlei` 1。

## 三、能力矩阵（严格区分证据强度）

| 能力 | 结论 | 证据强度 |
| --- | --- | --- |
| 存在阿里云盘相关调用/域名 | **已确认（字符串层）** | observed：`www.aliyundrive.com` ×4、`aliyundrive/alipan` ×16 |
| 存在 UC 网盘相关调用 | **已确认（字符串层）** | observed：`drive.uc.cn` ×2 |
| 存在夸克标记 | **已确认（字符串层）** | observed：`quark` ×2（与 UC 同源的分享路径不足以区分，需类级分析） |
| 存在百度网盘标记 | **已确认（字符串层）** | observed：`imgsrc.baidu.com`、`pan.baidu` ×1（后者可能是图床/普通链） |
| 存在迅雷标记 | 已确认（字符串层） | observed：`xunlei|thunder` |
| 具体鉴权方式（Cookie / token / 签名） | **无法确认** | 需 dex 方法级解析，本轮未做 |
| 分享链接解析、文件列表、下载直链、刷新机制 | **无法确认** | 仅有域名，无接口路径证据 |
| 各接口当前是否可用 | **不得宣称** | 未做联网验证；夸克相关源在真机上表现为「需扫码登录」 |

## 四、下一步（按 DOCX 顺序，先证据后接入）

1. dex 方法级解析（`baksmali`/`dexdump` 类工具或自写 DEX 解析器）提取类名、方法签名、字符串常量引用关系，定位网盘相关类。
2. 对定位到的类做**只读**调用链还原（鉴权字段、请求头、签名参数、分享 ID 提取、直链刷新）。
3. 联网验证只在获得明确接口形态后进行，且与既有 `spider/` 只读边界一致；验证结果区分 confirmed / inferred。
4. 形成正式「接口能力矩阵 + 证据」报告后，才讨论真实接入方案（夸克 / UC / 阿里云盘 / 百度网盘）。

## 五、附：第 6 项核心目标（TMDB 联动）核验结论

- 代码链：`AppearanceSettings.tmdbLanguage`（`zh-CN`/`en-US`/`fr-FR`…）→ `tmdbClientProvider` 的 `language`；`regionCode ?? language.defaultRegion`（`CN`/`US`/`FR`）→ `region`；`language.imageLanguage` → `imageLanguage`（`include_image_language`）。
- 请求级验证：新增 `test/tmdb_linkage_test.dart`，用记录型 `HttpClientAdapter` 捕获真实 `RequestOptions.uri`，断言 zh/en/fr 下 `language=zh-CN|en-US|fr-FR`、`region=CN|US|FR`、`include_image_language` 首项为 `zh|en|fr`，4 例全绿。
- 结论：**核心目标 PASS（请求参数与图片语言联动已用真实请求对象验证）**；「三种语言下 TMDB 实际返回内容不同」未验证（设备直连 TMDB 常超时，且中/英/法流行片单高度重叠，不能据此推断联动失败）。
