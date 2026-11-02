package com.m3catvod

import android.app.Application

/** 全局 Application 引用，供兼容垫片使用。 */
object AppHolder {
    lateinit var application: Application
        private set

    fun install(app: Application) {
        application = app
    }
}