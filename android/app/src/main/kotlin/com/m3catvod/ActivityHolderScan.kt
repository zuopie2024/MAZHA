package com.m3catvod

import android.app.Activity
import android.os.SystemClock
import android.util.Log
import java.lang.reflect.Field
import java.lang.reflect.Modifier

/**
 * M0-2：只读扫描「谁持有当前 MainActivity 实例」。
 *
 * 硬约束（m77671）：
 * - 只用**对象身份比较**（`value === self`）判定命中；
 * - 不调用任何 getter / 业务方法；不修改任何字段；
 * - 不给尚未初始化的类触发 `<clinit>`：优先用 `sun.misc.Unsafe` 读静态字段；
 *   取不到 Unsafe 时只对宿主类（`com.m3catvod.**`，初始化无害）退回 `field.get(null)`，
 *   jar 类一律跳过并计入「未覆盖」；
 * - 不遍历对象图：只查 ①可枚举类的静态字段 ②少数已知单例的实例字段；
 * - 失败必须分类记录，不得算「未命中」。
 */
object ActivityHolderScan {

    private const val TAG = "M3CatVod"
    private const val PREFIX = "HOST SCAN"
    private const val MAX_CLASSES = 3000
    private const val TIME_BUDGET_MS = 450L
private const val MAX_HOLDERS = 12

    private var unsafe: Any? = null
    private var mStaticBase: java.lang.reflect.Method? = null
    private var mStaticOffset: java.lang.reflect.Method? = null
    private var mGetObject: java.lang.reflect.Method? = null
    private var mObjectOffset: java.lang.reflect.Method? = null

    private val hostClasses = listOf(
        "com.m3catvod.AppHolder",
        "com.m3catvod.AppWindowGuard",
        "com.m3catvod.GripEngine",
        "com.m3catvod.CatVodBridge",
        "com.m3catvod.KernelBridge",
        "com.m3catvod.DocumentBridge",
        "com.m3catvod.ShareBridge",
        "com.m3catvod.HostSourceProbe",
        "com.m3catvod.ActivityHolderScan",
        "com.m3catvod.MainActivity",
        "com.m3catvod.catvod.CatVodEngine",
        "com.m3catvod.catvod.JsSpider",
        "com.github.catvod.crawler.Spider",
        "com.github.catvod.Runtime"
    )

    private val singletonNames = listOf(
        "com.m3catvod.AppHolder",
        "com.m3catvod.GripEngine",
        "com.m3catvod.AppWindowGuard",
        "com.m3catvod.HostSourceProbe",
        "com.m3catvod.ActivityHolderScan",
        "com.github.catvod.Runtime"
    )

    private sealed class Read {
        class Ok(val value: Any?) : Read()
        object SkipInit : Read()
        class Fail(val reason: String) : Read()
    }

