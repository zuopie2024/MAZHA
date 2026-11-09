package com.m3catvod.catvod;

import java.io.File;
import java.io.FileOutputStream;
import java.util.ArrayList;
import java.util.List;

/**
 * SpiderJarSpec 的自测（不依赖 JUnit，直接用 javac/java 运行）。
 *
 * <p>运行：{@code javac -d out <本文件> SpiderJarSpec.java && java -cp out com.m3catvod.catvod.SpiderJarSpecSelfTest}
 */
public final class SpiderJarSpecSelfTest {

    private static int failed = 0;
    private static final List<String> PASSED = new ArrayList<>();

    public static void main(String[] args) throws Exception {
        // 1. 正确 URL + 正确 MD5：URL 干净、MD5 归一化
        SpiderJarSpec ok = SpiderJarSpec.parse(
                "https://example.com/spider.jpg;md5;9d5f341aa5f3353b50cc3bc16b4f3e8a");
        check("valid spec parsed", ok.isValid());
        check("url has no md5 suffix", "https://example.com/spider.jpg".equals(ok.url));
        check("md5 captured", "9d5f341aa5f3353b50cc3bc16b4f3e8a".equals(ok.md5));

        // 2. 大写 MD5 归一化为小写
        SpiderJarSpec upper = SpiderJarSpec.parse(
                "https://example.com/a.jar;md5;9D5F341AA5F3353B50CC3BC16B4F3E8A");
        check("uppercase md5 lowercased",
                upper.isValid() && "9d5f341aa5f3353b50cc3bc16b4f3e8a".equals(upper.md5));

        // 3. 旧格式（无 MD5）保持兼容
        SpiderJarSpec legacy = SpiderJarSpec.parse("https://example.com/old.jar");
        check("legacy spec valid", legacy.isValid());
        check("legacy has no md5", legacy.md5 == null);
        check("legacy url unchanged", "https://example.com/old.jar".equals(legacy.url));

        // 4. 错误 MD5：格式不合法直接拒绝
        check("short md5 rejected", !SpiderJarSpec.parse("https://e.com/a.jar;md5;abc").isValid());
        check("non-hex md5 rejected",
                !SpiderJarSpec.parse("https://e.com/a.jar;md5;zz5f341aa5f3353b50cc3bc16b4f3e8a").isValid());
        check("empty md5 rejected", !SpiderJarSpec.parse("https://e.com/a.jar;md5;").isValid());

        // 5. 空字段/空 URL/非法协议
        check("null rejected", !SpiderJarSpec.parse(null).isValid());
        check("blank rejected", !SpiderJarSpec.parse("   ").isValid());
        check("empty url rejected", !SpiderJarSpec.parse(";md5;9d5f341aa5f3353b50cc3bc16b4f3e8a").isValid());
        check("file scheme rejected", !SpiderJarSpec.parse("file:///tmp/a.jar").isValid());

        // 6. 重复 ;md5; 只取第一个
        SpiderJarSpec dup = SpiderJarSpec.parse(
                "https://e.com/a.jar;md5;9d5f341aa5f3353b50cc3bc16b4f3e8a;md5;deadbeef");
        check("duplicate md5 keeps first",
                dup.isValid() && "9d5f341aa5f3353b50cc3bc16b4f3e8a".equals(dup.md5));

        // 7. cacheKey 随 URL/MD5 变化
        check("cacheKey differs on md5",
                !ok.cacheKey().equals(legacy.cacheKey()));

        // 8. 文件 MD5 计算
        File tmp = File.createTempFile("spider-spec", ".bin");
        try (FileOutputStream out = new FileOutputStream(tmp)) {
            out.write("hello".getBytes("UTF-8"));
        }
        String md5 = SpiderJarSpec.md5Of(tmp);
        check("md5Of(hello) == 5d41402abc4b2a76b9719d911017c592",
                "5d41402abc4b2a76b9719d911017c592".equals(md5));
        check("matches is case insensitive", SpiderJarSpec.matches(md5.toUpperCase(), md5));
        check("matches null is false", !SpiderJarSpec.matches(null, md5));
        check("mismatch detected", !SpiderJarSpec.matches("00000000000000000000000000000000", md5));

        // 9. 非文件输入明确报错
        boolean threw = false;
        try {
            SpiderJarSpec.md5Of(new File(tmp.getAbsolutePath() + ".missing"));
        } catch (Exception expected) {
            threw = true;
        }
        check("md5Of missing file throws", threw);

        System.out.println("----");
        for (String line : PASSED) {
            System.out.println("PASS " + line);
        }
        System.out.println("TOTAL passed=" + PASSED.size() + " failed=" + failed);
        if (failed > 0) {
            System.exit(1);
        }
    }

    private static void check(String name, boolean condition) {
        if (condition) {
            PASSED.add(name);
        } else {
            failed++;
            System.out.println("FAIL " + name);
        }
    }

    private SpiderJarSpecSelfTest() {
    }
}
