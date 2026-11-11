package com.m3catvod.catvod;

/**
 * P2-08A5：{@link PanLog#shareSummary(String)} 的最终文本断言。
 *
 * <p>纯 JDK，可直接 `javac` + `java` 运行。断言的是「日志里真正会出现的那串字符」，
 * 不是内部结构。
 */
public final class PanLogSelfTest {

    private static int passed;
    private static int failed;

    public static void main(String[] args) {
        caseQuarkNormal();
        caseIdLengths();
        caseQueryAndPwd();
        caseTrailingSlash();
        caseOtherHosts();
        caseUpperCaseHost();
        casePortAndSchemeCase();
        caseEmptyAndNull();
        caseMalformed();
        caseNoSecretsAnywhere();

        System.out.println();
        System.out.println("passed=" + passed + " failed=" + failed);
        System.out.println(failed == 0 ? "RESULT=PASS" : "RESULT=FAIL");
        if (failed != 0) {
            System.exit(1);
        }
    }

    // 1. 正常夸克分享链接：分享 ID 长度按实际计算
    private static void caseQuarkNormal() {
        String url = "https://pan.quark.cn/s/" + repeat('a', 12);
        String out = PanLog.shareSummary(url);
        eq(out, "host=pan.quark.cn id.len=12");
        deny(out, repeat('a', 12), "pan.quark.cn/s/", "https://", "/");
    }

    // 2. 不同长度的分享 ID
    private static void caseIdLengths() {
        int[] lens = {1, 5, 12, 24, 32};
        for (int len : lens) {
            String id = repeat('b', len);
            eq(PanLog.shareSummary("https://pan.quark.cn/s/" + id),
                    "host=pan.quark.cn id.len=" + len);
        }
    }

    // 3. 带 query（pwd / 其它参数）：长度只取路径段，query 不参与、不输出
    private static void caseQueryAndPwd() {
        String id = repeat('c', 12);
        String out = PanLog.shareSummary("https://pan.quark.cn/s/" + id + "?pwd=SECRET_PWD&fid=SECRET_FID");
        eq(out, "host=pan.quark.cn id.len=12");
        deny(out, "SECRET_PWD", "SECRET_FID", "pwd", "fid", "?", id);
    }

    // 4. 结尾斜杠：最后一段为空 → 0
    private static void caseTrailingSlash() {
        eq(PanLog.shareSummary("https://pan.quark.cn/s/"), "host=pan.quark.cn id.len=0");
        eq(PanLog.shareSummary("https://pan.quark.cn/s/" + repeat('d', 8) + "/"),
                "host=pan.quark.cn id.len=0");
        eq(PanLog.shareSummary("https://pan.quark.cn/s/" + repeat('d', 8)),
                "host=pan.quark.cn id.len=8");
    }

    // 5. 其它网盘主机
    private static void caseOtherHosts() {
        eq(PanLog.shareSummary("https://pan.baidu.com/s/" + repeat('e', 10)),
                "host=pan.baidu.com id.len=10");
        eq(PanLog.shareSummary("https://www.aliyundrive.com/s/" + repeat('f', 11)),
                "host=www.aliyundrive.com id.len=11");
        eq(PanLog.shareSummary("https://www.alipan.com/s/" + repeat('g', 9)),
                "host=www.alipan.com id.len=9");
    }

    // 6. 大写主机归一为小写
    private static void caseUpperCaseHost() {
        eq(PanLog.shareSummary("HTTPS://PAN.QUARK.CN/s/" + repeat('h', 12)),
                "host=pan.quark.cn id.len=12");
    }

    // 7. 带端口：只输出主机，不带端口
    private static void casePortAndSchemeCase() {
        String out = PanLog.shareSummary("http://pan.quark.cn:443/s/" + repeat('i', 12));
        eq(out, "host=pan.quark.cn id.len=12");
        deny(out, ":443", "443");
    }

    // 8. 空与 null
    private static void caseEmptyAndNull() {
        eq(PanLog.shareSummary(null), "host=? id.len=0");
        eq(PanLog.shareSummary(""), "host=? id.len=0");
        eq(PanLog.shareSummary("   "), "host=? id.len=0");
    }

    // 9. 非法输入
    private static void caseMalformed() {
        eq(PanLog.shareSummary("not a url"), "host=? id.len=0");
        eq(PanLog.shareSummary("https://"), "host=? id.len=0");
        eq(PanLog.shareSummary("ftp://pan.quark.cn/s/" + repeat('j', 12)), "host=? id.len=0");
        eq(PanLog.shareSummary("pan.quark.cn/s/" + repeat('k', 12)), "host=? id.len=0");
    }

    // 10. 任何分支的输出都不含 scheme / path / query / 分享 ID
    private static void caseNoSecretsAnywhere() {
        String id = repeat('Z', 16);
        String[] inputs = {
                "https://pan.quark.cn/s/" + id,
                "https://pan.quark.cn/s/" + id + "?pwd=" + repeat('P', 8),
                "https://pan.baidu.com/s/" + id + "?fid=" + repeat('F', 32),
                null,
                "garbage"
        };
        for (String input : inputs) {
            String out = PanLog.shareSummary(input);
            deny(out, id, "Z", "pwd", "fid", "https://", "http://", "pan.quark.cn/s/", "/s/");
            want(out, "host=");
            want(out, "id.len=");
        }
    }

    // ---- 断言辅助 ----

    private static String repeat(char c, int times) {
        StringBuilder sb = new StringBuilder(times);
        for (int i = 0; i < times; i++) {
            sb.append(c);
        }
        return sb.toString();
    }

    private static void eq(String actual, String expected) {
        if (expected.equals(actual)) {
            passed++;
        } else {
            failed++;
            System.out.println("FAIL eq: expected=" + expected + " actual=" + actual);
        }
    }

    private static void want(String actual, String needle) {
        if (actual != null && actual.contains(needle)) {
            passed++;
        } else {
            failed++;
            System.out.println("FAIL want: " + needle + " not in " + actual);
        }
    }

    private static void deny(String actual, String... needles) {
        for (String needle : needles) {
            if (actual != null && actual.contains(needle)) {
                failed++;
                System.out.println("FAIL deny: " + needle + " found in " + actual);
            } else {
                passed++;
            }
        }
    }
}
