package com.m3catvod.catvod;

/**
 * 一次探测的结构化记录（SOURCE-P1-02）。
 *
 * <p>纯数据 + 纯 Java 序列化：不依赖 Android，便于在 JVM 上做自测。
 * 字段口径见 docs/SOURCE_P1_02_PROBE_UPGRADE.md，禁止把 Token/Cookie 之类写进 raw_preview。
 */
public final class ProbeRecord {

    public String siteKey = "";
    public String siteName = "";
    public int siteType = 0;
    public String api = "";
    public String stage = "";
    public String status = "NOT_TESTED";
    public long startedAt = 0L;
    public long durationMs = 0L;
    public int returnLength = 0;
    public boolean hasClass = false;
    public int classCount = 0;
    public boolean hasList = false;
    public int listCount = 0;
    public boolean hasVodId = false;
    public int vodIdCount = 0;
    public String exceptionType = "";
    public String exceptionMessage = "";
    public String rawPreview = "";
    /** 前置条件 / 归因说明（例如「需要登录」「仅返回分类」）。 */
    public String note = "";

    /** 以同一站点的身份字段复制一条新记录（不同 stage 共用站点信息）。 */
    public static ProbeRecord copy(ProbeRecord src) {
        ProbeRecord record = new ProbeRecord();
        if (src == null) {
            return record;
        }
        record.siteKey = src.siteKey;
        record.siteName = src.siteName;
        record.api = src.api;
        record.siteType = src.siteType;
        return record;
    }

    public ProbeRecord site(String key, String name, String api, int type) {        this.siteKey = key == null ? "" : key;
        this.siteName = name == null ? "" : name;
        this.api = api == null ? "" : api;
        this.siteType = type;
        return this;
    }

    public ProbeRecord stage(String stage) {
        this.stage = stage == null ? "" : stage;
        return this;
    }

    public ProbeRecord fail(Throwable error) {
        if (error == null) {
            return this;
        }
        this.exceptionType = error.getClass().getName();
        String message = error.getMessage();
        this.exceptionMessage = ProbeAnalysis.clip(ProbeAnalysis.redact(
                message == null ? "" : message), 220);
        return this;
    }

    /** 单行 JSON，供 Logcat 采集后离线还原。 */
    public String toJson() {
        StringBuilder sb = new StringBuilder(512);
        sb.append('{');
        field(sb, "site_key", siteKey, false);
        field(sb, "site_name", siteName, true);
        sb.append(",\"site_type\":").append(siteType);
        field(sb, "api", api, true);
        field(sb, "stage", stage, true);
        field(sb, "status", status, true);
        sb.append(",\"started_at\":").append(startedAt);
        sb.append(",\"duration_ms\":").append(durationMs);
        sb.append(",\"return_length\":").append(returnLength);
        sb.append(",\"has_class\":").append(hasClass);
        sb.append(",\"class_count\":").append(classCount);
        sb.append(",\"has_list\":").append(hasList);
        sb.append(",\"list_count\":").append(listCount);
        sb.append(",\"has_vod_id\":").append(hasVodId);
        sb.append(",\"vod_id_count\":").append(vodIdCount);
        field(sb, "exception_type", exceptionType, true);
        field(sb, "exception_message", exceptionMessage, true);
        field(sb, "note", note, true);
        field(sb, "raw_preview", rawPreview, true);
        sb.append('}');
        return sb.toString();
    }

    private static void field(StringBuilder sb, String name, String value, boolean comma) {
        if (comma) {
            sb.append(',');
        }
        sb.append('"').append(name).append("\":\"").append(escape(value)).append('"');
    }

    static String escape(String value) {
        if (value == null || value.isEmpty()) {
            return "";
        }
        StringBuilder sb = new StringBuilder(value.length() + 16);
        for (int i = 0; i < value.length(); i++) {
            char c = value.charAt(i);
            switch (c) {
                case '"':
                    sb.append("\\\"");
                    break;
                case '\\':
                    sb.append("\\\\");
                    break;
                case '\n':
                    sb.append("\\n");
                    break;
                case '\r':
                    sb.append("\\r");
                    break;
                case '\t':
                    sb.append("\\t");
                    break;
                default:
                    if (c < 0x20) {
                        sb.append(String.format("\\u%04x", (int) c));
                    } else {
                        sb.append(c);
                    }
            }
        }
        return sb.toString();
    }
}
