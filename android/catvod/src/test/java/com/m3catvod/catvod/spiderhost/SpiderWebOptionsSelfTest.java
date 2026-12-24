package com.m3catvod.catvod.spiderhost;

import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.atomic.AtomicReference;

/** JVM self-test for SpiderWebOptions (no Android APIs, no JUnit). */
public final class SpiderWebOptionsSelfTest {

    private static int failed = 0;
    private static int passed = 0;

    public static void main(String[] args) {
        minimal();
        invalid();
        cookies();
        multipleGroups();
        jsonRoundTrip();
        cookieValues();

        System.out.println();
        System.out.println(failed == 0 ? "ALL PASSED (" + passed + " checks)"
                : failed + " FAILED, " + passed + " passed");
        if (failed != 0) System.exit(1);
    }

    private static void minimal() {
        section("minimal payload");
        SpiderWebOptions o = SpiderWebOptions.parse("{\"url\":\"https://example.com/a\"}");
        check("parsed", o != null);
        check("url", "https://example.com/a".equals(o.getUrl()));
        check("default mode browser", !o.isView() && "browser".equals(o.getMode()));
        check("no cookies", !o.hasCookies());
        o.snapshot(h -> { throw new AssertionError("reader must not be called without cookies"); });
        check("isComplete false without cookies", !o.isComplete("https://example.com/a", h -> "x"));

        SpiderWebOptions view = SpiderWebOptions.parse("{\"url\":\"http://example.com\",\"mode\":\"view\"}");
        check("view mode", view != null && view.isView() && "view".equals(view.getMode()));
    }

    private static void invalid() {
        section("invalid payloads");
        String[] bad = {
                null, "", "   ", "[]", "null", "not json",
                "{}",
                "{\"url\":null}",
                "{\"url\":123}",
                "{\"url\":\"ftp://example.com/a\"}",
                "{\"url\":\"/relative\"}",
                "{\"url\":\"https://\"}",
                "{\"url\":\"http://example.com\",\"mode\":\"web\"}",
                "{\"url\":\"http://example.com\",\"mode\":1}",
                "{\"url\":\"http://example.com\",\"cookie\":{}}",
                "{\"url\":\"http://example.com\",\"cookie\":[1]}",
                "{\"url\":\"http://example.com\",\"cookie\":[{\"url\":\"ftp://x\",\"keys\":[\"a\"]}]}",
                "{\"url\":\"http://example.com\",\"cookie\":[{\"keys\":\"a\"}]}",
                "{\"url\":\"http://example.com\",\"cookie\":[{\"keys\":[]}]}",
                "{\"url\":\"http://example.com\",\"cookie\":[{\"keys\":[1]}]}",
                "{\"url\":\"http://example.com\",\"cookie\":[{\"keys\":[\"\"]}]}",
                "{\"url\":\"http://example.com\",\"cookie\":[{\"keys\":[\"a b\"]}]}",
                "{\"url\":\"http://example.com\",\"cookie\":[{\"keys\":[\"a=b\"]}]}",
                "{\"url\":\"http://example.com\",\"cookie\":[{\"keys\":[\"a;b\"]}]}"
        };
        for (String json : bad) {
            check("rejected: " + (json == null ? "null" : (json.length() > 40 ? json.substring(0, 40) + "..." : json)),
                    SpiderWebOptions.parse(json) == null);
        }
    }

