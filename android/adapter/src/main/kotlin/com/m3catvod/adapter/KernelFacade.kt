package com.m3catvod.adapter

/**
 * UI ↔ 内核的唯一入口。
 *
 * 约定：
 * - UI（Flutter 侧经 MethodChannel）只认这里的方法与 DTO；
 * - 实现类可以自由使用 com.github.catvod.* / com.fongmi.* ，但**不得**把这些类型暴露到签名里；
 * - 所有方法都可能抛异常，调用方负责提示；等待态由调用方（UI）管理，不用回调把状态压在原生侧。
 *
 * 阶段一（P1）实现范围：sites / state / quickJsProbe / home / category / search / detail / play。
 * 未实现的方法（如 live / danmaku / download）必须在实现类里显式抛 UnsupportedOperationException，
 * 不允许静默返回空对象把「没做」伪装成「没数据」。
 */
interface KernelFacade {

    /** 载入订阅配置，返回归一化后的站点清单。 */
    fun loadConfig(configJson: String): List<SiteSpec>

    /** 内核健康状态（Java/QuickJS 运行时是否可用、站点数等）。 */
    fun state(): KernelState

    /**
     * QuickJS 运行时自检：真实创建上下文并求值 `6*7`。
     * 返回 null 表示通过；返回字符串表示失败原因（含异常类名与首行消息）。
     */
    fun quickJsProbe(): String?

    fun home(key: String): List<VodItem>

    /**
     * 分类列表（P2 S10 新增，默认空实现保持既有实现类可编译）。
     * 内核轨道要进分类页必须拿到 `tid`，旧实现是让 Dart 侧解析原始 JSON 的 `class` 数组。
     */
    fun classes(key: String): List<SiteClass> = emptyList()

    fun category(key: String, tid: String, page: String, filter: Boolean, extend: Map<String, String>): List<VodItem>

    fun search(key: String, keyword: String, quick: Boolean, page: String): List<VodItem>

    fun detail(key: String, vodId: String): VodDetail?

    fun play(key: String, flag: String, episodeUrl: String, vipFlags: List<String>): PlaySpec?

    /** 释放所有已加载 spider 与 JS 上下文。 */
    fun close()
}
