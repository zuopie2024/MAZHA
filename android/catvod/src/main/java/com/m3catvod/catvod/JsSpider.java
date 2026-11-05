package com.m3catvod.catvod;

import android.content.Context;
import android.util.Base64;
import android.util.Log;

import com.github.catvod.crawler.Spider;
import com.github.catvod.js.utils.Parser;
import com.github.catvod.net.Net;
import com.quickjs.JSArray;
import com.quickjs.JSContext;
import com.quickjs.JSFunction;
import com.quickjs.JSObject;
import com.quickjs.JavaCallback;
import com.quickjs.QuickJS;

import org.json.JSONObject;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/**
 * js 源宿主（TVBox 里 JsLoader 的位置），架在 {@code quickjs-android}
 * （Maven: io.github.taoweiji.quickjs:quickjs-android，自带 libquickjs.so）上。
 *
 * 约定与 TVBox 的 js 蜘蛛一致：脚本顶层定义
 * `home()` / `category(tid, pg, filter, extend)` / `detail(id)` /
 * `search(wd, quick)` / `play(flag, id, flags)`，每个函数返回 JSON 字符串。
 *
 * 注入的宿主能力（够大多数源用）：
 * - `req(url[, optionsJson])`：走内核自带的 OkHttp（catvod Net），支持 headers/method/body
 * - `joinUrl(base, href)`、`md5(s)`、`sha1(s)`、`base64Encode/base64Decode`
 * - `local.get(key)` / `local.set(key, value)`、`log(...)`
 * 没实现的（pdfh/pdfa 这类 CSS 选择器）会明确抛错，而不是悄悄返回空。
 */
final class JsSpider extends Spider {

    private static final String TAG = "M3CatVod/Js";

    private final String source;
    private final String ext;
    private final Map<String, String> localStore = new ConcurrentHashMap<>();
    private final Net http = new Net();
    /** DOM 解析器（jsoup）：pdfh/pdfa/pd/pdfl 的真实现，规则语法与 TVBox 一致。 */
    private final Parser parser = new Parser();
    /** QuickJS 只能在同一个线程上访问，所有 JS 调用都排到它上面。 */
    private final java.util.concurrent.ExecutorService worker =
            java.util.concurrent.Executors.newSingleThreadExecutor();

    private QuickJS runtime;
    private JSContext js;
    private boolean ready;
    private Context appContext;

    JsSpider(String source, String ext) {
        this.source = source;
        this.ext = ext;
    }

    @Override
    public void init(Context context, String ext) throws Exception {
        super.init(context, ext);
        this.appContext = context == null ? null : context.getApplicationContext();
        try {
            // QuickJS 在 createRuntime 时就把「归属线程」定死，创建也必须发生在 worker 里
            onJsThread(() -> {
                runtime = QuickJS.createRuntime();
                js = runtime.createContext();
                installHost();
                loadScript();
                return null;
            }, null);
            ready = js != null;
        } catch (UnsatisfiedLinkError error) {
            throw new IllegalStateException(
                    "quickjs 原生库没加载起来（libquickjs.so）", error);
        } catch (Throwable error) {
            Log.w(TAG, "js init failed: " + error);
            throw new IllegalStateException("js 源初始化失败：" + error.getMessage(), error);
        }
    }

    // ── 宿主绑定 ────────────────────────────────────────────────


    // QuickJS 在 JS 侧传 undefined 时，回调里的 JSArray 可能为 null —— 直接 .length() 会抛
    // 异常并被 ART 当致命错误（SIGABRT 闪退）。统一走这两个安全取值器。
    private static int argc(JSArray a) {
        return a == null ? 0 : a.length();
    }

    private static String arg(JSArray a, int i) {
        if (a == null || i < 0 || i >= a.length()) {
            return "";
        }
        String v = a.getString(i);
        return v == null ? "" : v;
    }

