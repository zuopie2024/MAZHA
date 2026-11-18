package com.m3catvod.kernel

import android.content.Context
import android.util.Log
import dalvik.system.DexClassLoader

/**
 * ZXing 运行时可见性探针（只为取证，不参与业务逻辑）。
 *
 * 背景：release 构建开了 R8（minify + shrinkResources），而订阅下发的 spider jar 是
 * **运行期按名字** 引用 `com.google.zxing.*` 的，编译期宿主代码看不到这些引用。
 * 一旦 ProGuard 里没有 keep zxing，R8 会把整包裁掉，spider 通过 App ClassLoader
 * 去要时拿到 ClassNotFoundException，主线程直接崩。
 *
 * 这个探针复刻生产的类加载形状：
 *   DexClassLoader(apk, codeCache, null, context.classLoader)   ← parent 与
 *   CatVodEngine / SiteLoader 里的构造完全一致（parent = App ClassLoader）
 * 然后通过这个 loader 反射拿到 zxing 的类，并真的生成一次二维码矩阵。
 *
 * 输出一行 `ZXING_PROBE ...`，供 `adb logcat | grep ZXING_PROBE` 取证。
 */
object ZxingRuntimeProbe {

    private const val TAG = "M3CatVod"

    fun run(context: Context) {
        val started = System.currentTimeMillis()
        val steps = StringBuilder()

        // 1) 宿主 ClassLoader 是否看得见（parent 链的最末端）
        val hostVisible = runCatching {
            Class.forName("com.google.zxing.EncodeHintType", false, context.classLoader)
            true
        }.getOrElse { false }
        steps.append("host=").append(hostVisible)

        // 2) 生产形状的 DexClassLoader（parent = App ClassLoader）
        var loaderVisible = false
        var matrixSize = "none"
        var error = "none"
        try {
            val loader = DexClassLoader(
                context.applicationInfo.sourceDir,
                context.codeCacheDir.absolutePath,
                null,
                context.classLoader,
            )
            loaderVisible = runCatching {
                Class.forName("com.google.zxing.EncodeHintType", false, loader)
                Class.forName("com.google.zxing.MultiFormatWriter", false, loader)
                true
            }.getOrElse { false }

            // 3) 真的生成一次二维码，证明调用链（不只是「类在」）
            if (loaderVisible) {
                matrixSize = generateQr(loader)
            }
        } catch (t: Throwable) {
            error = "${t.javaClass.simpleName}:${t.message.orEmpty().take(80)}"
        }

        val ms = System.currentTimeMillis() - started
        Log.i(
            TAG,
            "ZXING_PROBE $steps dexloader=$loaderVisible qr=$matrixSize err=$error ms=$ms",
        )
    }

    /** 用探针 loader 里的 zxing 类生成 256x256 二维码，返回 "宽x高"。 */
    private fun generateQr(loader: ClassLoader): String {
        val hintClass = Class.forName("com.google.zxing.EncodeHintType", false, loader)
        val formatClass = Class.forName("com.google.zxing.BarcodeFormat", false, loader)
        val writerClass = Class.forName("com.google.zxing.MultiFormatWriter", false, loader)

        val margin = hintClass.enumConstants.first { it.toString() == "MARGIN" }
        val qrCode = formatClass.enumConstants.first { it.toString() == "QR_CODE" }
        val hints = HashMap<Any, Any>().apply { put(margin, 1) }

        val writer = writerClass.getDeclaredConstructor().newInstance()
        val encode = writerClass.getMethod(
            "encode",
            String::class.java,
            formatClass,
            Int::class.javaPrimitiveType,
            Int::class.javaPrimitiveType,
            java.util.Map::class.java,
        )
        val matrix = encode.invoke(writer, "https://mazha.invalid/zxing-probe", qrCode, 256, 256, hints)
            ?: return "null"
        val w = matrix.javaClass.getMethod("getWidth").invoke(matrix)
        val h = matrix.javaClass.getMethod("getHeight").invoke(matrix)
        return "${w}x${h}"
    }
}
