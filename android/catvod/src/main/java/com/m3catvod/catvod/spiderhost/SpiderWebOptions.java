package com.m3catvod.catvod.spiderhost;

import com.google.gson.Gson;
import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;

import java.net.URI;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.function.Function;

/**
 * Parsed {@code openWeb(options)} payload. Semantics mirror FongMi's Web bean: a valid http(s)
 * url, optional mode (browser default / view), and optional cookie groups that decide when the
 * web flow is finished. Pure Java on purpose so the contract is testable without Android.
 */
public final class SpiderWebOptions {
    private static final Gson GSON = new Gson();

    private final String url;
    private final String mode;
    private final List<Group> cookies;

    private SpiderWebOptions(String url, String mode, List<Group> cookies) {
        this.url = url;
        this.mode = mode;
        this.cookies = cookies;
    }

    /** @return parsed options, or null when the payload is not valid (fail-closed). */
    public static SpiderWebOptions parse(String json) {
        if (json == null || json.trim().isEmpty()) return null;
        try {
            JsonElement root = JsonParser.parseString(json);
            if (root == null || !root.isJsonObject()) return null;
            JsonObject obj = root.getAsJsonObject();
            String url = stringOrNull(obj, "url");
            if (url == null || !validHttpUrl(url)) return null;
            String mode = stringOrNull(obj, "mode");
            if (mode != null && !"browser".equals(mode) && !"view".equals(mode)) return null;
            List<Group> groups = null;
            if (obj.has("cookie") && !obj.get("cookie").isJsonNull()) {
                JsonElement cookie = obj.get("cookie");
                if (!cookie.isJsonArray()) return null;
                groups = new ArrayList<>();
                for (JsonElement item : cookie.getAsJsonArray()) {
                    if (item == null || !item.isJsonObject()) return null;
                    JsonObject group = item.getAsJsonObject();
                    String groupUrl = stringOrNull(group, "url");
                    if (groupUrl == null) groupUrl = url;
                    if (!validHttpUrl(groupUrl)) return null;
                    if (!group.has("keys") || !group.get("keys").isJsonArray()) return null;
                    JsonArray keys = group.getAsJsonArray("keys");
                    if (keys.size() == 0) return null;
                    List<String> list = new ArrayList<>();
                    for (JsonElement key : keys) {
                        if (key == null || !key.isJsonPrimitive() || !key.getAsJsonPrimitive().isString()) return null;
                        String value = key.getAsString();
                        if (!validKey(value)) return null;
                        list.add(value);
                    }
                    groups.add(new Group(groupUrl, Collections.unmodifiableList(list)));
                }
            }
            return new SpiderWebOptions(url, mode, groups);
        } catch (RuntimeException error) {
            return null;
        }
    }

    private static String stringOrNull(JsonObject obj, String name) {
        if (!obj.has(name) || obj.get(name).isJsonNull()) return null;
        JsonElement value = obj.get(name);
        if (value == null || !value.isJsonPrimitive() || !value.getAsJsonPrimitive().isString()) {
            throw new IllegalArgumentException("not a string: " + name);
        }
        return value.getAsString();
    }

    public String getUrl() {
        return url;
    }

    /** FongMi: only the exact string "view" selects standalone view mode. */
    public boolean isView() {
        return "view".equals(mode);
    }

    public String getMode() {
        return mode == null ? "browser" : mode;
    }

    public boolean hasCookies() {
        return cookies != null && !cookies.isEmpty();
    }

    private static boolean validKey(String key) {
        if (key == null || key.isEmpty()) return false;
        for (int i = 0; i < key.length(); i++) {
            char value = key.charAt(i);
            if (value <= 0x20 || value >= 0x7F || "()<>@,;:\\\"/[]?={}".indexOf(value) >= 0) return false;
        }
        return true;
    }

    private static boolean validHttpUrl(String value) {
        if (value == null || value.isEmpty()) return false;
        try {
            URI uri = new URI(value);
            String scheme = uri.getScheme();
            return scheme != null
                    && ("http".equalsIgnoreCase(scheme) || "https".equalsIgnoreCase(scheme))
                    && uri.getHost() != null && !uri.getHost().isEmpty();
        } catch (Exception error) {
            return false;
        }
    }

    /** Baseline cookie values for every group; call again only if you intentionally reset it. */
    public void snapshot(Function<String, String> reader) {
        if (cookies == null) return;
        for (Group group : cookies) group.snapshot(reader);
    }

    /** True once any group is on the same origin as the page, all keys exist and one changed. */
    public boolean isComplete(String page, Function<String, String> reader) {
        if (cookies == null) return false;
        for (Group group : cookies) {
            if (group.isComplete(page, reader)) return true;
        }
        return false;
    }

    public String toJson() {
        JsonObject root = new JsonObject();
        root.addProperty("url", url);
        if (mode != null) root.addProperty("mode", mode);
        if (cookies != null) {
            JsonArray array = new JsonArray();
            for (Group group : cookies) {
                JsonObject item = new JsonObject();
                item.addProperty("url", group.url);
                JsonArray keys = new JsonArray();
                for (String key : group.keys) keys.add(key);
                item.add("keys", keys);
                array.add(item);
            }
            root.add("cookie", array);
        }
        return GSON.toJson(root);
    }

    private static final class Group {
        final String url;
        final List<String> keys;
        Map<String, String> initial;

        Group(String url, List<String> keys) {
            this.url = url;
            this.keys = keys;
        }

        void snapshot(Function<String, String> reader) {
            Map<String, String> current = values(reader == null ? null : reader.apply(url));
            initial = new HashMap<>();
            for (String key : keys) initial.put(key, current.getOrDefault(key, ""));
        }

        boolean isComplete(String page, Function<String, String> reader) {
            if (initial == null || !sameOrigin(url, page)) return false;
            Map<String, String> current = values(reader == null ? null : reader.apply(url));
            boolean ready = true;
            boolean changed = false;
            for (String key : keys) {
                String value = current.getOrDefault(key, "");
                ready &= !value.isEmpty();
                changed |= !value.equals(initial.getOrDefault(key, ""));
            }
            return ready && changed;
        }
    }

    private static boolean sameOrigin(String originUrl, String page) {
        try {
            URI origin = new URI(originUrl);
            URI current = page == null ? null : new URI(page);
            if (origin.getHost() == null || current == null || current.getHost() == null) return false;
            return origin.getScheme().equalsIgnoreCase(current.getScheme())
                    && origin.getHost().equalsIgnoreCase(current.getHost())
                    && effectivePort(origin) == effectivePort(current);
        } catch (Exception error) {
            return false;
        }
    }

    private static int effectivePort(URI uri) {
        if (uri.getPort() >= 0) return uri.getPort();
        String scheme = uri.getScheme() == null ? "" : uri.getScheme().toLowerCase(Locale.ROOT);
        return "https".equals(scheme) ? 443 : 80;
    }

    static Map<String, String> values(String header) {
        if (header == null) return Collections.emptyMap();
        Map<String, String> values = new HashMap<>();
        for (String item : header.split(";")) {
            int separator = item.indexOf('=');
            if (separator <= 0) continue;
            String key = item.substring(0, separator).trim();
            if (key.isEmpty()) continue;
            values.put(key, item.substring(separator + 1).trim());
        }
        return values;
    }
}
