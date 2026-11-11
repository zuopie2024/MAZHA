package com.m3catvod.catvod;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.TreeSet;

/**
 * 播放日志脱敏（P2-08A）。
 *
 * <p>只做一件事：把「可能含播放 URL / 临时凭据」的原值，换算成**结构描述**再交给日志。
 * 输出里永远不出现：scheme://、主机全名（只保留可注册域的最后两段）、路径、查询值、JSON 原文。
 *
 * <p>纯 JDK 实现（不依赖 android.util.Log / gson），因此可以在 JVM 上直接跑回归测试；
 * {@code CatVodEngine} 只负责把返回的字符串交给 {@code Log.i}。
 *
 * <p>白名单：{@code key}、{@code flag}、{@code scheme}、{@code host}、{@code port}、
 * {@code ext}、{@code qk}（查询键名）、{@code len}、{@code parse}、{@code vip 个数}。
 * 任何无法确认安全的字段一律不输出。
 */
public final class LogSafe {

    private static final int MAX_KEYS = 6;
    private static final int MAX_TOKEN = 48;

    private LogSafe() {
    }

    /** 播放请求行：`player[key] flag=… id=<结构> vip=<个数>`。 */
    public static String playerRequest(String key, String flag, String id, List<String> vipFlags) {
        return "player[" + token(key) + "] flag=" + token(flag)
                + " id=" + describe(id)
                + " vip=" + (vipFlags == null ? "0" : String.valueOf(vipFlags.size()));
    }

    /** 播放结果行：`player[key] -> <N>B parse=<n> url=<结构>`；null 原样标 null。 */
    public static String playerResult(String key, String raw) {
        if (raw == null) {
            return "player[" + token(key) + "] -> null";
        }
        int parse = intField(raw, "parse");
        int jx = intField(raw, "jx");
        String url = stringField(raw, "url");
        if (url == null) {
            url = stringField(raw, "playUrl");
        }
        return "player[" + token(key) + "] -> " + raw.length() + "B"
                + " parse=" + (parse == Integer.MIN_VALUE ? "-" : String.valueOf(parse))
                + " jx=" + (jx == Integer.MIN_VALUE ? "-" : String.valueOf(jx))
                + " url=" + (url == null ? "-" : describe(url));
    }

    /**
     * 把 URL / 播放 id 换算成结构描述。
     *
     * <p>示例：`url(scheme=https,host=ffzy-plays.com,ext=m3u8,qk=hash|sign,len=132)`。
     */
    public static String describe(String value) {
        if (value == null) {
            return "null";
        }
        String v = value.trim();
        if (v.isEmpty()) {
            return "empty";
        }
        int len = v.length();
        String lower = v.toLowerCase(Locale.ROOT);
        if (lower.startsWith("quark://")) {
            return "quark(len=" + len + ")";
        }
        if (lower.startsWith("quarkown://")) {
            return "quarkown(len=" + len + ")";
        }
        int schemeEnd = v.indexOf("://");
        if (schemeEnd > 0 && isScheme(v.substring(0, schemeEnd))) {
            String scheme = lower.substring(0, schemeEnd);
            String rest = v.substring(schemeEnd + 3);
            int cut = indexOfAny(rest, "/?#");
            String authority = cut < 0 ? rest : rest.substring(0, cut);
            String tail = cut < 0 ? "" : rest.substring(cut);

            String host = authority;
            int port = -1;
            int at = host.lastIndexOf('@');
            if (at >= 0) {
                host = host.substring(at + 1);
            }
            if (host.startsWith("[")) {
                // IPv6 字面量：[::1] 或 [::1]:9978
                int close = host.indexOf(']');
                if (close > 0) {
                    if (close + 1 < host.length() && host.charAt(close + 1) == ':') {
                        int parsed = parsePort(host.substring(close + 2));
                        if (parsed > 0) {
                            port = parsed;
                        }
                    }
                    host = host.substring(0, close + 1);
                }
            } else {
                int colon = host.lastIndexOf(':');
                if (colon > 0 && host.indexOf(':') == colon) {
                    int parsed = parsePort(host.substring(colon + 1));
                    if (parsed > 0) {
                        port = parsed;
                        host = host.substring(0, colon);
                    }
                }
            }

            String path = tail;
            String query = "";
            int q = tail.indexOf('?');
            if (q >= 0) {
                query = tail.substring(q + 1);
                path = tail.substring(0, q);
            }
            int hash = path.indexOf('#');
            if (hash >= 0) {
                path = path.substring(0, hash);
            }

            StringBuilder sb = new StringBuilder("url(scheme=").append(scheme);
            sb.append(",host=").append(hostLabel(host));
            if (port > 0) {
                sb.append(",port=").append(port);
            }
            sb.append(",ext=").append(extOf(path));
            String keys = keysOf(query);
            if (!keys.isEmpty()) {
                sb.append(",qk=").append(keys);
            }
            return sb.append(",len=").append(len).append(')').toString();
        }
        // 非 URL 的 id（站源内部 id、相对路径等）：只留扩展名与长度。
        return "id(ext=" + extOf(v) + ",len=" + len + ")";
    }

    /** 日志里出现的站源 key / flag：去掉换行与控制字符，限长。 */
    static String token(String value) {
        if (value == null) {
            return "-";
        }
        StringBuilder sb = new StringBuilder(Math.min(value.length(), MAX_TOKEN));
        for (int i = 0; i < value.length() && sb.length() < MAX_TOKEN; i++) {
            char c = value.charAt(i);
            if (c == '\n' || c == '\r' || c == '\t') {
                sb.append(' ');
            } else if (c >= 0x20) {
                sb.append(c);
            }
        }
        return sb.length() == 0 ? "-" : sb.toString();
    }

