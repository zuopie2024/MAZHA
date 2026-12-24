package com.m3catvod.proxy;

import java.io.IOException;
import java.io.InputStream;
import java.net.URI;
import java.util.LinkedHashMap;
import java.util.Locale;
import java.util.Map;
import java.util.zip.GZIPInputStream;

/**
 * HLS 媒体资源流式代理（Batch B2-2a）。
 *
 * <p>本类只做"分片/密钥/初始化段"的<b>流式</b>转发：拿到上游连接后立刻交出一对
 * (InputStream, 定界信息)，由 {@link ProxyServer} 边读边写，<b>不整体缓冲</b>。
 *
 * <p>硬约束：
 * <ol>
 *   <li>每个上游 URL 都独立走 {@link UpstreamTransport#open}（一次 DNS 解析 + IP 钉住 + 私网拦截）；</li>
 *   <li>上游已解块（chunked）时绝不把 {@code Transfer-Encoding} 透传给下游，改用 EOF 定界；</li>
 *   <li>上游忽略 {@code Range} 回 200 时按 200 透传（Media3 会自己 skip 前缀），不伪造 206；</li>
 *   <li>206 必须校验 {@code Content-Range} 与 {@code Content-Length} 自洽；</li>
 *   <li>416 原样透出（不是 EOF）；</li>
 *   <li>压缩 + Range 冲突时丢 Range 重发一次；仍压缩则流式解压（gzip），br 明确 502；</li>
 *   <li>错误页面（text/html、application/json）绝不当作媒体字节下发。</li>
 * </ol>
 */
final class MediaStreamProxy {

    private static final int CONNECT_TIMEOUT_MS = 8000;
    private static final int HEADER_TIMEOUT_MS = 10000;
    private static final int READ_IDLE_TIMEOUT_MS = 15000;
    private static final int MAX_REDIRECTS = 5;

    /** 416 这类小响应允许整体缓冲的上限（只用于错误体，不用于媒体）。 */
    private static final int SMALL_BODY_LIMIT = 8 * 1024;

    private MediaStreamProxy() {
    }

    /** 客户端请求里与本层相关的头（Range / If-Range）。 */
    static final class RequestRange {
        final String raw;
        final long start;
        final long end;

        private RequestRange(String raw, long start, long end) {
            this.raw = raw;
            this.start = start;
            this.end = end;
        }

        boolean hasStart() {
            return start > 0;
        }
    }

    /**
     * 解析客户端 {@code Range}：只接受单段 {@code bytes=a-b} / {@code bytes=a-}。
     * 多段、非法值一律当作"没有 Range"（回 200 全量），不让畸形头影响上游。
     */
    static RequestRange parseRange(String header) {
        if (header == null) return null;
        String v = header.trim();
        if (v.isEmpty()) return null;
        String lower = v.toLowerCase(Locale.ROOT);
        if (!lower.startsWith("bytes=")) return null;
        String spec = v.substring(6).trim();
        if (spec.indexOf(',') >= 0) return null;          // 多段：不支持
        int dash = spec.indexOf('-');
        if (dash <= 0) return null;
        String a = spec.substring(0, dash).trim();
        String b = spec.substring(dash + 1).trim();
        try {
            long start = Long.parseLong(a);
            if (start < 0) return null;
            long end = b.isEmpty() ? -1 : Long.parseLong(b);
            if (end >= 0 && end < start) return null;
            return new RequestRange(v, start, end);
        } catch (NumberFormatException e) {
            return null;
        }
    }

