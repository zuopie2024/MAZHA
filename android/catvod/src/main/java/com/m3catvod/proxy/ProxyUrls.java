package com.m3catvod.proxy;

import java.io.ByteArrayOutputStream;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import java.util.Locale;
import java.util.Map;

/**
 * 代理 URL 的编码/解码契约（可逆、只解一次）。
 *
 * <p>为什么不用 {@code URLEncoder}：它把空格编成 {@code +}，解码时又把 {@code +} 解成空格，
 * 于是上游 URL 里本来合法的 {@code +}（时间戳、签名）会被改写。这里用 RFC 3986 的
 * 无保留字符集，其余字节一律 {@code %XX}，且解码<b>只做一次百分号解码</b>，
 * 不把 {@code +} 当空格。
 *
 * <p>参数约定：
 * <ul>
 *   <li>{@code do=m3u8|segment}：能力</li>
 *   <li>{@code url=<percent-encoded 原始上游 URL>}：只解一次即可还原</li>
 *   <li>{@code h=<percent-encoded "K: V\nK2: V2">}：可选的上游请求头上下文</li>
 * </ul>
 */
public final class ProxyUrls {

    private static final char[] HEX = "0123456789ABCDEF".toCharArray();

    private ProxyUrls() {
    }

    public static String encode(String raw) {
        if (raw == null) return "";
        byte[] bytes = raw.getBytes(StandardCharsets.UTF_8);
        StringBuilder sb = new StringBuilder(bytes.length + 16);
        for (byte b : bytes) {
            int c = b & 0xFF;
            if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')
                    || c == '-' || c == '.' || c == '_' || c == '~') {
                sb.append((char) c);
            } else {
                sb.append('%').append(HEX[c >> 4]).append(HEX[c & 0x0F]);
            }
        }
        return sb.toString();
    }

    /**
     * 百分号解码，只解一次；{@code +} 原样保留（不当空格）。
     *
     * <p>遇到非法 {@code %} 序列时按字面量保留，不抛异常——宁可保留原始文本，
     * 也不能把上游 URL 解释成另一个地址。
     */
    public static String decodeOnce(String raw) {
        if (raw == null || raw.isEmpty()) return "";
        ByteArrayOutputStream out = new ByteArrayOutputStream(raw.length());
        int i = 0;
        while (i < raw.length()) {
            char c = raw.charAt(i);
            if (c == '%' && i + 2 < raw.length()) {
                int hi = hexValue(raw.charAt(i + 1));
                int lo = hexValue(raw.charAt(i + 2));
                if (hi >= 0 && lo >= 0) {
                    out.write((hi << 4) | lo);
                    i += 3;
                    continue;
                }
            }
            byte[] bytes = String.valueOf(c).getBytes(StandardCharsets.UTF_8);
            out.write(bytes, 0, bytes.length);
            i++;
        }
        return new String(out.toByteArray(), StandardCharsets.UTF_8);
    }

    private static int hexValue(char c) {
        if (c >= '0' && c <= '9') return c - '0';
        if (c >= 'a' && c <= 'f') return c - 'a' + 10;
        if (c >= 'A' && c <= 'F') return c - 'A' + 10;
        return -1;
    }

    /** 是否是本机代理地址（用于防递归包装）。 */
    public static boolean isLocalProxy(String url) {
        URI uri = safeParse(url);
        if (uri == null || uri.getHost() == null) return false;
        String host = uri.getHost().toLowerCase(Locale.ROOT);
        boolean loopback = "127.0.0.1".equals(host) || "localhost".equals(host) || "::1".equals(host)
                || "[::1]".equals(host);
        if (!loopback) return false;
        String path = uri.getPath();
        return path != null && path.startsWith("/proxy");
    }

    /** 是否是 http/https 绝对地址（相对地址交给 base 解析后判断）。 */
    public static boolean isHttpUri(URI uri) {
        if (uri == null || uri.getScheme() == null) return false;
        String scheme = uri.getScheme().toLowerCase(Locale.ROOT);
        return "http".equals(scheme) || "https".equals(scheme);
    }

    public static URI safeParse(String url) {
        if (url == null) return null;
        try {
            return new URI(url.trim());
        } catch (Exception e) {
            return null;
        }
    }

    /** 生成清单代理地址：{@code /proxy?do=m3u8&url=…&h=…}。 */
    public static String manifestUrl(ProxyRuntime runtime, String target, Map<String, String> headers) {
        return build(runtime, "m3u8", target, headers);
    }

    /** 生成分片代理地址（B1 只生成，不实现内容代理；请求仍回 501）。 */
    public static String segmentUrl(ProxyRuntime runtime, String target, Map<String, String> headers) {
        return build(runtime, "segment", target, headers);
    }

    /**
     * 生成普通媒体流代理地址：{@code /proxy?do=segment&url=…&h=…}。
     *
     * <p>与 {@link #segmentUrl} 走同一条 {@code MediaStreamProxy} 通道（Range/206/
     * Content-Range 都在那里校验），区别只在调用方语义：这里是「一个完整媒体文件
     * 需要带请求头播放」，不是 HLS 分片。播放器只看 {@code 127.0.0.1}，请求头由
     * 代理注入，避免把防盗链头部塞进 Media3 的数据源。
     */
    public static String mediaUrl(ProxyRuntime runtime, String target, Map<String, String> headers) {
        return build(runtime, "segment", target, headers);
    }

    private static String build(ProxyRuntime runtime, String doValue, String target,
                               Map<String, String> headers) {
        if (runtime == null || !runtime.isReady()) {
            throw new ProxyUnavailableException("proxy not ready");
        }
        StringBuilder sb = new StringBuilder(128);
        sb.append("http://").append(runtime.bindAddress()).append(':').append(runtime.port())
                .append("/proxy?do=").append(doValue)
                .append("&url=").append(encode(target));
        String headerParam = encodeHeaders(headers);
        if (!headerParam.isEmpty()) sb.append("&h=").append(encode(headerParam));
        return sb.toString();
    }

    /** 头上下文序列化：每行 {@code Key: Value}，用 {@code \n} 分隔；只保留安全键名。 */
    public static String encodeHeaders(Map<String, String> headers) {
        if (headers == null || headers.isEmpty()) return "";
        StringBuilder sb = new StringBuilder();
        for (Map.Entry<String, String> e : headers.entrySet()) {
            String name = e.getKey() == null ? "" : e.getKey().trim();
            String value = e.getValue() == null ? "" : e.getValue().trim();
            if (name.isEmpty() || value.isEmpty()) continue;
            if (!ProxySecurity.headerAllowed(name)) continue;
            if (name.indexOf(':') >= 0 || name.indexOf('\n') >= 0 || name.indexOf('\r') >= 0) continue;
            if (value.indexOf('\n') >= 0 || value.indexOf('\r') >= 0) continue;
            if (sb.length() > 0) sb.append('\n');
            sb.append(name).append(": ").append(value);
        }
        return sb.toString();
    }

    /** 反序列化头上下文；非法行直接丢弃（不猜测）。 */
    public static Map<String, String> decodeHeaders(String encoded) {
        Map<String, String> out = new LinkedHashMap<>();
        if (encoded == null || encoded.trim().isEmpty()) return out;
        for (String line : encoded.split("\n")) {
            int colon = line.indexOf(':');
            if (colon <= 0) continue;
            String name = line.substring(0, colon).trim();
            String value = line.substring(colon + 1).trim();
            if (name.isEmpty() || value.isEmpty()) continue;
            if (!ProxySecurity.headerAllowed(name)) continue;
            out.put(name, value);
        }
        return out;
    }
}
