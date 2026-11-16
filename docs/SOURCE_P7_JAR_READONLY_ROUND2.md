# 第 7 项 · 第二轮：DEX 方法级只读逆向

只读约束：**未修改、未重打包、未脱壳、未绕过授权**。原始 JAR 在分析前后 SHA256 完全一致（见第 2 节）。

## 1. 工具与版本

| 工具 | 版本/路径 | 用途 |
| --- | --- | --- |
| `dexdump` | Android SDK build-tools **36.0.0**（`D:\dev\android-sdk\build-tools\36.0.0\dexdump.exe`） | DEX 反汇编（`-d`），输出类/方法/指令流与 `string@`、`method@` 引用 |
| Python | 3.12（DSH 内置运行时） | 解析 dexdump 文本，按「类 → 方法 → 字符串/调用引用」建立证据索引 |

未使用 `baksmali`/`jadx`（本机未安装）。**说明**：`dexdump` 反汇编足以提供「字符串所在方法 + 调用目标」级证据，但不还原控制流语义；凡语义推断一律标 INFERRED。

## 2. 分析前后 SHA256（证明未改动）

| JAR | 大小 | 分析前 SHA256 | 分析后 SHA256 |
| --- | --- | --- | --- |
| `android/app/src/main/assets/spiders/fallback.jar` | 685,819 B | `9cd59efecf1a83d8bae5efb76e42a7429de2a11cb0f8bb5dc66723c90e020597` | **完全相同** |
| `android/app/src/main/assets/spiders/gao.jar` | 266,777 B | `646c5449e06bceea84eac4f42341a887187c4f09cfcb038820418719a898669f` | **完全相同** |

提取出的中间产物（只读副本，不在仓库内）：`C:\pt\p7\fallback.dex`（1,643,820 B）、`C:\pt\p7\gao.dex`（1,156,116 B）、`fallback.dump.txt`（305,365 行）、`gao.dump.txt`（193,534 行）。

## 3. DEX 类与方法清单（网盘相关）

### 3.1 `fallback.jar`（968 个类）

| 类 | 反汇编行数 | 关键方法（含签名） |
| --- | --- | --- |
| `Lcom/github/catvod/spider/Pan;` | 1,720 | `notEnoughSpace(Ljava/lang/String;)Lorg/json/JSONObject;`、`proxyInput()[Ljava/lang/Object;`、`dismissInputQRCode()Landroid/content/DialogInterface$OnDismissListener;`、`yq()Ljava/lang/String;` |
| `Lcom/github/catvod/spider/Pan$KeyValueData;` / `$KeyValueData$1` / `$VodResult` | 412 / 144 / 182 | 内部数据载体（键值、VOD 结果） |
| `Lcom/github/catvod/spider/Quark;` | 928 | `init(Landroid/content/Context;Ljava/lang/String;)V`、`proxy(Ljava/util/Map;)[Ljava/lang/Object;`、`detailContent(Ljava/util/List;)Ljava/lang/String;`、`detailVideo(Ljava/util/List;)Lcom/github/catvod/spider/merge/fU;`、`playerContent(Ljava/lang/String;Ljava/lang/String;Ljava/util/List;)Ljava/lang/String;` + 4 个混淆名方法（含 `۟ۧۧۡ۟()Ljava/lang/String;`、`ۤ۟ۨۡ()[S`） |
| `Lcom/github/catvod/spider/Uc;` | 887 | 同类结构（混淆方法为主） |
| `Lcom/github/catvod/spider/Ali;` | 950 | 同类结构 |
| `Lcom/github/catvod/spider/AList;` | 1,119 | `Gc(...)`（含 `/api/auth/login`）、`i(Ljava/lang/String;Z)Ljava/util/List;`（`/api/fs/list`、`/api/public/path`）、`tF(Ljava/lang/String;)Lcom/github/catvod/spider/merge/zn;`（`/api/fs/get`） |
| `Lcom/github/catvod/spider/Proxy;` | — | `proxy(Ljava/util/Map;)[Ljava/lang/Object;`、`proxyDrive(Ljava/util/Map;)[Ljava/lang/Object;`（分发入口） |
| `Lcom/github/catvod/spider/SN;` | — | `call()Ljava/lang/Object;`（链接种类识别） |
| `Lcom/github/catvod/spider/PanSso;` | 504 | 单点登录辅助 |
| `Lcom/github/catvod/spider/MIPanSo;` | — | `searchContent(Ljava/lang/String;ZLjava/lang/String;)Ljava/lang/String;` |
| `Lcom/github/catvod/spider/PanSearch;` | 190 | `searchContent(Ljava/lang/String;Z)Ljava/lang/String;` |