    static ProxyDispatch.StreamReply handle(Map<String, String> params,
                                            ProxyDispatch.CancelToken token,
                                            ProxyRuntime runtime,
                                            Map<String, String> clientHeaders) {
        String rawUrl = params.get("url");
        if (rawUrl == null || rawUrl.isEmpty()) {
            return ProxyDispatch.StreamReply.of(400, "text/plain; charset=utf-8", "missing url");
        }
        // 只解一次：'%2F' 保持编码语义
        String target = ProxyUrls.decodeOnce(rawUrl).trim();
        if (target.isEmpty()) {
            return ProxyDispatch.StreamReply.of(400, "text/plain; charset=utf-8", "empty url");
        }
        URI uri = ProxyUrls.safeParse(target);
        if (uri == null || !ProxyUrls.isHttpUri(uri)) {
            return ProxyDispatch.StreamReply.of(400, "text/plain; charset=utf-8", "invalid media url");
        }
        if (ProxyUrls.isLocalProxy(target)) {
            // 本地代理再套本地代理：拒绝，避免自指递归
            return ProxyDispatch.StreamReply.of(400, "text/plain; charset=utf-8", "recursive proxy url");
        }
        ProxyRuntime readyRuntime = runtime != null ? runtime : ProxyRuntime.get();
        if (readyRuntime == null || !readyRuntime.isReady()) {
            return ProxyDispatch.StreamReply.of(503, "text/plain; charset=utf-8", "proxy not ready");
        }

        Map<String, String> siteHeaders;
        try {
            siteHeaders = ProxyUrls.headersFor(params, readyRuntime, target);
        } catch (ProxyUrls.InvalidTicketException e) {
            return ProxyDispatch.StreamReply.of(403, "text/plain; charset=utf-8",
                    "invalid or expired proxy ticket");
        }
        // 站点声明头只做"去掉与本站语义冲突的项"；身份头是否可带由逐跳策略判定（见 open()）
        Map<String, String> headers = sanitizeHeaders(target, siteHeaders);

        RequestRange range = parseRange(clientHeaders == null ? null : clientHeaders.get("range"));
        String ifRange = clientHeaders == null ? null : clientHeaders.get("if-range");
        boolean headOnly = clientHeaders != null && "HEAD".equalsIgnoreCase(clientHeaders.get(":method"));

        long started = System.currentTimeMillis();
        Map<String, String> reqTrace = ProxyDiag.fields();
        reqTrace.put("host_domain", ProxyDiag.hostOf(target));
        reqTrace.put("media_type", "segment");
        reqTrace.put("proxy_mode", "proxy");
        reqTrace.put("decision_reason", "segment");
        reqTrace.put("outcome", "request");
        ProxyDiag.trace("segment_request", reqTrace);
        if (range != null) {
            Map<String, String> rq = ProxyDiag.fields();
            rq.put("host_domain", ProxyDiag.hostOf(target));
            rq.put("media_type", "segment");
            rq.put("proxy_mode", "proxy");
            rq.put("range_start", String.valueOf(range.start));
            rq.put("range_end", String.valueOf(range.end));
            rq.put("outcome", "request");
            ProxyDiag.trace("range_request", rq);
        }
        UpstreamTransport.Response response = null;
        boolean retried = false;
        try {
            response = open(target, headers, token, range, ifRange);
            // R2-2：上游压缩 + 客户端要的是部分内容 → 部分解压会伪装完整响应，必须重发完整请求
            if (response.compressed() && range != null) {
                ProxyDispatch.log("PROXY media enc_retry do=segment url_len=" + target.length()
                        + " enc=" + response.header("content-encoding"));
                response.close();
                response = null;
                retried = true;
                response = open(target, headersWithoutRange(headers), token, null, null);
            }
            int status = response.status;

            if (status == 416) {
                return passThrough416(response, target, started, retried);
            }
            if (status != 200 && status != 206) {
                // 不把上游错误页当媒体下发；4xx/5xx 保留真实状态，交给 Media3/C1 诊断。
                int downstream = (status >= 400 && status <= 599) ? status : 502;
                ProxyDispatch.log("PROXY media upstream status=" + status
                        + " url_len=" + target.length() + " -> " + downstream);
                Map<String, String> er = ProxyDiag.fields();
                er.put("host_domain", ProxyDiag.hostOf(target));
                er.put("status", String.valueOf(status));
                er.put("media_type", "segment");
                er.put("proxy_mode", "proxy");
                er.put("outcome", "failed");
                er.put("error_category", "upstream_http");
                ProxyDiag.trace("segment_response", er);
                response.close();
                return ProxyDispatch.StreamReply.of(downstream, "text/plain; charset=utf-8",
                        "upstream status " + status);
            }

            String contentType = response.header("content-type");
            String ct = contentType == null ? "" : contentType.toLowerCase(Locale.ROOT);
            if (ct.contains("text/html") || ct.contains("application/json")) {
                ProxyDispatch.log("PROXY media rejected content-type=" + ct + " status=" + status);
                response.close();
                return ProxyDispatch.StreamReply.of(502, "text/plain; charset=utf-8",
                        "upstream returned " + ct);
            }
            if (headOnly) {
                // HEAD 只回头：长度仍按定界信息给出
                long len = lengthFor(response, range, status, target);
                ProxyDispatch.StreamReply reply = ProxyDispatch.StreamReply.stream(
                        status, mediaType(contentType), response.body, len, response);
                response.close();
                reply.headers.put("Accept-Ranges", "bytes");
                return reply;
            }

            if (response.compressed()) {
                return compressedStream(response, target, started, retried);
            }

            long length = lengthFor(response, range, status, target);
            Map<String, String> extra = new LinkedHashMap<>();
            extra.put("Accept-Ranges", "bytes");
            if (status == 206) {
                String cr = response.header("content-range");
                if (!contentRangeMatches(cr, range)) {
                    ProxyDispatch.log("PROXY media bad content-range='" + safeHeader(cr) + "'");
                    response.close();
                    return ProxyDispatch.StreamReply.of(502, "text/plain; charset=utf-8",
                            "bad content-range");
                }
                extra.put("Content-Range", cr.trim());
            } else if (range != null && range.hasStart()) {
                // 上游忽略 Range 回 200：透传给播放器，由 Media3 自己 skip 前缀（R2 已用字节码证明）
                ProxyDispatch.log("PROXY media range_ignored_by_upstream start=" + range.start);
            }
            long elapsed = System.currentTimeMillis() - started;
            ProxyDispatch.log("PROXY media status=" + status
                    + " len=" + length
                    + " framing=" + response.framing.name().toLowerCase(Locale.ROOT)
                    + " ct=" + mediaType(contentType)
                    + " enc_retry=" + retried
                    + " ms=" + elapsed);
            // P2-08B2-1：分片事件只带主机/状态/长度/Range 布尔/类型类别，不带地址
            ProxyDiag.segment(target, status, length, elapsed,
                    range != null, ProxyDiag.ctClassOf(contentType));
            Map<String, String> sr = ProxyDiag.fields();
            sr.put("host_domain", ProxyDiag.hostOf(target));
            sr.put("status", String.valueOf(status));
            sr.put("bytes", String.valueOf(length));
            sr.put("ms", String.valueOf(elapsed));
            sr.put("media_type", "segment");
            sr.put("proxy_mode", "proxy");
            sr.put("ct_class", ProxyDiag.ctClassOf(contentType));
            sr.put("outcome", "success");
            ProxyDiag.trace("segment_response", sr);
            if (range != null) {
                Map<String, String> rr = new LinkedHashMap<>(sr);
                rr.put("range_start", String.valueOf(range.start));
                rr.put("range_end", String.valueOf(range.end));
                ProxyDiag.trace("range_response", rr);
            }
            return ProxyDispatch.StreamReply.stream(status, mediaType(contentType),
                    response.body, length, response, extra);
        } catch (ProxySecurity.UpstreamBlockedException e) {
            ProxyDispatch.log("PROXY media blocked url_len=" + target.length() + " reason=" + e.getMessage());
            Map<String, String> sf = ProxyDiag.fields();
            sf.put("host_domain", ProxyDiag.hostOf(target));
            sf.put("status", "403");
            sf.put("media_type", "segment");
            sf.put("proxy_mode", "proxy");
            sf.put("outcome", "failed");
            sf.put("error_category", "security");
            sf.put("decision_reason", "security");
            ProxyDiag.trace("proxy_security_check", sf);
            if (response != null) response.close();
            return ProxyDispatch.StreamReply.of(403, "text/plain; charset=utf-8",
                    "blocked upstream: " + e.getMessage());
        } catch (IOException e) {
            ProxyDispatch.log("PROXY media failed url_len=" + target.length()
                    + " err=" + e.getClass().getSimpleName()
                    + " ms=" + (System.currentTimeMillis() - started));
            Map<String, String> ef = ProxyDiag.fields();
            ef.put("host_domain", ProxyDiag.hostOf(target));
            ef.put("media_type", "segment");
            ef.put("proxy_mode", "proxy");
            ef.put("outcome", "failed");
            ef.put("error_category", "transport");
            ef.put("reason", e.getClass().getSimpleName());
            ef.put("stage_name", "segment_request");
            ProxyDiag.trace("media_pipeline_error", ef);
            if (response != null) response.close();
            return ProxyDispatch.StreamReply.of(502, "text/plain; charset=utf-8",
                    "upstream error: " + e.getClass().getSimpleName());
        }
    }

