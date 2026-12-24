package com.m3catvod

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import com.m3catvod.catvod.spiderhost.SpiderHostException
import com.m3catvod.catvod.spiderhost.SpiderWebOptions
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Minimal internal browser for FongMi `Host.openWeb(options)`.
 *
 * Mirrors upstream WebActivity semantics: validate options; snapshot CookieManager per cookie
 * group; poll once per second; finish when a same-origin group has every configured key present
 * and at least one changed. No cookie group means the page stays open until the user closes it
 * (back / Close), which is an explicit CANCELLED result instead of pretending login succeeded.
 */
class SpiderWebActivity : Activity() {
    private var webView: WebView? = null
    private var options: SpiderWebOptions? = null
    private val main = Handler(Looper.getMainLooper())
    private val finishedOnce = AtomicBoolean(false)
    @Volatile private var resumed = false
    private val checkLogin = object : Runnable {
        override fun run() {
            val view = webView ?: return
            val current = options ?: return
            if (!resumed || isFinishing || isDestroyed) return
            if (!current.hasCookies()) return
            try {
                val cookies = CookieManager.getInstance()
                val reader = java.util.function.Function<String, String> { url ->
                    cookies.getCookie(url) ?: ""
                }
                if (current.isComplete(view.url, reader)) {
                    try { cookies.flush() } catch (_: Throwable) {}
                    finishWith(RESULT_OK_STRING, null)
                    return
                }
            } catch (_: Throwable) {
                // treat as not complete and poll again
            }
            main.postDelayed(this, POLL_MS)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        AppWindowGuard.enterOwnedWindow()
        val raw = intent?.getStringExtra(EXTRA_WEB)
        val parsed = SpiderWebOptions.parse(raw)
        if (parsed == null) {
            finishWith(INVALID_OPTIONS, "openWeb options are invalid")
            return
        }
        options = parsed
        val cookies = CookieManager.getInstance()
        try {
            cookies.setAcceptCookie(true)
        } catch (_: Throwable) {}
        parsed.snapshot(java.util.function.Function<String, String> { url ->
            cookies.getCookie(url) ?: ""
        })
        try { setContentView(buildContent(parsed)) } catch (error: Throwable) {
            finishWith(START_FAILED, "WebView creation failed: $error")
            return
        }
        val view = webView
        if (view == null) {
            finishWith(START_FAILED, "WebView creation failed")
            return
        }
        view.loadUrl(parsed.url)
        // Upstream starts the login poll in onResume (not onCreate); see onResume below.
    }

    override fun onResume() {
        super.onResume()
        resumed = true
        if (options?.hasCookies() == true) {
            main.removeCallbacks(checkLogin)
            main.postDelayed(checkLogin, POLL_MS)
        }
    }

    override fun onPause() {
        resumed = false
        main.removeCallbacks(checkLogin)
        super.onPause()
    }

    private fun buildContent(parsed: SpiderWebOptions): View {
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.WHITE)
        }
        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(Color.rgb(245, 245, 245))
            setPadding(dp(12), dp(4), dp(4), dp(4))
        }
        bar.addView(TextView(this).apply {
            text = if (parsed.isView) "Web view" else "Web"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
            setTextColor(Color.rgb(33, 33, 33))
        }, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        bar.addView(Button(this).apply {
            text = "Close"
            setOnClickListener { finishWith(CANCELLED, "closed by user") }
        })
        root.addView(bar, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))

        val view = WebView(this)
        webView = view
        try {
            CookieManager.getInstance().setAcceptThirdPartyCookies(view, true)
        } catch (_: Throwable) {}
        view.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            databaseEnabled = true
            useWideViewPort = true
            loadWithOverviewMode = true
        }
        view.webChromeClient = WebChromeClient()
        view.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean {
                val uri = request?.url ?: return false
                return handleUri(uri)
            }

            override fun onReceivedError(
                view: WebView?, request: WebResourceRequest?, error: WebResourceError?
            ) {
                if (request?.isForMainFrame == true) {
                    finishWith(LOAD_FAILED, "load failed: ${error?.description ?: "unknown"}")
                }
            }

            override fun onPageFinished(view: WebView?, url: String?) {
                super.onPageFinished(view, url)
                // The upstream login poll runs on a fixed 1 s cadence; trigger one early check too
                // (only while resumed, so a paused WebView never finishes the Activity in background).
                if (resumed && options?.hasCookies() == true) {
                    main.removeCallbacks(checkLogin)
                    main.post(checkLogin)
                }
            }
        }
        root.addView(view, LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
        return root
    }

    private fun handleUri(uri: Uri): Boolean {
        val scheme = uri.scheme?.lowercase()
        if (scheme == "http" || scheme == "https") return false
        if (uri.toString() == "tv-spider://close") {
            finishWith(CANCELLED, "page requested close")
            return true
        }
        if (options?.isView == true) return true
        return try {
            val intent = externalIntent(uri)
            if (intent != null) startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            true
        } catch (_: Throwable) {
            true
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        // Upstream: non-spider pages navigate WebView history before closing.
        val view = webView
        if (view != null && view.canGoBack()) {
            view.goBack()
        } else {
            finishWith(CANCELLED, "closed by user")
        }
    }

    private fun finishWith(code: String, message: String?) {
        if (!finishedOnce.compareAndSet(false, true)) return
        val data = Intent().putExtra(EXTRA_RESULT_CODE, code)
        if (message != null) data.putExtra(EXTRA_RESULT_MESSAGE, message)
        setResult(if (code == RESULT_OK_STRING) RESULT_OK else RESULT_CANCELED, data)
        if (!isFinishing) finish()
    }

    override fun onDestroy() {
        main.removeCallbacks(checkLogin)
        try {
            webView?.stopLoading()
            webView?.destroy()
        } catch (_: Throwable) {}
        webView = null
        AppWindowGuard.exitOwnedWindow()
        super.onDestroy()
    }

    companion object {
        const val EXTRA_WEB = "spider_host_web"
        const val EXTRA_RESULT_CODE = "spider_host_web_code"
        const val EXTRA_RESULT_MESSAGE = "spider_host_web_message"
        const val RESULT_OK_STRING = "OK"
        const val CANCELLED = "SPIDER_HOST_OPENWEB_CANCELLED"
        const val INVALID_OPTIONS = SpiderHostException.OPENWEB_INVALID
        const val START_FAILED = SpiderHostException.OPENWEB_START_FAILED
        const val LOAD_FAILED = "SPIDER_HOST_OPENWEB_LOAD_FAILED"
        private const val POLL_MS = 1000L

        fun intent(context: Context, optionsJson: String): Intent =
            Intent(context, SpiderWebActivity::class.java).putExtra(EXTRA_WEB, optionsJson)

        private val BLOCKED_SCHEMES = setOf("file", "content", "javascript", "data", "about", "intent")

        /**
         * Mirrors upstream WebActivity.externalIntent: an `intent:` URI is parsed with its
         * package, then only non-file/content/javascript/data/about/intent targets are launched.
         */
        private fun externalIntent(uri: Uri): Intent? {
            val parsed = if ("intent".equals(uri.scheme, ignoreCase = true)) {
                Intent.parseUri(uri.toString(), Intent.URI_INTENT_SCHEME)
            } else {
                Intent(Intent.ACTION_VIEW, uri)
            }
            val data = parsed.data ?: return null
            val scheme = data.scheme?.lowercase() ?: return null
            if (scheme in BLOCKED_SCHEMES) return null
            return Intent(Intent.ACTION_VIEW, data)
                .addCategory(Intent.CATEGORY_BROWSABLE)
                .setPackage(parsed.`package`)
        }
    }

    private fun dp(value: Int): Int =
        (value * resources.displayMetrics.density).toInt()
}
