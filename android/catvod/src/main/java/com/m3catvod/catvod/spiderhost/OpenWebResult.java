package com.m3catvod.catvod.spiderhost;

/** Result of the host openWeb call. The boolean only means "the request was accepted". */
public final class OpenWebResult {
    private final boolean ok;
    private final String code;
    private final String message;

    private OpenWebResult(boolean ok, String code, String message) {
        this.ok = ok;
        this.code = code;
        this.message = message;
    }

    public static OpenWebResult success() {
        return new OpenWebResult(true, "", "");
    }

    public static OpenWebResult failure(String code, String message) {
        String safeCode = code == null || code.isEmpty() ? SpiderHostException.OPENWEB_START_FAILED : code;
        return new OpenWebResult(false, safeCode, message == null ? "" : message);
    }

    public boolean isOk() {
        return ok;
    }

    public String getCode() {
        return code;
    }

    public String getMessage() {
        return message;
    }

    @Override
    public String toString() {
        return ok ? "OpenWebResult{ok}" : "OpenWebResult{" + code + ": " + message + "}";
    }
}