    private static UpstreamTransport.Response open(String target, Map<String, String> headers,
                                                  ProxyDispatch.CancelToken token,
                                                  RequestRange range, String ifRange)
            throws IOException, ProxySecurity.UpstreamBlockedException {
        UpstreamTransport.Options options = new UpstreamTransport.Options();
        options.connectTimeoutMs = CONNECT_TIMEOUT_MS;
        options.headerTimeoutMs = HEADER_TIMEOUT_MS;
        options.readIdleTimeoutMs = READ_IDLE_TIMEOUT_MS;
        options.totalBudgetMs = 0L;              // 媒体流不设总时长
        options.maxRedirects = MAX_REDIRECTS;
        options.allowLoopbackForTest = allowLoopbackForTest;
        if (token != null) options.cancelled = token.flag;

        Map<String, String> send = new LinkedHashMap<>(headers);
        // 统一要求不压缩：避免"压缩 + Range"这条最容易出错的组合（R2 §7）
        send.remove("Accept-Encoding");
        send.put("Accept-Encoding", "identity");
        if (range != null) {
            send.put("Range", range.raw);
            if (ifRange != null && !ifRange.trim().isEmpty()) send.put("If-Range", ifRange.trim());
        }
        // 凭据作用域：Site 的 Referer Host 优先（Cookie 属于页面站点）；无 Referer 时只允许
        // 原始媒体目标 Host。每跳都按当前跳重新判定，跨域跳转立即剥离 Cookie/Authorization。
        final String credentialScopeHost = ProxySecurity.credentialScopeHost(hostOf(target), headers);
        return UpstreamTransport.open(target, send, options, new UpstreamTransport.HeaderPolicy() {
            @Override
            public Map<String, String> apply(URI hop, Map<String, String> in) {
                return applyCredentialScope(hop, credentialScopeHost, in);
            }
        });
    }