### 3.2 `gao.jar`（528 个类）

| 类 | 反汇编行数 | 关键方法 |
| --- | --- | --- |
| `Lcom/github/catvod/spider/Ali;` | 2,428 | `<clinit>()V` 内含分享链接正则 |
| `Lcom/github/catvod/spider/AList;` | 2,340 | `playerContent(Ljava/lang/String;Ljava/lang/String;Ljava/util/List;)Ljava/lang/String;` |
| `Lcom/github/catvod/spider/PanSou;` | 593 | `b(Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;`、`detailContent(Ljava/util/List;)Ljava/lang/String;` |
| `Lcom/github/catvod/spider/PanSearch;` | 341 | `searchContent(Ljava/lang/String;Z)Ljava/lang/String;` |
| `Lcom/github/catvod/spider/merge/a/j;` | — | `q()Z`、`p(...)`、`b(...)`、`c(...)`、`o(...)`（阿里云盘鉴权/API 封装） |
| `Lcom/github/catvod/spider/merge/a/f;` / `a/b` | — | `run()V`（扫码登录生成/轮询） |
| `Lcom/github/catvod/spider/merge/LX;` | — | `i(Lcom/github/catvod/spider/merge/Ux;)Lcom/github/catvod/spider/merge/J7;`（HTTP 客户端，含 Range 构造） |

## 4. 调用链与关键方法证据（字符串 → 所在方法）

