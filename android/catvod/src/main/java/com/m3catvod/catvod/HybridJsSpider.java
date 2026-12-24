package com.m3catvod.catvod;

import android.content.Context;
import android.util.Log;

import com.github.catvod.crawler.Spider;
import com.github.catvod.net.Net;
import com.fongmi.quickjs.crawler.Loader;
import com.fongmi.quickjs.host.Host;
import com.m3catvod.catvod.spiderhost.OpenWebResult;
import com.m3catvod.catvod.spiderhost.SpiderHostException;
import com.m3catvod.catvod.spiderhost.SpiderHostService;

import org.json.JSONObject;

import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ConcurrentHashMap;
import java.util.function.Consumer;
import java.util.function.Function;

/**
 * P10-E JS compatibility wrapper.
 *
 * <p>TVBox/FongMi style JS spiders are ES modules whose default export extends
 * the runtime Spider class and whose methods return Promises.  The original
 * {@link JsSpider} uses the older taoweiji QuickJS API and cannot execute that
 * contract correctly, so we first try the bundled FongMi QuickJS runtime.  If
 * the native wrapper is unavailable (or the module cannot be loaded), the old
 * runtime remains available as a compatibility fallback instead of leaving the
 * site completely unusable.
 */
final class HybridJsSpider extends Spider {
    private static final String TAG = "M3CatVod";

    /** A per-instance cookie jar keeps one site's JS cookies out of every other site. */
    private static final class SiteHost implements Host {
        private final Map<String, String> cookies = new ConcurrentHashMap<>();
        private final Set<CompletableFuture<String>> dialogs = ConcurrentHashMap.newKeySet();
        private final long callTimeout;
        private final String userAgent;
        private volatile boolean closed;

        SiteHost(long callTimeout, String userAgent) {
            this.callTimeout = callTimeout;
            this.userAgent = userAgent == null ? "" : userAgent;
        }

        @Override
        public long getCallTimeout() {
            return callTimeout;
        }

        @Override
        public String getCookie(String url) {
            return url == null ? "" : cookies.getOrDefault(url, "");
        }

        @Override
        public boolean setCookie(String url, String cookie) {
            if (url == null || url.isEmpty() || cookie == null || cookie.isEmpty()) return false;
            if (cookie.indexOf('\r') >= 0 || cookie.indexOf('\n') >= 0) return false;
            cookies.put(url, cookie);
            return true;
        }

        @Override
        public String getUserAgent() {
            return userAgent;
        }

        @Override
        public boolean openWeb(String options) {
            if (closed) return false;
            OpenWebResult result = SpiderHostService.get().openWeb(options);
            if (!result.isOk()) {
                Log.w(TAG, "openWeb rejected code=" + result.getCode() + " message=" + result.getMessage());
            }
            return result.isOk();
        }

        @Override
        public CompletableFuture<String> dialog(String options) {
            return dialog(options, null);
        }

        @Override
        public CompletableFuture<String> dialog(
                String options, Function<String, CompletableFuture<String>> callback) {
            if (closed) {
                return CompletableFuture.failedFuture(new SpiderHostException(
                        SpiderHostException.LIFECYCLE_CANCELLED, "Spider host is destroyed"));
            }
            CompletableFuture<String> future = SpiderHostService.get().dialog(options, callback);
            dialogs.add(future);
            future.whenComplete((value, error) -> dialogs.remove(future));
            if (closed) future.cancel(true);
            return future;
        }

        /** Destroy hook: cancel pending dialogs so their windows close and JS callers see the error. */
        void close() {
            closed = true;
            for (CompletableFuture<String> future : dialogs) future.cancel(true);
            dialogs.clear();
        }
    }

    private final String api;
    private final String ext;
    private Spider primary;
    private JsSpider fallback;
    private SiteHost host;

    HybridJsSpider(String api, String ext) {
        this.api = api == null ? "" : api.trim();
        this.ext = ext == null ? "" : ext;
    }

    private static String fongmiUrl(String api) {
        String text = api == null ? "" : api.trim();
        if (text.startsWith("js:")) text = text.substring(3).trim();
        if (text.startsWith("http://") || text.startsWith("https://")
                || text.startsWith("assets://")) {
            return text;
        }
        return null;
    }

    @Override
    public void init(Context context, String extend) throws Exception {
        String url = fongmiUrl(api);
        if (url != null) {
            try {
                host = new SiteHost(20000L, "okhttp/3.15");
                primary = new Loader().spider(url, null, host);
                primary.siteKey = siteKey;
                primary.net = net;
                primary.init(context, extend);
                Log.i(TAG, "js runtime=fongmi api=" + url);
                return;
            } catch (Throwable error) {
                Log.w(TAG, "fongmi js init failed, fallback to legacy: " + error);
                if (primary != null) {
                    try {
                        primary.destroy();
                    } catch (Throwable ignored) {
                    }
                }
                primary = null;
            }
        }
        fallback = new JsSpider(api, ext);
        fallback.siteKey = siteKey;
        fallback.net = net;
        fallback.init(context, extend);
        Log.i(TAG, "js runtime=legacy api=" + api);
    }

    private Spider active() {
        return primary != null ? primary : fallback;
    }

    @Override
    public String homeContent(boolean filter) throws Exception {
        return active().homeContent(filter);
    }

    @Override
    public String homeVideoContent() throws Exception {
        return active().homeVideoContent();
    }

    @Override
    public String categoryContent(String tid, String pg, boolean filter,
                                  HashMap<String, String> extend) throws Exception {
        return active().categoryContent(tid, pg, filter, extend);
    }

    @Override
    public String detailContent(List<String> ids) throws Exception {
        return active().detailContent(ids);
    }

    @Override
    public String searchContent(String key, boolean quick) throws Exception {
        return active().searchContent(key, quick);
    }

    @Override
    public String searchContent(String key, boolean quick, String pg) throws Exception {
        return active().searchContent(key, quick, pg);
    }

    @Override
    public String playerContent(String flag, String id, List<String> vipFlags) throws Exception {
        return active().playerContent(flag, id, vipFlags);
    }

    @Override
    public String liveContent(String url) throws Exception {
        return active().liveContent(url);
    }

    @Override
    public boolean manualVideoCheck() throws Exception {
        return active().manualVideoCheck();
    }

    @Override
    public boolean isVideoFormat(String url) throws Exception {
        return active().isVideoFormat(url);
    }

    @Override
    public Object[] proxy(Map<String, String> params) throws Exception {
        return active().proxy(params);
    }

    @Override
    public String action(String action) throws Exception {
        return active().action(action);
    }

    @Override
    public AutoCloseable danmaku(String id, Consumer<JSONObject> emit) throws Exception {
        return active().danmaku(id, emit);
    }

    @Override
    public void destroy() {
        if (host != null) {
            try {
                host.close();
            } catch (Throwable error) {
                Log.w(TAG, "js host close failed: " + error);
            }
        }
        if (primary != null) {
            try {
                primary.destroy();
            } catch (Throwable error) {
                Log.w(TAG, "fongmi js destroy failed: " + error);
            }
            primary = null;
        }
        if (fallback != null) {
            try {
                fallback.destroy();
            } catch (Throwable error) {
                Log.w(TAG, "legacy js destroy failed: " + error);
            }
            fallback = null;
        }
        try {
            super.close();
        } catch (Throwable error) {
            Log.w(TAG, "js close failed: " + error);
        }
    }
}
