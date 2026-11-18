import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

val localProperties = Properties().apply {
    val file = rootProject.file("local.properties")
    if (file.exists()) {
        file.inputStream().use { load(it) }
    }
}

android {
    namespace = "com.m3catvod"
    compileSdk = 37
    buildToolsVersion = "37.0.0"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_21
        targetCompatibility = JavaVersion.VERSION_21
        // C6：内核 AAR 声明必须至少 desugar_jdk_libs_nio（NIO 脱糖）。
        // minSdk=24，java.nio 部分 API 需要脱糖，否则内核 net/* 在 API 24–25 上会崩。
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        applicationId = "com.m3catvod"
        minSdk = 24
        targetSdk = 37
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        debug {
            isMinifyEnabled = false
            applicationIdSuffix = ".dev"
        }
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            signingConfig = signingConfigs.getByName("debug")
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }

    sourceSets {
        getByName("main") {
            // 追加而不是覆盖：Flutter 插件稍后还要往 jniLibs 里放 libflutter.so / libapp.so
            java.srcDir("../catvod/src/main/java")
            jniLibs.srcDir("../catvod/src/main/jniLibs")
        }
    }

    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_21)
    }
}

flutter {
    source = "../.."
}

dependencies {
    // S1：旧 catvod-api-fixed.jar（50 类）已 100% 被 :kernel 覆盖，退役。
    // S2：旧 quickjs-api.jar（54 类）已 100% 被 :kernel-quickjs 的 wrapper-java.jar 覆盖，退役。
    implementation(project(":kernel"))
    implementation(project(":kernel-quickjs"))
    // S6-2：LegacyBridge 走适配层的 DTO/接口，App 层只做实现与注入
    implementation(project(":adapter"))
    implementation("androidx.core:core-ktx:1.19.1")
    implementation("androidx.window:window:1.3.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1")

    // CatVodSpider 内核运行期依赖（与上游 app/build.gradle 对齐）
    implementation("com.google.code.gson:gson:2.14.0")
    // 订阅里的第三方 spider 会调用 ZXing 生成二维码（com.google.zxing.EncodeHintType）；
    // 缺这个类时它们在主线程抛 NoClassDefFoundError，直接把进程带走（真机栈见 docs/evidence/source_p7_b2_isolation）。
    implementation("com.google.zxing:core:3.5.3")
    implementation("com.google.guava:guava:33.7.2-android")
    implementation("org.jsoup:jsoup:1.23.2")
    implementation("com.squareup.okhttp3:okhttp:5.5.0")
    implementation("androidx.annotation:annotation:1.11.0")
    implementation("org.slf4j:slf4j-api:2.0.20")
    implementation("com.hierynomus:smbj:0.15.0")
    implementation("com.github.thegrizzlylabs:sardine-android:0.9")
    // js 源宿主：自带 libquickjs.so（arm64/armv7/x86/x86_64），JsSpider 架在它的 API 上
    implementation("io.github.taoweiji.quickjs:quickjs-android:1.4.6")

    // C5：FongMi 内核运行期依赖（版本取自上游 gradle/libs.versions.toml@8626650e，不擅自升级）
    //  - net/OkHttp.java:214 直接 new HttpLoggingInterceptor()
    //  - net/OkDns.java 使用 okhttp3.dnsoverhttps.DnsOverHttps
    //  - crawler/SpiderDebug.java:21 使用 com.orhanobut.logger.Logger
    // 注意：logger 不再引外部包——android/catvod/src/main/java 已自带同包名的最小兼容实现
    //       （Logger.t()/d()/i()/e() 全覆盖），引入 com.orhanobut:logger:2.2.0 会与其重复类。
    implementation("com.squareup.okhttp3:logging-interceptor:5.5.0")
    implementation("com.squareup.okhttp3:okhttp-dnsoverhttps:5.5.0")

    // C6：NIO 脱糖运行时（与上游同版本）
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs_nio:2.1.5")
}