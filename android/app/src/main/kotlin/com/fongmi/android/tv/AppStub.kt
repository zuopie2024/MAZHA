package com.fongmi.android.tv

import android.app.Application

object App {
    @JvmStatic
    fun getInstance(): Application = com.m3catvod.AppHolder.application
}