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
    implementation(files("../catvod/libs/catvod-api-fixed.jar", "../catvod/libs/quickjs-api.jar"))
    implementation("androidx.core:core-ktx:1.19.1")
    implementation("androidx.window:window:1.3.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1")

    // CatVodSpider 内核运行期依赖（与上游 app/build.gradle 对齐）
    implementation("com.google.code.gson:gson:2.14.0")
    implementation("com.google.guava:guava:33.7.2-android")
    implementation("org.jsoup:jsoup:1.23.2")
    implementation("com.squareup.okhttp3:okhttp:5.5.0")
    implementation("androidx.annotation:annotation:1.11.0")
    implementation("org.slf4j:slf4j-api:2.0.20")
    implementation("com.hierynomus:smbj:0.15.0")
    implementation("com.github.thegrizzlylabs:sardine-android:0.9")
    // js 源宿主：自带 libquickjs.so（arm64/armv7/x86/x86_64），JsSpider 架在它的 API 上
    implementation("io.github.taoweiji.quickjs:quickjs-android:1.4.6")
}