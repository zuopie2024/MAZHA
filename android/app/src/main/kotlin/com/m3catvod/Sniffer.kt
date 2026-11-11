package com.m3catvod

import android.annotation.SuppressLint
import android.app.Activity
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.webkit.JavascriptInterface
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import com.m3catvod.catvod.SniffLog
import java.util.concurrent.atomic.AtomicBoolean

/**
 * 解析型线路（TVBox 里 `parse=1`）的嗅探器。
 *
 * 这类源的 `playerContent` 返回的不是媒体地址，而是一个播放页
 * （例：`https://hhjx.hhplayer.com/?url=<加密串>`），真正的 m3u8 要靠页面里的
 * HLS.js 发出来。这里用不可见的 WebView 跑那个页面，同时：
 *
 *  1. `shouldInterceptRequest` 拦下带 `.m3u8/.mp4/.flv/.ts` 的请求；
 *  2. 注入脚本 Hook `fetch` / `XMLHttpRequest` / `HTMLMediaElement.src`，
 *     把 `blob:` 之外的媒体地址回传给原生（HLS.js 走的是 XHR）。
 *
 * 命中第一条媒体地址就回调并结束，超时/失败回调 null。
 */
object Sniffer {
    private const val TAG = "M3CatVod/Sniff"

    private const val HOOK_JS = """
        (function () {
          if (window.__m3sniff) { return; }
          window.__m3sniff = true;
          function report(u) {
            try { if (u && String(u).length > 0) { M3Sniff.report(String(u)); } } catch (e) {}
          }
          var open = XMLHttpRequest.prototype.open;
          XMLHttpRequest.prototype.open = function (m, u) {
            report(u);
            return open.apply(this, arguments);
          };
          if (window.fetch) {
            var f = window.fetch;
            window.fetch = function (input) {
              try { report(typeof input === 'string' ? input : (input && input.url)); } catch (e) {}
              return f.apply(this, arguments);
            };
          }
          try {
            var d = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'src');
            if (d && d.set) {
              Object.defineProperty(HTMLMediaElement.prototype, 'src', {
                set: function (v) { report(v); return d.set.call(this, v); },
                get: d.get
              });
            }
          } catch (e) {}
          document.addEventListener('play', function (e) {
            try { report(e.target && e.target.currentSrc); } catch (err) {}
          }, true);
        })();
    """

    @SuppressLint("SetJavaScriptEnabled", "AddJavascriptInterface")
    fun sniff(
        activity: Activity,
        pageUrl: String,
        timeoutMs: Long,
        onResult: (String?) -> Unit,
    ) {
        val main = Handler(Looper.getMainLooper())
        val done = AtomicBoolean(false)
        var webView: WebView? = null

        fun finish(url: String?) {
            if (!done.compareAndSet(false, true)) {
                return
            }
            if (url.isNullOrEmpty()) {
                // P2-08A3：miss 与 start 用同一个 pageUrl，查询串里可能是加密载荷。
                Log.w(TAG, SniffLog.miss(pageUrl))
            } else {
                // P2-08A2：媒体直链带 dis_k/dis_t 等临时签名，只输出结构描述。
                Log.i(TAG, SniffLog.hit(url))
            }
            main.post {
                try {
                    webView?.stopLoading()
                    webView?.destroy()
                } catch (_: Throwable) {
                }
                webView = null
            }
            onResult(url)
        }

        main.post {
            try {
                val view = WebView(activity)
                webView = view
                val settings = view.settings
                settings.javaScriptEnabled = true
                settings.domStorageEnabled = true
                settings.mediaPlaybackRequiresUserGesture = false
                settings.cacheMode = WebSettings.LOAD_DEFAULT
                settings.userAgentString =
                    "Mozilla/5.0 (Linux; Android 13; M3CatVod) AppleWebKit/537.36 " +
                    "(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36"
                view.addJavascriptInterface(
                    object {
                        @JavascriptInterface
                        fun report(url: String) {
                            if (isMedia(url)) {
                                finish(url)
                            }
                        }
                    },
                    "M3Sniff",
                )
                view.webViewClient = object : WebViewClient() {
                    override fun shouldInterceptRequest(
                        view: WebView,
                        request: WebResourceRequest,
                    ): WebResourceResponse? {
                        val url = request.url?.toString().orEmpty()
                        if (isMedia(url)) {
                            finish(url)
                        }
                        return null
                    }

                    override fun onPageStarted(
                        view: WebView,
                        url: String?,
                        favicon: android.graphics.Bitmap?,
                    ) {
                        view.evaluateJavascript(HOOK_JS, null)
                    }

                    override fun onPageFinished(view: WebView, url: String?) {
                        view.evaluateJavascript(HOOK_JS, null)
                    }
                }
                view.loadUrl(pageUrl)
                // P2-08A2：播放页 URL 的查询串里可能是加密载荷，只输出结构描述。
                Log.i(TAG, SniffLog.start(pageUrl))
            } catch (error: Throwable) {
                Log.w(TAG, "sniff failed to start", error)
                finish(null)
            }
        }

        main.postDelayed({ finish(null) }, timeoutMs)
    }

    private fun isMedia(url: String): Boolean {
        val lower = url.lowercase()
        if (lower.startsWith("data:")) {
            return false
        }
        return lower.contains(".m3u8") ||
            lower.contains(".mp4") ||
            lower.contains(".flv") ||
            lower.contains(".m4s") ||
            lower.contains("mime=video") ||
            lower.contains("/hls/")
    }
}
