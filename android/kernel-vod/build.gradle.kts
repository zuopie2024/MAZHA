// P2 S10：FongMi VOD 业务层（L2/L3 最小子集）——从上游 5.8.7 `app` 模块移植。
//
// 为什么单独立模块：S7 审计指出 adapter 里的 FongMiKernelFacade 在“重写 L2”，
// 上游 loader / SiteApi 的修复永远继承不到。这里把上游的业务语义（站点调用、
// Flag/Episode 切分、播放结果装配、加载器分派、生命周期）原样搬进来，
// adapter 只做 DTO 映射，UI 依旧不依赖 FongMi 原生 UI。
//
// 与上游的差异只允许两类：
//   1) 去掉 App/Room/UI 耦合（VodConfig、AppDatabase、Prefers、ResUtil…）→ 由本模块的
//      SiteDef / 参数显式传入；
//   2) 播放器解析（Source/ParseJob/Proxy）不在本模块，留给播放器适配阶段。
// 差异逐条登记在 android/kernel-vod/PATCHES.md。
plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.fongmi.vod"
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
    // 内核（Spider / Runtime / runtime 模块抽象）只在模块内部可见。
    implementation(project(":kernel"))
    implementation(project(":kernel-quickjs"))
}
