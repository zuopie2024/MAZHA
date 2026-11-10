package com.m3catvod.proxy;

import java.net.Inet4Address;
import java.net.Inet6Address;
import java.net.InetAddress;
import java.net.URI;
import java.net.UnknownHostException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;

/**
 * 代理层统一安全校验入口（Batch B0：URL / DNS / IP 规范化校验，不做上游转发）。
 *
 * <p>与 Batch A 的差别只有一点：判定不再依赖字符串前缀，而是先把主机名解析成<b>规范化的 16/32 位地址</b>，
 * 再按网段位图分类。这样 {@code 2130706433}、{@code 0177.0.0.1}、{@code 127.1}、{@code ::ffff:127.0.0.1}、
 * {@code 64:ff9b::7f00:1} 之类写法都会落到同一条判定上。
 *
 * <p>DNS：{@link #resolveChecked(String)} 只解析一次，逐个地址校验，任一命中禁止网段即整组拒绝；
 * 返回的地址列表就是上游连接<b>必须</b>使用的目标（由 {@link UpstreamTransport} 绑定），
 * 不允许 HTTP 客户端再次自行解析。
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

    // ---------------------------------------------------------------- URL

    /**
     * 只做「字面量」校验：scheme、host 形式、以及 host 本身是 IP 时的网段判定。
     * 域名在这里不做 DNS，交给 {@link #resolveChecked(String)}。
     *
     * @return {@code null} 表示通过；否则返回不可用原因。
     */
    public static String validateUpstream(String rawUrl) {
        URI uri = parse(rawUrl);
        if (uri == null) return "invalid url";
        String scheme = uri.getScheme() == null ? "" : uri.getScheme().toLowerCase(Locale.ROOT);
        if (!"http".equals(scheme) && !"https".equals(scheme)) return "unsupported scheme";
        String host = uri.getHost();
        if (host == null || host.isEmpty()) return "missing host";
        int port = uri.getPort();
        if (port != -1 && (port < 1 || port > 65535)) return "invalid port";
        byte[] literal = literalBytes(host);
        if (literal != null) {
            String reason = classify(literal);
            if (reason != null) return reason;
            return null;
        }
        // 非 IP 字面量：形式校验（ASCII 主机名 / 单标签不允许用于生产上游）
        String h = host.toLowerCase(Locale.ROOT);
        if (h.endsWith(".")) h = h.substring(0, h.length() - 1);
        if (h.isEmpty() || h.equals("localhost") || h.endsWith(".localhost") || h.endsWith(".local")) {
            return "blocked host";
        }
        if (!h.contains(".")) return "blocked host"; // 单标签名走内网解析，直接拒绝
        if (!h.matches("[a-z0-9._-]+")) return "invalid host";
        return null;
    }

    /**
     * 解析 + 逐个地址校验。<b>这是上游连接的唯一合法地址来源。</b>
     *
     * @return 已通过校验的地址列表（至少一个）
     * @throws UpstreamBlockedException 解析失败或任一地址落在禁止网段
     */
    public static List<InetAddress> resolveChecked(String rawUrl) throws UpstreamBlockedException {
        URI uri = parse(rawUrl);
        if (uri == null) throw new UpstreamBlockedException("invalid url");
        String basic = validateUpstream(rawUrl);
        if (basic != null) throw new UpstreamBlockedException(basic);
        String host = uri.getHost();
        byte[] literal = literalBytes(host);
        if (literal != null) {
            return Collections.singletonList(toAddress(literal));
        }
        InetAddress[] all;
        try {
            all = InetAddress.getAllByName(host);
        } catch (UnknownHostException e) {
            throw new UpstreamBlockedException("unresolvable host");
        }
        if (all == null || all.length == 0) throw new UpstreamBlockedException("unresolvable host");
        List<InetAddress> out = new ArrayList<>(all.length);
        for (InetAddress address : all) {
            String reason = classify(address.getAddress());
            if (reason != null) throw new UpstreamBlockedException(reason + " (" + host + ")");
            out.add(address);
        }
        if (out.isEmpty()) throw new UpstreamBlockedException("unresolvable host");
        return Collections.unmodifiableList(out);
    }

    /** 供测试与调用方复用的地址判定：返回 {@code null} 表示可访问。 */
    public static String classify(InetAddress address) {
        return address == null ? "missing address" : classify(address.getAddress(), false);
    }

    /** 地址字节判定（4 或 16 字节，不接受其它长度）。 */
    public static String classify(byte[] bytes) {
        return classify(bytes, false);
    }

    /**
     * @param allowLoopback 仅测试用：放行 127.0.0.0/8 与 ::1（其它禁止网段仍然拦截）
     */
    public static String classify(byte[] bytes, boolean allowLoopback) {
        if (bytes == null) return "missing address";
        if (bytes.length == 4) return classifyV4(bytes, allowLoopback);
        if (bytes.length == 16) return classifyV6(bytes, allowLoopback);
        return "invalid address length";
    }

    // ------------------------------------------------------------- 地址解析

    /**
     * 把 host 解析成规范字面量地址字节；非 IP 字面量返回 {@code null}。
     * <p>支持：点分十进制、八进制（前导 0）、十六进制（0x）、缩写形式（{@code 127.1} / {@code 10.1}）、
     * 以及 IPv6 文本（含 {@code ::} 压缩与内嵌 IPv4）。
     */
    public static byte[] literalBytes(String host) {
        if (host == null) return null;
        String h = host.trim();
        if (h.startsWith("[") && h.endsWith("]")) h = h.substring(1, h.length() - 1);
        if (h.isEmpty()) return null;
        if (h.indexOf(':') >= 0) return parseIpv6(h);
        return parseIpv4(h);
    }

    /** inet_aton 语义：1~4 段，每段十进制/八进制/十六进制，末段可占剩余字节。 */
    static byte[] parseIpv4(String text) {
        String[] parts = text.split("\\.", -1);
        if (parts.length < 1 || parts.length > 4) return null;
        int[] values = new int[parts.length];
        for (int i = 0; i < parts.length; i++) {
            String p = parts[i];
            if (p.isEmpty()) return null;
            int base = 10;
            int start = 0;
            if (p.length() > 2 && (p.startsWith("0x") || p.startsWith("0X"))) {
                base = 16;
                start = 2;
            } else if (p.length() > 1 && p.charAt(0) == '0') {
                base = 8;
                start = 1;
            }
            String digits = p.substring(start);
            if (digits.isEmpty()) {
                values[i] = 0; // "0" / "0x" 视为 0
                continue;
            }
            for (int k = 0; k < digits.length(); k++) {
                char c = digits.charAt(k);
                boolean digit = c >= '0' && c <= '9';
                boolean hex = base == 16 && ((c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F'));
                boolean oct = base == 8 && c >= '0' && c <= '7';
                if (!(base == 10 && digit) && !hex && !oct) return null;
            }
            long value;
            try {
                value = Long.parseLong(digits, base);
            } catch (NumberFormatException e) {
                return null;
            }
            values[i] = (int) Math.min(value, 0xFFFFFFFFL);
            if (value > 0xFFFFFFFFL) return null;
        }
        long result;
        switch (parts.length) {
            case 1:
                if (values[0] > 0xFFFFFFFFL) return null;
                result = values[0];
                break;
            case 2:
                if (values[0] > 0xFF || values[1] > 0xFFFFFF) return null;
                result = ((long) values[0] << 24) | values[1];
                break;
            case 3:
                if (values[0] > 0xFF || values[1] > 0xFF || values[2] > 0xFFFF) return null;
                result = ((long) values[0] << 24) | ((long) values[1] << 16) | values[2];
                break;
            default:
                if (values[0] > 0xFF || values[1] > 0xFF || values[2] > 0xFF || values[3] > 0xFF) return null;
                result = ((long) values[0] << 24) | ((long) values[1] << 16) | ((long) values[2] << 8) | values[3];
                break;
        }
        return new byte[]{
                (byte) ((result >>> 24) & 0xFF),
                (byte) ((result >>> 16) & 0xFF),
                (byte) ((result >>> 8) & 0xFF),
                (byte) (result & 0xFF)};
    }

    static byte[] parseIpv6(String text) {
        String t = text;
        if (t.indexOf(':') < 0) return null;
        int doubleColon = t.indexOf("::");
        if (doubleColon >= 0 && t.indexOf("::", doubleColon + 1) >= 0) return null; // 只允许一个 "::"
        String head = doubleColon >= 0 ? t.substring(0, doubleColon) : t;
        String tail = doubleColon >= 0 ? t.substring(doubleColon + 2) : "";
        List<Integer> headWords = new ArrayList<>();
        List<Integer> tailWords = new ArrayList<>();
        if (!parseGroups(head, headWords)) return null;
        if (doubleColon >= 0) {
            if (!parseGroups(tail, tailWords)) return null;
        } else {
            tailWords = new ArrayList<>();
        }
        int total = headWords.size() + tailWords.size();
        if (doubleColon < 0) {
            if (total != 8) return null;
        } else if (total > 7) {
            return null;
        }
        byte[] out = new byte[16];
        int pos = 0;
        for (Integer w : headWords) {
            out[pos++] = (byte) ((w >>> 8) & 0xFF);
            out[pos++] = (byte) (w & 0xFF);
        }
        if (doubleColon >= 0) {
            int gap = 8 - total;
            pos += gap * 2;
        }
        for (Integer w : tailWords) {
            out[pos++] = (byte) ((w >>> 8) & 0xFF);
            out[pos++] = (byte) (w & 0xFF);
        }
        return out;
    }

    /** 解析 "a:b:c" 或内嵌 IPv4 的 "a:b:1.2.3.4"，输出 16 位分组。 */
    private static boolean parseGroups(String part, List<Integer> out) {
        if (part.isEmpty()) return true;
        String[] groups = part.split(":", -1);
        for (int i = 0; i < groups.length; i++) {
            String g = groups[i];
            if (g.isEmpty()) return false;
            if (g.indexOf('.') >= 0) {
                if (i != groups.length - 1) return false;
                byte[] v4 = parseIpv4(g);
                if (v4 == null) return false;
                out.add(((v4[0] & 0xFF) << 8) | (v4[1] & 0xFF));
                out.add(((v4[2] & 0xFF) << 8) | (v4[3] & 0xFF));
                continue;
            }
            if (g.length() > 4) return false;
            try {
                out.add(Integer.parseInt(g, 16));
            } catch (NumberFormatException e) {
                return false;
            }
        }
        return true;
    }

    private static InetAddress toAddress(byte[] bytes) throws UpstreamBlockedException {
        try {
            return InetAddress.getByAddress(bytes);
        } catch (UnknownHostException e) {
            throw new UpstreamBlockedException("invalid address");
        }
    }

    // --------------------------------------------------------------- 网段判定

    private static String classifyV4(byte[] b, boolean allowLoopback) {
        int a0 = b[0] & 0xFF;
        int a1 = b[1] & 0xFF;
        if (a0 == 0) return "blocked address 0.0.0.0/8";
        if (a0 == 10) return "blocked address 10.0.0.0/8";
        if (a0 == 100 && a1 >= 64 && a1 <= 127) return "blocked address 100.64.0.0/10";
        if (a0 == 127) return allowLoopback ? null : "blocked address 127.0.0.0/8";
        if (a0 == 169 && a1 == 254) return "blocked address 169.254.0.0/16";
        if (a0 == 172 && a1 >= 16 && a1 <= 31) return "blocked address 172.16.0.0/12";
        if (a0 == 192 && a1 == 0 && (b[2] & 0xFF) == 0) return "blocked address 192.0.0.0/24";
        if (a0 == 192 && a1 == 0 && (b[2] & 0xFF) == 2) return "blocked address 192.0.2.0/24";
        if (a0 == 192 && a1 == 88 && (b[2] & 0xFF) == 99) return "blocked address 192.88.99.0/24";
        if (a0 == 192 && a1 == 168) return "blocked address 192.168.0.0/16";
        if (a0 == 198 && (a1 == 18 || a1 == 19)) return "blocked address 198.18.0.0/15";
        if (a0 == 198 && a1 == 51 && (b[2] & 0xFF) == 100) return "blocked address 198.51.100.0/24";
        if (a0 == 203 && a1 == 0 && (b[2] & 0xFF) == 113) return "blocked address 203.0.113.0/24";
        if (a0 >= 224 && a0 <= 239) return "blocked address multicast";
        if (a0 >= 240) return "blocked address reserved";
        return null;
    }

    private static String classifyV6(byte[] b, boolean allowLoopback) {
        // ::  与 ::1
        boolean allZero = true;
        for (int i = 0; i < 15; i++) {
            if (b[i] != 0) {
                allZero = false;
                break;
            }
        }
        if (allZero && b[15] == 0) return "blocked address ::";
        if (allZero && b[15] == 1) return allowLoopback ? null : "blocked address ::1";
        int b0 = b[0] & 0xFF;
        // IPv4-mapped ::ffff:0:0/96
        if (isPrefix(b, MAPPED_PREFIX, 96)) {
            byte[] v4 = new byte[]{b[12], b[13], b[14], b[15]};
            String r = classifyV4(v4, allowLoopback);
            return r == null ? "blocked address ipv4-mapped" : r + " (ipv4-mapped)";
        }
        // NAT64 64:ff9b::/96 与 64:ff9b:1::/48
        if (isPrefix(b, NAT64_PREFIX, 96)) {
            byte[] v4 = new byte[]{b[12], b[13], b[14], b[15]};
            String r = classifyV4(v4, allowLoopback);
            return r == null ? "blocked address nat64" : r + " (nat64)";
        }
        if (isPrefix(b, NAT64_LOCAL_PREFIX, 48)) return "blocked address nat64-local";
        // 6to4 2002::/16 内嵌 IPv4
        if (b0 == 0x20 && (b[1] & 0xFF) == 0x02) {
            byte[] v4 = new byte[]{b[2], b[3], b[4], b[5]};
            String r = classifyV4(v4, allowLoopback);
            if (r != null) return r + " (6to4)";
        }
        if ((b0 & 0xFE) == 0xFC) return "blocked address fc00::/7";
        if (b0 == 0xFE && (b[1] & 0xC0) == 0x80) return "blocked address fe80::/10";
        if (b0 == 0xFF) return "blocked address multicast";
        // 2001:db8::/32 文档网段
        if (b0 == 0x20 && (b[1] & 0xFF) == 0x01 && (b[2] & 0xFF) == 0x0D && (b[3] & 0xFF) == 0xB8) {
            return "blocked address 2001:db8::/32";
        }
        return null;
    }

    private static final byte[] MAPPED_PREFIX = new byte[12];
    private static final byte[] NAT64_PREFIX = {0, 0x64, (byte) 0xFF, (byte) 0x9B, 0, 0, 0, 0, 0, 0, 0, 0};
    private static final byte[] NAT64_LOCAL_PREFIX = {0, 0x64, (byte) 0xFF, (byte) 0x9B, 0, 0x01};

    static {
        MAPPED_PREFIX[10] = (byte) 0xFF;
        MAPPED_PREFIX[11] = (byte) 0xFF;
    }

    static boolean isPrefix(byte[] address, byte[] prefix, int bits) {
        int full = bits / 8;
        for (int i = 0; i < full; i++) {
            if (i >= address.length || i >= prefix.length) return false;
            if (address[i] != prefix[i]) return false;
        }
        int rest = bits % 8;
        if (rest == 0) return true;
        int mask = 0xFF << (8 - rest);
        return (address[full] & mask) == (prefix[full] & mask);
    }

    // ---------------------------------------------------------------- 辅助

    private static URI parse(String rawUrl) {
        if (rawUrl == null) return null;
        String s = rawUrl.trim();
        if (s.isEmpty()) return null;
        try {
            URI uri = new URI(s);
            return uri.getHost() == null ? null : uri;
        } catch (Exception e) {
            return null;
        }
    }

    /** 日志脱敏：只输出 do 与 url 长度，绝不输出完整 query / Cookie / Token。 */
    public static String describeForLog(Map<String, String> params) {
        if (params == null) return "do=- url_len=0";
        String doValue = params.get("do");
        String url = params.get("url");
        int len = url == null ? 0 : url.length();
        return "do=" + (doValue == null || doValue.isEmpty() ? "-" : doValue) + " url_len=" + len;
    }

    /** 上游目标被拒绝（携带原因，便于回 403 与打日志）。 */
    public static final class UpstreamBlockedException extends Exception {
        public UpstreamBlockedException(String message) {
            super(message);
        }
    }
}
