# ─────────────────────────────────────────────────────────────
# CatVodSpider 内核（含订阅下发的 spider jar）是「运行时按名字加载」的：
# 它引用的 okhttp/okio/gson/jsoup 等库类名必须保持原样，
# 否则 R8 改名后会出现 Failed resolution of: Lokhttp3/OkHttpClient$Builder;
# ─────────────────────────────────────────────────────────────
-keep class com.github.catvod.** { *; }
-keep class com.fongmi.quickjs.** { *; }
-keep class com.m3catvod.catvod.** { *; }

# 内核/spider jar 直接依赖的库：整体保留（不混淆、不裁剪）
-keep class okhttp3.** { *; }
-keep class okio.** { *; }
-keep class com.google.gson.** { *; }
-keep class org.jsoup.** { *; }
-keep class com.google.common.** { *; }
-dontwarn okhttp3.**
-dontwarn okio.**
-dontwarn com.google.gson.**
-dontwarn org.jsoup.**

# 可选实现（TVBox 宿主才提供的类），运行时不存在也不影响我们用到的路径
-dontwarn com.github.catvod.net.**
-dontwarn com.github.catvod.runtime.**
-dontwarn com.github.catvod.utils.RuntimeModule
-keep class com.orhanobut.** { *; }
-dontwarn com.orhanobut.**
-dontwarn net.engio.mbassy.**
-dontwarn javax.el.**
-dontwarn org.slf4j.**
-dontwarn org.bouncycastle.**
-dontwarn org.conscrypt.**
-dontwarn org.openjsse.**
-dontwarn org.apache.sshd.**
-dontwarn com.hierynomus.**
-dontwarn javax.annotation.**
# js 源：quickjs-android 的 Java 层 + JNI 方法名都要保留
-keep class com.quickjs.** { *; }
-keepclasseswithmembernames class * { native <methods>; }
-dontwarn com.quickjs.**

# 订阅下发的第三方 spider（如 com.github.catvod.spider.merge.*）会在运行时调用 ZXing
# 生成二维码。这些调用在编译期不可见，R8 会把整个包裁掉，真机于是抛
# NoClassDefFoundError: com.google.zxing.EncodeHintType（进程直接被杀）。
# 运行期由 App ClassLoader 作为 parent 提供给 spider 的 DexClassLoader，保留即可见。
-keep class com.google.zxing.** { *; }
-dontwarn com.google.zxing.**

# P5-3-4-alpha: QualityProbeBridge reflection
# The bridge reflects into video_player_android internals by NAME (no compile-time ref),
# so R8 must keep those members visible in release builds.
-keepclassmembers class io.flutter.plugins.videoplayer.VideoPlayerPlugin { private android.util.LongSparseArray videoPlayers; }
-keepclassmembers class io.flutter.plugins.videoplayer.VideoPlayer { public *; }
-keep class io.flutter.plugins.videoplayer.VideoPlayerPlugin { *; }

# P5-3-4-alpha: Flutter plugin registry must stay reflectable
# engine.plugins is a FlutterEngineConnectionRegistry; the bridge calls its get(Class)
# by name (no compile-time reference), so R8 must not rename the class or the method.
-keep class io.flutter.embedding.engine.FlutterEngineConnectionRegistry { *; }
-keep interface io.flutter.plugin.common.PluginRegistry { *; }