| 证据 | 类 :: 方法 | 字面量/指令 | 级别 |
| --- | --- | --- | --- |
| 分享链接种类识别 | `spider/SN :: call()` | `quark`、`aliyundrive`、`alipan`、`drive.uc.cn` | CONFIRMED |
| 网盘分发表 | `spider/Proxy :: proxy()` / `proxyDrive()` | `quark`、`ali` | CONFIRMED |
| 夸克播放入口 | `spider/Quark :: playerContent(String,String,List)String` | 方法存在（类内仅 2 个字符串常量：`OTZeotCVUN36rBCVboGuV`、`2HyXo`，疑为加密常量） | 方法 CONFIRMED / 语义 INFERRED |
| 夸克详情入口 | `spider/Quark :: detailContent(List)String`、`detailVideo(List)fU` | 同上 | 方法 CONFIRMED / 语义 INFERRED |
| UC 分享域 | `spider/MIPanSo :: searchContent(...)`、`spider/SN :: call()` | `https://drive.uc.cn`、`drive.uc.cn`（伴随 `User-Agent`/`Referer`） | CONFIRMED（域级） |
| 阿里分享 URL（fallback） | `spider/merge/qW :: tF()fU` | `https://www.aliyundrive.com/s/` | CONFIRMED |
| 阿里分享解析（gao） | `spider/Ali :: <clinit>()V` | `(www.aliyundrive.com\|www.alipan.com)/s/([^/]+)(/folder/([^/]+))?` | CONFIRMED（含 shareId + folderId 捕获组） |
| 阿里扫码登录 | `merge/a/f :: run()`、`merge/a/b :: run()` | `passport.aliyundrive.com/newlogin/qrcode/generate.do?appName=aliyun_drive&fromSite=52&appEntrance=web&isMobile=false&lang=zh_CN`、`.../qrcode/query.do?appName=aliyun_drive&fromSite=52` | CONFIRMED |
| 阿里 token 刷新 | `merge/a/j :: q()Z`、`o(String,String,Boolean)String` | `https://auth.aliyundrive.com/v2/account/token`、`refresh_token` | CONFIRMED |
| 阿里用户信息 | `merge/a/j :: c(String,String)String` | `https://user.aliyundrive.com/v2/user/get` | CONFIRMED |
| 阿里开放平台 | `merge/a/j :: o(...)` | `https://open.aliyundrive.com/adrive/v1.0/`、`https://open.aliyundrive.com/oauth/users/authorize?client_id=76917ccccd4441c39457a04f6084fb2f&redirect_uri=https://alist.nn.ci/tool/aliyundrive/callback&scope=user:base,file:all:read,file:all:write&state=` | CONFIRMED |
| 空间不足错误分支 | `spider/Pan :: notEnoughSpace(String)JSONObject` | 由混淆类 `spider/ۦۣۧ۟ :: ۠ۥۥۥ(Object)JSONObject` 以 `invoke-static` 调用 | CONFIRMED |
| QR 登录 UI 钩子 | `spider/Pan :: dismissInputQRCode()`、`proxyInput()` | 返回 `DialogInterface$OnDismissListener` / `Object[]` | 方法 CONFIRMED / 语义 INFERRED |
| Range 请求构造 | `merge/LX :: i(Ux)J7` | `bytes=0-`、`bytes=(\d+)` | CONFIRMED（通用 HTTP 层，非网盘专属） |
| 百度链接出现在播放路径 | `gao/AList :: playerContent(...)` | `pan.baidu.com` | INFERRED（仅路径出现，无 API 调用链） |
| 迅雷/磁力识别 | `gao/merge/o/d :: <clinit>()V` | `(magnet\|thunder\|ed2k):.*` | CONFIRMED（链接类型识别） |
| 迅雷线路标识 | `fallback/merge/۟ۤۤۡ۟ :: ۟ۥۦ۠ۨ()String` | 播放线路表含 key `xunlei1`/`xunlei2`、显示名「百度云盘」「迅雷云盘」 | CONFIRMED（仅线路命名，非网盘 API） |
| AList 协议 | `fallback/AList`、`gao/AList` | `/api/auth/login`、`/api/fs/list`、`/api/fs/get`、`/api/public/path`、`/api/fs/search`、`/api/public/settings` | CONFIRMED（协议级） |
| 第三方网盘搜索站 | `gao/PanSou :: b(...)`、`detailContent(...)` | `https://www.alipansou.com/search?k=`、`https://www.alipansou.com` | CONFIRMED |
| 网盘搜索参数 | `gao/PanSearch :: searchContent(...)`、`fallback/PanSearch :: <init>()` | `&pan=aliyundrive`、`aliyundrive` | CONFIRMED（参数级） |

## 5. 五家网盘能力矩阵

> 判定标准：CONFIRMED = 方法级证据（方法签名 + 字符串/调用在其方法体内）；INFERRED = 有相关调用/字段但链路不完整；UNKNOWN = 证据不足；NOT_SUPPORTED = 有明确反证。

### 5.1 夸克网盘

| 能力 | 结论 | 证据 |
| --- | --- | --- |
| 鉴权 | **INFERRED** | `Quark.init(Context,String)` 接收凭据参数；类内字符串被加密（仅 2 个常量），未见 Cookie/token 字段名 |
| 分享解析 | **INFERRED** | `SN.call()` 含 `quark` 字面量做种类识别；`Quark.proxy(Map)[]` 存在；未见分享 ID 正则 |
| 提取码 | **UNKNOWN** | 无 `passcode`/`pwd` 相关方法级证据 |
| 文件列表 | **INFERRED** | `Quark.detailContent(List)String`、`detailVideo(List)fU` 存在，未还原请求 |
| 下载直链 | **INFERRED** | `Quark.playerContent(String,String,List)String` 存在（播放器入口形态），未见 URL 构造 |
| 直链刷新 | **UNKNOWN** | 无 refresh/expire 相关方法 |
| 错误处理 | **CONFIRMED（通用）** | `Pan.notEnoughSpace(String)JSONObject` 被 `ۦۣۧ۟` 调用；夸克专属错误码 UNKNOWN |

### 5.2 UC 网盘

