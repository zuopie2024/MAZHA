package com.m3catvod.proxy;

import java.net.InetAddress;
import java.net.URI;
import java.util.Collections;
import java.util.LinkedHashSet;
import java.util.Locale;
import java.util.Map;
import java.util.Set;

/**
 * 代理层统一安全校验入口（Batch A 只"预留并生效"，不做上游转发）。
 *
 * <p>规则先落地、后续 Batch B/C 复用同一入口，避免以后出现"又一个不受约束的 URL 代理"：
 * <ul>
 *   <li>scheme 只允许 http/https；</li>
 *   <li>拒绝回环、私网、链路本地、云元数据地址（含 IPv6 形式）；</li>
 *   <li>请求头白名单 + 字节上限；</li>
 *   <li>日志只允许出现 do 与长度，不允许出现完整 query / Cookie。</li>
 * </ul>
 */
public final class ProxySecurity {

    /** 允许透传的上游请求头（小写）。 */
    private static final Set<String> ALLOWED_HEADERS;

    static {
        Set<String> set = new LinkedHashSet<>();
        Collections.addAll(set,
                "user-agent", "referer", "origin", "accept", "accept-language",
                "accept-encoding", "cookie", "authorization", "range", "if-range",
                "x-requested-with");
        ALLOWED_HEADERS = Collections.unmodifiableSet(set);
    }

    /** 头部总字节上限：超过直接 431，避免慢速大包头打满内存。 */
    public static final int MAX_HEADER_BYTES = 4096;

    private ProxySecurity() {
    }

    /** 请求头是否允许透传（大小写不敏感）。 */
    public static boolean headerAllowed(String name) {
        return name != null && ALLOWED_HEADERS.contains(name.trim().toLowerCase(Locale.ROOT));
    }

    /**
     * 校验上游 URL 是否可访问。
     *
     * @return {@code null} 表示通过；否则返回不可用的原因（可直接回给客户端）。
     */
    public static String validateUpstream(String rawUrl) {
        if (rawUrl == null || rawUrl.trim().isEmpty()) return "empty url";
        URI uri;
        try {
            uri = new URI(rawUrl.trim());
        } catch (Exception e) {
            return "invalid url";
        }
        String scheme = uri.getScheme() == null ? "" : uri.getScheme().toLowerCase(Locale.ROOT);
        if (!"http".equals(scheme) && !"https".equals(scheme)) return "unsupported scheme";
        String host = uri.getHost();
        if (host == null || host.isEmpty()) return "missing host";
        if (isBlockedHost(host)) return "blocked host";
        return null;
    }

    /** 字面量地址判定（不做 DNS 解析；需要解析时调用 {@link #validateResolved(String)}）。 */
    public static boolean isBlockedHost(String host) {
        String h = host.trim().toLowerCase(Locale.ROOT);
        if (h.startsWith("[") && h.endsWith("]")) h = h.substring(1, h.length() - 1);
        if ("localhost".equals(h) || "0.0.0.0".equals(h) || "::".equals(h) || "::1".equals(h)) return true;
        if (h.startsWith("127.") || h.startsWith("10.") || h.startsWith("192.168.")) return true;
        if (h.startsWith("169.254.")) return true;              // 含 169.254.169.254 云元数据
        if (h.startsWith("fc") || h.startsWith("fd") || h.startsWith("fe80")) {
            // fc00::/7（唯一本地）与 fe80::/10（链路本地）
            if (h.contains(":")) return true;
        }
        if (isPrivate172(h)) return true;
        return false;
    }

    private static boolean isPrivate172(String h) {
        if (!h.startsWith("172.")) return false;
        int firstDot = h.indexOf('.');
        int secondDot = h.indexOf('.', firstDot + 1);
        if (secondDot < 0) return false;
        try {
            int second = Integer.parseInt(h.substring(firstDot + 1, secondDot));
            return second >= 16 && second <= 31;
        } catch (NumberFormatException e) {
            return false;
        }
    }

    /**
     * 解析后的二次校验：字面量没拦住、但解析到内网/回环的域名必须拒绝。
     * Batch A 不发起上游请求，因此只在测试与后续 Batch 调用。
     */
    public static String validateResolved(String rawUrl) {
        String basic = validateUpstream(rawUrl);
        if (basic != null) return basic;
        try {
            URI uri = new URI(rawUrl.trim());
            InetAddress[] addresses = InetAddress.getAllByName(uri.getHost());
            for (InetAddress address : addresses) {
                if (address.isLoopbackAddress() || address.isAnyLocalAddress()
                        || address.isLinkLocalAddress() || address.isSiteLocalAddress()) {
                    return "blocked resolved address";
                }
            }
        } catch (Exception e) {
            return "unresolvable host";
        }
        return null;
    }

    /** 日志脱敏：只输出 do 与 url 长度，绝不输出完整 query / Cookie / Token。 */
    public static String describeForLog(Map<String, String> params) {
        if (params == null) return "do=- url_len=0";
        String doValue = params.get("do");
        String url = params.get("url");
        int len = url == null ? 0 : url.length();
        return "do=" + (doValue == null || doValue.isEmpty() ? "-" : doValue) + " url_len=" + len;
    }
}
