package com.m3catvod

import android.content.Context
import android.content.SharedPreferences
import android.util.Base64
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.util.concurrent.TimeUnit

/**
 * 夸克 TV 设备码授权（原生实现，无 WebView / 无浏览器）。
 *
 * 流程：
 *   authorize -> qr_data(base64 PNG) + query_token
 *   code      -> 轮询；errno 11003 等待确认，11002 二维码过期，status=0 拿 code
 *   token     -> HTTPS 交换 access_token / refresh_token
 *   user      -> 校验登录态 + 取昵称
 *   file      -> 列目录 / 取直链
 *
 * 只有 HTTPS；token 用 Android Keystore AES-GCM 加密后落 SharedPreferences。
 */
object QuarkTvAuth {
    private const val TAG = "QuarkTvAuth"
    private const val CHANNEL = "m3catvod/quark"
    private const val CLIENT_ID = "d3194e61504e493eb6222857bccfed94"
    private const val SIGN_KEY = "kw2dvtd7p4t3pjl2d9ed9yc8yej8kw2d"
    private const val APP_VER = "1.5.6"
    private const val CHANNEL_CODE = "CP"
    private const val API = "https://open-api-drive.quark.cn"
    private const val TOKEN_API = "https://api.extscreen.com/quarkdrive/token"
    private const val UA =
        "Mozilla/5.0 (Linux; U; Android 13; zh-cn; M2004J7AC Build/UKQ1.231108.001) " +
            "AppleWebKit/533.1 (KHTML, like Gecko) Mobile Safari/533.1"

    /** PC 网盘接口（另一套认证：Cookie `__puus`/`__pus`，与 TV 的 access_token 无关）。 */
    private const val PC = "https://drive-pc.quark.cn/1/clouddrive"

    /**
     * 分享类接口走独立域名（官方 PC 页面也是分开的）：share/sharepage 系列发到 drive-pc 会被判
     * 「签名验证失败，禁止访问」(errno=10001)，转存则静默回 errno=-999。
     */
    private const val SHARE = "https://drive.quark.cn/1/clouddrive"

