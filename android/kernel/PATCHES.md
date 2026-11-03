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
