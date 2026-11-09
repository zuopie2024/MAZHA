package com.m3catvod.catvod;

import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Locale;

/**
 * 订阅 {@code spider} 字段的解析结果。
 *
 * <p>TVBox 的约定是 {@code URL;md5;HASH}，其中 HASH 是 jar 的 MD5（可能带前缀
 * {@code http://…jar;md5;abcdef…}）。旧的订阅也可能只写一个纯 URL，此时没有校验值。
 *
 * <p>这个类只做纯字符串/文件运算，不引用 Android API，方便在 JVM 上直接测。
 */
public final class SpiderJarSpec {

    /** ";md5;" 分隔符（TVBox 统一小写，这里做大小写不敏感处理）。 */
    private static final String MD5_TAG = ";md5;";

    /** 拆分后的真实下载地址；解析失败时为 null。 */
    public final String url;

    /** 期望的 MD5（小写）；旧格式或解析失败时为 null。 */
    public final String md5;

    /** 解析失败原因；成功时为 null。 */
    public final String error;

    private SpiderJarSpec(String url, String md5, String error) {
        this.url = url;
        this.md5 = md5;
        this.error = error;
    }

    public boolean isValid() {
        return error == null;
    }

    /** 缓存键：URL + 期望 MD5，两者任一变化都要重新安装。 */
    public String cacheKey() {
        return url + MD5_TAG + (md5 == null ? "-" : md5);
    }

    /**
     * 解析订阅里的 spider 字段。
     *
     * @param raw 原始字段，可能为 null / 空串 / "url;md5;hash" / "url"
     * @return 解析结果；失败时 {@link #isValid()} 为 false 且 {@link #error} 给出原因
     */
    public static SpiderJarSpec parse(String raw) {
        if (raw == null) {
            return new SpiderJarSpec(null, null, "empty");
        }
        String spec = raw.trim();
        if (spec.isEmpty()) {
            return new SpiderJarSpec(null, null, "empty");
        }
        String urlPart = spec;
        String md5Part = null;
        int at = indexOfMd5Tag(spec);
        if (at >= 0) {
            urlPart = spec.substring(0, at).trim();
            md5Part = spec.substring(at + MD5_TAG.length()).trim();
            // 兼容 "url;md5;hash;md5;hash" 这类脏数据：只认第一个 hash。
            int next = indexOfMd5Tag(md5Part);
            if (next >= 0) {
                md5Part = md5Part.substring(0, next).trim();
            }
        }
        if (urlPart.isEmpty()) {
            return new SpiderJarSpec(null, null, "empty-url");
        }
        String lower = urlPart.toLowerCase(Locale.ROOT);
        if (!lower.startsWith("http://") && !lower.startsWith("https://")) {
            return new SpiderJarSpec(null, null, "unsupported-scheme");
        }
        if (md5Part == null) {
            // 旧格式：没有校验值，保持兼容。
            return new SpiderJarSpec(urlPart, null, null);
        }
        if (md5Part.isEmpty()) {
            return new SpiderJarSpec(null, null, "empty-md5");
        }
        if (md5Part.startsWith("md5:")) {
            md5Part = md5Part.substring(4).trim();
        }
        if (md5Part.length() != 32 || !isHex(md5Part)) {
            return new SpiderJarSpec(null, null, "malformed-md5");
        }
        return new SpiderJarSpec(urlPart, md5Part.toLowerCase(Locale.ROOT), null);
    }

    private static int indexOfMd5Tag(String value) {
        int direct = value.toLowerCase(Locale.ROOT).indexOf(MD5_TAG);
        return direct;
    }

    private static boolean isHex(String value) {
        for (int i = 0; i < value.length(); i++) {
            char c = value.charAt(i);
            boolean hex = (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F');
            if (!hex) {
                return false;
            }
        }
        return true;
    }

    /** 校验两个 MD5 是否一致（大小写不敏感，null 视为不匹配）。 */
    public static boolean matches(String expected, String actual) {
        if (expected == null || actual == null) {
            return false;
        }
        return expected.trim().equalsIgnoreCase(actual.trim());
    }

    /** 流式计算文件 MD5，返回小写十六进制串。 */
    public static String md5Of(File file) throws IOException {
        if (file == null || !file.isFile()) {
            throw new IOException("not a file: " + file);
        }
        MessageDigest digest;
        try {
            digest = MessageDigest.getInstance("MD5");
        } catch (NoSuchAlgorithmException e) {
            throw new IOException("MD5 unavailable", e);
        }
        byte[] buffer = new byte[16384];
        try (InputStream input = new FileInputStream(file)) {
            int read;
            while ((read = input.read(buffer)) != -1) {
                digest.update(buffer, 0, read);
            }
        }
        byte[] out = digest.digest();
        StringBuilder sb = new StringBuilder(out.length * 2);
        for (byte b : out) {
            sb.append(Character.forDigit((b >> 4) & 0xF, 16));
            sb.append(Character.forDigit(b & 0xF, 16));
        }
        return sb.toString();
    }
}
