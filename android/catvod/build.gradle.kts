plugins {
    id("com.android.library")
}

android {
    namespace = "com.m3catvod.catvod"
    compileSdk = 37

    defaultConfig {
        minSdk = 24
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") {
            // 原版 CatVodSpider 源码按原包路径搬进来（com/github/catvod/**），
            // 我们从这里加宿主适配层（com/m3catvod/catvod/**），不碰爬虫代码。
            java.srcDirs("src/main/java")
            jniLibs.srcDirs("src/main/jniLibs")
        }
    }
}

dependencies {
    // catvod-api.jar / quickjs-api.jar：与上游 app/build.gradle 的 compileOnly 清单一致，
    // 但这里必须是 implementation —— 宿主就是我们自己，运行时需要这些类。
    implementation(files("libs/catvod-api.jar"))
    implementation(files("libs/quickjs-api.jar"))

    implementation("com.google.code.gson:gson:2.14.0")
    implementation("com.google.guava:guava:33.7.2-android")
    implementation("org.jsoup:jsoup:1.23.2")
    implementation("com.squareup.okhttp3:okhttp:5.5.0")
    implementation("androidx.annotation:annotation:1.11.0")
    implementation("org.slf4j:slf4j-api:2.0.20")
    // AList / WebDAV / SMB 蜘蛛用到的可选依赖，FongMi 原版也是 compileOnly 之外的运行期依赖
    implementation("com.hierynomus:smbj:0.15.0")
    implementation("com.github.thegrizzlylabs:sardine-android:0.9")
    // spider jar 的 SpiderDebug 依赖它：com.github.catvod.crawler.SpiderDebug.log()
    // 内部用 com.orhanobut.logger.Logger。缺了它 Init.init 会抛
    // NoClassDefFoundError → jar 内部的 App/Local 静态属性没被赋值 →
    // 之后所有 getSharedPreferences 空指针（玩偶哥哥、MTV1 等全部 ids=0 的真因）。
    // 用自带的最小兼容实现（src/main/java/com/orhanobut/logger），不再依赖外部包。
}
