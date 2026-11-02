package com.orhanobut.logger;

/** jar 只用到 Printer.d(Object)；其余方法补全是为了任何重载都不会 NoSuchMethod。 */
public interface Printer {
    void d(Object o);
    void e(Object o);
    void i(Object o);
    void v(Object o);
    void w(Object o);
    void wtf(Object o);
    void json(String s);
    void xml(String s);
}