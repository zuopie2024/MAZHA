package com.github.catvod.net;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * Host rewrite table. Fed by the subscription `hosts` field and by built-ins for
 * domains we already know are gone. Every request from a spider jar goes through
 * OkHttp, so rewriting here revives a moved site without patching its dex.
 */
public final class HostMap {

    private static final String[][] BUILT_IN = {
            {"wogg.xxooo.cf", "http://wogg.xyz"},
    };

    private static final Map<String, String> DYNAMIC = new LinkedHashMap<>();

    private HostMap() {
    }

    public static synchronized void putAll(List<String> hosts) {
        if (hosts == null) return;
        for (String raw : hosts) {
            if (raw == null) continue;
            for (String piece : raw.split("[,;\\s]+")) {
                int eq = piece.indexOf('=');
                if (eq <= 0) continue;
                String from = normalize(piece.substring(0, eq));
                String to = piece.substring(eq + 1).trim();
                if (from.isEmpty() || to.isEmpty()) continue;
                DYNAMIC.put(from, to);
            }
        }
    }

    public static synchronized void put(String from, String to) {
        if (from == null || to == null) return;
        DYNAMIC.put(normalize(from), to.trim());
    }

    public static synchronized int size() {
        return DYNAMIC.size() + BUILT_IN.length;
    }

    public static synchronized String rewrite(String url) {
        if (url == null || url.isEmpty()) return url;
        String lower = url.toLowerCase(Locale.ROOT);
        int schemeEnd = lower.indexOf("://");
        if (schemeEnd < 0) return url;
        int hostStart = schemeEnd + 3;
        int hostEnd = lower.length();
        for (int i = hostStart; i < lower.length(); i++) {
            char c = lower.charAt(i);
            if (c == '/' || c == '?' || c == '#') {
                hostEnd = i;
                break;
            }
        }
        String hostPort = lower.substring(hostStart, hostEnd);
        String host = hostPort;
        int colon = hostPort.indexOf(':');
        if (colon >= 0) host = hostPort.substring(0, colon);

        String target = DYNAMIC.get(host);
        if (target == null) {
            for (String[] pair : BUILT_IN) {
                if (pair[0].equalsIgnoreCase(host)) {
                    target = pair[1];
                    break;
                }
            }
        }
        if (target == null) return url;
        String path = url.substring(hostEnd);
        if (target.contains("://")) return target + path;
        return "http://" + target + path;
    }

    private static String normalize(String value) {
        String v = value.trim().toLowerCase(Locale.ROOT);
        int at = v.indexOf("://");
        if (at >= 0) v = v.substring(at + 3);
        if (v.startsWith("www.")) v = v.substring(4);
        int slash = v.indexOf('/');
        if (slash >= 0) v = v.substring(0, slash);
        int colon = v.indexOf(':');
        if (colon >= 0) v = v.substring(0, colon);
        return v;
    }
}