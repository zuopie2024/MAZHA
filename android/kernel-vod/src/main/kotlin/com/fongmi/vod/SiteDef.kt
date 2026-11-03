package com.fongmi.vod

/**
 * 站点定义：从上游 `com.fongmi.android.tv.bean.Site` 里**只取** VOD 调用链路真正用到的字段。
 *
 * 上游 @Entity 站点同时承担 Room 持久化、UI 展示、代理、弹幕等职责；这些在本模块不需要，
 * 因此这里保留的是 `SiteApi` / `BaseLoader` / `JarLoader` / `JsLoader` 读取的那部分：
 * key、name、api、ext、jar、type、playerType、header、searchable、filter。
 * 字段语义与上游一致，**不做重命名**（api/ext/jar/type/playerType 是配置文件里的原始键）。
 */
data class SiteDef(
    val key: String,
    val name: String = "",
    val api: String = "",
    val ext: String = "",
    val jar: String? = null,
    /** 上游 type：0=xml, 1=json, 3=spider, 4=spider(ext 走 POST)；VOD 链路只区分 3/4 与直连。 */
    val type: Int = 0,
    val playerType: Int = 0,
    val header: Map<String, String> = emptyMap(),
    val searchable: Boolean = true,
    val filter: Boolean = true,
) {
    /** 上游 `SiteApi.isSpider()`：type==3。type==4 也由 spider 承接，但走 ext 直连分支。 */
    val isSpider: Boolean get() = type == 3

    fun isEmpty(): Boolean = key.isBlank() && api.isBlank()
}