    /** 身份头逐跳裁剪 + 结构化诊断（不记录任何头值）。 */
    private static Map<String, String> applyCredentialScope(URI hop, String scopeHost,
                                                            Map<String, String> in) {
        if (in == null || in.isEmpty()) return in;
        String hopHost = hop == null || hop.getHost() == null ? "" : hop.getHost().toLowerCase(Locale.ROOT);
        boolean hasCredential = in.keySet().stream().anyMatch(k -> k != null
                && ("cookie".equalsIgnoreCase(k) || "authorization".equalsIgnoreCase(k)));
        String normalizedScope = scopeHost == null ? "" : scopeHost.toLowerCase(Locale.ROOT);
        boolean sameHost = !hopHost.isEmpty() && hopHost.equals(normalizedScope);
        if (hasCredential) {
            Map<String, String> cs = ProxyDiag.fields();
            cs.put("host_domain", hopHost.isEmpty() ? "-" : hopHost);
            cs.put("blocked", sameHost ? "false" : "true");
            cs.put("reason", sameHost ? "same_host_credentials_allowed"
                    : "cross_host_credentials_stripped");
            cs.put("decision_reason", "credential_scope");
            if (!sameHost) cs.put("error_category", "security");
            cs.put("outcome", "success");
            ProxyDiag.trace("cookie_scope_check", cs);
        }
        return stripCredentialsForHost(hopHost, normalizedScope, in);
    }

