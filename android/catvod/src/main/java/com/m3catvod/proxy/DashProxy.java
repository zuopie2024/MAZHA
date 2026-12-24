package com.m3catvod.proxy;

import java.io.IOException;
import java.net.URI;
import java.util.Locale;
import java.util.Map;

/** P10-D DASH MPD 代理：取上游 MPD → 安全校验 → 改写为本地代理 URL。 */
public final class DashProxy {

    private static final int CONNECT_TIMEOUT_MS = 8000;
    private static final int HEADER_TIMEOUT_MS = 10000;
    private static final int READ_IDLE_TIMEOUT_MS = 15000;
    private static final int TOTAL_BUDGET_MS = 15000;

    private DashProxy() {
    }

    /** 仅供 JVM 自检；生产路径恒为 false。 */
    static void setAllowLoopbackForTest(boolean allow) {
        allowLoopbackForTest = allow;
    }

    private static volatile boolean allowLoopbackForTest = false;

    public static ProxyDispatch.Result handle(Map<String, String> params,
                                               ProxyDispatch.CancelToken token,
                                               ProxyRuntime runtime) {
        String rawUrl = params.get("url");
        if (rawUrl == null || rawUrl.isEmpty()) return ProxyDispatch.text(400, "missing url");
        String target = ProxyUrls.decodeOnce(rawUrl).trim();
        if (target.isEmpty()) return ProxyDispatch.text(400, "empty url");
        if (ProxyUrls.isLocalProxy(target)) return ProxyDispatch.text(400, "recursive proxy url");

        ProxyRuntime readyRuntime = runtime != null ? runtime : ProxyRuntime.get();
        if (readyRuntime == null || !readyRuntime.isReady()) {
            return ProxyDispatch.text(503, "proxy not ready");
        }

        Map<String, String> headers;
        try {
            headers = ProxyUrls.headersFor(params, readyRuntime, target);
        } catch (ProxyUrls.InvalidTicketException e) {
            return ProxyDispatch.text(403, "invalid or expired proxy ticket");
        }
        headers = HlsProxy.manifestHeaders(headers);

        UpstreamTransport.Options options = new UpstreamTransport.Options();
        options.connectTimeoutMs = CONNECT_TIMEOUT_MS;
        options.headerTimeoutMs = HEADER_TIMEOUT_MS;
        options.readIdleTimeoutMs = READ_IDLE_TIMEOUT_MS;
        options.totalBudgetMs = TOTAL_BUDGET_MS;
        options.maxRedirects = 5;
        options.allowLoopbackForTest = allowLoopbackForTest;
        if (token != null) options.cancelled = token.flag;

        long started = System.currentTimeMillis();
        Map<String, String> mreq = ProxyDiag.fields();
        mreq.put("host_domain", ProxyDiag.hostOf(target));
        mreq.put("media_type", "dash");
        mreq.put("proxy_mode", "proxy");
        mreq.put("outcome", "unobserved");
        ProxyDiag.trace("manifest_request", mreq);
        UpstreamTransport.Response response = null;
        try {
            final String initialHost = hostOf(target);
            final String credentialScopeHost = ProxySecurity.credentialScopeHost(initialHost, headers);
            UpstreamTransport.HeaderPolicy policy = (hop, in) -> {
                Map<String, String> out = new java.util.LinkedHashMap<>(in);
                String hopHost = hop == null || hop.getHost() == null ? "" : hop.getHost().toLowerCase(Locale.ROOT);
                boolean hasCredential = in.keySet().stream().anyMatch(k -> k != null
                        && ("cookie".equalsIgnoreCase(k) || "authorization".equalsIgnoreCase(k)));
                if (hasCredential) {
                    Map<String, String> cs = ProxyDiag.fields();
                    cs.put("host_domain", hopHost.isEmpty() ? "-" : hopHost);
                    boolean sameHost = hopHost.equals(credentialScopeHost);
                    cs.put("blocked", sameHost ? "false" : "true");
                    cs.put("reason", sameHost
                            ? "same_host_credentials_allowed" : "cross_host_credentials_stripped");
                    cs.put("decision_reason", "credential_scope");
                    if (!sameHost) cs.put("error_category", "security");
                    cs.put("outcome", "success");
                    ProxyDiag.trace("cookie_scope_check", cs);
                }
                if (!hopHost.equals(credentialScopeHost)) {
                    out.keySet().removeIf(k -> k != null
                            && ("cookie".equalsIgnoreCase(k) || "authorization".equalsIgnoreCase(k)));
                }
                return out;
            };
            response = UpstreamTransport.open(target, headers, options, policy);
            int status = response.status;
            if (status < 200 || status >= 300) {
                ProxyDiag.trace("manifest_response", traceFields(target, status, 0,
                        System.currentTimeMillis() - started, "dash",
                        "error_category=upstream_http"));
                return ProxyDispatch.text(status, "upstream returned " + status);
            }
            String contentType = response.header("content-type");
            if (contentType != null) {
                String ct = contentType.toLowerCase(Locale.ROOT);
                if (ct.contains("text/html") || ct.contains("application/json")) {
                    return ProxyDispatch.text(502, "upstream is not an mpd");
                }
            }
            byte[] body = ProxyBody.readManifest(response, DashManifest.MAX_MPD_BYTES);
            if (body == null) {
                return ProxyDispatch.text(413, "mpd too large (limit " + DashManifest.MAX_MPD_BYTES + " bytes)");
            }
            String text = new String(body, java.nio.charset.StandardCharsets.UTF_8);
            if (text.startsWith("\uFEFF")) text = text.substring(1);
            String trimmed = text.trim();
            boolean looksLikeMpd = trimmed.startsWith("<?xml") || trimmed.startsWith("<MPD")
                    || trimmed.startsWith("<!--");
            if (!looksLikeMpd) {
                return ProxyDispatch.text(502, "not an mpd");
            }
            URI base = ProxyUrls.safeParse(response.finalUrl);
            if (base == null) base = ProxyUrls.safeParse(target);
            DashManifest.Stats stats = new DashManifest.Stats();
            String rewritten = DashManifest.rewrite(text, base, readyRuntime, headers, stats);
            long elapsed = System.currentTimeMillis() - started;
            String diagUrl = response.finalUrl != null ? response.finalUrl : target;
            ProxyDiag.trace("manifest_response", traceFields(diagUrl, 200, body.length, elapsed, "dash"));
            ProxyDiag.trace("manifest_rewrite", traceFields(diagUrl, 200, rewritten.length(), elapsed, "dash",
                    "template=" + stats.templateUrls, "segments=" + stats.segmentUrls,
                    "bases=" + stats.baseUrls, "skipped=" + stats.skipped,
                    "count=" + (stats.manifestUrls + stats.segmentUrls)));
            ProxyDispatch.log("PROXY mpd status=200 in=" + body.length
                    + " out=" + rewritten.length() + " " + stats + " ms=" + elapsed);
            return ProxyDispatch.raw(200, DashManifest.CONTENT_TYPE,
                    rewritten.getBytes(java.nio.charset.StandardCharsets.UTF_8));
        } catch (ProxySecurity.UpstreamBlockedException e) {
            ProxyDispatch.log("PROXY mpd blocked url_len=" + target.length() + " reason=" + e.getMessage());
            ProxyDiag.trace("proxy_security_check", traceFields(target, 403, 0,
                    System.currentTimeMillis() - started, "dash",
                    "blocked=true", "reason=security", "error_category=security",
                    "decision_reason=security"));
            return ProxyDispatch.text(403, "blocked upstream: " + e.getMessage());
        } catch (IOException e) {
            ProxyDispatch.log("PROXY mpd failed url_len=" + target.length()
                    + " err=" + e.getClass().getSimpleName()
                    + " ms=" + (System.currentTimeMillis() - started));
            ProxyDiag.trace("media_pipeline_error", traceFields(target, 502, 0,
                    System.currentTimeMillis() - started, "dash",
                    "error_category=transport", "reason=" + e.getClass().getSimpleName(),
                    "stage_name=manifest_request"));
            return ProxyDispatch.text(502, "upstream error: " + e.getClass().getSimpleName());
        } catch (Exception e) {
            ProxyDispatch.log("PROXY mpd rewrite failed err=" + e.getClass().getSimpleName());
            ProxyDiag.trace("media_pipeline_error", traceFields(target, 502, 0,
                    System.currentTimeMillis() - started, "dash",
                    "error_category=manifest_rewrite", "reason=" + e.getClass().getSimpleName(),
                    "stage_name=manifest_rewrite"));
            return ProxyDispatch.text(502, "mpd rewrite failed: " + e.getClass().getSimpleName());
        } finally {
            if (response != null) response.close();
        }
    }

    private static Map<String, String> traceFields(String url, int status, long bytes, long ms,
                                                     String mediaType, String... extra) {
        Map<String, String> f = ProxyDiag.fields();
        f.put("host_domain", ProxyDiag.hostOf(url));
        f.put("status", String.valueOf(status));
        f.put("bytes", String.valueOf(bytes));
        f.put("ms", String.valueOf(ms));
        f.put("media_type", mediaType);
        f.put("proxy_mode", "proxy");
        f.put("outcome", status >= 200 && status < 300 ? "success" : "failed");
        if (extra != null) {
            for (String item : extra) {
                if (item == null) continue;
                int eq = item.indexOf('=');
                if (eq <= 0) continue;
                f.put(item.substring(0, eq), item.substring(eq + 1));
            }
        }
        return f;
    }

    private static String hostOf(String url) {
        URI uri = ProxyUrls.safeParse(url);
        return uri == null || uri.getHost() == null ? "" : uri.getHost().toLowerCase(Locale.ROOT);
    }
}
