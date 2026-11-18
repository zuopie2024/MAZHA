# ZXing ClassLoader 可见性根因分析

- 日期：2026-11-18
- 问题：spider 运行期调用 `com.google.zxing.EncodeHintType` 抛 `NoClassDefFoundError`
- 本文件只回答一件事：**类到底由谁加载，宿主 DEX 里的类 spider 能不能看见。**

---

## 1. 三条 spider 加载路径（真实代码）

| 路径 | 文件:行 | 构造 |
| --- | --- | --- |
| 订阅 jar（主） | `android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java:1248` | `new DexClassLoader(jar.getAbsolutePath(), dexOut.getAbsolutePath(), null, context.getClassLoader())` |
| gao 包 / 第二入口 | `android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java:1614` | `new DexClassLoader(jar.getAbsolutePath(), dexOut.getAbsolutePath(), null, context.getClassLoader())` |
| 内置兜底包 `fallback.jar` | `android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java:1847` | `new DexClassLoader(jar.getAbsolutePath(), dexOut.getAbsolutePath(), null, context.getClassLoader())` |
| kernel-vod 版 SiteLoader | `android/kernel-vod/src/main/kotlin/com/fongmi/vod/loader/SiteLoader.kt:80` | `DexClassLoader(jar.absolutePath, dexOut().absolutePath, null, javaClass.classLoader ?: ClassLoader.getSystemClassLoader())` |
| 插件化 RuntimeModule | `android/kernel/src/main/java/com/github/catvod/utils/RuntimeModule.java:186` | `new PluginLoader(this, metadata.info.applicationInfo.sourceDir, optimizedDirectory(metadata), nativePath)`（`PluginLoader extends DexClassLoader`，:545） |

四个构造点的第 4 个参数（parent）都是 **App 自己的 ClassLoader**：

- `context.getClassLoader()`：`CatVodEngine` 持有的 `context` 是 Application context，其 `getClassLoader()` 返回应用的 `PathClassLoader`；
- `javaClass.classLoader`：`SiteLoader` 自身就是 App DEX 里的类，其 classloader 同样是应用 `PathClassLoader`。

`DexClassLoader` 的委派模型是 **parent-first**：`loadClass(name)` 先问 parent，parent 找不到才查自己的 dex。因此：

> 只要某个类出现在 **App DEX**（APK 的 `classes*.dex`）里，spider jar 里的类就能通过 parent 拿到它 —— 这正是本项目 `okhttp3 / okio / gson / jsoup / guava / com.quickjs` 能在 spider 里正常使用的原因（它们都写在 `android/app/proguard-rules.pro` 的 keep 清单里）。

---

## 2. 崩溃瞬间发生了什么

真机 `logcat`（`docs/evidence/source_p7_zxing/crash_zxing_stack.txt`）：

```
E AndroidRuntime: java.lang.NoClassDefFoundError: Failed resolution of: Lcom/google/zxing/EncodeHintType;
E AndroidRuntime:  at com.github.catvod.spider.merge.I1II1I1llllIl.l11111l1lII1.lIl111Ill1l1I1l1(Unknown Source:2)
E AndroidRuntime:  at com.github.catvod.spider.merge.I1II1I1llllIl.IIII1lI1llIlllI1.Il1llll1llIII11Il(SourceFile:2)
E AndroidRuntime:  at com.github.catvod.spider.merge.I1II1I1llllIl.IIII1lI1llIlllI1.IIIIIllII1l1(Unknown Source:0)
E AndroidRuntime:  at com.github.catvod.spider.merge.I1II1I1llllIl.l1II1l11ll1111l11I.run(Unknown Source:26)
E AndroidRuntime:  at android.os.Handler.handleCallback(Handler.java:959)
E AndroidRuntime:  at android.os.Handler.dispatchMessage(Handler.java:100)
E AndroidRuntime:  at android.os.Looper.loop(Looper.java:342)
E AndroidRuntime:  at android.app.ActivityThread.main(ActivityThread.java:9638)
E AndroidRuntime: Caused by: java.lang.ClassNotFoundException: com.google.zxing.EncodeHintType
```

要点：

1. 调用发生在 **主线程** 的 `Handler` 回调里（spider 自己 post 的 Runnable）→ 抛出即杀进程，没有兜底窗口；
2. 异常是 `ClassNotFoundException`（不是 `NoSuchMethodError`、不是 `ExceptionInInitializerError`）→ **类根本没加载到**，不是版本/签名/初始化问题；
3. `DexPathList` 只包含 spider jar 与系统库，`parent` 里也没有该类 —— 因为 release APK 的 DEX 里 `com/google/zxing` **一个类都没有**（见 `ZXING_RUNTIME_DEPENDENCY_AUDIT.md` 第 3 节：`classes.dex` / `classes2.dex` 命中数均为 0）。

---

## 3. 判定

| 假设 | 结论 | 依据 |
| --- | --- | --- |
| ZXing 进了 APK，但 spider 的 ClassLoader 看不到 | **否** | parent 是 App `PathClassLoader`，parent-first；同类机制下 okhttp/gson/quickjs 在 spider 里工作正常 |
| spider 需要自带 zxing（打进 jar） | 不需要 | 生态约定：宿主提供公共库，spider 只按名引用（与 okhttp/gson 相同） |
| child-first / 自定义 findClass 拦截 | 无 | 4 个构造点均用系统 `DexClassLoader`，未覆写 `findClass`（`PluginLoader` 也未覆写） |
| 类加载顺序 / 线程问题 | 无证据 | 崩溃点是 `ClassNotFoundException`，与初始化顺序无关 |
| 宿主流行的公共库缺失 | **是** | APK DEX 中 zxing 全部缺失（R8 裁剪），parent 无法提供 |

**根因（单因）**：release 构建的 R8/shrink 把 `com.google.zxing.**` 整包裁掉，导致父加载器（App `PathClassLoader`）里没有这些类；spider 通过 parent-first 委派去要，得到 `ClassNotFoundException` → `NoClassDefFoundError` → 主线程崩溃。

ClassLoader 结构本身**不需要改造**：只要类重新出现在 App DEX 中，现有委派链即可让 spider 访问到。