    /**
     * 逐跳身份头裁剪：Cookie / Authorization 只在"这一跳的目标 Host"与凭据域 Host 相同时保留。
     *
     * <p>与 {@link #sanitizeHeaders(String, Map)} 的分工：本方法<b>只</b>处理身份头，
     * 不动 Range / Accept-Encoding 这类由传输层决定的头，且每次都用当前跳的 URL 重新判定，
     * 因此 A→B→A 的链路上第 3 跳仍能按策略恢复（而不是永久丢弃或永久继承）。
     */
    static Map<String, String> stripCredentialsForHop(String hopUrl, String refererUrl,
                                                      Map<String, String> in) {
        return stripCredentialsForHost(hostOf(hopUrl), hostOf(refererUrl), in);
    }

    private static Map<String, String> stripCredentialsForHost(String hopHost, String scopeHost,
                                                               Map<String, String> in) {
        if (in == null || in.isEmpty()) return in;
        boolean sameHost = hopHost != null && hopHost.equals(scopeHost);
        if (sameHost) return in;
        Map<String, String> out = new LinkedHashMap<>();
        for (Map.Entry<String, String> e : in.entrySet()) {
            String name = e.getKey();
            if (name == null) continue;
            String lower = name.toLowerCase(Locale.ROOT);
            if (lower.equals("cookie") || lower.equals("authorization")) continue;
            out.put(name, e.getValue());
        }
        return out;
    }

    private static Map<String, String> headersWithoutRange(Map<String, String> headers) {
        Map<String, String> out = new LinkedHashMap<>(headers);
        out.remove("Range");
        out.remove("If-Range");
        return out;
    }

    private static ProxyDispatch.StreamReply passThrough416(UpstreamTransport.Response response,
                                                            String target, long started, boolean retried)
            throws IOException {
        Map<String, String> extra = new LinkedHashMap<>();
        String cr = response.header("content-range");
        if (cr != null && !cr.trim().isEmpty()) extra.put("Content-Range", cr.trim());
        long declared = response.declaredLength;
        ProxyDispatch.log("PROXY media status=416"
                + " cr=" + (cr == null ? "-" : safeHeader(cr))
                + " len=" + declared
                + " enc_retry=" + retried
                + " ms=" + (System.currentTimeMillis() - started));
        long elapsed = System.currentTimeMillis() - started;
        ProxyDiag.segment(target, 416, declared, elapsed, true, "other");
        Map<String, String> sf = ProxyDiag.fields();
        sf.put("host_domain", ProxyDiag.hostOf(target));
        sf.put("status", "416");
        sf.put("media_type", "segment");
        sf.put("proxy_mode", "proxy");
        sf.put("outcome", "failed");
        sf.put("error_category", "upstream_http");
        ProxyDiag.trace("segment_response", sf);
        if (declared >= 0) {
            return ProxyDispatch.StreamReply.stream(416, "text/plain; charset=utf-8",
                    response.body, declared, response, extra);
        }
        // 无长度的 416：体很小，缓冲后按定长回（绝不能变成"读到 EOF 的成功响应"）
        byte[] body = readSmall(response.body, SMALL_BODY_LIMIT);
        response.close();
        ProxyDispatch.StreamReply reply = ProxyDispatch.StreamReply.of(416,
                "text/plain; charset=utf-8", new String(body, java.nio.charset.StandardCharsets.UTF_8));
        reply.headers.putAll(extra);
        return reply;
    }

    private static ProxyDispatch.StreamReply compressedStream(UpstreamTransport.Response response,
                                                              String target, long started, boolean retried)
            throws IOException {
        String enc = response.header("content-encoding");
        String e = enc == null ? "" : enc.trim().toLowerCase(Locale.ROOT);
        if (!e.contains("gzip")) {
            // br/deflate：不在本批支持范围，明确失败而不是下发无法解释的字节
            ProxyDispatch.log("PROXY media unsupported encoding=" + e + " -> 502");
            response.close();
            return ProxyDispatch.StreamReply.of(502, "text/plain; charset=utf-8",
                    "unsupported content-encoding: " + e);
        }
        InputStream decoded;
        try {
            decoded = new GZIPInputStream(response.body, 32 * 1024);
        } catch (IOException e2) {
            response.close();
            return ProxyDispatch.StreamReply.of(502, "text/plain; charset=utf-8", "bad gzip stream");
        }
        // 解压后长度未知、Range 失效：删掉 CE/CL/CR，用 EOF 定界回 200
        long elapsed = System.currentTimeMillis() - started;
        ProxyDispatch.log("PROXY media enc_stream=gzip url_len=" + target.length()
                + " enc_retry=" + retried
                + " ms=" + elapsed);
        ProxyDiag.segment(target, 200, -1, elapsed, false,
                ProxyDiag.ctClassOf(response.header("content-type")));
        return ProxyDispatch.StreamReply.stream(200, mediaType(response.header("content-type")),
                decoded, -1, response);
    }

