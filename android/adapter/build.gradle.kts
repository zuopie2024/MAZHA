// P1 适配层：M3CatVod UI ↔ FongMi 内核（:kernel / :kernel-quickjs）
//
// 设计原则（见 P1_M3CatVod适配层接口设计.md）：
// 1. UI 只依赖本模块暴露的 facade/DTO，不依赖 com.github.catvod.* / com.fongmi.* 任何类。
// 2. 内核版本升级时，只需修改本模块的映射实现，UI 不动。
// 3. 阶段一先打通「站点枚举 + 内核健康 + QuickJS 自检」的最小接口面，
//    旧 com.m3catvod.catvod.CatVodEngine 保持不动，两者并存以便对照与回滚。
plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.m3catvod.adapter"
    compileSdk = 37

    defaultConfig {
        minSdk = 24
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_21
        targetCompatibility = JavaVersion.VERSION_21
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_21)
    }
}

dependencies {
    // 内核只在本模块内部可见（implementation），不向 UI 泄漏。
    implementation(project(":kernel"))
    implementation(project(":kernel-quickjs"))
    // P2 S10：FongMi VOD 业务层（SiteApi / loader 的移植）。adapter 只做 DTO 映射，不再自写业务。
    implementation(project(":kernel-vod"))
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1")
}
