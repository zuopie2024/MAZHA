package com.github.tvbox.osc.base

import android.app.Application

/** 兼容垫片：部分加固 spider 会探测 TVBox 宿主的 App 类，缺失就拒绝加载。 */
object App {
    @JvmStatic
    fun getInstance(): Application = com.m3catvod.AppHolder.application
}