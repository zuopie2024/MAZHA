package com.m3catvod.proxy;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.URI;
import java.util.LinkedHashMap;
import java.util.Locale;
import java.util.Map;

/**
 * HLS 清单代理（Batch B1）：取上游清单 → 校验 → 重写 URI → 返回本地清单。
 *
 * <p>只处理清单文本；分片、密钥、初始化段的<b>内容</b>都不在本阶段读取或缓存
 * （重写出来的 {@code do=segment} 请求仍由 {@link ProxyDispatch} 回 501）。
 */
public final class HlsProxy {

    /** 清单请求的上游超时：清单属于短请求，可以给总预算；媒体流不给。 */
    private static final int CONNECT_TIMEOUT_MS = 8000;
    private static final int HEADER_TIMEOUT_MS = 10000;
    private static final int READ_IDLE_TIMEOUT_MS = 15000;
    private static final int TOTAL_BUDGET_MS = 15000;

    private HlsProxy() {
    }

    /**
     * 仅供 JVM 自检：允许上游解析到回环地址（生产路径恒为 false）。
     *
     * <p>生产环境里 {@code ProxySecurity} 一定会拒绝回环上游，这里只是给测试一个本地
     * HTTP 服务当"上游"，不改变任何线上行为。
     */
    static void setAllowLoopbackForTest(boolean allow) {
        allowLoopbackForTest = allow;
    }

    private static volatile boolean allowLoopbackForTest = false;

