package com.m3catvod.catvod.spiderhost;

/** Stable, UI/script-visible error codes for the Spider host bridge. */
public final class SpiderHostException extends RuntimeException {
    public static final String UNAVAILABLE = "SPIDER_HOST_UNAVAILABLE";
    public static final String PRESENTER_FAILED = "SPIDER_HOST_PRESENTER_FAILED";
    public static final String INVALID_OPTIONS = "SPIDER_HOST_INVALID_OPTIONS";
    public static final String CALLBACK_FAILED = "SPIDER_HOST_CALLBACK_FAILED";
    public static final String CALLBACK_INVALID = "SPIDER_HOST_CALLBACK_INVALID";
    public static final String SUBMIT_INVALID = "SPIDER_HOST_SUBMIT_INVALID";
    public static final String TIMEOUT = "SPIDER_HOST_TIMEOUT";
    public static final String LIFECYCLE_CANCELLED = "SPIDER_HOST_LIFECYCLE_CANCELLED";
    public static final String QR_ENCODE_FAILED = "SPIDER_HOST_QR_ENCODE_FAILED";
    public static final String IMAGE_DECODE_FAILED = "SPIDER_HOST_IMAGE_DECODE_FAILED";
    public static final String OPENWEB_INVALID = "SPIDER_HOST_OPENWEB_INVALID";
    public static final String OPENWEB_NO_ACTIVITY = "SPIDER_HOST_OPENWEB_NO_ACTIVITY";
    public static final String OPENWEB_NO_HANDLER = "SPIDER_HOST_OPENWEB_NO_HANDLER";
    public static final String OPENWEB_START_FAILED = "SPIDER_HOST_OPENWEB_START_FAILED";
    public static final String UNSUPPORTED_RUNTIME = "SPIDER_HOST_UNSUPPORTED_RUNTIME";

    private final String code;

    public SpiderHostException(String code, String message) {
        super(message == null ? code : code + ": " + message);
        this.code = code;
    }

    public SpiderHostException(String code, Throwable cause) {
        super(code, cause);
        this.code = code;
    }

    public String getCode() {
        return code;
    }

    /** First SpiderHostException in the cause chain, otherwise a generic failure code. */
    public static String codeOf(Throwable error) {
        Throwable cursor = error;
        int guard = 0;
        while (cursor != null && guard++ < 16) {
            if (cursor instanceof SpiderHostException) {
                return ((SpiderHostException) cursor).getCode();
            }
            cursor = cursor.getCause();
        }
        return CALLBACK_FAILED;
    }

    public static SpiderHostException from(Throwable error) {
        Throwable cursor = error;
        int guard = 0;
        while (cursor != null && guard++ < 16) {
            if (cursor instanceof SpiderHostException) {
                return (SpiderHostException) cursor;
            }
            cursor = cursor.getCause();
        }
        return new SpiderHostException(CALLBACK_FAILED, error == null ? "unknown error" : error.toString());
    }
}
