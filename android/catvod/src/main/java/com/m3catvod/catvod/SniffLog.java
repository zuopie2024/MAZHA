package com.m3catvod.catvod;

import java.util.Locale;

/**
 * P2-08A2：Sniffer 日志白名单化。
 *
 * <p>嗅探链路会拿到两类 URL：解析型线路的播放页地址（查询串里可能塞着上百位十六进制载荷），
 * 以及 WebView 命中的媒体直链（带 {@code dis_k}/{@code dis_t} 这类临时签名）。两者都不允许
 * 进日志原文，只保留可安全推理的结构：scheme、host、端口、末段扩展名、长度。
 *
 * <p>刻意不输出：path、查询串（含键名）、fragment、Cookie/Authorization、页面内容。
 * scheme + host + ext + len 无法拼回原始 URL。
 *
 * <p>纯 JDK 实现，无 android / gson 依赖，可在 JVM 直接跑测试。
 */
public final class SniffLog {

    /** host 超过该长度视为异常输入，只输出 host=long，避免把载荷塞进 host 段。 */
    private static final int HOST_MAX = 80;

    private SniffLog() {
    }

    /** 嗅探开始：只描述播放页地址的结构。 */
    public static String start(String pageUrl) {
        return "sniff start: " + describe(pageUrl);
    }

    /** 嗅探命中：只描述媒体地址的结构。 */
    public static String hit(String mediaUrl) {
        return "sniff hit: " + describe(mediaUrl);
    }

    /** P2-08A3：嗅探超时/失败：只描述播放页地址的结构，不再输出整条 pageUrl。 */
    public static String miss(String pageUrl) {
        return "sniff miss: " + describe(pageUrl);
    }

    /**
     * 结构描述：{@code url(scheme=https,host=example.com[,port=8443],ext=mp4,len=127)}。
     * 无法安全解析时输出 {@code url(bad,len=N)}。
     */
    public static String describe(String url) {
        if (url == null) {
            return "url(bad,len=0)";
        }
        String s = url.trim();
        int n = s.length();
        if (n == 0) {
            return "url(bad,len=0)";
        }
        int sep = s.indexOf("://");
        if (sep <= 0) {
            return "url(bad,len=" + n + ")";
        }
        String scheme = s.substring(0, sep).toLowerCase(Locale.ROOT);
        if (!scheme.equals("http") && !scheme.equals("https")) {
            return "url(bad,len=" + n + ")";
        }
        int authStart = sep + 3;
        int authEnd = authStart;
        while (authEnd < n) {
            char c = s.charAt(authEnd);
            if (c == '/' || c == '?' || c == '#') {
                break;
            }
            authEnd++;
        }
        String authority = s.substring(authStart, authEnd);
        if (authority.isEmpty()) {
            return "url(bad,len=" + n + ")";
        }
        int at = authority.lastIndexOf('@');
        if (at >= 0) {
            authority = authority.substring(at + 1);
        }
        String host;
        int port = -1;
        if (authority.startsWith("[")) {
            int close = authority.indexOf(']');
            if (close < 0) {
                return "url(bad,len=" + n + ")";
            }
            host = authority.substring(0, close + 1);
            String rest = authority.substring(close + 1);
            if (rest.startsWith(":")) {
                port = parseInt(rest.substring(1));
            }
        } else {
            int colon = authority.lastIndexOf(':');
            if (colon > 0) {
                host = authority.substring(0, colon);
                port = parseInt(authority.substring(colon + 1));
            } else {
                host = authority;
            }
        }
        host = host.toLowerCase(Locale.ROOT);
        if (host.isEmpty()) {
            return "url(bad,len=" + n + ")";
        }
        boolean longHost = host.length() > HOST_MAX;
        if (longHost) {
            host = "long";
        }

        String ext = "-";
        int pathEnd = authEnd;
        while (pathEnd < n) {
            char c = s.charAt(pathEnd);
            if (c == '?' || c == '#') {
                break;
            }
            pathEnd++;
        }
        String path = s.substring(authEnd, pathEnd);
        int slash = path.lastIndexOf('/');
        String segment = slash >= 0 ? path.substring(slash + 1) : path;
        int dot = segment.lastIndexOf('.');
        if (dot >= 0 && dot < segment.length() - 1) {
            String candidate = segment.substring(dot + 1);
            if (isSafeToken(candidate)) {
                ext = candidate.toLowerCase(Locale.ROOT);
            }
        }

        StringBuilder out = new StringBuilder(64);
        out.append("url(scheme=").append(scheme).append(",host=").append(host);
        if (!longHost && port > 0) {
            out.append(",port=").append(port);
        }
        out.append(",ext=").append(ext).append(",len=").append(n).append(')');
        return out.toString();
    }

    private static int parseInt(String s) {
        if (s == null || s.isEmpty() || s.length() > 5) {
            return -1;
        }
        int v = 0;
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (c < '0' || c > '9') {
                return -1;
            }
            v = v * 10 + (c - '0');
        }
        return v > 0 && v <= 65535 ? v : -1;
    }

    /** 扩展名白名单：1–6 位字母数字，避免把路径里的随机串当扩展名输出。 */
    private static boolean isSafeToken(String s) {
        if (s.isEmpty() || s.length() > 6) {
            return false;
        }
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            boolean ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9');
            if (!ok) {
                return false;
            }
        }
        return true;
    }
}