    private static boolean isScheme(String s) {
        if (s.isEmpty() || !Character.isLetter(s.charAt(0))) {
            return false;
        }
        for (int i = 1; i < s.length(); i++) {
            char c = s.charAt(i);
            if (!(Character.isLetterOrDigit(c) || c == '+' || c == '-' || c == '.')) {
                return false;
            }
        }
        return true;
    }

    private static int indexOfAny(String s, String chars) {
        for (int i = 0; i < s.length(); i++) {
            if (chars.indexOf(s.charAt(i)) >= 0) {
                return i;
            }
        }
        return -1;
    }

    private static int parsePort(String s) {
        if (s.isEmpty() || s.length() > 5) {
            return -1;
        }
        int value = 0;
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (c < '0' || c > '9') {
                return -1;
            }
            value = value * 10 + (c - '0');
        }
        return value > 0 && value < 65536 ? value : -1;
    }

    private static String hostLabel(String host) {
        if (host.isEmpty()) {
            return "-";
        }
        String h = host.toLowerCase(Locale.ROOT);
        if (h.startsWith("[") || h.indexOf(':') >= 0) {
            return "ip";
        }
        boolean digitsOnly = true;
        for (int i = 0; i < h.length(); i++) {
            char c = h.charAt(i);
            if (c != '.' && (c < '0' || c > '9')) {
                digitsOnly = false;
                break;
            }
        }
        if (digitsOnly) {
            return "ip";
        }
        String[] parts = h.split("\\.");
        if (parts.length <= 2) {
            return h;
        }
        return parts[parts.length - 2] + "." + parts[parts.length - 1];
    }

    private static String extOf(String path) {
        if (path == null || path.isEmpty()) {
            return "-";
        }
        int slash = path.lastIndexOf('/');
        String last = slash >= 0 ? path.substring(slash + 1) : path;
        int dot = last.lastIndexOf('.');
        if (dot <= 0 || dot == last.length() - 1) {
            return "-";
        }
        String ext = last.substring(dot + 1);
        if (ext.length() > 6) {
            return "-";
        }
        for (int i = 0; i < ext.length(); i++) {
            char c = ext.charAt(i);
            if (!Character.isLetterOrDigit(c)) {
                return "-";
            }
        }
        return ext.toLowerCase(Locale.ROOT);
    }

    private static String keysOf(String query) {
        if (query.isEmpty()) {
            return "";
        }
        TreeSet<String> keys = new TreeSet<>();
        for (String pair : query.split("&")) {
            if (pair.isEmpty()) {
                continue;
            }
            int eq = pair.indexOf('=');
            String k = (eq < 0 ? pair : pair.substring(0, eq)).trim().toLowerCase(Locale.ROOT);
            if (k.isEmpty()) {
                continue;
            }
            if (k.length() > 24) {
                k = k.substring(0, 24);
            }
            keys.add(k);
            if (keys.size() >= MAX_KEYS) {
                break;
            }
        }
        StringBuilder sb = new StringBuilder();
        for (String k : keys) {
            if (sb.length() > 0) {
                sb.append('|');
            }
            sb.append(k);
        }
        return sb.toString();
    }

    /** 读取 JSON 里的整数字段；找不到返回 {@link Integer#MIN_VALUE}。 */
    static int intField(String raw, String name) {
        String key = "\"" + name + "\"";
        int idx = raw.indexOf(key);
        if (idx < 0) {
            return Integer.MIN_VALUE;
        }
        int i = idx + key.length();
        while (i < raw.length() && (raw.charAt(i) == ':' || raw.charAt(i) == ' '
                || raw.charAt(i) == '\t')) {
            i++;
        }
        int start = i;
        while (i < raw.length() && (Character.isDigit(raw.charAt(i))
                || (i == start && raw.charAt(i) == '-'))) {
            i++;
        }
        if (i == start) {
            return Integer.MIN_VALUE;
        }
        try {
            return Integer.parseInt(raw.substring(start, i));
        } catch (NumberFormatException e) {
            return Integer.MIN_VALUE;
        }
    }

    /** 读取 JSON 里的字符串字段（支持 `\/` 与 `\"` 转义）；找不到返回 null。 */
    static String stringField(String raw, String name) {
        String key = "\"" + name + "\"";
        int idx = raw.indexOf(key);
        if (idx < 0) {
            return null;
        }
        int i = idx + key.length();
        while (i < raw.length() && raw.charAt(i) != ':') {
            i++;
        }
        if (i >= raw.length()) {
            return null;
        }
        i++;
        while (i < raw.length() && (raw.charAt(i) == ' ' || raw.charAt(i) == '\t')) {
            i++;
        }
        if (i >= raw.length() || raw.charAt(i) != '"') {
            return null;
        }
        i++;
        StringBuilder sb = new StringBuilder();
        while (i < raw.length()) {
            char c = raw.charAt(i);
            if (c == '\\' && i + 1 < raw.length()) {
                char next = raw.charAt(i + 1);
                if (next == '/' || next == '"' || next == '\\') {
                    sb.append(next);
                    i += 2;
                    continue;
                }
                sb.append(c);
                i++;
                continue;
            }
            if (c == '"') {
                return sb.toString();
            }
            sb.append(c);
            i++;
        }
        return null;
    }

    /** 供测试用：一次拿到「请求行 + 结果行」两条最终日志文本。 */
    public static List<String> linesFor(String key, String flag, String id, String raw,
                                        List<String> vipFlags) {
        List<String> out = new ArrayList<>(2);
        out.add(playerRequest(key, flag, id, vipFlags));
        out.add(playerResult(key, raw));
        return out;
    }
}