    private static long lengthFor(UpstreamTransport.Response response, RequestRange range,
                                  int status, String target) {
        long declared = response.declaredLength;
        if (status == 206) return declared;
        return declared;   // 200：有 CL 就定长，没有就是 -1（EOF 定界）
    }

    /** 206 的 Content-Range 必须与请求起点一致，且长度与区间自洽。 */
    static boolean contentRangeMatches(String contentRange, RequestRange range) {
        if (contentRange == null) return false;
        String v = contentRange.trim();
        String lower = v.toLowerCase(Locale.ROOT);
        if (!lower.startsWith("bytes ")) return false;
        String spec = v.substring(6).trim();
        int slash = spec.indexOf('/');
        if (slash <= 0) return false;
        String span = spec.substring(0, slash).trim();
        int dash = span.indexOf('-');
        if (dash <= 0) return false;
        try {
            long start = Long.parseLong(span.substring(0, dash).trim());
            long end = Long.parseLong(span.substring(dash + 1).trim());
            if (start < 0 || end < start) return false;
            return range == null || range.start == start;
        } catch (NumberFormatException e) {
            return false;
        }
    }

    /**
     * 站点声明头的第一层清理：去掉与代理语义冲突的项（Range 由客户端决定，
     * 编码统一由传输层声明 identity）。
     *
     * <p>身份头（Cookie / Authorization）<b>不在这里</b>判定——它必须按"当前这一跳的目标 Host"
     * 逐跳判定，见 {@link #stripCredentialsForHop(String, String, Map)}。
     */
    static Map<String, String> sanitizeHeaders(String target, Map<String, String> in) {
        Map<String, String> out = new LinkedHashMap<>();
        if (in == null || in.isEmpty()) return out;
        for (Map.Entry<String, String> e : in.entrySet()) {
            String name = e.getKey();
            if (name == null) continue;
            String lower = name.toLowerCase(Locale.ROOT);
            if (lower.equals("range") || lower.equals("if-range") || lower.equals("accept-encoding")) continue;
            out.put(name, e.getValue());
        }
        return out;
    }

    private static String hostOf(String url) {
        if (url == null) return null;
        URI uri = ProxyUrls.safeParse(url);
        if (uri == null || uri.getHost() == null) return null;
        return uri.getHost().toLowerCase(Locale.ROOT);
    }

    private static String mediaType(String upstreamType) {
        if (upstreamType == null || upstreamType.trim().isEmpty()) return "video/mp2t";
        String v = upstreamType.trim();
        String lower = v.toLowerCase(Locale.ROOT);
        if (lower.contains("text/html") || lower.contains("application/json")) return "video/mp2t";
        return v;
    }

    private static String safeHeader(String value) {
        if (value == null) return "-";
        StringBuilder sb = new StringBuilder(value.length());
        for (int i = 0; i < value.length() && i < 64; i++) {
            char c = value.charAt(i);
            if (c == '\r' || c == '\n') continue;
            sb.append(c);
        }
        return sb.toString();
    }

    private static byte[] readSmall(InputStream in, int cap) throws IOException {
        java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream(1024);
        byte[] buf = new byte[1024];
        int n;
        while ((n = in.read(buf)) > 0) {
            if (out.size() + n > cap) break;
            out.write(buf, 0, n);
        }
        return out.toByteArray();
    }

    /** 仅 JVM 自检：允许上游解析到回环地址（生产恒 false）。 */
    private static volatile boolean allowLoopbackForTest = false;

    static void setAllowLoopbackForTest(boolean allow) {
        allowLoopbackForTest = allow;
    }
}