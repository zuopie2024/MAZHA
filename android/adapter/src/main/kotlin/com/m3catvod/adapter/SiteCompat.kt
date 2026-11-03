package com.m3catvod.adapter

/**
 * 站点兼容层：把 TVBox/FongMi 订阅里各种形态的 `api` / `ext` 归一化成 [SiteSpec]，
 * 并判断该站点应该走哪种加载器（jar / js / py / node / quickjs）。
 *
 * 规则来源（全部来自 FongMi app/api/loader/BaseLoader.java 与 5.8.7 的 SourceUrl/TorrentUrl）：
 * - `csp_` 前缀 → jar 型 spider（类名 = 去掉 csp_ 前缀）
 * - 以 `.js` 结尾（或 `js:` / `js_`）→ QuickJS 型
 * - 以 `.py` 结尾 → Python 型
 * - 以 `node:` 开头 → Node.js 型
 * - 其余视为内置类名或 http url
 *
 * 注意：这里只做**声明归一化**，不等于该运行环境可用；可用性由 [KernelFacade.quickJsState] 等探测。
 */
object SiteCompat {

    /** 加载器种类。 */
    enum class Loader {
        JAR,
        QUICK_JS,
        PYTHON,
        NODE,
        BUILTIN,
    }

    fun loaderOf(api: String): Loader = when {
        api.startsWith("csp_") -> Loader.JAR
        api.contains(".js") -> Loader.QUICK_JS
        api.contains(".py") -> Loader.PYTHON
        api.startsWith("node:") -> Loader.NODE
        else -> Loader.BUILTIN
    }

    /** jar 型站点的真实类名（剥掉 csp_ 前缀）。 */
    fun classNameOf(api: String): String =
        if (api.startsWith("csp_")) api.removePrefix("csp_") else api

    /**
     * ext 归一化：订阅里 ext 可能是字符串、JSON 对象被压成 `{json:...}` 形态，
     * 或直接是站点根 URL。这里统一成**内核 init(ctx, ext) 期望的原始字符串**：
     * - 本身就是合法 JSON 文本 → 原样返回
     * - 形如 `{json:https://...}` / `{url:https://...}` → 取右侧值（Bili 之类同款处理）
     * - 其它 → 原样返回（不要做任何猜测性改写）
     */
    fun normalizeExt(ext: String?): String {
        val raw = ext?.trim().orEmpty()
        if (raw.isEmpty()) return ""
        if (raw.startsWith("{") && !raw.startsWith("{\"")) {
            val inner = raw.removePrefix("{").removeSuffix("}")
            val idx = inner.indexOf(':')
            if (idx > 0) return inner.substring(idx + 1).trim()
        }
        return raw
    }

    /**
     * 判断站点 kind。依据 FongMi 配置里常见的 type 字段与 api 形态，
     * 缺省按 VOD 处理——宁可多展示，也不要因为分类错误让用户看不到站点。
     */
    fun kindOf(type: Int, api: String, name: String): SiteKind = when {
        type == 3 && (api.contains("live", true) || name.contains("直播")) -> SiteKind.LIVE
        type == 3 -> SiteKind.TOOL
        else -> SiteKind.VOD
    }
}