| 能力 | 结论 | 证据 |
| --- | --- | --- |
| 鉴权 | **UNKNOWN** | 仅见 `Uc` 类（887 行），无方法级鉴权证据 |
| 分享解析 | **CONFIRMED（域级）** | `MIPanSo.searchContent` / `SN.call` 内 `https://drive.uc.cn`、`drive.uc.cn` |
| 提取码 | **UNKNOWN** | 无证据 |
| 文件列表 | **UNKNOWN** | 无证据 |
| 下载直链 | **UNKNOWN** | 无证据 |
| 直链刷新 | **UNKNOWN** | 无证据 |
| 错误处理 | **UNKNOWN** | 无 UC 专属分支证据 |

### 5.3 阿里云盘

| 能力 | 结论 | 证据 |
| --- | --- | --- |
| 鉴权 | **CONFIRMED** | `merge/a/j.q()Z` → `https://auth.aliyundrive.com/v2/account/token` + `refresh_token`；`merge/a/f`/`a/b` → `passport.aliyundrive.com/newlogin/qrcode/generate.do` / `query.do`（扫码登录） |
| 分享解析 | **CONFIRMED** | `gao/Ali.<clinit>` 正则 `(www.aliyundrive.com\|www.alipan.com)/s/([^/]+)(/folder/([^/]+))?`；`fallback/merge/qW.tF()` 含 `https://www.aliyundrive.com/s/` |
| 提取码 | **UNKNOWN** | 阿里分享本身无提取码语义，未找到相关处理 |
| 文件列表 | **INFERRED** | `merge/a/j` 内有 `https://api.aliyundrive.com/`、`https://user.aliyundrive.com/v2/user/get`、`open.aliyundrive.com/adrive/v1.0/`；具体 list 路径未见字面量 |
| 下载直链 | **INFERRED** | 同上 API 封装存在，直链方法未定位 |
| 直链刷新 | **CONFIRMED（token 层）** | `refresh_token` + `auth.aliyundrive.com/v2/account/token`；直链（download_url）刷新 UNKNOWN |
| 错误处理 | **UNKNOWN** | 未定位阿里专属错误码分支 |

### 5.4 百度网盘

| 能力 | 结论 | 证据 |
| --- | --- | --- |
| 鉴权 | **UNKNOWN** | 全量扫描 `pan.baidu`/`bdstoken`/`bduss`：fallback **0 命中**，gao 仅 1 处（见下） |
| 分享解析 | **INFERRED** | `gao/AList.playerContent(...)` 内含 `pan.baidu.com`（仅链接出现在播放内容方法内） |
| 提取码 | **UNKNOWN** | 无证据 |
| 文件列表 | **UNKNOWN** | 无证据 |
| 下载直链 | **UNKNOWN** | 无证据 |
| 直链刷新 | **UNKNOWN** | 无证据 |
| 错误处理 | **UNKNOWN** | 无证据 |

### 5.5 迅雷网盘

| 能力 | 结论 | 证据 |
| --- | --- | --- |
| 鉴权 | **UNKNOWN** | 无 token/cookie 级证据 |
| 分享解析 | **CONFIRMED（链接类型）** | `gao/merge/o/d.<clinit>` 正则 `(magnet\|thunder\|ed2k):.*` |
| 提取码 | **UNKNOWN** | 无证据 |
| 文件列表 | **UNKNOWN** | 无证据 |
| 下载直链 | **UNKNOWN** | 无证据（仅线路命名 `xunlei1/xunlei2`） |
| 直链刷新 | **UNKNOWN** | 无证据 |
| 错误处理 | **UNKNOWN** | 无证据 |

## 6. 请求头、鉴权与参数传递分析

- **站点抓取类 UA/Referer/Cookie**（CONFIRMED，非网盘鉴权）：`Anime1.i()/tF()/zH()`（`Referer`、`User-Agent`、`cookie`、`set-cookie` 解析在 `Anime1$1.onParseResponse`）、`Dm84.SN()`、`MIPanSo.searchContent`、`PanSearch.searchContent`。
- **阿里云盘鉴权参数**（CONFIRMED）：`refresh_token`（`merge/a/j.o` 与 `q()`），token 端点 `auth.aliyundrive.com/v2/account/token`；开放平台走 OAuth authorize + `client_id`/`redirect_uri`/`scope`（`merge/a/j.o`）。
- **夸克/UC 鉴权参数**：**UNKNOWN** —— 两个类体内字符串常量极少（`Quark` 仅 2 条），说明敏感常量以加密/拼接方式持有，静态字符串层不可见。
- **Range**：`merge/LX.i(Ux)J7` 内 `bytes=0-`、`bytes=(\d+)` → HTTP 客户端具备 Range 构造能力（CONFIRMED），是否用于网盘下载：UNKNOWN。

