# :kernel 与上游 catvod 的差异记录（PATCHES）

上游基准：`FongMi/TV` 提交 `8626650ebcbc0d028e16d859e826fcf439720f3a`（versionCode 587 / 5.8.7）
来源目录：`android/kernel/src/main/java` ≈ 上游 `catvod/src/main/java`（原样导入，逐文件 SHA-256 一致，除下表所列）

每次上游升级时，按本表逐条复核并重新应用。

| # | 文件 | 改动 | 原因 | 上游若已提供等价能力则废弃本条 |
|---|------|------|------|------------------------------|
| 1 | `net/OkHttp.java` | `getBuilder()` 里在 `requestInterceptor()` **之前**插入一个应用拦截器，调用 `NetHooks.rewrite(request.url())`，命中则替换 URL | M3CatVod 需要在订阅 `hosts` 字段与已知迁址域名上做请求地址改写（原实现放在自有 `OkHttp` shim 的拦截器里；S3 退役 shim 后必须保留该能力）。未注册 hook 时行为与上游完全一致 | 上游若提供「请求前 URL 改写」扩展点 |
| 2 | `net/NetHooks.java` | 新增文件（约 60 行）：`setHostRewriter(UrlRewriter)` / `rewrite(String)` / `rewrite(HttpUrl)`，异常与空值一律回原值 | 上面那条拦截器的宿主侧挂点。唯一调用方是 M3 自有代码 `CatVodEngine`（`NetHooks.setHostRewriter(HostMap::rewrite)`） | 同上 |

## 复核方法

```bash
# 逐文件比对（排除上表两个文件后应无差异）
diff -r upstream/catvod/src/main/java android/kernel/src/main/java
```

## 已确认无需改动即可共存的差异

- 上游 `catvod` 模块依赖 `com.fongmi.quickjs.host.Host`（内嵌于 `catvod` 包内，本项目随 `:kernel` 一起导入）。
- 上游 `app` 模块的播放器/UI 代码**不在** `:kernel` 内，播放器依赖隔离见 `P1_播放器依赖隔离清单.md`。

# `:kernel-vod` 与上游 `app` 模块 VOD 业务层的差异记录（S10）

上游基准同上（`8626650e`，5.8.7）。`:kernel-vod` 是上游 **`app` 模块** 里 VOD 业务层的最小移植，
不是 `catvod` 模块的拷贝，因此不能用 `diff -r catvod` 校验，逐条记在这里。

| 上游文件 | 本模块对应 | 移植程度 | 差异 / 未移植 |
|---|---|---|---|
| `app/.../api/SiteApi.java` | `api/VodApi.kt` | 五出口（home/category/search/detail/play）语义移植 | 未移植 `Source.get().parse(...)`、`fetch`、`push` 直链分支、`fetchPic`、`setTypes`、`Trans.convert`、`preload`、`danmaku`、`action`；`VodConfig` 改为调用方传 `SiteDef` |
| `app/.../api/loader/BaseLoader.java` | `loader/SiteLoader.kt` | jar/js 两条加载路径 + `csp_`/`.js`/`.py`/`node:` 判定 | 未移植 py/node loader（显式抛 `UnsupportedOperationException`，不伪装成功）；未移植 `Proxy.getUrl` 代理解析（`proxy://` 由播放器层负责） |
| `app/.../bean/Vod.java` | `bean/VodBean.kt` | 字段 + `setFlags()` | 未带 Room 注解与 `VodConfig` 依赖（本模块不落库） |
| `app/.../bean/Flag.java` | `bean/FlagBean.kt` | `setEpisodes` 的 `#`/`$`/零填充序号/去重逐行照搬 | 未带 Room 注解 |
| `app/.../bean/Result.java` | `bean/ResultBean.kt` | `parse/url/header/flag/key/playUrl/vod/list/class` | 未移植 `Result.getVod()` 之外的历史字段与 `Vod` 转换链 |
| `app/.../bean/Site.java` | `SiteDef.kt` | key/name/api/ext/jar/type/playerType/header/searchable/filter | 未带 Room 持久化、最近使用、`click`/`playUrl`/`style` 等 UI 字段 |

已知行为差异（有意为之，报告 §5 有说明）：

1. `home` 的 video 覆盖 list 逻辑、`play` 的二次 `setFlags()`、`detail` 的 `listOf(id)` 均与上游一致。
2. `detail` 的返回体是 `{list:[vod]}`，`vod` 字段按上游 `Result.getVod()` 语义回落 `list[0]`——**不是**新行为。
3. 站点 `type` 由调用方给定：订阅里 VOD 站点一律按 `type=3`（spider）处理，与 M3 现网配置一致。

## 复核方法（`:kernel-vod`）

```bash
# 1) 上游语义是否变化：先看上游这三个文件的 diff
git -C upstream log -p 8626650e -- app/src/main/java/com/fongmi/android/tv/api/SiteApi.java \
    app/src/main/java/com/fongmi/android/tv/api/loader/BaseLoader.java \
    app/src/main/java/com/fongmi/android/tv/bean/Flag.java
# 2) 本模块对外契约：只有 VodApi 五个方法 + SiteDef/VodBean/FlagBean/ResultBean，改签名必须同步 adapter
```