    /**
     * pdfh / pd 的落点。drpy2 大量规则是「选择器 && 属性」，规则写错时上游会抛异常，
     * 这里统一兜住并记一条带规则的日志——空串比崩溃更容易让脚本继续往下走。
     */
    private String parseDomForUrl(String html, String rule, String urlKey) {
        if (html == null || html.isEmpty() || rule == null || rule.isEmpty()) {
            return "";
        }
        try {
            return parser.parseDomForUrl(html, rule, urlKey == null ? "" : urlKey);
        } catch (RuntimeException error) {
            Log.w(TAG, "pdfh failed rule=" + rule + " err=" + error.getClass().getSimpleName() + ": " + error.getMessage());
            return "";
        }
    }
    private void installHost() {
        js.set("req", fn((JavaCallback) (thisObj, args) -> request(args)));
        js.set("joinUrl", fn((JavaCallback) (thisObj, args) -> joinUrl(
                arg(args, 0),
                arg(args, 1))));
        js.set("md5", fn((JavaCallback) (thisObj, args) -> digest("MD5",
                arg(args, 0))));
        js.set("sha1", fn((JavaCallback) (thisObj, args) -> digest("SHA-1",
                arg(args, 0))));
        js.set("base64Encode", fn((JavaCallback) (thisObj, args) ->
                Base64.encodeToString(
                        (arg(args, 0))
                                .getBytes(StandardCharsets.UTF_8),
                        Base64.NO_WRAP)));
        js.set("base64Decode", fn((JavaCallback) (thisObj, args) -> new String(
                Base64.decode(
                        arg(args, 0),
                        Base64.DEFAULT),
                StandardCharsets.UTF_8)));
        js.set("log", fn((JavaCallback) (thisObj, args) -> {
            Log.i(TAG, arg(args, 0));
            return null;
        }));

        // drpy / cheerio 里到处是 console.log，给它一个落点
        JSObject console = new JSObject(js);
        console.set("log", fn((JavaCallback) (thisObj, args) ->
                logArgs(args)));
        console.set("warn", fn((JavaCallback) (thisObj, args) ->
                logArgs(args)));
        console.set("error", fn((JavaCallback) (thisObj, args) ->
                logArgs(args)));
        js.set("console", console);
        // drpy2 里到处是 print(...)
        js.set("print", fn((JavaCallback) (thisObj, args) -> logArgs(args)));
        // pdfh / pdfa / pd / pdfl：drpy2 顶层就引用它们，必须是真实现。
        // 直接用 catvod 自带的 jsoup Parser（与上游 TVBox 的 com.github.catvod.js.Function 同源），
        // 语义：pdfh=取单个串、pdfa=取 outerHtml 数组、pd=带 urlKey 的取串、pdfl=「文本$链接」数组。
        js.set("pdfh", fn((JavaCallback) (thisObj, args) ->
                parseDomForUrl(arg(args, 0), arg(args, 1), "")));
        js.set("pdfa", fn((JavaCallback) (thisObj, args) -> {
            JSArray out = new JSArray(js);
            for (String item : parser.parseDomForArray(arg(args, 0), arg(args, 1))) out.push(item);
            return out;
        }));
        js.set("pd", fn((JavaCallback) (thisObj, args) ->
                parseDomForUrl(arg(args, 0), arg(args, 1), arg(args, 2))));
        js.set("pdfl", fn((JavaCallback) (thisObj, args) -> {
            JSArray out = new JSArray(js);
            for (String item : parser.parseDomForList(
                    arg(args, 0), arg(args, 1), arg(args, 2), arg(args, 3), arg(args, 4))) {
                out.push(item);
            }
            return out;
        }));

        JSObject local = new JSObject(js);
        local.set("get", fn((JavaCallback) (thisObj, args) -> localStore.getOrDefault(
                arg(args, 0), "")));
        local.set("set", fn((JavaCallback) (thisObj, args) -> {
            if (argc(args) > 1) {
                localStore.put(args.getString(0), args.getString(1));
            }
            return null;
        }));
        js.set("local", local);

        // drpy2 的 init_test() 会打这几项，缺一个就整段 `not a function`。
        // 本机没有内置代理服务，如实返回「未启用」，而不是伪造一个地址。
        js.set("getProxyUrl", fn((JavaCallback) (thisObj, args) -> ""));
        js.set("getProxy", fn((JavaCallback) (thisObj, args) -> false));
        // 跨会话存储：写进 SharedPreferences（键前缀 item:），重启后仍然在。
        // 无 Context 时退回进程内 map（例如单元测试/无壳调用），行为一致但不落盘。
        js.set("setItem", fn((JavaCallback) (thisObj, args) -> {
            if (argc(args) > 1) {
                putItem(arg(args, 0), arg(args, 1));
            }
            return null;
        }));
        js.set("getItem", fn((JavaCallback) (thisObj, args) -> getItem(arg(args, 0))));
        js.set("ocr", fn((JavaCallback) (thisObj, args) -> {
            Log.w(TAG, "ocr 未接入（无识别服务），返回空串");
            return "";
        }));
    }