    fun scan(self: Activity, phase: String) {
        val t0 = SystemClock.elapsedRealtime()
        ensureUnsafe()

        var classesSeen = 0
        var staticChecked = 0
        var staticOk = 0
        var staticFail = 0
        var skipInit = 0
        var hits = 0
        val failures = LinkedHashMap<String, Int>()

        fun note(reason: String) {
            failures[reason] = (failures[reason] ?: 0) + 1
        }

        val loaders = jarLoaders()
        Log.i(TAG, "$PREFIX start phase=$phase self=${id(self)} loaders=${loaders.size} unsafe=${unsafe != null} t=$t0")

        val jarNames = jarClassNames()
        val names = ArrayList<String>(hostClasses.size + jarNames.size)
        names.addAll(hostClasses)
        names.addAll(jarNames)

        for (name in names) {
            if (SystemClock.elapsedRealtime() - t0 > TIME_BUDGET_MS) {
                note("time_budget")
                break
            }
            classesSeen++
            val clazz = classOf(name, loaders)
            if (clazz == null) {
                note("class_load_failed")
                continue
            }
            val fields = try {
                clazz.declaredFields
            } catch (t: Throwable) {
                note("fields_unavailable")
                continue
            }
            val isHost = name.startsWith("com.m3catvod.")
            for (field in fields) {
                if (!Modifier.isStatic(field.modifiers)) continue
                staticChecked++
                when (val read = readStatic(field, isHost)) {
                    is Read.Ok -> {
                        staticOk++
                        if (read.value === self) {
                            hits++
                            Log.w(TAG, "$PREFIX HIT static type=${clazz.name} field=${field.name} decl=${field.type.name} t=${SystemClock.elapsedRealtime()}")
                        }
                    }
                    is Read.SkipInit -> {
                        skipInit++
                        note("skip_would_initialize")
                    }
                    is Read.Fail -> {
                        staticFail++
                        note(read.reason)
                    }
                }
            }
        }

        var objects = 0
        var instChecked = 0
        var instOk = 0
        var instFail = 0

        // 指定实例：MainActivity 自身 + 它持有的宿主对象（仅限 com.m3catvod.** 的字段值，深度 1）
        val holders = ArrayList<Any>(2 + MAX_HOLDERS)
        holders.add(self)
        var discovered = 0
        var cls: Class<*>? = self.javaClass
        while (cls != null && cls.name != "android.app.Activity" && cls.name != "java.lang.Object") {
            val fs = try {
                cls.declaredFields
            } catch (t: Throwable) {
                note("fields_unavailable")
                null
            }
            if (fs != null) {
                for (field in fs) {
                    if (Modifier.isStatic(field.modifiers)) continue
                    if (discovered >= MAX_HOLDERS) {
                        note("holder_cap")
                        break
                    }
                    val value = when (val read = readInstance(field, self)) {
                        is Read.Ok -> read.value
                        is Read.SkipInit -> {
                            note("instance_skip")
                            null
                        }
                        is Read.Fail -> {
                            note(read.reason)
                            null
                        }
                    }
                    if (value != null && value.javaClass.name.startsWith("com.m3catvod.") &&
                        value.javaClass.name != self.javaClass.name
                    ) {
                        holders.add(value)
                        discovered++
                        Log.i(TAG, "$PREFIX holder discovered=${value.javaClass.name} via=${cls.name}.${field.name}")
                    }
                }
            }
            cls = cls.superclass
        }
        for (holderName in singletonNames) {
            val holder = singletonInstance(holderName, loaders)
            if (holder == null) {
                note("singleton_absent")
                continue
            }
            holders.add(holder)
            discovered++
        }

        for (holder in holders) {
            objects++
            val clazz = holder.javaClass
            val fields = try {
                clazz.declaredFields
            } catch (t: Throwable) {
                note("fields_unavailable")
                continue
            }
            for (field in fields) {
                if (Modifier.isStatic(field.modifiers)) continue
                instChecked++
                when (val read = readInstance(field, holder)) {
                    is Read.Ok -> {
                        instOk++
                        if (read.value === self) {
                            hits++
                            Log.w(TAG, "$PREFIX HIT instance type=${clazz.name} field=${field.name} decl=${field.type.name} holder=${id(holder)} t=${SystemClock.elapsedRealtime()}")
                        }
                    }
                    is Read.SkipInit -> {
                        instFail++
                        note("instance_skip")
                    }
                    is Read.Fail -> {
                        instFail++
                        note(read.reason)
                    }
                }
            }
        }

        val cost = SystemClock.elapsedRealtime() - t0
        val failText = failures.entries.joinToString(",") { "${it.key}=${it.value}" }
        Log.i(
            TAG,
            "$PREFIX done phase=$phase cost=${cost}ms classes=$classesSeen jar=${jarNames.size}" +
                " static(checked=$staticChecked ok=$staticOk fail=$staticFail skipInit=$skipInit)" +
                " instance(objects=$objects checked=$instChecked ok=$instOk fail=$instFail)" +
                " hits=$hits failures=[$failText]"
        )
    }

    // ------------------------------------------------------------------ unsafe

    private fun ensureUnsafe() {
        if (unsafe != null) return
        try {
            val clazz = Class.forName("sun.misc.Unsafe")
            val f = clazz.getDeclaredField("theUnsafe")
            f.isAccessible = true
            val instance = f.get(null)
            if (instance == null) {
                Log.w(TAG, "$PREFIX unsafe null")
                return
            }
            unsafe = instance
            mStaticBase = clazz.getMethod("staticFieldBase", Field::class.java)
            mStaticOffset = clazz.getMethod("staticFieldOffset", Field::class.java)
            mGetObject = clazz.getMethod("getObject", Any::class.java, java.lang.Long.TYPE)
            mObjectOffset = clazz.getMethod("objectFieldOffset", Field::class.java)
        } catch (t: Throwable) {
            Log.w(TAG, "$PREFIX unsafe unavailable ${t.javaClass.simpleName}: ${t.message}")
            unsafe = null
        }
    }

    private fun readStatic(field: Field, hostClass: Boolean): Read {
        val u = unsafe
        if (u != null) {
            return try {
                val base = mStaticBase!!.invoke(u, field)
                val offset = mStaticOffset!!.invoke(u, field) as Long
                Read.Ok(mGetObject!!.invoke(u, base, offset))
            } catch (t: Throwable) {
                Read.Fail("static_read_failed:" + t.javaClass.simpleName)
            }
        }
        if (!hostClass) return Read.SkipInit
        return try {
            field.isAccessible = true
            Read.Ok(field.get(null))
        } catch (t: Throwable) {
            Read.Fail("static_read_failed:" + t.javaClass.simpleName)
        }
    }

    private fun readInstance(field: Field, holder: Any): Read {
        val u = unsafe
        if (u != null) {
            return try {
                val offset = mObjectOffset!!.invoke(u, field) as Long
                Read.Ok(mGetObject!!.invoke(u, holder, offset))
            } catch (t: Throwable) {
                Read.Fail("instance_read_failed:" + t.javaClass.simpleName)
            }
        }
        return try {
            field.isAccessible = true
            Read.Ok(field.get(holder))
        } catch (t: Throwable) {
            Read.Fail("instance_read_failed:" + t.javaClass.simpleName)
        }
    }