## 7. 分享 → 播放直链：证据化流程图

```
分享 URL（用户输入）
   │
   ├─[CONFIRMED] spider/SN.call()           识别 kind：quark / aliyundrive / alipan / drive.uc.cn
   │
   ├─[CONFIRMED] spider/Proxy.proxy()/proxyDrive()   按 'quark' / 'ali' 分发
   │
   ├─[CONFIRMED 方法] Quark.proxy(Map)[] / Uc / Ali   驱动实现入口
   │        └─[UNKNOWN] 内部 HTTP 请求、签名、Cookie 组装（字符串加密）
   │
   ├─[CONFIRMED] gao/Ali.<clinit> 正则 提取 shareId(+folderId)
   ├─[CONFIRMED] merge/a/j 阿里 token/refresh/openapi 封装
   │
   ├─[CONFIRMED] Pan.notEnoughSpace(String)JSONObject  空间不足/失败分支
   │
   └─[INFERRED] Quark/Ali.playerContent(...)String → 播放器 URL
```

## 8. 与 MAZHA 现有代码的接入差距

MAZHA 侧现有文件（仅按文件名与既有批次结论，不修改）：

| 关注点 | MAZHA 现状 | JAR 内证据 | 差距 |
| --- | --- | --- | --- |
| 夸克登录/授权 | `lib/catvod/quark_login.dart`、`quark_web_api.dart`、`quark_tv_api.dart`、`lib/ui/pan/quark_*` | `Quark.init(Context,String)` + `Pan.dismissInputQRCode()`（方法级） | MAZHA 走 Web/TV 扫码自有实现；JAR 的 `Quark` 类接口形态未被复用，内部参数 UNKNOWN |
| 分享→转存/解析 | `lib/catvod/quark_pan.dart`、`lib/catvod/cloud_drive.dart`、`lib/ui/detail/pan_play.dart` | `Proxy.proxyDrive` + `Quark.proxy` | 需要 JAR 内部签名/密钥（加密常量）才能对齐 |
| 文件信息 | `pan_identity.dart` 等 | `detailContent(List)String` | JAR 语义未还原 |
| 直链→播放器 | `pan_play.dart` 已有播放接线 | `playerContent(...)String` | 若接入 JAR 需解出真实 URL 形态 |
| Token 失效/重授权 | 有重新授权入口（UI） | `refresh_token`（阿里，CONFIRMED） | 夸克/UC 刷新机制 UNKNOWN |
| UC / 百度 / 迅雷 | 未见对应实现 | 仅域级/正则级证据 | 均需从零接入，且证据不足 |

**结论**：JAR 内**已具备**（方法级可证）的是：分享链接种类识别与分发表、阿里云盘扫码登录/token 刷新/开放平台封装、AList 协议、Range 构造、空间不足错误分支。**MAZHA 尚未接通**的是：夸克/UC 内部签名与直链刷新、百度与迅雷网盘 API（证据本身也不足）。

## 9. 下一轮联网验证建议（本轮不做）

1. **阿里云盘（证据最充分，优先）**：用匿名分享页 `https://www.alipan.com/s/<shareId>` 的公开 GET 验证「分享页 → 文件列表 JSON」是否可直接解析，与 `gao/Ali` 正则链路对齐；不携带任何账号凭据。
2. **夸克/UC**：静态层已到极限（字符串加密）。下一步建议用**运行时观察**（Frida hook `okhttp3.Request` 的 URL/Header，只在本地测试机、仅观察、不注入业务改动）获取真实端点与参数名；或先用公开分享页 GET 确认域名与参数形态，再决定是否值得投入。
3. **百度/迅雷**：证据不足以支撑接入，建议先补「是否有可用公开分享页接口」的最小验证（单次 GET，观察是否需要登录），再决定是否列为本期目标。
4. 所有联网验证限定：单次、低频、无凭据、不复用 Cookie，仅记录端点与状态码，不下载内容。