    private JSFunction fn(JavaCallback callback) {
        return new JSFunction(js, callback);
    }

    private static final String PREFS = "js_spider_store";

    private void putItem(String key, String value) {
        localStore.put("item:" + key, value);
        Context context = appContext;
        if (context == null) {
            return;
        }
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit()
                .putString(key, value)
                .apply();
    }

    private String getItem(String key) {
        Context context = appContext;
        if (context != null) {
            String stored = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                    .getString(key, null);
            if (stored != null) {
                localStore.put("item:" + key, stored);
                return stored;
            }
        }
        return localStore.getOrDefault("item:" + key, "");
    }

    /** 含中文/空格的 URL 先做百分号编码，否则 OkHttp 直接报错或对方 404。 */
    private String encodeUrl(String url) {
        if (url == null || url.isEmpty()) {
            return "";
        }
        boolean needEncode = false;
        for (int i = 0; i < url.length(); i++) {
            if (url.charAt(i) > 127) {
                needEncode = true;
                break;
            }
        }
        if (!needEncode) {
            return url;
        }
        StringBuilder sb = new StringBuilder(url.length() + 32);
        for (byte value : url.getBytes(StandardCharsets.UTF_8)) {
            int code = value & 0xFF;
            if (code < 128 && code != ' ') {
                sb.append((char) code);
            } else {
                sb.append('%').append(String.format("%02X", code));
            }
        }
        return sb.toString();
    }