    public static ProxyDispatch.Result handle(Map<String, String> params, ProxyDispatch.CancelToken token, ProxyRuntime runtime) {
        String rawUrl = params.get("url");
        if (rawUrl == null || rawUrl.isEmpty()) {
            return ProxyDispatch.text(400, "missing url");
        }
        // 只解一次：'%2F' 保持编码语义，不会被二次解码
        String target = ProxyUrls.decodeOnce(rawUrl).trim();
        if (target.isEmpty()) return ProxyDispatch.text(400, "empty url");
        if (ProxyUrls.isLocalProxy(target)) {
            // 已在本地代理里再套一层：直接拒绝，避免自指递归
            return ProxyDispatch.text(400, "recursive proxy url");
        }
        // 代理没就绪就不要发上游请求：既省一次外网往返，也避免返回伪造的本地 URL
        ProxyRuntime readyRuntime = runtime != null ? runtime : ProxyRuntime.get();
        if (readyRuntime == null || !readyRuntime.isReady()) {
            return ProxyDispatch.text(503, "proxy not ready");
        }

        // 新版 `hc` 是绑定主机的运行期票据；旧版 `h` / `headers` 仅作兼容读取
        Map<String, String> headers;
        try {
            headers = ProxyUrls.headersFor(params, readyRuntime, target);
        } catch (ProxyUrls.InvalidTicketException e) {
            return ProxyDispatch.text(403, "invalid or expired proxy ticket");
        }
        headers = manifestHeaders(headers);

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
        mreq.put("media_type", "hls");
        mreq.put("proxy_mode", "proxy");
        mreq.put("outcome", "unobserved");
        ProxyDiag.trace("manifest_request", mreq);
        UpstreamTransport.Response response = null;
        try {
            final String initialHost = safeHost(ProxyUrls.safeParse(target)).toLowerCase(Locale.ROOT);
            final String credentialScopeHost = ProxySecurity.credentialScopeHost(initialHost, headers);
            UpstreamTransport.HeaderPolicy policy = (hop, in) -> {
                Map<String, String> out = new LinkedHashMap<>(in);
                String hopHost = hop == null || hop.getHost() == null ? "" : hop.getHost().toLowerCase(Locale.ROOT);
                boolean hasCredential = in.keySet().stream().anyMatch(k -> k != null
                        && ("cookie".equalsIgnoreCase(k) || "authorization".equalsIgnoreCase(k)));
                if (hasCredential) {
                    Map<String, String> cs = ProxyDiag.fields();
                    cs.put("host_domain", hopHost.isEmpty() ? "-" : hopHost);
                    if (!hopHost.equals(credentialScopeHost)) {
                        cs.put("blocked", "true");
                        cs.put("reason", "cross_host_credentials_stripped");
                        cs.put("decision_reason", "credential_scope");
                        cs.put("error_category", "security");
                    } else {
                        cs.put("blocked", "false");
                        cs.put("reason", "same_host_credentials_allowed");
                        cs.put("decision_reason", "credential_scope");
                    }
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
                // 上游失败原样透出状态码，绝不伪装成清单
                Map<String, String> f = ProxyDiag.fields();
                f.put("host_domain", ProxyDiag.hostOf(target));
                f.put("status", String.valueOf(status));
                f.put("media_type", "hls");
                f.put("proxy_mode", "proxy");
                f.put("error_category", "upstream_http");
                f.put("outcome", "failed");
                ProxyDiag.trace("manifest_response", f);
                return ProxyDispatch.text(status, "upstream returned " + status);
            }
            String contentType = response.header("content-type");
            if (contentType != null) {
                String ct = contentType.toLowerCase(Locale.ROOT);
                if (ct.contains("text/html") || ct.contains("application/json")) {
                    return ProxyDispatch.text(502, "upstream is not a playlist");
                }
            }
            byte[] body = ProxyBody.readManifest(response, HlsManifest.MAX_MANIFEST_BYTES);
            if (body == null) {
                return ProxyDispatch.text(413, "manifest too large (limit " + HlsManifest.MAX_MANIFEST_BYTES + " bytes)");
            }
            String text = HlsManifest.stripBom(new String(body, java.nio.charset.StandardCharsets.UTF_8));
            String trimmed = text.trim();
            if (trimmed.isEmpty()) return ProxyDispatch.text(502, "empty manifest");
            if (!trimmed.startsWith("#EXTM3U")) return ProxyDispatch.text(502, "not an m3u8 manifest");
            boolean masterPlaylist = text.contains("#EXT-X-STREAM-INF");

            URI base = ProxyUrls.safeParse(response.finalUrl);
            if (base == null) base = ProxyUrls.safeParse(target);
            HlsManifest.Stats stats = new HlsManifest.Stats();
            String rewritten = HlsManifest.rewrite(text, base, readyRuntime, headers, stats);

            long elapsed = System.currentTimeMillis() - started;
            ProxyDispatch.log("PROXY hls status=200 in=" + body.length
                    + " out=" + rewritten.length()
                    + " base=" + safeHost(base)
                    + " " + stats
                    + " ms=" + elapsed);
            // P2-08B2-1：只上报结构（主机/字节/数量/标签布尔），不上报地址，不改变响应
            String diagUrl = response.finalUrl != null ? response.finalUrl : target;
            if (!masterPlaylist) {
                Map<String, String> vr = ProxyDiag.fields();
                vr.put("host_domain", ProxyDiag.hostOf(diagUrl));
                vr.put("media_type", "hls_variant");
                vr.put("proxy_mode", "proxy");
                vr.put("decision_reason", "variant-playlist");
                vr.put("outcome", "unobserved");
                ProxyDiag.trace("variant_request", vr);
            }
            Map<String, String> rf = ProxyDiag.fields();
            rf.put("host_domain", ProxyDiag.hostOf(diagUrl));
            rf.put("status", "200");
            rf.put("bytes", String.valueOf(body.length));
            rf.put("ms", String.valueOf(elapsed));
            rf.put("media_type", masterPlaylist ? "hls_master" : "hls_variant");
            rf.put("proxy_mode", "proxy");
            rf.put("outcome", "success");
            ProxyDiag.trace("manifest_response", rf);
            Map<String, String> rw = new LinkedHashMap<>(rf);
            rw.put("bytes", String.valueOf(rewritten.length()));
            rw.put("count", String.valueOf(stats.manifestUris + stats.segmentUris));
            rw.put("manifests", String.valueOf(stats.manifestUris));
            rw.put("segments", String.valueOf(stats.segmentUris));
            ProxyDiag.trace("manifest_rewrite", rw);
            if (stats.manifestUris > 0 && stats.segmentUris == 0) {
                ProxyDiag.master(diagUrl, body.length, stats.manifestUris, elapsed);
            } else {
                ProxyDiag.variant(diagUrl, body.length, stats.segmentUris, elapsed,
                        ProxyDiag.containsTag(text, "#EXT-X-MAP"),
                        ProxyDiag.containsTag(text, "#EXT-X-KEY")
                                || ProxyDiag.containsTag(text, "#EXT-X-SESSION-KEY"),
                        ProxyDiag.containsTag(text, "#EXT-X-BYTERANGE"));
            }
            return ProxyDispatch.raw(200, HlsManifest.CONTENT_TYPE, rewritten.getBytes(java.nio.charset.StandardCharsets.UTF_8));
        } catch (ProxySecurity.UpstreamBlockedException e) {
            ProxyDispatch.log("PROXY hls blocked url_len=" + target.length() + " reason=" + e.getMessage());
            Map<String, String> sf = ProxyDiag.fields();
            sf.put("host_domain", ProxyDiag.hostOf(target));
            sf.put("status", "403");
            sf.put("media_type", "hls");
            sf.put("proxy_mode", "proxy");
            sf.put("outcome", "failed");
            sf.put("error_category", "security");
            sf.put("decision_reason", "security");
            ProxyDiag.trace("proxy_security_check", sf);
            return ProxyDispatch.text(403, "blocked upstream: " + e.getMessage());
        } catch (IOException e) {
            ProxyDispatch.log("PROXY hls failed url_len=" + target.length()
                    + " err=" + e.getClass().getSimpleName()
                    + " ms=" + (System.currentTimeMillis() - started));
            Map<String, String> ef = ProxyDiag.fields();
            ef.put("host_domain", ProxyDiag.hostOf(target));
            ef.put("media_type", "hls");
            ef.put("proxy_mode", "proxy");
            ef.put("error_category", "transport");
            ef.put("reason", e.getClass().getSimpleName());
            ef.put("stage_name", "manifest_request");
            ef.put("outcome", "failed");
            ProxyDiag.trace("media_pipeline_error", ef);
            return ProxyDispatch.text(502, "upstream error: " + e.getClass().getSimpleName());
        } finally {
            if (response != null) response.close();
        }
    }

    /**
     * 清单请求头：去掉会改变响应字节语义的 Range / 压缩协商头，统一要求 identity。
     * 上游若仍返回 gzip，{@link ProxyBody} 会按响应头解压；br 不再透传协商。
     */
    static Map<String, String> manifestHeaders(Map<String, String> headers) {
        Map<String, String> out = new LinkedHashMap<>();
        if (headers != null) {
            for (Map.Entry<String, String> e : headers.entrySet()) {
                String name = e.getKey();
                if (name == null) continue;
                String lower = name.toLowerCase(Locale.ROOT);
                if (lower.equals("accept-encoding") || lower.equals("range") || lower.equals("if-range")) {
                    continue;
                }
                out.put(name, e.getValue());
            }
        }
        out.put("Accept-Encoding", "identity");
        return out;
    }

    /**
     * 解析请求头参数：站源传的是 base64(`User-Agent: …\nReferer: …`)，我们自己生成的
     * {@code h} 是同一份文本的明文（外层再做一次 URL 编码）。
     *
     * <p>两步都做也安全：明文里没有合法 base64 字符集时不尝试解码。
     */
    static Map<String, String> parseHeaders(String raw) {
        return ProxyUrls.parseHeaderParam(raw);
    }

    /** 读满上限就失败（返回 null），绝不把超大响应堆进内存。 */    private static byte[] readCapped(InputStream in, int cap) throws IOException {
        if (in == null) return new byte[0];
        ByteArrayOutputStream out = new ByteArrayOutputStream(16 * 1024);
        byte[] buf = new byte[8192];
        int n;
        while ((n = in.read(buf)) > 0) {
            if (out.size() + n > cap) return null;
            out.write(buf, 0, n);
        }
        return out.toByteArray();
    }

    private static String safeHost(URI uri) {
        return uri == null || uri.getHost() == null ? "-" : uri.getHost();
    }

    /** 供 ProxyDispatch 复用的空头表（避免 null 判断散落各处）。 */
    static Map<String, String> emptyHeaders() {
        return new LinkedHashMap<>();
    }
}
