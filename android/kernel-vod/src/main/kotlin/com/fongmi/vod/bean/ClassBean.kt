package com.fongmi.vod.bean

/**
 * 分类：上游 `com.fongmi.android.tv.bean.Class` 的子集（type_id / type_name）。
 *
 * 上游还带 `filters`（筛选项）与 `land`/`year`/`by` 等平铺字段；筛选项属于 CATEGORY 出口的
 * `extend` 参数来源，本阶段只保留 id/name，筛选结构在需要时再按同一份源码补。
 */
data class ClassBean(
    val typeId: String = "",
    val typeName: String = "",
)
