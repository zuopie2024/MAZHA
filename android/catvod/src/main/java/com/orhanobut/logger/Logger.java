package com.orhanobut.logger;

/**
 * com.orhanobut:logger 的最小兼容实现。
 * spider jar 的 SpiderDebug 只调 Logger.t(tag).d(x)，而 R8 会把这个纯反射引用剥掉，
 * 导致 Init.init 直接 NoClassDefFoundError（进而 jar 内部 App/Local 全为 null，
 * 所有云盘源 getSharedPreferences 空指针）。这里自带一份，彻底不依赖外部包。
 */
public final class Logger {
    private static final Settings SETTINGS = new Settings();

    private static final Printer PRINTER = new Printer() {
        @Override public void d(Object o) { log("D", o); }
        @Override public void e(Object o) { log("E", o); }
        @Override public void i(Object o) { log("I", o); }
        @Override public void v(Object o) { log("V", o); }
        @Override public void w(Object o) { log("W", o); }
        @Override public void wtf(Object o) { log("W", o); }
        @Override public void json(String s) { log("D", s); }
        @Override public void xml(String s) { log("D", s); }
    };

    private static String tag = "Spider";

    private Logger() {}

    public static Printer t(String value) {
        tag = value == null ? "Spider" : value;
        return PRINTER;
    }

    public static Settings init(String value) { return SETTINGS; }

    public static void d(Object o) { log("D", o); }
    public static void e(Object o) { log("E", o); }
    public static void i(Object o) { log("I", o); }
    public static void v(Object o) { log("V", o); }
    public static void w(Object o) { log("W", o); }
    public static void json(String s) { log("D", s); }
    public static void xml(String s) { log("D", s); }

    private static void log(String level, Object o) {
        try {
            android.util.Log.println(android.util.Log.INFO,
                    "Spider/" + tag, level + " " + (o == null ? "null" : String.valueOf(o)));
        } catch (Throwable ignored) {
        }
    }

    public static final class Settings {
        public Settings setMethodCount(int ignored) { return this; }
        public Settings hideThreadInfo() { return this; }
        public Settings setLogLevel(int ignored) { return this; }
    }
}