    private static void cookies() {
        section("cookie completion");
        String json = "{\"url\":\"https://example.com/login\",\"mode\":\"browser\","
                + "\"cookie\":[{\"url\":\"https://example.com\",\"keys\":[\"token\",\"uid\"]}]}";
        SpiderWebOptions o = SpiderWebOptions.parse(json);
        check("parsed with cookies", o != null && o.hasCookies());
        AtomicReference<String> header = new AtomicReference<>("token=old; uid=u1");
        o.snapshot(url -> {
            check("snapshot reader url", "https://example.com".equals(url));
            return header.get();
        });
        check("not complete when unchanged", !o.isComplete("https://example.com/home", url -> header.get()));
        header.set("token=new; uid=u1");
        check("complete on same origin changed", o.isComplete("https://example.com/home", url -> header.get()));
        check("same origin default port 443", o.isComplete("https://EXAMPLE.com:443/home", url -> header.get()));
        check("different scheme not complete", !o.isComplete("http://example.com/home", url -> header.get()));
        check("different host not complete", !o.isComplete("https://other.example.com/home", url -> header.get()));
        check("different port not complete", !o.isComplete("https://example.com:8443/home", url -> header.get()));
        check("null page not complete", !o.isComplete(null, url -> header.get()));
        header.set("token=new; uid=");
        check("missing key not complete", !o.isComplete("https://example.com/home", url -> header.get()));
        header.set("token=new");
        check("absent key not complete", !o.isComplete("https://example.com/home", url -> header.get()));
        check("null reader not complete", !o.isComplete("https://example.com/home", null));
        header.set("uid=u2; token=new");
        check("order independent", o.isComplete("https://example.com/home", url -> header.get()));
    }

    private static void multipleGroups() {
        section("multiple cookie groups / default group url");
        String json = "{\"url\":\"http://example.com/a\",\"cookie\":["
                + "{\"url\":\"https://other.com\",\"keys\":[\"a\"]},"
                + "{\"keys\":[\"b\"]}]}";
        SpiderWebOptions o = SpiderWebOptions.parse(json);
        check("parsed", o != null && o.hasCookies());
        Map<String, String> headers = new HashMap<>();
        headers.put("https://other.com", "a=base");
        headers.put("http://example.com/a", "b=base");
        o.snapshot(headers::get);
        headers.put("https://other.com", "a=changed");
        check("first group complete", o.isComplete("https://other.com/x", headers::get));
        check("second group not yet", !o.isComplete("http://example.com/y", headers::get));
        headers.put("http://example.com/a", "b=changed");
        check("second group (default url) complete", o.isComplete("http://example.com/y", headers::get));
    }

    private static void jsonRoundTrip() {
        section("toJson round trip");
        String json = "{\"url\":\"https://example.com/a\",\"mode\":\"view\","
                + "\"cookie\":[{\"url\":\"https://example.com\",\"keys\":[\"k1\",\"k2\"]}]}";
        SpiderWebOptions first = SpiderWebOptions.parse(json);
        String again = first.toJson();
        SpiderWebOptions second = SpiderWebOptions.parse(again);
        check("round trip parsed", second != null);
        check("url preserved", first.getUrl().equals(second.getUrl()));
        check("mode preserved", first.isView() == second.isView());
        check("cookies preserved", second.hasCookies());
        String minimal = SpiderWebOptions.parse("{\"url\":\"https://example.com\"}").toJson();
        SpiderWebOptions minimalAgain = SpiderWebOptions.parse(minimal);
        check("minimal round trip", minimalAgain != null && minimalAgain.getUrl().equals("https://example.com"));
    }

    private static void cookieValues() {
        section("cookie header parsing");
        Map<String, String> v = SpiderWebOptions.values("a=1; token = abc = def; ; broken; =x; empty=");
        check("a", "1".equals(v.get("a")));
        check("token with spaces/equals", "abc = def".equals(v.get("token")));
        check("empty value", "".equals(v.get("empty")));
        check("no broken key", !v.containsKey("broken") && v.size() == 3);
        check("null header empty", SpiderWebOptions.values(null).isEmpty());
    }

    private static void section(String name) {
        System.out.println("== " + name);
    }

    private static void check(String name, boolean condition) {
        if (condition) {
            passed++;
            System.out.println("  ok   " + name);
        } else {
            failed++;
            System.out.println("  FAIL " + name);
        }
    }
}
