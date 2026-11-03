pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        maven("https://maven.aliyun.com/repository/google")
        maven("https://maven.aliyun.com/repository/public")
        maven("https://maven.aliyun.com/repository/gradle-plugin")
        maven("https://jitpack.io")
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.4.1" apply false
    id("org.jetbrains.kotlin.android") version "2.4.0" apply false
    id("com.android.library") version "9.4.1" apply false
}

include(":app")

// P1 内核融合（上游基准 FongMi TV 8626650e / 5.8.7）：
// :kernel        = 上游 catvod 业务内核源码（54 文件，namespace com.github.catvod.crawler）
// :kernel-quickjs= 上游 quickjs 运行时（QuickJSLoader / crawler.Spider / method.* / libs 下 wrapper）
// 阶段一说明：旧 android/catvod 源码仍由 :app 的 sourceSets 直接编译，暂不与 :kernel 交叉，
// 以避免重复类；两者并存直至适配层切换完成。详见 P1_内核模块与依赖关系图.md。
include(":kernel")
include(":kernel-quickjs")
include(":kernel-vod")
include(":adapter")