    private Object logArgs(JSArray args) {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < argc(args); i++) {
            if (i > 0) {
                sb.append(' ');
            }
            sb.append(args.getString(i));
        }
        Log.i(TAG, sb.toString());
        return null;
    }

    private String request(JSArray args) {
        try {
            String url = encodeUrl(arg(args, 0));
            String options = arg(args, 1);
            Map<String, String> headers = new HashMap<>();
            String method = "GET";
            String body = null;
            if (options != null && options.trim().startsWith("{")) {
                JSONObject json = new JSONObject(options);
                JSONObject headerJson = json.optJSONObject("headers");
                if (headerJson != null) {
                    for (java.util.Iterator<String> it = headerJson.keys(); it.hasNext(); ) {
                        String key = it.next();
                        headers.put(key, headerJson.optString(key));
                    }
                }
                method = json.optString("method", "GET");
                body = json.optString("body", null);
            }
            if ("POST".equalsIgnoreCase(method) && body != null) {
                return http.post(url, body, headers);
            }
            return http.get(url, headers);
        } catch (Throwable error) {
            Log.w(TAG, "req failed: " + error);
            return "";
        }
    }

    private String joinUrl(String base, String href) {
        try {
            return new java.net.URI(base).resolve(href).toString();
        } catch (Throwable ignored) {
            return href;
        }
    }

    private String digest(String algorithm, String value) {
        try {
            MessageDigest md = MessageDigest.getInstance(algorithm);
            byte[] bytes = md.digest(value.getBytes(StandardCharsets.UTF_8));
            StringBuilder sb = new StringBuilder();
            for (byte b : bytes) {
                sb.append(String.format("%02x", b));
            }
            return sb.toString();
        } catch (Throwable error) {
            return "";
        }
    }

    // ── 脚本来源 ────────────────────────────────────────────────

    /** 加载主脚本：classic 脚本直接跑；ES module（drpy 那种）先加载依赖再跑主脚本。 */
    private void loadScript() throws Exception {
        String path = source.startsWith("js:") ? source.substring(3) : source;
        String base = path.startsWith("http") ? path : null;
        String text = fetchText(path);
        if (text.contains("import ") || text.contains("export ")) {
            loadEsm(text, base);
        } else {
            js.executeVoidScript(text, "spider.js");
        }
        // drpy 这类引擎要先 init(rule)，rule 来自订阅里的 ext
        if (ext == null || ext.isEmpty() || !hasGlobal("init")) {
            return;
        }
        try {
            if (ext.startsWith("http")) {
                // 自己把 rule 脚本拉下来（带缓存/重试），再以对象形式交给 init，
                // 不依赖 drpy 内部那次 req —— 那一步在国内网络经常超时。
                final String ruleText = fetchText(ext);
                js.executeVoidScript(toIife(ruleText), "rule.js");
                js.executeVoidScript(
                        "(function(){try{globalThis.__init_error=null;"
                                + "init(globalThis.rule);}catch(e){"
                                + "globalThis.__init_error=String(e&&e.message||e);"
                                + "globalThis.__init_stack=String(e&&e.stack||'');"
                                + "}})();",
                        "init-rule.js");
                Object error = js.executeScript("globalThis.__init_error", "probe.js");
                String message = error == null ? "" : String.valueOf(error);
                Object stack = js.executeScript("globalThis.__init_stack", "probe.js");
                String trace = stack == null ? "" : String.valueOf(stack);
                if (!trace.isEmpty() && !"null".equals(trace)) {
                    // drpy 的 init_test 只报 "not a function"，看不出是哪一行调的谁；
                    // 把栈打到日志里，定位缺失符号才有依据。
                    Log.i(TAG, "js init(rule) stack: " + trace.replace('\n', ' '));
                }
                Log.i(TAG, "js init(rule) done" + (message.isEmpty() || "null".equals(message)
                        ? "" : " (error: " + message + ")"));
            } else {
                js.executeFunction2("init", ext);
                Log.i(TAG, "js init(ext) ok");
            }
        } catch (Throwable error) {
            Log.w(TAG, "js init failed: " + error);
        }
    }

    private boolean hasGlobal(String name) {
        try {
            Object type = js.executeScript("typeof " + name, "probe.js");
            return "function".equals(String.valueOf(type));
        } catch (Throwable error) {
            return false;
        }
    }

    /**
     * ESM-lite：把 `import x from "./y.js"` 的依赖按序 fetch 下来、把 `export` 语法降级成
     * 全局变量后再执行；主脚本的 `export` 同样降级。够 drpy2 / cheerio / crypto-js 这类用。
     */
    private void loadEsm(String mainText, String baseUrl) {
        // UMD 库（cheerio / crypto-js）会找 window/global/module 挂载，先铺好垫片
        try {
            js.executeVoidScript(
                    "globalThis.window=globalThis;globalThis.global=globalThis;"
                            + "globalThis.self=globalThis;globalThis.module={exports:{}};"
                            + "globalThis.exports=globalThis.module.exports;",
                    "shim.js");
        } catch (Throwable error) {
            Log.w(TAG, "shim failed: " + error);
        }
        java.util.regex.Pattern importPattern = java.util.regex.Pattern.compile(
                "import\\s*([^;\"']*?)\\s*from\\s*[\"']([^\"']+)[\"']\\s*;?");
        java.util.regex.Pattern sideImport = java.util.regex.Pattern.compile(
                "import\\s*[\"']([^\"']+)[\"']\\s*;?");

        // 记录「默认导入名 → 依赖地址」，例如 `import 模板 from "./模板.js"`
        java.util.List<String[]> imports = new java.util.ArrayList<>();
        java.util.List<String> deps = new java.util.ArrayList<>();
        java.util.regex.Matcher matcher = importPattern.matcher(mainText);
        while (matcher.find()) {
            String clause = matcher.group(1) == null ? "" : matcher.group(1).trim();
            String path = matcher.group(2);
            deps.add(path);
            imports.add(new String[]{clause, path});
        }
        matcher = sideImport.matcher(mainText);
        while (matcher.find()) {
            deps.add(matcher.group(1));
        }
        for (String dep : deps) {
            String url = resolveDependency(baseUrl, dep);
            try {
                String depText = fetchText(url);
                js.executeVoidScript(toIife(depText), "dep:" + dep);
                promoteExports(dep);
                Log.i(TAG, "esm dep loaded: " + dep);
            } catch (Throwable error) {
                Log.w(TAG, "esm dep failed " + dep + ": " + error);
            }
        }
        // 依赖都就位后，把 import 的默认名指向它的默认导出（模板.js 就是这样用的）
        for (String[] pair : imports) {
            bindImportName(pair[0], pair[1]);
        }
        String body = importPattern.matcher(mainText).replaceAll("");
        body = sideImport.matcher(body).replaceAll("");
        js.executeVoidScript(toIife(body), "spider.js");
        // 默认导出是个对象时，把里面的函数摊到全局（drpy 就是这样暴露 home/category/…）
        try {
            js.executeVoidScript(
                    "(function(){var d=globalThis.__esm_default;"
                            + "if(d&&typeof d==='object'){for(var k in d){"
                            + "try{globalThis[k]=d[k];}catch(e){}}}})();",
                    "esm-link.js");
        } catch (Throwable error) {
            Log.w(TAG, "esm link failed: " + error);
        }
    }

    private String resolve(String base, String relative) {
        try {
            if (base == null) {
                return relative;
            }
            return new java.net.URI(base).resolve(relative).toString();
        } catch (Throwable ignored) {
            return relative;
        }
    }

    /**
     * 依赖解析：`assets://` 是宿主自带的库（TVBox 的 assets/js/lib），
     * 其余按主脚本所在目录解析相对路径。
     */
    private String resolveDependency(String baseUrl, String dep) {
        if (dep.startsWith("assets://") || dep.startsWith("http")) {
            return dep;
        }
        return resolve(baseUrl, dep);
    }

    /**
     * 把 `import X from "..."` / `import {a as b} from "..."` / `import * as N from "..."` 的名字
     * 绑到全局。drpy2 里 `import 模板 from "./模板.js"` 之后直接用 `模板.getMubans()`。
     */
    private void bindImportName(String clause, String dep) {
        if (clause == null || clause.isEmpty()) {
            return;
        }
        try {
            String trimmed = clause.trim();
            if (trimmed.startsWith("{")) {
                String inner = trimmed.substring(1, trimmed.endsWith("}")
                        ? trimmed.length() - 1
                        : trimmed.length());
                for (String part : inner.split(",")) {
                    String item = part.trim();
                    if (item.isEmpty()) {
                        continue;
                    }
                    String[] pair = item.split("\\s+as\\s+");
                    String origin = pair[0].trim();
                    String alias = pair.length > 1 ? pair[1].trim() : origin;
                    js.executeVoidScript(
                            "try{if(globalThis['" + origin + "']!==undefined)"
                                    + "globalThis['" + alias + "']=globalThis['" + origin + "'];}"
                                    + "catch(e){}",
                            "bind.js");
                }
                return;
            }
            String name = trimmed;
            if (name.startsWith("*")) {
                int as = name.indexOf(" as ");
                name = as >= 0 ? name.substring(as + 4).trim() : name.substring(1).trim();
            }
            if (name.isEmpty()) {
                return;
            }
            js.executeVoidScript(
                    "(function(){var d=globalThis.__esm_default;"
                            + "if(d!==undefined&&d!==null){globalThis['" + name + "']=d;}})();",
                    "bind.js");
        } catch (Throwable error) {
            Log.w(TAG, "bind import failed " + clause + ": " + error);
        }
    }

    /** UMD 依赖把东西挂在 module.exports 上，这里按文件名 + 属性名摊到全局。 */
    private void promoteExports(String dep) {
        String base = new java.io.File(dep.replace('\\', '/')).getName();
        // cheerio.min.js → cheerio（先剥 .min.js 再剥 .js）
        base = base.replaceAll("\\.(min\\.)?js$", "").replaceAll("[^A-Za-z0-9_$]", "");
        if (base.isEmpty()) {
            base = "lib";
        }
        // 常用全局别名（drpy2 里都是按这些名字引用的）
        StringBuilder aliases = new StringBuilder();
        String lower = base.toLowerCase();
        if (lower.startsWith("crypto")) {
            aliases.append("'CryptoJS',");
        }
        if (lower.startsWith("json5")) {
            aliases.append("'JSON5',");
        }
        if (lower.startsWith("jinja")) {
            aliases.append("'jinja','jinja2','nunjucks',");
        }
        if (lower.startsWith("node")) {
            aliases.append("'NodeRSA',");
        }
        try {
            js.executeVoidScript(
                    "(function(){var m=globalThis.module;if(!m||!m.exports)return;"
                            + "var e=m.exports;"
                            + "var names=['" + base + "'," + aliases + "];"
                            + "for(var i=0;i<names.length;i++){try{globalThis[names[i]]=e;}catch(x){}}"
                            + "if(e&&(typeof e==='object'||typeof e==='function')){"
                            + "for(var k in e){try{if(globalThis[k]===undefined)globalThis[k]=e[k];}catch(x){}}}"
                            + "m.exports={};})();",
                    "promote.js");
        } catch (Throwable error) {
            Log.w(TAG, "promote failed for " + dep + ": " + error);
        }
    }

    /** 远程 js 的本地缓存文件（按 url 的 md5 命名）。 */
    private File jsCacheFile(String url) {
        try {
            File dir = new File(appContext.getCacheDir(), "jscache");
            //noinspection ResultOfMethodCallIgnored
            dir.mkdirs();
            return new File(dir, digest("MD5", url) + ".js");
        } catch (Throwable error) {
            return null;
        }
    }

    /** 读宿主资产里的 js 库（assets/js/lib/xxx），也兼容不带前缀的写法。 */
    private String readAsset(String path) throws Exception {
        if (appContext == null) {
            throw new IllegalStateException("没有 Context，读不了 assets://" + path);
        }
        String name = path;
        while (name.startsWith("/")) {
            name = name.substring(1);
        }
        String[] candidates = {
                "js/lib/" + name,
                "flutter_assets/" + name,
                name,
                "js/lib/" + new java.io.File(name).getName(),
        };
        for (String candidate : candidates) {
            try (java.io.InputStream input = appContext.getAssets().open(candidate)) {
                java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream();
                byte[] buffer = new byte[8192];
                int read;
                while ((read = input.read(buffer)) != -1) {
                    out.write(buffer, 0, read);
                }
                Log.i(TAG, "asset loaded: " + candidate + " (" + out.size() + "B)");
                return new String(out.toByteArray(), StandardCharsets.UTF_8);
            } catch (java.io.IOException ignored) {
                // 试下一个候选
            }
        }
        throw new java.io.FileNotFoundException("assets://" + path);
    }

    /** `export default X` → `globalThis.__esm_default = X`；`export ...` → 去掉关键字。 */
    private String downgradeModule(String text) {
        return text
                .replaceAll("export\\s+default\\b\\s*", "globalThis.__esm_default = ")
                .replaceAll("export\\s+(?=(function|class|const|let|var|async))", "")
                .replaceAll("export\\s*\\{[^}]*\\}\\s*;?", "");
    }

    /**
     * 每个模块包进独立函数作用域（避免 `const rc` 这类跨模块重名），
     * 再把它的导出名显式挂到 globalThis 上。
     */
    private String toIife(String text) {
        java.util.LinkedHashSet<String> names = new java.util.LinkedHashSet<>();
        java.util.regex.Matcher named = java.util.regex.Pattern.compile(
                "export\\s+(?:async\\s+)?(?:function|class|const|let|var)\\s+"
                        + "([A-Za-z_$][\\w$]*)").matcher(text);
        while (named.find()) {
            names.add(named.group(1));
        }
        java.util.regex.Matcher listed = java.util.regex.Pattern.compile(
                "export\\s*\\{([^}]*)\\}").matcher(text);
        while (listed.find()) {
            for (String part : listed.group(1).split(",")) {
                String name = part.trim().split("\\s+as\\s+")[0].trim();
                if (!name.isEmpty()) {
                    names.add(name);
                }
            }
        }
        // 依赖脚本的顶层 var/function 也要挂到全局：模板/cheerio/pako 都是这么被 drpy2 用的
        java.util.regex.Matcher declared = java.util.regex.Pattern.compile(
                "(?m)^\\s*(?:var|let|const|function|class|async\\s+function)\\s+"
                        + "(?:\\*\s*)?" + "([A-Za-z_$\\u4e00-\\u9fa5][\\w$\\u4e00-\\u9fa5]*)")
                .matcher(text);
        while (declared.find()) {
            names.add(declared.group(1));
        }
        StringBuilder tail = new StringBuilder();
        for (String name : names) {
            tail.append("try{globalThis['").append(name).append("']=")
                    .append(name).append(";}catch(e){}");
        }
        return "(function(){" + downgradeModule(text) + ";" + tail + "})();";
    }

    private String fetchText(String path) throws Exception {
        if (path.startsWith("assets://")) {
            return readAsset(path.substring("assets://".length()));
        }
        if (path.startsWith("http")) {
            // 这些 js 库每次 init 都要用，落盘缓存 + 失败重试一次，别让首屏卡在网络上
            File cache = jsCacheFile(path);
            if (cache != null && cache.isFile() && cache.length() > 0) {
                return new String(
                        java.nio.file.Files.readAllBytes(cache.toPath()),
                        StandardCharsets.UTF_8);
            }
            String text = null;
            for (int attempt = 0; attempt < 2 && text == null; attempt++) {
                try {
                    String body = http.get(path, new HashMap<>());
                    if (body != null && !body.isEmpty()) {
                        text = body;
                    }
                } catch (Throwable error) {
                    Log.w(TAG, "fetch retry " + attempt + " " + path + ": " + error);
                }
            }
            if (text == null) {
                throw new IllegalStateException("拉取 js 失败：" + path);
            }
            if (cache != null) {
                try {
                    java.nio.file.Files.write(cache.toPath(), text.getBytes(StandardCharsets.UTF_8));
                } catch (Throwable ignored) {
                    // 缓存写失败不影响功能
                }
            }
            return text;
        }
        File file = new File(path);
        return new String(
                java.nio.file.Files.readAllBytes(file.toPath()),
                StandardCharsets.UTF_8);
    }

    // ── 五个入口 ────────────────────────────────────────────────

    /**
     * QuickJS 要求所有调用都在**同一个线程**上（它自带线程断言）。
     * spider 的 init 与 home/category/... 会被内核派到不同线程池线程上，
     * 所以这里统一塞进一个单线程执行器，保证始终是同一个线程。
     */
    private <T> T onJsThread(java.util.concurrent.Callable<T> task, T fallback) {
        try {
            return worker.submit(task).get();
        } catch (Throwable error) {
            Throwable cause = error.getCause() == null ? error : error.getCause();
            Log.w(TAG, "js thread task failed: " + cause);
            return fallback;
        }
    }

    private String call(String function, Object... args) {
        if (!ready) {
            return "{}";
        }
        return onJsThread(() -> {
            Object result = js.executeFunction2(function, args);
            if (result == null) {
                return "{}";
            }
            String text = String.valueOf(result);
            return text.isEmpty() ? "{}" : text;
        }, "{}");
    }

    @Override
    public String homeContent(boolean filter) {
        return call("home");
    }

    @Override
    public String categoryContent(
            String tid,
            String page,
            boolean quick,
            HashMap<String, String> extend
    ) {
        if (!ready) {
            return "{}";
        }
        // drpy2 的签名叫 category(tid, pg, filter, extend)，extend 必须是对象，
        // 传 JSON 字符串会让它 Object.keys 拿不到东西 → 返回空列表。
        return onJsThread(() -> {
            JSObject extendObject = new JSObject(js);
            if (extend != null) {
                for (Map.Entry<String, String> entry : extend.entrySet()) {
                    extendObject.set(entry.getKey(), entry.getValue());
                }
            }
            Object result = js.executeFunction2("category", tid, page, false, extendObject);
            if (result == null) {
                return "{}";
            }
            String text = String.valueOf(result);
            return text.isEmpty() ? "{}" : text;
        }, "{}");
    }

    @Override
    public String detailContent(List<String> ids) {
        return call("detail", ids.isEmpty() ? "" : ids.get(0));
    }

    @Override
    public String searchContent(String key, boolean quick) {
        return call("search", key, quick);
    }

    @Override
    public String playerContent(String flag, String id, List<String> vipFlags) {
        return call("play", flag, id, "[]");
    }

    @Override
    public void destroy() {
        ready = false;
        try {
            if (js != null) {
                js.close();
            }
            if (runtime != null) {
                runtime.close();
            }
        } catch (Throwable ignored) {
            // 关闭阶段忽略
        }
        js = null;
        runtime = null;
        worker.shutdownNow();
    }
}