    // ------------------------------------------------------------------ class / instance access

    private fun classOf(name: String, loaders: List<ClassLoader>): Class<*>? {
        for (loader in loaders) {
            try {
                return Class.forName(name, false, loader)
            } catch (ignored: Throwable) {
            }
        }
        return try {
            Class.forName(name, false, javaClass.classLoader)
        } catch (ignored: Throwable) {
            null
        }
    }

    private fun id(obj: Any?): String =
        if (obj == null) "-" else obj.javaClass.simpleName + "@" + System.identityHashCode(obj).toString(16)

    private fun engineClass(): Class<*>? = try {
        Class.forName("com.m3catvod.catvod.CatVodEngine", false, javaClass.classLoader)
    } catch (t: Throwable) {
        null
    }

    /** 只读：从 CatVodEngine 的静态字段取单例，再读三个 DexClassLoader 字段。 */
    private fun jarLoaders(): List<ClassLoader> {
        val engineClass = engineClass() ?: return emptyList()
        val engine = engineInstance(engineClass) ?: return emptyList()
        val out = ArrayList<ClassLoader>(3)
        for (name in arrayOf("dexLoader", "fallbackLoader", "gaoLoader")) {
            val field = try {
                engineClass.getDeclaredField(name)
            } catch (t: Throwable) {
                Log.w(TAG, "$PREFIX loader field missing $name")
                continue
            }
            when (val read = readInstance(field, engine)) {
                is Read.Ok -> {
                    val loader = read.value as? ClassLoader
                    if (loader != null) out.add(loader)
                }
                else -> Log.w(TAG, "$PREFIX loader read failed $name")
            }
        }
        return out
    }

    private fun engineInstance(engineClass: Class<*>): Any? {
        val fields = try {
            engineClass.declaredFields
        } catch (t: Throwable) {
            return null
        }
        for (field in fields) {
            if (!Modifier.isStatic(field.modifiers)) continue
            if (!engineClass.isAssignableFrom(field.type)) continue
            val read = readStatic(field, true)
            if (read is Read.Ok && read.value != null) {
                Log.i(TAG, "$PREFIX engine via ${engineClass.name}.${field.name}")
                return read.value
            }
        }
        return null
    }

    private fun singletonInstance(className: String, loaders: List<ClassLoader>): Any? {
        // 宿主类必须用 AppClassLoader 解析：jar 的 DexClassLoader 会优先命中自己那份同名类。
        val clazz = try {
            Class.forName(className, false, javaClass.classLoader)
        } catch (t: Throwable) {
            Log.w(TAG, "$PREFIX singleton resolve failed $className ${t.javaClass.simpleName}: ${t.message}")
            classOf(className, loaders) ?: return null
        }
        val field = try {
            clazz.getDeclaredField("INSTANCE")
        } catch (t: Throwable) {
            Log.w(TAG, "$PREFIX singleton field missing ${clazz.name} loader=${clazz.classLoader} ${t.javaClass.simpleName}")
            return null
        }
        when (val read = readStatic(field, true)) {
            is Read.Ok -> return read.value
            is Read.Fail -> Log.w(TAG, "$PREFIX singleton read failed ${clazz.name} ${read.reason}")
            is Read.SkipInit -> Log.w(TAG, "$PREFIX singleton skip ${clazz.name}")
        }
        return null
    }

    // ------------------------------------------------------------------ jar class names

    private fun jarClassNames(): List<String> {
        val names = LinkedHashSet<String>()
        val cacheDir = engineCacheDir() ?: return emptyList()
        val jars = try {
            cacheDir.listFiles { f -> f.isFile && f.name.endsWith(".jar") }?.toList() ?: emptyList()
        } catch (t: Throwable) {
            emptyList()
        }
        for (jar in jars) {
            try {
                val dex = dalvik.system.DexFile(jar)
                val entries = dex.entries()
                while (entries.hasMoreElements() && names.size < MAX_CLASSES) {
                    val n = entries.nextElement()
                    if (n.startsWith("com.github.catvod.") || n.startsWith("com.m3catvod.") || n.startsWith("com.fongmi.")) {
                        names.add(n)
                    }
                }
                try {
                    dex.close()
                } catch (ignored: Throwable) {
                }
            } catch (t: Throwable) {
                Log.w(TAG, "$PREFIX dex open failed ${jar.name}: ${t.javaClass.simpleName}")
            }
        }
        Log.i(TAG, "$PREFIX jar enumerated classes=${names.size} jars=${jars.size}")
        return names.toList()
    }

    private fun engineCacheDir(): java.io.File? {
        val engineClass = engineClass() ?: return null
        val engine = engineInstance(engineClass) ?: return null
        val field = try {
            engineClass.getDeclaredField("cacheDir")
        } catch (t: Throwable) {
            return null
        }
        val read = readInstance(field, engine)
        return if (read is Read.Ok) read.value as? java.io.File else null
    }
}
