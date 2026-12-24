package com.m3catvod.proxy;

import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.util.Arrays;
import java.util.Base64;
import java.util.HashMap;
import java.util.Iterator;
import java.util.Locale;
import java.util.Map;
import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;

/**
 * 代理请求头票据：把上游请求头从代理 URL 挪到运行期内存表。
 *
 * <p>票据是 {@code HMAC-SHA256(key, targetHost + "\n" + canonicalHeaders)} 的前 16 字节
 * （base64url 无填充）。它只在本 ProxyRuntime 生命周期内有效，绑定目标主机，带滑动 TTL
 * 与容量上限；stop/restart 时清空。日志与 URL 中永远只出现随机票据，不出现 Cookie /
 * Authorization / Referer 等原始值。
 */
final class ProxyHeaderTickets {

    static final long TTL_NANOS = 24L * 60L * 60L * 1_000_000_000L;
    static final int MAX_ENTRIES = 512;

    private final SecretKeySpec key;
    private final Map<String, Entry> entries = new HashMap<>();

    ProxyHeaderTickets() {
        byte[] raw = new byte[32];
        new SecureRandom().nextBytes(raw);
        this.key = new SecretKeySpec(raw, "HmacSHA256");
    }

    synchronized String register(String target, Map<String, String> headers) {
        String canonical = ProxyUrls.encodeHeaders(headers);
        String host = hostOf(target);
        if (canonical.isEmpty() || host == null) return "";
        long now = System.nanoTime();
        purgeExpiredLocked(now);
        String ticket = ticketFor(host, canonical);
        Entry existing = entries.get(ticket);
        if (existing != null) {
            existing.expiresAt = now + TTL_NANOS;
            existing.lastUsed = now;
            return ticket;
        }
        if (entries.size() >= MAX_ENTRIES) evictOldestLocked();
        entries.put(ticket, new Entry(host, canonical, now + TTL_NANOS, now));
        return ticket;
    }

    /** 返回 null 表示票据不存在、过期或与目标主机不匹配。 */
    synchronized Map<String, String> resolve(String ticket, String target) {
        if (ticket == null || ticket.isEmpty()) return null;
        String host = hostOf(target);
        if (host == null) return null;
        long now = System.nanoTime();
        purgeExpiredLocked(now);
        Entry e = entries.get(ticket);
        if (e == null || !e.host.equals(host) || now - e.expiresAt >= 0) return null;
        e.lastUsed = now;
        e.expiresAt = now + TTL_NANOS;
        return ProxyUrls.decodeHeaders(e.headerText);
    }

    synchronized void clear() {
        entries.clear();
    }

    synchronized int size() {
        return entries.size();
    }

    private String ticketFor(String host, String canonical) {
        try {
            Mac mac = Mac.getInstance("HmacSHA256");
            mac.init(key);
            byte[] digest = mac.doFinal((host + "\n" + canonical).getBytes(StandardCharsets.UTF_8));
            return Base64.getUrlEncoder().withoutPadding()
                    .encodeToString(Arrays.copyOf(digest, 16));
        } catch (GeneralSecurityException e) {
            throw new IllegalStateException("HmacSHA256 unavailable", e);
        }
    }

    private static String hostOf(String target) {
        URI uri = ProxyUrls.safeParse(target);
        if (uri == null) return null;
        String host = uri.getHost();
        if (host == null) return null;
        host = host.toLowerCase(Locale.ROOT);
        if (host.startsWith("[") && host.endsWith("]")) {
            host = host.substring(1, host.length() - 1);
        }
        return host.isEmpty() ? null : host;
    }

    private void purgeExpiredLocked(long now) {
        Iterator<Map.Entry<String, Entry>> it = entries.entrySet().iterator();
        while (it.hasNext()) {
            Entry e = it.next().getValue();
            if (now - e.expiresAt >= 0) it.remove();
        }
    }

    private void evictOldestLocked() {
        String oldestKey = null;
        long oldest = Long.MAX_VALUE;
        for (Map.Entry<String, Entry> e : entries.entrySet()) {
            if (e.getValue().lastUsed < oldest) {
                oldest = e.getValue().lastUsed;
                oldestKey = e.getKey();
            }
        }
        if (oldestKey != null) entries.remove(oldestKey);
    }

    private static final class Entry {
        final String host;
        final String headerText;
        long expiresAt;
        long lastUsed;

        Entry(String host, String headerText, long expiresAt, long lastUsed) {
            this.host = host;
            this.headerText = headerText;
            this.expiresAt = expiresAt;
            this.lastUsed = lastUsed;
        }
    }
}