    private const val PC_UA =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) " +
            "Chrome/131.0.0.0 Safari/537.36"

    private const val PREFS = "quark_tv_auth"
    private const val K_AT = "at"
    private const val K_RT = "rt"
    private const val K_DEV = "device_id"
    private const val K_NAME = "nickname"

    private val http: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(20, TimeUnit.SECONDS)
        .readTimeout(25, TimeUnit.SECONDS)
        .build()
    private val jsonType = "application/json; charset=utf-8".toMediaType()

    private var appContext: Context? = null

    fun attach(messenger: BinaryMessenger, context: Context) {
        appContext = context.applicationContext
        val main = android.os.Handler(android.os.Looper.getMainLooper())
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            // 通道回调在主线程，网络必须挪到后台线程，结果回主线程。
            pool.execute {
                try {
                    val value: Any? = when (call.method) {
                        "startAuth" -> startAuth()
                        "poll" -> poll(str(call, "queryToken"))
                        "exchange" -> exchange(str(call, "code"))
                        "status" -> status()
                        "refresh" -> refresh()
                        "logout" -> { logout(); true }
                        "listDir" -> listDir(str(call, "fid").ifEmpty { "0" })
                        "downloadUrl" -> downloadUrl(str(call, "fid"))
                        "playUrl" -> playUrl(str(call, "fid"))
                        "probeShare" -> probeShare(str(call, "pwdId"))
                        "pcReady" -> pcReady()
                        "saveSharePlay" -> saveSharePlay(str(call, "pwdId"), str(call, "keyword"), call.argument<Int>("index") ?: 0)
                        "saveSharePlayByFid" -> saveSharePlayByFid(str(call, "pwdId"), str(call, "fid"))
                        else -> null
                    }
                    main.post {
                        if (value == null && call.method !in HANDLED) {
                            result.notImplemented()
                        } else {
                            result.success(value)
                        }
                    }
                } catch (t: Throwable) {
                    Log.w(TAG, "channel ${call.method} failed: $t")
                    main.post { result.error("quark_error", t.message ?: t.javaClass.simpleName, null) }
                }
            }
        }
    }

    private val HANDLED = setOf(
        "startAuth", "poll", "exchange", "status", "refresh", "logout", "listDir", "downloadUrl",
        "playUrl",
        "probeShare", "pcReady", "saveSharePlay", "saveSharePlayByFid",
    )
    private val pool: java.util.concurrent.ExecutorService =
        java.util.concurrent.Executors.newSingleThreadExecutor()

    // ---------------- 授权三步 ----------------

    fun startAuth(): Map<String, Any?> {
        val (tm, reqId, sign) = sign("GET", "/oauth/authorize")
        val url = buildString {
            append(API).append("/oauth/authorize?").append(baseQuery(reqId, ""))
            append("&client_id=").append(CLIENT_ID)
            append("&scope=netdisk&auth_type=code&qrcode=1&qr_width=460&qr_height=460")
        }
        val body = get(url, tm, sign, "/oauth/authorize")
        val json = JSONObject(body)
        if (json.optInt("status", -1) != 0) {
            throw IllegalStateException("authorize failed: ${json.optString("error_info")}")
        }
        val qr = json.optString("qr_data")
        val qt = json.optString("query_token")
        Log.i(TAG, "startAuth ok qr.len=${qr.length} qt.len=${qt.length}")
        return mapOf(
            "qrBase64" to qr,
            "queryToken" to qt,
            "expiresInSec" to 160,
            "deviceId" to deviceId(),
        )
    }

    fun poll(queryToken: String): Map<String, Any?> {
        if (queryToken.isEmpty()) return mapOf("state" to "error", "message" to "no query_token")
        val (tm, reqId, sign) = sign("GET", "/oauth/code")
        val url = "$API/oauth/code?${baseQuery(reqId, "")}&client_id=$CLIENT_ID&scope=netdisk&query_token=$queryToken"
        val res = getRaw(url, tm, sign, "/oauth/code")
        val json = JSONObject(res.second.ifEmpty { "{}" })
        val status = json.optInt("status", -1)
        if (status == 0) {
            val code = json.optString("code")
            if (code.isNotEmpty()) {
                Log.i(TAG, "poll confirmed code.len=${code.length}")
                return mapOf("state" to "confirmed", "code" to code)
            }
        }
        return when (json.optInt("errno", 0)) {
            11003 -> mapOf("state" to "waiting")
            11002 -> mapOf("state" to "expired", "message" to "二维码已过期")
            else -> mapOf(
                "state" to "waiting",
                "message" to json.optString("error_info"),
            )
        }
    }

    fun exchange(code: String): Map<String, Any?> {
        if (code.isEmpty()) return mapOf("ok" to false, "message" to "no code")
        val body = JSONObject()
            .put("req_id", md5(deviceId() + System.currentTimeMillis()))
            .put("app_ver", APP_VER)
            .put("device_id", deviceId())
            .put("device_brand", "Xiaomi")
            .put("platform", "tv")
            .put("device_name", "M2004J7AC")
            .put("device_model", "M2004J7AC")
            .put("build_device", "M2004J7AC")
            .put("build_product", "M2004J7AC")
            .put("device_gpu", "Adreno (TM) 550")
            .put("activity_rect", "{}")
            .put("channel", CHANNEL_CODE)
            .put("code", code)
            .toString()
        val json = JSONObject(postJson(TOKEN_API, body))
        val access = json.optJSONObject("data")?.optString("access_token").orEmpty()
        val refresh = json.optJSONObject("data")?.optString("refresh_token").orEmpty()
        Log.i(TAG, "exchange https biz=${json.optInt("code", -1)} at.len=${access.length} rt.len=${refresh.length}")
        if (access.isEmpty()) {
            return mapOf("ok" to false, "message" to json.optString("message"))
        }
        save(K_AT, access)
        save(K_RT, refresh)
        val info = userInfo(access)
        return mapOf("ok" to true, "nickname" to info.first, "space" to info.second)
    }

    // ---------------- 登录态 ----------------

    fun status(): Map<String, Any?> {
        val at = load(K_AT)
        if (at.isEmpty()) return mapOf("loggedIn" to false)
        val (nick, space) = userInfo(at)
        if (nick == null) {
            val fresh = refresh()
            return if (fresh["ok"] == true) status() else mapOf("loggedIn" to false, "message" to "credential expired")
        }
        return mapOf("loggedIn" to true, "nickname" to nick, "space" to space)
    }

    fun refresh(): Map<String, Any?> {
        val rt = load(K_RT)
        if (rt.isEmpty()) return mapOf("ok" to false, "message" to "no refresh_token")
        val body = JSONObject()
            .put("req_id", md5(deviceId() + System.currentTimeMillis()))
            .put("app_ver", APP_VER)
            .put("device_id", deviceId())
            .put("device_brand", "Xiaomi")
            .put("platform", "tv")
            .put("device_name", "M2004J7AC")
            .put("device_model", "M2004J7AC")
            .put("build_device", "M2004J7AC")
            .put("build_product", "M2004J7AC")
            .put("device_gpu", "Adreno (TM) 550")
            .put("activity_rect", "{}")
            .put("channel", CHANNEL_CODE)
            .put("refresh_token", rt)
            .toString()
        val json = JSONObject(postJson(TOKEN_API, body))
        val access = json.optJSONObject("data")?.optString("access_token").orEmpty()
        val newRt = json.optJSONObject("data")?.optString("refresh_token").orEmpty()
        Log.i(TAG, "refresh https biz=${json.optInt("code", -1)} at.len=${access.length}")
        if (access.isEmpty()) return mapOf("ok" to false, "message" to json.optString("message"))
        save(K_AT, access)
        if (newRt.isNotEmpty()) save(K_RT, newRt)
        return mapOf("ok" to true)
    }

    fun logout() {
        val p = prefs() ?: return
        p.edit().remove(K_AT).remove(K_RT).remove(K_NAME).apply()
    }

    // ---------------- 网盘数据 ----------------

    private fun userInfo(access: String): Pair<String?, String?> {
        val (tm, reqId, sign) = sign("GET", "/user")
        val url = "$API/user?${baseQuery(reqId, access)}&method=user_info"
        val res = getRaw(url, tm, sign, "/user")
        val json = JSONObject(res.second.ifEmpty { "{}" })
        val d = json.optJSONObject("data") ?: return Pair(null, null)
        val nick = d.optString("nickname").ifEmpty { d.optString("nick_name") }.ifEmpty { "夸克用户" }
        val space = d.optString("total_capacity")
        Log.i(TAG, "user_info status=${json.optInt("status", -1)} nick.len=${nick.length}")
        save(K_NAME, nick)
        return Pair(nick, space)
    }

    fun listDir(fid: String): Map<String, Any?> {
        val at = requireAccess()
        val (tm, reqId, sign) = sign("GET", "/file")
        val url = "$API/file?${baseQuery(reqId, at)}&method=list&parent_fid=$fid" +
            "&order_by=3&desc=1&category=&source=&ex_source=&list_all=0&page_size=100&page_index=0"
        val json = JSONObject(get(url, tm, sign, "/file"))
        val data = json.optJSONObject("data") ?: return mapOf("ok" to false, "message" to "no data")
        val arr = data.optJSONArray("files") ?: return mapOf("ok" to true, "files" to emptyList<Any>())
        if (arr.length() > 0) {
            Log.i(TAG, "listDir raw[0]=${arr.optJSONObject(0)?.toString()?.take(300)}")
        }
        val out = ArrayList<Map<String, Any?>>()
        for (i in 0 until arr.length()) {
            val f = arr.optJSONObject(i) ?: continue
            val name = f.optString("filename")
                .ifEmpty { f.optString("file_name") }
                .ifEmpty { f.optString("name") }
                .ifEmpty { f.optString("title") }
            out.add(
                mapOf(
                    "fid" to f.optString("fid"),
                    "name" to name,
                    "size" to f.optLong("size"),
                    "dir" to (f.optInt("isdir", 0) == 1 ||
                        f.optInt("file_type") == 0 ||
                        f.optBoolean("dir")),
                ),
            )
        }
        Log.i(TAG, "listDir fid=$fid files=${out.size}")
        return mapOf("ok" to true, "files" to out)
    }

    fun downloadUrl(fid: String): Map<String, Any?> {
        val at = requireAccess()
        val (tm, reqId, sign) = sign("GET", "/file")
        val url = "$API/file?${baseQuery(reqId, at)}&method=download&group_by=source&fid=$fid" +
            "&resolution=low,normal,high,super,2k,4k&support=dolby_vision"
        val json = JSONObject(get(url, tm, sign, "/file"))
        val d = json.optJSONObject("data")
        val link = d?.optString("download_url").orEmpty()
        Log.i(TAG, "downloadUrl fid=$fid status=${json.optInt("status", -1)} len=${link.length}")
        return if (link.isEmpty()) {
            mapOf("ok" to false, "message" to json.optString("error_info"))
        } else {
            mapOf("ok" to true, "url" to link)
        }
    }

    /**
     * 播放地址：优先 PC 会话的 `/file/play`（视频播放通道），失败再回落到 `/file/download`。
     * `/file/download` 出来的直链在非会员账号上单连接被限到 0.2MB/s 左右，4K 根本流不动。
     */
    fun playUrl(fid: String): Map<String, Any?> {
        val viaPlay = pcPlayUrl(fid)
        if (viaPlay.isNotEmpty()) {
            Log.i(TAG, "playUrl src=file/play len=${viaPlay.length}")
            return mapOf("ok" to true, "url" to viaPlay, "src" to "play")
        }
        val dl = downloadUrl(fid)
        Log.i(TAG, "playUrl src=file/download ok=${dl["ok"]}")
        return dl
    }

    /** `GET /file/play?fid=&resolution=`：Quark 自己的播放通道，按画质降序试。 */
    fun pcPlayUrl(fid: String): String {
        val cookie = webCookie()
        if (!cookie.contains("__puus")) return ""
        val h = mapOf(
            "Cookie" to cookie,
            "x-requested-with" to "XMLHttpRequest",
            "Origin" to "https://pan.quark.cn",
            "Referer" to "https://pan.quark.cn/list",
        )
        for (res in listOf("4k", "2k", "super", "high", "normal", "low")) {
            val u = "$PC/file/play?pr=ucpro&fr=pc&fid=$fid&resolution=$res"
            val (c, t) = httpCall("GET", u, h, null)
            val j = runCatching { JSONObject(t) }.getOrNull()
            val d = j?.optJSONObject("data")
            val link = d?.optString("url", "")
                ?: d?.optJSONObject("video_info")?.optString("url", "") ?: ""
            Log.i(TAG, "PLAY url res=$res http=$c code=${j?.optInt("code", -999)} " +
                "msg=${(j?.optString("message", "") ?: "").take(30)} len=${link.length}")
            if (link.isNotEmpty()) return link
        }
        return ""
    }

    /**
     * 探针：TV 开放接口上是否存在「分享转存」能力。
     * 只读探测，不改任何数据；结果写日志，供判断分享直链能否走 TV token。
     */
    fun probeShare(pwdId: String): Map<String, Any?> {
        val at = requireAccess()
        val probes = listOf(
            "/share/sharepage/token" to "&pwd_id=$pwdId&passcode=",
            "/share/sharepage/detail" to "&pwd_id=$pwdId&stoken=x&pdir_fid=0&_page=1&_size=50",
        )
        val out = LinkedHashMap<String, Any?>()
        for ((path, extra) in probes) {
            val (tm, reqId, sign) = sign("GET", path)
            val url = "$API$path?${baseQuery(reqId, at)}$extra"
            val (code, body) = try {
                getRaw(url, tm, sign, path)
            } catch (t: Throwable) {
                -1 to "exc:${t.message}"
            }
            Log.i(TAG, "probeShare $path http=$code body=${body.take(160)}")
            out[path] = "http=$code ${body.take(160)}"
        }
        return out
    }


    // ---------------- 分享 → 转存 → 播放（生产链路） ----------------

    /** PC 会话是否已具备（网页登录一次后 CookieManager 里会有 `__puus`）。 */
    fun pcReady(): Map<String, Any?> {
        val c = webCookie()
        return mapOf("ready" to c.contains("__puus"), "cookieCount" to c.split(";").count { it.contains('=') })
    }

    /** 分享里取文件清单（公开接口）：token → detail（递归两层目录）。 */
    private fun shareFiles(pwdId: String): Triple<String, List<JSONObject>, String> {
        val cookie = webCookie()
        val h = mapOf(
            "Cookie" to cookie,
            "x-requested-with" to "XMLHttpRequest",
            "Origin" to "https://pan.quark.cn",
            "Referer" to "https://pan.quark.cn/list",
        )
        val (c1, t1) = httpCall("POST", "$SHARE/share/sharepage/token?${commonQ()}", h,
            """{"pwd_id":"$pwdId","passcode":"","support_visit_limit_private_share":true}""")
        Log.i(TAG, "SHARE token http=$c1 ${briefJson(t1)}")
        val stoken = runCatching {
            JSONObject(t1).optJSONObject("data")?.optString("stoken", "") ?: ""
        }.getOrDefault("")
        val files = ArrayList<JSONObject>()
        fun walk(pdir: String, depth: Int) {
            if (depth > 2 || stoken.isEmpty()) return
            val u = "$SHARE/share/sharepage/detail?${commonQ()}&pwd_id=$pwdId" +
                "&stoken=${url(stoken)}&pdir_fid=$pdir&force=0&_page=1&_size=200&ver=2"
            val (c2, t2) = httpCall("GET", u, h, null)
            Log.i(TAG, "SHARE detail pdir=$pdir http=$c2 ${briefJson(t2)}")
            val arr = runCatching {
                JSONObject(t2).optJSONObject("data")?.optJSONArray("list")
            }.getOrNull() ?: return
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                val isDir = o.optInt("dir", 0) == 1 || (o.optInt("file_type", 1) == 0 && o.optLong("size", 0L) == 0L)
                if (isDir) walk(o.optString("fid", ""), depth + 1) else files.add(o)
            }
        }
        walk("0", 0)
        Log.i(TAG, "SHARE files=${files.size}")
        return Triple(stoken, files, pwdId)
    }

    /** 挑当前集：先按关键词，再按序号，最后取第一个视频。 */
    private fun pickFile(files: List<JSONObject>, keyword: String, index: Int): JSONObject? {
        if (files.isEmpty()) return null
        val vids = files.filter {
            val n = it.optString("file_name", "").lowercase()
            n.endsWith(".mp4") || n.endsWith(".mkv") || n.endsWith(".ts") || n.endsWith(".m2ts")
        }.ifEmpty { files }
        val k = keyword.trim()
        if (k.isNotEmpty()) {
            vids.firstOrNull { it.optString("file_name", "").contains(k, ignoreCase = true) }
                ?.let { return it }
            val num = Regex("(\\d{1,4})").find(k)?.groupValues?.get(1)
            if (num != null) {
                vids.firstOrNull { f ->
                    Regex("(^|\\D)0*${num}(\\D|$)").containsMatchIn(f.optString("file_name", ""))
                }?.let { return it }
            }
        }
        return vids.getOrNull(index.coerceIn(0, vids.size - 1)) ?: vids.first()
    }

    /**
     * 一次授权直达播放：分享 → 转存当前集 → 等任务 → 自有网盘确认 → 取直链。
     * 没有 PC 会话时返回 needLogin=true，由 UI 弹一次官方授权页。
     */
    fun saveSharePlay(pwdId: String, keyword: String, index: Int): Map<String, Any?> =
        saveSharePlayInternal(pwdId, null, keyword, index)

    /**
     * 按分享内的 fid 精确转存并播放。
     *
     * 站点给的是 `quark://<pwdId>/<fid>`，fid 就是真实 episodeId；用它定位比
     * 「关键字 + 序号」稳——选集顺序一变，序号就指到别的集上去了。
     */
    fun saveSharePlayByFid(pwdId: String, fid: String): Map<String, Any?> =
        saveSharePlayInternal(pwdId, fid, "", 0)

    private fun saveSharePlayInternal(
        pwdId: String,
        fidWanted: String?,
        keyword: String,
        index: Int
    ): Map<String, Any?> {
        val cookie = webCookie()
        if (!cookie.contains("__puus")) {
            return mapOf("ok" to false, "needLogin" to true, "message" to "需要一次夸克网页授权")
        }
        requireAccess()
        val (stoken, files, _) = shareFiles(pwdId)
        if (stoken.isEmpty()) return mapOf("ok" to false, "message" to "分享链接不可用")
        val target = if (fidWanted != null) {
            var hit: JSONObject? = null
            for (f in files) {
                if (f.optString("fid", "") == fidWanted) {
                    hit = f
                    break
                }
            }
            Log.i(TAG, "SHARE byFid fid.len=${fidWanted.length} hit=${hit != null} files=${files.size}")
            hit
        } else {
            pickFile(files, keyword, index)
        } ?: return mapOf("ok" to false, "message" to "分享里没有视频文件")
        val fid = target.optString("fid", "")
        val ftoken = target.optString("share_fid_token", "")
        val name = target.optString("file_name", "")
        Log.i(TAG, "SHARE picked fid=${fid.isNotEmpty()} ftoken=${ftoken.isNotEmpty()} name.len=${name.length}")

        val h = mapOf(
            "Cookie" to cookie,
            "x-requested-with" to "XMLHttpRequest",
            "Origin" to "https://pan.quark.cn",
            "Referer" to "https://pan.quark.cn/list",
        )
        val saveBody = """{"fid_list":["$fid"],"fid_token_list":["$ftoken"],""" +
            """"to_pdir_fid":"0","pwd_id":"$pwdId","stoken":"$stoken","pdir_fid":"0",""" +
            """"pdir_save_all":false,"exclude_fids":[],"scene":"link"}"""
        probeSharePlayback(pwdId, stoken, fid, h)
        val (c3, t3) = httpCall("POST", "$SHARE/share/sharepage/save?${commonQ()}", h, saveBody)
        Log.i(TAG, "SHARE save http=$c3 ${briefJson(t3)}")
        val j3 = runCatching { JSONObject(t3) }.getOrNull()
        Log.i(TAG, "SHARE save errno=${j3?.optInt("errno", 0)} code=${j3?.optInt("code", -1)} " +
            "task=${j3?.optJSONObject("data")?.optString("task_id", "")?.length}")
        if (j3 == null || j3.optInt("code", -1) != 0) {
            return mapOf("ok" to false, "message" to (j3?.optString("message", "") ?: "save failed"))
        }
        val taskId = runCatching {
            j3.optJSONObject("data")?.optString("task_id", "") ?: ""
        }.getOrDefault("")
        var done = false
        var taskMsg = ""
        if (taskId.isNotEmpty()) {
            for (i in 0 until 10) {
                Thread.sleep(900)
                val (c4, t4) = httpCall("GET", "$PC/task?pr=ucpro&fr=pc&task_id=$taskId&retry_index=$i", h, null)
                val st = runCatching {
                    JSONObject(t4).optJSONObject("data")?.optInt("status", -1) ?: -1
                }.getOrDefault(-1)
                Log.i(TAG, "SHARE task#$i http=$c4 status=$st ${briefJson(t4)}")
                if (st == 3 || st == 4) {
                    taskMsg = runCatching {
                        JSONObject(t4).optString("message", "")
                    }.getOrDefault("")
                }
                if (st == 2) { done = true; break }
                if (st == 3 || st == 4) break
            }
        }
        var ownFid = ""
        var ownName = ""
        val base = name.substringBeforeLast('.').trim()
        for (i in 0 until 6) {
            val (c5, t5) = httpCall("GET",
                "$PC/file/sort?pr=ucpro&fr=pc&pdir_fid=0&_page=1&_size=200&_fetch_total=1" +
                    "&_sort=file_type:asc,updated_at:desc", h, null)
            val arr = runCatching {
                JSONObject(t5).optJSONObject("data")?.optJSONArray("list")
            }.getOrNull()
            val seen = ArrayList<String>()
            if (arr != null) {
                for (k in 0 until arr.length()) {
                    val o = arr.optJSONObject(k) ?: continue
                    val n = o.optString("file_name", "")
                    if (seen.size < 6) seen.add(n)
                    // 转存可能被重命名成「名字(1).mkv」，所以既比全名也比去扩展名的主干。
                    val matched = n == name ||
                        (base.isNotEmpty() && (n == base || n.startsWith("$base.") || n.startsWith("$base(")))
                    if (matched) {
                        ownFid = o.optString("fid", ""); ownName = n; break
                    }
                }
            }
            Log.i(TAG, "SHARE ownlist#$i http=$c5 total=${arr?.length() ?: -1} " +
                "found=${ownFid.isNotEmpty()} head=${seen.joinToString("|").take(120)}")
            if (ownFid.isNotEmpty()) break
            Thread.sleep(1200)
        }
        if (ownFid.isEmpty()) {
            val quota = taskMsg.contains("capacity limit", ignoreCase = true)
            val msg = if (quota) {
                "夸克网盘空间不足，这集转存不进去；清理网盘（或扩容）后再点一次就行"
            } else if (taskMsg.isNotEmpty()) {
                "转存失败：$taskMsg"
            } else {
                "转存已提交，网盘里暂未出现该文件"
            }
            return mapOf("ok" to false, "tasked" to done, "name" to name, "message" to msg)
        }
        val dl = playUrl(ownFid)
        val link = (dl["url"] as? String).orEmpty()
        if (link.isNotEmpty()) probeSpeedAsync(link, ownFid)
        probeTranscode(ownFid)
        return mapOf("ok" to link.isNotEmpty(), "fid" to ownFid, "name" to ownName,
            "url" to link, "ua" to UA)
    }

    /**
     * 诊断用：走分享直链（不转存）拿 URL 并测速。
     * 用来验证「FongMi 同网络不卡」是不是因为走了分享通道而不是自有网盘通道。
     */
    private fun probeSharePlayback(
        pwdId: String, stoken: String, fid: String, h: Map<String, String>
    ) {
        Thread {
            try {
                val body = """{"fids":["$fid"],"pwd_id":"$pwdId","stoken":"$stoken"}"""
                val (c, t) = httpCall(
                    "POST", "$SHARE/share/sharepage/download?${commonQ()}", h, body
                )
                Log.i(TAG, "SPD share http=$c ${briefJson(t)}")
                val url = runCatching {
                    val d = JSONObject(t).optJSONObject("data")
                    val arr = d?.optJSONArray("list")
                    when {
                        arr != null && arr.length() > 0 ->
                            arr.optJSONObject(0)?.optString("download_url", "") ?: ""
                        d != null && d.has("download_url") -> d.optString("download_url", "")
                        else -> ""
                    }
                }.getOrDefault("")
                if (url.isEmpty()) {
                    Log.i(TAG, "SPD share no url")
                } else {
                    measure("share", url, PC_UA)
                }
            } catch (t: Throwable) {
                Log.i(TAG, "SPD share failed: ${t.javaClass.simpleName}: ${t.message}")
            }
        }.start()
    }

    /**
     * 转码播放地址（PC 会话）：`POST /file/v2/play/project`。
     * 与 `/file/download` 的原始文件直链是两个 CDN 通道，转码通道支持自适应码率、可 302。
     */
    fun transcodeUrl(fid: String, prefer: String = ""): Map<String, Any?> {
        val cookie = webCookie()
        if (!cookie.contains("__puus")) return mapOf("ok" to false, "message" to "no pc session")
        val h = mapOf(
            "Cookie" to cookie,
            "Content-Type" to "application/json",
            "x-requested-with" to "XMLHttpRequest",
            "Origin" to "https://pan.quark.cn",
            "Referer" to "https://pan.quark.cn/list",
        )
        val body = """{"fid":"$fid","resolutions":"low,normal,high,super,2k,4k",""" +
            """"supports":"fmp4_av,m3u8,dolby_vision"}"""
        val (code, text) = httpCall("POST", "$PC/file/v2/play/project?pr=ucpro&fr=pc", h, body)
        Log.i(TAG, "TRANSCODE http=$code ${briefJson(text)}")
        return runCatching {
            val arr = JSONObject(text).optJSONObject("data")?.optJSONArray("video_list")
                ?: return mapOf("ok" to false, "message" to "no video_list")
            val names = ArrayList<String>()
            var chosen = ""
            var chosenMeta = ""
            var bestRank = -1
            for (i in 0 until arr.length()) {
                val v = arr.optJSONObject(i) ?: continue
                val res = v.optString("resolution", "?")
                val info = v.optJSONObject("video_info") ?: continue
                val u = info.optString("url", "")
                val ok = info.optBoolean("finish", false) || info.optBoolean("success", false)
                names.add("$res${if (u.isEmpty()) "(none)" else ""}${if (ok) "" else "(unfinished)"}")
                if (u.isEmpty() || !ok) continue
                val rank = rankOf(res)
                if (rank > bestRank) {
                    bestRank = rank
                    chosen = u
                    chosenMeta = "res=$res codec=${info.optString("codec")} " +
                        "bitrate=${info.optInt("bitrate")} fps=${info.optInt("fps")} " +
                        "${info.optInt("width")}x${info.optInt("height")} size=${info.optLong("size")}"
                }
            }
            Log.i(TAG, "TRANSCODE list=${names.joinToString(",")}")
            if (chosen.isEmpty()) {
                mapOf("ok" to false, "message" to "no playable resolution", "list" to names)
            } else {
                Log.i(TAG, "TRANSCODE pick $chosenMeta")
                mapOf("ok" to true, "url" to chosen, "meta" to chosenMeta,
                    "cookie" to cookie, "list" to names)
            }
        }.getOrDefault(mapOf("ok" to false, "message" to "parse failed"))
    }

    private fun rankOf(res: String): Int = when (res.lowercase()) {
        "4k" -> 60
        "2k" -> 50
        "super" -> 40
        "high" -> 30
        "normal" -> 20
        "low" -> 10
        else -> 0
    }

    private fun probeTranscode(fid: String) {
        Thread {
            try {
                val r = transcodeUrl(fid)
                val u = (r["url"] as? String).orEmpty()
                if (u.isEmpty()) {
                    Log.i(TAG, "SPEED transcode skipped: ${r["message"]}")
                    tryVariants(fid)
                } else {
                    measure("transcode", u, UA)
                }
            } catch (t: Throwable) {
                Log.i(TAG, "SPEED transcode failed: ${t.javaClass.simpleName}: ${t.message}")
            }
        }.start()
    }

    /** 只为了定位 `plf_invalid`：逐个试端点/参数组合，只打状态码与错误码。 */
    private fun tryVariants(fid: String) {
        val cookie = webCookie()
        val base = mapOf(
            "Cookie" to cookie,
            "Content-Type" to "application/json",
            "x-requested-with" to "XMLHttpRequest",
            "Origin" to "https://pan.quark.cn",
            "Referer" to "https://pan.quark.cn/list",
        )
        val b1 = """{"fid":"$fid","resolutions":"low,normal,high,super,2k,4k",""" +
            """"supports":"fmp4_av,m3u8,dolby_vision"}"""
        val b2 = """{"fid":"$fid","resolutions":"low,normal,high,super,2k,4k",""" +
            """"supports":"fmp4_av,m3u8,dolby_vision","plf":"web"}"""
        val cases = listOf(
            Triple("A pc+pr", "https://drive-pc.quark.cn/1/clouddrive/file/v2/play/project?pr=ucpro&fr=pc&uc_param_str=", b1),
            Triple("B drive", "https://drive.quark.cn/1/clouddrive/file/v2/play/project?pr=ucpro&fr=pc&uc_param_str=", b1),
            Triple("C plf=web", "https://drive-pc.quark.cn/1/clouddrive/file/v2/play/project?pr=ucpro&fr=pc&plf=web", b1),
            Triple("D body plf", "https://drive-pc.quark.cn/1/clouddrive/file/v2/play/project?pr=ucpro&fr=pc&uc_param_str=", b2),
            Triple("E file/play", "https://drive-pc.quark.cn/1/clouddrive/file/play?pr=ucpro&fr=pc&fid=$fid", b1),
            Triple("F play/project pwd", "https://drive-pc.quark.cn/1/clouddrive/file/v2/play/project?pr=ucpro&fr=pc&pwd_id=", b1),
        )
        for ((label, url, body) in cases) {
            try {
                val (c, t) = httpCall("POST", url, base, body)
                val j = runCatching { JSONObject(t) }.getOrNull()
                val hasList = j?.optJSONObject("data")?.optJSONArray("video_list")?.length() ?: -1
                Log.i(TAG, "TRV $label http=$c code=${j?.optInt("code", -999)} " +
                    "msg=${(j?.optString("message", "") ?: "").take(40)} vlist=$hasList")
            } catch (e: Throwable) {
                Log.i(TAG, "TRV $label err ${e.javaClass.simpleName}")
            }
        }
        val getCases = listOf(
            "G GET file/play" to "https://drive-pc.quark.cn/1/clouddrive/file/play?pr=ucpro&fr=pc&fid=$fid",
            "H GET play/project" to "https://drive-pc.quark.cn/1/clouddrive/file/v2/play/project?pr=ucpro&fr=pc&fid=$fid",
            "I GET video/preview" to "https://drive-pc.quark.cn/1/clouddrive/file/video/preview?pr=ucpro&fr=pc&fid=$fid",
            "J GET file/m3u8" to "https://drive-pc.quark.cn/1/clouddrive/file/m3u8?pr=ucpro&fr=pc&fid=$fid",
        )
        for ((label, url) in getCases) {
            try {
                val (c, t) = httpCall("GET", url, base, null)
                val j = runCatching { JSONObject(t) }.getOrNull()
                val hasList = j?.optJSONObject("data")?.optJSONArray("video_list")?.length() ?: -1
                Log.i(TAG, "TRV $label http=$c code=${j?.optInt("code", -999)} " +
                    "msg=${(j?.optString("message", "") ?: "").take(40)} vlist=$hasList len=${t.length}")
            } catch (e: Throwable) {
                Log.i(TAG, "TRV $label err ${e.javaClass.simpleName}")
            }
        }
        // `/file/play` 是真端点，只是必须带 resolution；逐个画质试，拿到 URL 立刻测速。
        for (res in listOf("4k", "2k", "super", "high", "normal", "low")) {
            try {
                val u = "https://drive-pc.quark.cn/1/clouddrive/file/play" +
                    "?pr=ucpro&fr=pc&fid=$fid&resolution=$res"
                val (c, t) = httpCall("GET", u, base, null)
                val j = runCatching { JSONObject(t) }.getOrNull()
                val d = j?.optJSONObject("data")
                val url = d?.optString("url", "")
                    ?: d?.optJSONObject("video_info")?.optString("url", "") ?: ""
                Log.i(TAG, "TRV play $res http=$c code=${j?.optInt("code", -999)} " +
                    "msg=${(j?.optString("message", "") ?: "").take(30)} url.len=${url.length} " +
                    "keys=${d?.keys()?.asSequence()?.take(6)?.joinToString(",") ?: "-"}")
                if (url.isNotEmpty()) {
                    measure("play-$res", url, PC_UA)
                    break
                }
            } catch (e: Throwable) {
                Log.i(TAG, "TRV play $res err ${e.javaClass.simpleName}")
            }
        }
    }

    /**
     * PC 会话（`__puus`）拿同一个 fid 的下载直链。
     * 与 TV 开放接口是两个通道，实测吞吐完全不同，播放优先用这个。
     */
    fun pcDownloadUrl(fid: String): String {
        val cookie = webCookie()
        if (!cookie.contains("__puus")) return ""
        val h = mapOf(
            "Cookie" to cookie,
            "Content-Type" to "application/json",
            "x-requested-with" to "XMLHttpRequest",
            "Origin" to "https://pan.quark.cn",
            "Referer" to "https://pan.quark.cn/list",
        )
        val (code, text) = httpCall(
            "POST", "$PC/file/download?pr=ucpro&fr=pc", h, """{"fids":["$fid"]}"""
        )
        Log.i(TAG, "PCDL http=$code ${briefJson(text)}")
        return runCatching {
            val root = JSONObject(text)
            val data = root.optJSONObject("data")
            val arr = data?.optJSONArray("list")
            when {
                arr != null && arr.length() > 0 -> arr.optJSONObject(0)?.optString("download_url", "") ?: ""
                data != null && data.has("download_url") -> data.optString("download_url", "")
                else -> ""
            }
        }.getOrDefault("")
    }

    /**
     * 诊断用：拿直链做一次 Range 限长测速，只打日志（不打印 URL 本身）。
     * 用来区分「CDN 给得慢」和「播放器缓冲/解码慢」。
     */
    private fun probeSpeedAsync(link: String, fid: String = "") {
        Thread {
            measure("tv", link, UA)
            // 同一根直链换 UA / 带 cookie 再测：验证 CDN 是否按客户端标识限速。
            val ck = webCookie()
            measure("tv-browserUA", link, PC_UA)
            if (ck.contains("__puus")) measure("tv-browserUA-cookie", link, PC_UA, ck)
            if (fid.isNotEmpty()) {
                val pc = pcDownloadUrl(fid)
                if (pc.isNotEmpty()) measure("pc", pc, PC_UA)
            }
        }.start()
    }

    private fun measure(tag: String, link: String, ua: String, cookie: String? = null) {
        val host = runCatching { java.net.URL(link).host }.getOrDefault("?")
        for (round in 1..2) {
            try {
                val conn = java.net.URL(link).openConnection() as java.net.HttpURLConnection
                conn.connectTimeout = 8000
                conn.readTimeout = 20000
                conn.setRequestProperty("Range", "bytes=0-8388607")
                conn.setRequestProperty("User-Agent", ua)
                conn.setRequestProperty("Referer", "https://pan.quark.cn/")
                if (!cookie.isNullOrEmpty()) conn.setRequestProperty("Cookie", cookie)
                val t0 = System.currentTimeMillis()
                val code = conn.responseCode
                val firstByteAt = System.currentTimeMillis() - t0
                var total = 0L
                conn.inputStream.use { ins ->
                    val buf = ByteArray(64 * 1024)
                    while (total < 8L * 1024 * 1024) {
                        val n = ins.read(buf)
                        if (n <= 0) break
                        total += n
                    }
                }
                conn.disconnect()
                val ms = (System.currentTimeMillis() - t0).coerceAtLeast(1)
                val mbps = total.toDouble() / 1024.0 / 1024.0 / (ms / 1000.0)
                Log.i(TAG, "SPEED $tag#$round host=$host code=$code bytes=$total ms=$ms " +
                    "firstByteMs=$firstByteAt mbps=" + "%.2f".format(mbps))
            } catch (t: Throwable) {
                Log.i(TAG, "SPEED $tag#$round host=$host failed: ${t.javaClass.simpleName}: ${t.message}")
                break
            }
        }
    }
    private fun webCookie(): String = try {
        android.webkit.CookieManager.getInstance().getCookie("https://pan.quark.cn/") ?: ""
    } catch (t: Throwable) {
        ""
    }

    private var lastBody: String = ""

    /** 只取 status/code/message 三个字段，别把整包（可能含用户信息）打出来。 */
    private fun briefJson(text: String): String {
        if (text.isEmpty()) return "empty"
        return try {
            val j = JSONObject(text)
            val msg = j.optString("message", j.optString("error_info", ""))
            "status=${j.optInt("status", -999)} code=${j.optInt("code", -999)} " +
                "errno=${j.optInt("errno", -999)} msg=${msg.take(60)}"
        } catch (t: Throwable) {
            "non-json len=${text.length}"
        }
    }

    private fun httpCall(
        method: String,
        url: String,
        headers: Map<String, String>,
        jsonBody: String?,
    ): Pair<Int, String> {
        val b = Request.Builder().url(url).header("User-Agent", PC_UA)
            .header("Accept", "application/json, text/plain, */*")
            .header("Referer", "https://pan.quark.cn/")
            .header("Origin", "https://pan.quark.cn")
        headers.forEach { (k, v) -> b.header(k, v) }
        if (method == "POST") {
            b.post((jsonBody ?: "{}").toRequestBody(jsonType))
        } else {
            b.get()
        }
        http.newCall(b.build()).execute().use { r ->
            val text = r.body?.string().orEmpty()
            return Pair(r.code, text)
        }
    }

    private fun requireAccess(): String {
        val at = load(K_AT)
        if (at.isNotEmpty()) return at
        throw IllegalStateException("not logged in")
    }

    // ---------------- HTTP + 签名 ----------------

    private fun deviceId(): String {
        val p = prefs()
        val saved = p?.getString(K_DEV, "")
        if (!saved.isNullOrEmpty()) return saved
        val id = md5(System.currentTimeMillis().toString() + SecureRandom().nextInt())
        p?.edit()?.putString(K_DEV, id)?.apply()
        return id
    }

    private fun sign(method: String, path: String): Triple<String, String, String> {
        val tm = System.currentTimeMillis().toString()
        val reqId = md5(deviceId() + tm)
        val sign = sha256("$method&$path&$tm&$SIGN_KEY")
        return Triple(tm, reqId, sign)
    }

    private fun baseQuery(reqId: String, access: String): String = buildString {
        append("req_id=").append(reqId)
        append("&access_token=").append(url(access))
        append("&app_ver=").append(APP_VER)
        append("&device_id=").append(deviceId())
        append("&device_brand=Xiaomi&platform=tv&device_name=M2004J7AC")
        append("&device_model=M2004J7AC&build_device=M2004J7AC&build_product=M2004J7AC")
        append("&device_gpu=").append(url("Adreno (TM) 550"))
        append("&activity_rect=%7B%7D&channel=").append(CHANNEL_CODE)
    }

    private fun url(s: String): String = java.net.URLEncoder.encode(s, "UTF-8")

    private fun get(url: String, tm: String, sign: String, path: String): String {
        val res = getRaw(url, tm, sign, path)
        if (res.second.isEmpty()) throw IllegalStateException("$path empty body http=${res.first}")
        return res.second
    }

    private fun getRaw(url: String, tm: String, sign: String, path: String): Pair<Int, String> {
        val req = Request.Builder()
            .url(url)
            .header("User-Agent", UA)
            .header("Accept", "application/json")
            .header("x-pan-tm", tm)
            .header("x-pan-token", sign)
            .header("x-pan-client-id", CLIENT_ID)
            .get()
            .build()
        http.newCall(req).execute().use { r ->
            val body = r.body?.string().orEmpty()
            if (r.code >= 400) {
                Log.i(TAG, "GET $path http=${r.code} body.len=${body.length} body=${body.take(240)}")
            } else {
                Log.i(TAG, "GET $path http=${r.code} body.len=${body.length}")
            }
            return Pair(r.code, body)
        }
    }

    private fun postJson(url: String, body: String): String {
        val req = Request.Builder()
            .url(url)
            .header("User-Agent", UA)
            .header("Accept", "application/json")
            .post(body.toRequestBody(jsonType))
            .build()
        http.newCall(req).execute().use { r ->
            val text = r.body?.string().orEmpty()
            Log.i(TAG, "POST token https=http=${r.code} body.len=${text.length}")
            return text.ifEmpty { "{}" }
        }
    }

    // ---------------- 加密持久化 ----------------

    private fun prefs(): SharedPreferences? = appContext?.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun key(): SecretKey {
        val ks = java.security.KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getEntry("quark_tv_key", null) as? java.security.KeyStore.SecretKeyEntry)?.let { return it.secretKey }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        gen.init(
            KeyGenParameterSpec.Builder(
                "quark_tv_key",
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            ).setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .build(),
        )
        return gen.generateKey()
    }

    private fun save(name: String, value: String) {
        val p = prefs() ?: return
        if (value.isEmpty()) { p.edit().remove(name).apply(); return }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val enc = cipher.doFinal(value.toByteArray(Charsets.UTF_8))
        val blob = Base64.encodeToString(cipher.iv, Base64.NO_WRAP) + ":" +
            Base64.encodeToString(enc, Base64.NO_WRAP)
        p.edit().putString(name, blob).apply()
    }

    private fun load(name: String): String {
        val p = prefs() ?: return ""
        val blob = p.getString(name, "").orEmpty()
        if (blob.isEmpty() || !blob.contains(":")) return ""
        return try {
            val (ivB64, dataB64) = blob.split(":", limit = 2)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(
                Cipher.DECRYPT_MODE,
                key(),
                GCMParameterSpec(128, Base64.decode(ivB64, Base64.NO_WRAP)),
            )
            String(cipher.doFinal(Base64.decode(dataB64, Base64.NO_WRAP)), Charsets.UTF_8)
        } catch (t: Throwable) {
            Log.w(TAG, "load $name failed: $t")
            ""
        }
    }

    private fun md5(s: String): String = MessageDigest.getInstance("MD5")
        .digest(s.toByteArray()).joinToString("") { "%02x".format(it) }

    private fun sha256(s: String): String = MessageDigest.getInstance("SHA-256")
        .digest(s.toByteArray()).joinToString("") { "%02x".format(it) }

    private fun str(call: MethodCall, key: String): String = call.argument<String>(key) ?: ""

    /** 官方默认公共参数：缺 __t/__dt 时分享域同样会拒签。 */
    private fun commonQ(): String =
        "pr=ucpro&fr=pc&uc_param_str=&__t=${System.currentTimeMillis()}&__dt=1000"
}