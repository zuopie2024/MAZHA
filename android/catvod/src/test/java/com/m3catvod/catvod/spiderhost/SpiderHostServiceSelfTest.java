package com.m3catvod.catvod.spiderhost;

import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.Function;

/**
 * JVM self-test for SpiderDialogSession / SpiderHostService (no Android APIs, no JUnit).
 *
 * <pre>
 * javac -cp build/app/intermediates/javac/debug/compileDebugJavaWithJavac/classes:gson.jar \
 *       -d out SpiderHostServiceSelfTest.java
 * java -cp out:...classes:gson.jar com.m3catvod.catvod.spiderhost.SpiderHostServiceSelfTest
 * </pre>
 */
public final class SpiderHostServiceSelfTest {

    private static int failed = 0;
    private static final List<String> PASSED = new ArrayList<>();

    public static void main(String[] args) throws Exception {
        run("parse: defaults produce implicit OK button", SpiderHostServiceSelfTest::testDefaults);
        run("parse: invalid options fail with INVALID_OPTIONS", SpiderHostServiceSelfTest::testInvalidOptions);
        run("submit: required validation keeps dialog open", SpiderHostServiceSelfTest::testValidation);
        run("submit: unknown input value fails SUBMIT_INVALID", SpiderHostServiceSelfTest::testUnknownValue);
        run("submit: select stays empty until chosen; multiselect normalizes order", SpiderHostServiceSelfTest::testValues);
        run("callback: busy, update patch, close", SpiderHostServiceSelfTest::testCallbackFlow);
        run("callback: null update keeps nonclosing dialog open", SpiderHostServiceSelfTest::testNullUpdate);
        run("callback: invalid JSON / throwing / null / failed future", SpiderHostServiceSelfTest::testCallbackErrors);
        run("callback: custom errors keep dialog open", SpiderHostServiceSelfTest::testCustomErrors);
        run("service: unavailable without presenter", SpiderHostServiceSelfTest::testUnavailable);
        run("service: timeout fails TIMEOUT and dismisses", SpiderHostServiceSelfTest::testTimeout);
        run("service: detach cancels pending LIFECYCLE_CANCELLED", SpiderHostServiceSelfTest::testDetach);
        run("service: owner cancel cleans up", SpiderHostServiceSelfTest::testOwnerCancel);
        run("service: user dismiss completes null", SpiderHostServiceSelfTest::testUserDismiss);
        run("service: presenter failures surface stable codes", SpiderHostServiceSelfTest::testPresenterFailures);
        run("service: concurrent dialogs are independent", SpiderHostServiceSelfTest::testConcurrent);
        run("service: disabled button ignores submit", SpiderHostServiceSelfTest::testDisabledButton);
        run("service: openWeb result passthrough and failure codes", SpiderHostServiceSelfTest::testOpenWeb);

        System.out.println();
        System.out.println(failed == 0 ? "ALL PASSED (" + PASSED.size() + " checks)"
                : failed + " FAILED, " + PASSED.size() + " passed");
        if (failed != 0) System.exit(1);
    }

    // ------------------------------------------------------------------ parse

    private static void testDefaults() throws Exception {
        Fixture f = new Fixture();
        CompletableFuture<String> result = f.service.dialog("{\"title\":\"T\",\"message\":\"M\"}", null);
        check("one presented", f.presenter.presentedCount() == 1);
        SpiderDialogSession session = f.presenter.lastPresented();
        check("id nonempty", session.getId() != null && !session.getId().isEmpty());
        JsonObject snapshot = session.snapshot();
        check("title", "T".equals(snapshot.get("title").getAsString()));
        check("message", "M".equals(snapshot.get("message").getAsString()));
        check("defaultButtons", snapshot.get("defaultButtons").getAsBoolean());
        check("cancelable default", snapshot.get("cancelable").getAsBoolean());
        check("copyable default", !snapshot.get("copyable").getAsBoolean());
        check("qrcodeSize default 220", snapshot.get("qrcodeSize").getAsInt() == 220);
        check("one implicit ok", snapshot.getAsJsonArray("buttons").size() == 1
                && "ok".equals(snapshot.getAsJsonArray("buttons").get(0).getAsJsonObject().get("id").getAsString()));
        session.submit("ok", null);
        JsonObject event = JsonParser.parseString(result.get(1, TimeUnit.SECONDS)).getAsJsonObject();
        check("inputEvent button", "ok".equals(event.get("button").getAsString()));
        check("inputEvent empty values", event.getAsJsonObject("values").size() == 0);
        check("dismissed after completion", f.presenter.dismissedCount() == 1);
        f.shutdown();
    }

    private static void testInvalidOptions() throws Exception {
        Fixture f = new Fixture();
        String[] bad = {
                null,
                "",
                "[]",
                "not json",
                "{\"inputs\":\"x\"}",
                "{\"inputs\":[{\"name\":\"\"}]}",
                "{\"inputs\":[{\"name\":\"a\"},{\"name\":\"a\"}]}",
                "{\"inputs\":[{\"name\":\"a\",\"type\":\"bogus\"}]}",
                "{\"inputs\":[{\"name\":\"a\",\"type\":\"select\"}]}",
                "{\"inputs\":[{\"name\":\"a\",\"type\":\"select\",\"options\":[]}]}",
                "{\"inputs\":[{\"name\":\"a\",\"type\":\"select\",\"options\":[{\"value\":\"x\"},{\"value\":\"x\"}]}]}",
                "{\"inputs\":[{\"name\":\"a\",\"maxLength\":2,\"minLength\":3}]}",
                "{\"inputs\":[{\"name\":\"a\",\"value\":1}]}",
                "{\"buttons\":[]}",
                "{\"buttons\":[{\"id\":\"a\",\"label\":\"A\"},{\"id\":\"a\",\"label\":\"B\"}]}",
                "{\"buttons\":[{\"id\":\"a\",\"label\":\"\"}]}",
                "{\"buttons\":[{\"id\":\"a\",\"label\":\"A\"},{\"id\":\"b\",\"label\":\"B\"},"
                        + "{\"id\":\"c\",\"label\":\"C\"},{\"id\":\"d\",\"label\":\"D\"}]}",
                "{\"buttons\":[{\"id\":\"a\",\"label\":\"A\",\"close\":false}]}",
                "{\"buttons\":[{\"id\":\"a\",\"label\":\"A\",\"validate\":[\"missing\"]}]}",
                "{\"qrcodeSize\":0}",
                "{\"qrcodeSize\":221}",
                "{\"qrcode\":1}",
                "{\"image\":\"https://example.com/a.png\"}",
                "{\"image\":\"data:image/png;base64,AAAA\",\"cancelable\":\"yes\"}"
        };
        for (String options : bad) {
            CompletableFuture<String> result = f.service.dialog(options, null);
            check("invalid: " + abbreviate(options), failedWith(result, SpiderHostException.INVALID_OPTIONS));
        }
        check("nothing presented for invalid", f.presenter.presentedCount() == 0);
        check("no pending sessions", f.service.pendingCount() == 0);
        f.shutdown();
    }

    // ------------------------------------------------------------------ submit

    private static void testValidation() throws Exception {
        Fixture f = new Fixture();
        String options = "{\"message\":\"m\",\"inputs\":[{\"name\":\"a\",\"label\":\"A\",\"required\":true,"
                + "\"minLength\":2,\"maxLength\":4}]}";
        CompletableFuture<String> result = f.service.dialog(options, null);
        SpiderDialogSession session = f.presenter.lastPresented();
        session.submit("ok", Collections.singletonMap("a", " "));
        check("blank required keeps open", !result.isDone());
        JsonObject snapshot = session.snapshot();
        JsonObject field = snapshot.getAsJsonArray("inputs").get(0).getAsJsonObject();
        check("required error code", field.has("error")
                && "required".equals(field.getAsJsonObject("error").get("code").getAsString()));
        check("value kept", " ".equals(field.get("value").getAsString()));
        check("refresh fired", f.presenter.refreshedCount() >= 1);

        session.submit("ok", Collections.singletonMap("a", "x"));
        field = session.snapshot().getAsJsonArray("inputs").get(0).getAsJsonObject();
        check("min_length error code", "min_length".equals(field.getAsJsonObject("error").get("code").getAsString()));

        session.submit("ok", Collections.singletonMap("a", "toolong"));
        field = session.snapshot().getAsJsonArray("inputs").get(0).getAsJsonObject();
        check("max_length error code", "max_length".equals(field.getAsJsonObject("error").get("code").getAsString()));
        check("still open", !result.isDone());

        session.submit("ok", Collections.singletonMap("a", "abc"));
        JsonObject event = JsonParser.parseString(result.get(1, TimeUnit.SECONDS)).getAsJsonObject();
        check("values echoed", "abc".equals(event.getAsJsonObject("values").get("a").getAsString()));
        f.shutdown();
    }

    private static void testUnknownValue() throws Exception {
        Fixture f = new Fixture();
        String options = "{\"inputs\":[{\"name\":\"s\",\"type\":\"select\",\"options\":[{\"value\":\"a\"}]}]}";
        CompletableFuture<String> result = f.service.dialog(options, null);
        SpiderDialogSession session = f.presenter.lastPresented();
        session.submit("ok", Collections.singletonMap("s", "zzz"));
        check("unknown select value fails SUBMIT_INVALID", failedWith(result, SpiderHostException.SUBMIT_INVALID));
        check("dismissed after error", f.presenter.dismissedCount() == 1);
        check("no pending after error", f.service.pendingCount() == 0);
        f.shutdown();
    }

    private static void testValues() throws Exception {
        Fixture f = new Fixture();
        String options = "{\"inputs\":["
                + "{\"name\":\"s\",\"type\":\"select\",\"options\":[{\"value\":\"a\",\"label\":\"A\"},{\"value\":\"b\"}]},"
                + "{\"name\":\"m\",\"type\":\"multiselect\",\"options\":[{\"value\":\"x\"},{\"value\":\"y\"},{\"value\":\"z\"}]},"
                + "{\"name\":\"n\",\"value\":\"12\"}]}";
        CompletableFuture<String> result = f.service.dialog(options, null);
        SpiderDialogSession session = f.presenter.lastPresented();
        JsonArray inputs = session.snapshot().getAsJsonArray("inputs");
        check("select initial empty", "".equals(inputs.get(0).getAsJsonObject().get("value").getAsString()));
        check("select has choices", inputs.get(0).getAsJsonObject().getAsJsonArray("choices").size() == 2);
        check("multiselect empty array", inputs.get(1).getAsJsonObject().getAsJsonArray("value").size() == 0);
        check("number initial", "12".equals(inputs.get(2).getAsJsonObject().get("value").getAsString()));

        Map<String, Object> values = new LinkedHashMap<>();
        values.put("s", "b");
        values.put("m", Arrays.asList("z", "x"));
        values.put("n", "99");
        session.submit("ok", values);
        JsonObject event = JsonParser.parseString(result.get(1, TimeUnit.SECONDS)).getAsJsonObject();
        check("select echoed", "b".equals(event.getAsJsonObject("values").get("s").getAsString()));
        JsonArray multiple = event.getAsJsonObject("values").getAsJsonArray("m");
        check("multiselect order normalized", multiple.size() == 2
                && "x".equals(multiple.get(0).getAsString())
                && "z".equals(multiple.get(1).getAsString()));
        f.shutdown();
    }

    // ------------------------------------------------------------------ callback

    private static void testCallbackFlow() throws Exception {
        Fixture f = new Fixture();
        AtomicReference<String> seen = new AtomicReference<>();
        AtomicReference<String> thread = new AtomicReference<>();
        CompletableFuture<String> update = new CompletableFuture<>();
        Function<String, CompletableFuture<String>> callback = event -> {
            seen.set(event);
            thread.set(Thread.currentThread().getName());
            return update;
        };
        String options = "{\"message\":\"first\",\"inputs\":[{\"name\":\"a\",\"value\":\"v1\"}],"
                + "\"buttons\":[{\"id\":\"go\",\"label\":\"Go\",\"close\":false},"
                + "{\"id\":\"cancel\",\"label\":\"Cancel\",\"close\":true}]}";
        CompletableFuture<String> result = f.service.dialog(options, callback);
        check("callback dialog presented", f.presenter.presentedCount() == 1);
        SpiderDialogSession session = f.presenter.lastPresented();
        check("not default buttons", !session.snapshot().get("defaultButtons").getAsBoolean());
        session.submit("go", Collections.singletonMap("a", "v2"));
        check("result pending while callback runs", !result.isDone());
        CountDownLatch called = new CountDownLatch(1);
        for (int i = 0; i < 100 && seen.get() == null; i++) Thread.sleep(20);
        check("callback invoked off main caller thread", seen.get() != null
                && !"main".equals(thread.get()) && thread.get().startsWith("spider-dialog-action"));
        JsonObject event = JsonParser.parseString(seen.get()).getAsJsonObject();
        check("callback sees button", "go".equals(event.get("button").getAsString()));
        check("callback sees submitted value", "v2".equals(event.getAsJsonObject("values").get("a").getAsString()));
        JsonObject busy = session.snapshot();
        check("busy true", busy.get("busy").getAsBoolean());
        check("activeButton set", "go".equals(busy.get("activeButton").getAsString()));
        check("inputs disabled while busy", !busy.getAsJsonArray("inputs").get(0).getAsJsonObject().get("enabled").getAsBoolean());
        check("buttons disabled while busy", !busy.getAsJsonArray("buttons").get(0).getAsJsonObject().get("enabled").getAsBoolean());
        session.submit("go", Collections.singletonMap("a", "ignored"));
        Thread.sleep(80);
        check("submit ignored while busy", seen.get() != null && "v2".equals(
                JsonParser.parseString(seen.get()).getAsJsonObject().getAsJsonObject("values").get("a").getAsString()));
        update.complete("{\"message\":\"second\",\"values\":{\"a\":\"v3\"},\"buttons\":[{\"id\":\"cancel\",\"enabled\":false}],\"close\":true}");
        JsonObject finalEvent = JsonParser.parseString(result.get(1, TimeUnit.SECONDS)).getAsJsonObject();
        check("completes with inputEvent", "go".equals(finalEvent.get("button").getAsString()));
        check("values from session state", "v3".equals(finalEvent.getAsJsonObject("values").get("a").getAsString()));
        check("dismissed once", f.presenter.dismissedCount() == 1);
        check("no pending", f.service.pendingCount() == 0);
        check("callback latch unused", called.getCount() == 1);
        f.shutdown();
    }

    private static void testNullUpdate() throws Exception {
        Fixture f = new Fixture();
        AtomicInteger actions = new AtomicInteger();
        Function<String, CompletableFuture<String>> callback = event -> {
            actions.incrementAndGet();
            String second = "{\"message\":\"after\",\"close\":true}";
            return CompletableFuture.completedFuture(second);
        };
        String options = "{\"message\":\"m\",\"buttons\":[{\"id\":\"go\",\"label\":\"Go\",\"close\":false}]}";
        CompletableFuture<String> result = f.service.dialog(options, callback);
        SpiderDialogSession session = f.presenter.lastPresented();
        session.submit("go", null);
        JsonObject event = JsonParser.parseString(result.get(1, TimeUnit.SECONDS)).getAsJsonObject();
        check("second action closes", actions.get() == 1 && "go".equals(event.get("button").getAsString()));

        // separate session: callback returns null update (meaning "{}") and button.close=false => stays open.
        Function<String, CompletableFuture<String>> nullUpdate = ignored -> CompletableFuture.completedFuture(null);
        CompletableFuture<String> open = f.service.dialog(options, nullUpdate);
        SpiderDialogSession s2 = f.presenter.lastPresented();
        s2.submit("go", null);
        Thread.sleep(150);
        check("empty update keeps open when close:false", !open.isDone() && !s2.isFinished());
        check("busy cleared after update", !s2.snapshot().get("busy").getAsBoolean());
        s2.submit("nope", null);
        check("unknown button ignored", !open.isDone());
        s2.cancelByOwner();
        check("owner cancel finishes silently", !open.isDone(), true);
        f.shutdown();
    }

    private static void testCallbackErrors() throws Exception {
        String options = "{\"buttons\":[{\"id\":\"go\",\"label\":\"Go\",\"close\":false}]}";
        Fixture f = new Fixture();
        CompletableFuture<String> thrown = f.service.dialog(options, event -> {
            throw new IllegalStateException("boom");
        });
        f.presenter.lastPresented().submit("go", null);
        check("throwing callback -> CALLBACK_FAILED", failedWith(thrown, SpiderHostException.CALLBACK_FAILED));

        CompletableFuture<String> nullFuture = f.service.dialog(options, event -> null);
        f.presenter.lastPresented().submit("go", null);
        check("null future -> CALLBACK_FAILED", failedWith(nullFuture, SpiderHostException.CALLBACK_FAILED));

        CompletableFuture<String> badJson = f.service.dialog(options, event -> CompletableFuture.completedFuture("[1]"));
        f.presenter.lastPresented().submit("go", null);
        check("non-object update -> CALLBACK_INVALID", failedWith(badJson, SpiderHostException.CALLBACK_INVALID));

        CompletableFuture<String> textJson = f.service.dialog(options, event -> CompletableFuture.completedFuture("\"str\""));
        f.presenter.lastPresented().submit("go", null);
        check("non-json update -> CALLBACK_INVALID", failedWith(textJson, SpiderHostException.CALLBACK_INVALID));

        CompletableFuture<String> failed = f.service.dialog(options, event -> {
            CompletableFuture<String> fut = new CompletableFuture<>();
            fut.completeExceptionally(new IllegalStateException("rejected"));
            return fut;
        });
        f.presenter.lastPresented().submit("go", null);
        check("failed future -> CALLBACK_FAILED", failedWith(failed, SpiderHostException.CALLBACK_FAILED));

        CompletableFuture<String> typed = f.service.dialog(options, event -> {
            CompletableFuture<String> fut = new CompletableFuture<>();
            fut.completeExceptionally(new SpiderHostException(SpiderHostException.TIMEOUT, "from callback"));
            return fut;
        });
        f.presenter.lastPresented().submit("go", null);
        check("typed failure preserves code", failedWith(typed, SpiderHostException.TIMEOUT));
        check("all callback failures dismissed", f.presenter.dismissedCount() == 6);
        f.shutdown();
    }

    private static void testCustomErrors() throws Exception {
        Fixture f = new Fixture();
        CompletableFuture<String> first = CompletableFuture.completedFuture("{\"errors\":{\"a\":\"bad code\"}}");
        CompletableFuture<String> second = CompletableFuture.completedFuture("{\"close\":true}");
        AtomicInteger calls = new AtomicInteger();
        Function<String, CompletableFuture<String>> callback = event ->
                calls.getAndIncrement() == 0 ? first : second;
        String options = "{\"inputs\":[{\"name\":\"a\"}],\"buttons\":[{\"id\":\"go\",\"label\":\"Go\",\"close\":true}]}";
        CompletableFuture<String> result = f.service.dialog(options, callback);
        SpiderDialogSession session = f.presenter.lastPresented();
        session.submit("go", Collections.singletonMap("a", "x"));
        waitUntil(() -> session.snapshot().get("busy").isJsonPrimitive()
                && !session.snapshot().get("busy").getAsBoolean(), 2000);
        check("dialog still open after errors patch", !result.isDone());
        JsonObject error = session.snapshot().getAsJsonArray("inputs").get(0).getAsJsonObject()
                .getAsJsonObject("error");
        check("custom error exposed", "custom".equals(error.get("code").getAsString())
                && "bad code".equals(error.get("message").getAsString()));
        session.submit("go", Collections.singletonMap("a", "y"));
        check("second action closes", "go".equals(
                JsonParser.parseString(result.get(1, TimeUnit.SECONDS)).getAsJsonObject().get("button").getAsString()));
        check("two callback invocations", calls.get() == 2);
        f.shutdown();
    }

    // ------------------------------------------------------------------ service

    private static void testUnavailable() throws Exception {
        Fixture f = new Fixture();
        SpiderHostService service = f.service;
        service.detachPresenter(f.presenter);
        CompletableFuture<String> result = service.dialog("{}", null);
        check("dialog unavailable code", failedWith(result, SpiderHostException.UNAVAILABLE));
        OpenWebResult open = service.openWeb("{\"url\":\"https://example.com\"}");
        check("openWeb no activity code", !open.isOk()
                && SpiderHostException.OPENWEB_NO_ACTIVITY.equals(open.getCode()));
        f.presenter.available = false;
        service.setPresenter(f.presenter);
        result = service.dialog("{}", null);
        check("unavailable when presenter reports unavailable", failedWith(result, SpiderHostException.UNAVAILABLE));
        open = service.openWeb("{\"url\":\"https://example.com\"}");
        check("openWeb no activity when unavailable", !open.isOk()
                && SpiderHostException.OPENWEB_NO_ACTIVITY.equals(open.getCode()));
        f.shutdown();
    }

    private static void testTimeout() throws Exception {
        Fixture f = new Fixture(120);
        CompletableFuture<String> result = f.service.dialog("{\"message\":\"slow\"}", null);
        long start = System.nanoTime();
        check("timeout code", failedWith(result, SpiderHostException.TIMEOUT, 3000));
        long elapsed = TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - start);
        check("timeout fired promptly", elapsed >= 80 && elapsed < 2500);
        waitUntil(() -> f.service.pendingCount() == 0, 2000);
        check("timed-out session removed", f.service.pendingCount() == 0);
        check("timed-out session dismissed", f.presenter.dismissedCount() == 1);
        f.shutdown();
    }

    private static void testDetach() throws Exception {
        Fixture f = new Fixture();
        CompletableFuture<String> a = f.service.dialog("{\"message\":\"a\"}", null);
        CompletableFuture<String> b = f.service.dialog("{\"message\":\"b\"}", null);
        check("two pending", f.service.pendingCount() == 2);
        f.service.detachPresenter(f.presenter);
        check("a cancelled", failedWith(a, SpiderHostException.LIFECYCLE_CANCELLED));
        check("b cancelled", failedWith(b, SpiderHostException.LIFECYCLE_CANCELLED));
        waitUntil(() -> f.service.pendingCount() == 0, 2000);
        check("pending cleared", f.service.pendingCount() == 0);
        check("both dismissed", f.presenter.dismissedCount() == 2);

        // stale detach must not detach the new presenter
        Fixture g = new Fixture();
        g.service.setPresenter(g.presenter);
        Fixture old = new Fixture();
        g.service.detachPresenter(old.presenter);
        check("stale detach keeps presenter", g.service.getPresenter() == g.presenter);
        CompletableFuture<String> c = g.service.dialog("{}", null);
        check("new session presented", g.presenter.presentedCount() == 1);
        g.presenter.lastPresented().dismissByUser();
        check("new session completes null", c.get(1, TimeUnit.SECONDS) == null);
        g.shutdown();
    }

    private static void testOwnerCancel() throws Exception {
        Fixture f = new Fixture();
        CompletableFuture<String> result = f.service.dialog("{}", null);
        check("pending before cancel", f.service.pendingCount() == 1);
        check("cancel accepted", result.cancel(true));
        check("pending removed after cancel", f.service.pendingCount() == 0);
        waitUntil(() -> f.presenter.dismissedCount() == 1, 2000);
        check("dismissed after cancel", f.presenter.dismissedCount() == 1);

        // owner cancel while callback is in-flight must cancel the action future
        CompletableFuture<String> action = new CompletableFuture<>();
        CompletableFuture<String> pending = f.service.dialog(
                "{\"buttons\":[{\"id\":\"go\",\"label\":\"Go\",\"close\":false}]}", event -> action);
        f.presenter.lastPresented().submit("go", null);
        waitUntil(() -> f.presenter.lastPresented().isBusy(), 2000);
        pending.cancel(true);
        waitUntil(action::isCancelled, 2000);
        check("in-flight callback future cancelled", action.isCancelled());
        check("pending cleared", f.service.pendingCount() == 0);
        f.shutdown();
    }

    private static void testUserDismiss() throws Exception {
        Fixture f = new Fixture();
        CompletableFuture<String> result = f.service.dialog("{}", null);
        SpiderDialogSession session = f.presenter.lastPresented();
        session.dismissByUser();
        check("user dismiss completes null", result.get(1, TimeUnit.SECONDS) == null);
        check("finished", session.isFinished());
        check("dismissed", f.presenter.dismissedCount() == 1);
        check("pending cleared", f.service.pendingCount() == 0);
        // second dismiss is harmless
        session.dismissByUser();
        check("double dismiss ignored", f.presenter.dismissedCount() == 1);
        f.shutdown();
    }

    private static void testPresenterFailures() throws Exception {
        Fixture f = new Fixture();
        f.presenter.failPresent = true;
        CompletableFuture<String> result = f.service.dialog("{}", null);
        check("present throw -> PRESENTER_FAILED", failedWith(result, SpiderHostException.PRESENTER_FAILED));
        waitUntil(() -> f.service.pendingCount() == 0, 2000);
        check("failed present removed", f.service.pendingCount() == 0);
        f.presenter.failPresent = false;
        f.presenter.failRefresh = true;
        CompletableFuture<String> result2 = f.service.dialog(
                "{\"inputs\":[{\"name\":\"a\",\"required\":true}]}", null);
        SpiderDialogSession session = f.presenter.lastPresented();
        session.submit("ok", null); // validation refresh triggers listener -> PRESENTER_FAILED
        check("refresh throw -> PRESENTER_FAILED", failedWith(result2, SpiderHostException.PRESENTER_FAILED));
        waitUntil(() -> f.service.pendingCount() == 0, 2000);
        f.presenter.failRefresh = false;

        f.presenter.openWebNull = true;
        OpenWebResult none = f.service.openWeb("{\"url\":\"https://example.com\"}");
        check("null presenter openWeb -> OPENWEB_NO_HANDLER", !none.isOk()
                && SpiderHostException.OPENWEB_NO_HANDLER.equals(none.getCode()));
        f.presenter.openWebNull = false;
        f.presenter.failOpenWeb = true;
        OpenWebResult failed = f.service.openWeb("{\"url\":\"https://example.com\"}");
        check("throwing presenter openWeb -> PRESENTER_FAILED", !failed.isOk()
                && SpiderHostException.PRESENTER_FAILED.equals(failed.getCode()));
        f.presenter.failOpenWeb = false;
        OpenWebResult ok = f.service.openWeb("{\"url\":\"https://example.com\"}");
        check("presenter openWeb success passthrough", ok.isOk());
        OpenWebResult invalid = f.service.openWeb("{\"url\":\"ftp://x\"}");
        check("invalid openWeb options code", !invalid.isOk()
                && SpiderHostException.OPENWEB_INVALID.equals(invalid.getCode()));
        f.shutdown();
    }

    private static void testConcurrent() throws Exception {
        Fixture f = new Fixture();
        CompletableFuture<String> a = f.service.dialog(
                "{\"message\":\"A\",\"inputs\":[{\"name\":\"x\",\"required\":true}]}", null);
        CompletableFuture<String> b = f.service.dialog(
                "{\"message\":\"B\",\"inputs\":[{\"name\":\"x\",\"required\":true}]}", null);
        check("two presented", f.presenter.presentedCount() == 2);
        check("two pending", f.service.pendingCount() == 2);
        SpiderDialogSession sa = f.presenter.presented.get(0);
        SpiderDialogSession sb = f.presenter.presented.get(1);
        check("distinct ids", !sa.getId().equals(sb.getId()));
        sa.submit("ok", Collections.singletonMap("x", "fromA"));
        check("A completed", "fromA".equals(JsonParser.parseString(a.get(1, TimeUnit.SECONDS))
                .getAsJsonObject().getAsJsonObject("values").get("x").getAsString()));
        check("B still pending", !b.isDone() && f.service.pendingCount() == 1);
        sb.submit("ok", Collections.singletonMap("x", "fromB"));
        check("B completed", "fromB".equals(JsonParser.parseString(b.get(1, TimeUnit.SECONDS))
                .getAsJsonObject().getAsJsonObject("values").get("x").getAsString()));
        check("both dismissed", f.presenter.dismissedCount() == 2);
        f.shutdown();
    }

    private static void testDisabledButton() throws Exception {
        Fixture f = new Fixture();
        CompletableFuture<String> result = f.service.dialog(
                "{\"buttons\":[{\"id\":\"go\",\"label\":\"Go\",\"enabled\":false}]}", null);
        SpiderDialogSession session = f.presenter.lastPresented();
        check("button snapshot disabled", !session.snapshot().getAsJsonArray("buttons").get(0)
                .getAsJsonObject().get("enabled").getAsBoolean());
        session.submit("go", null);
        check("disabled submit ignored", !result.isDone());
        session.dismissByUser();
        check("can dismiss", result.get(1, TimeUnit.SECONDS) == null);
        f.shutdown();
    }

    private static void testOpenWeb() throws Exception {
        Fixture f = new Fixture();
        OpenWebResult ok = f.service.openWeb(
                "{\"url\":\"https://example.com/a\",\"cookie\":[{\"url\":\"https://example.com\",\"keys\":[\"k\"]}]}");
        check("ok=accepted", ok.isOk());
        check("presenter received options", f.presenter.openWebCalls.get() == 1
                && f.presenter.lastOpenWeb.getUrl().equals("https://example.com/a")
                && f.presenter.lastOpenWeb.hasCookies());
        f.shutdown();
    }

    // ------------------------------------------------------------------ helpers

    private static final class Fixture {
        final ScheduledExecutorService scheduler = Executors.newSingleThreadScheduledExecutor(r -> {
            Thread t = new Thread(r, "spider-host-test-timer");
            t.setDaemon(true);
            return t;
        });
        final SpiderHostService service;
        final FakePresenter presenter = new FakePresenter();

        Fixture() {
            this(5000);
        }

        Fixture(long timeoutMs) {
            this.service = new SpiderHostService(timeoutMs, scheduler);
            this.service.setPresenter(presenter);
        }

        void shutdown() {
            service.shutdown();
            scheduler.shutdownNow();
        }
    }

    private static final class FakePresenter implements SpiderHostPresenter {
        volatile boolean available = true;
        volatile boolean failPresent, failRefresh, failOpenWeb, openWebNull;
        final List<SpiderDialogSession> presented = Collections.synchronizedList(new ArrayList<>());
        final List<SpiderDialogSession> refreshed = Collections.synchronizedList(new ArrayList<>());
        final List<SpiderDialogSession> dismissed = Collections.synchronizedList(new ArrayList<>());
        final AtomicInteger openWebCalls = new AtomicInteger();
        volatile SpiderWebOptions lastOpenWeb;

        @Override public boolean isAvailable() { return available; }

        @Override public void present(SpiderDialogSession session) {
            if (failPresent) throw new IllegalStateException("present failed");
            presented.add(session);
        }

        @Override public void refresh(SpiderDialogSession session) {
            if (failRefresh) throw new IllegalStateException("refresh failed");
            refreshed.add(session);
        }

        @Override public void dismiss(SpiderDialogSession session) { dismissed.add(session); }

        @Override public OpenWebResult openWeb(SpiderWebOptions options) {
            openWebCalls.incrementAndGet();
            lastOpenWeb = options;
            if (failOpenWeb) throw new IllegalStateException("open failed");
            if (openWebNull) return null;
            return OpenWebResult.success();
        }

        SpiderDialogSession lastPresented() { return presented.get(presented.size() - 1); }
        int presentedCount() { return presented.size(); }
        int refreshedCount() { return refreshed.size(); }
        int dismissedCount() { return dismissed.size(); }
    }

    private interface Body { void run() throws Exception; }

    private static void run(String name, Body body) {
        System.out.println("== " + name);
        try { body.run(); } catch (Throwable error) {
            failed++;
            System.out.println("FAIL " + name + " threw " + error);
            error.printStackTrace(System.out);
        }
    }

    private static void check(String name, boolean condition) {
        check(name, condition, true);
    }

    private static void check(String name, boolean condition, boolean expected) {
        if (condition == expected) {
            PASSED.add(name);
            System.out.println("  ok   " + name);
        } else {
            failed++;
            System.out.println("  FAIL " + name);
        }
    }

    private static boolean failedWith(CompletableFuture<String> result, String code) throws Exception {
        return failedWith(result, code, 3000);
    }

    private static boolean failedWith(CompletableFuture<String> result, String code, long timeoutMs) throws Exception {
        try {
            String value = result.get(timeoutMs, TimeUnit.MILLISECONDS);
            System.out.println("    expected failure " + code + " but completed with " + value);
            return false;
        } catch (ExecutionException error) {
            String actual = SpiderHostException.codeOf(error.getCause());
            if (!code.equals(actual)) System.out.println("    expected " + code + " got " + actual);
            return code.equals(actual);
        } catch (java.util.concurrent.TimeoutException timeout) {
            System.out.println("    timed out waiting for " + code);
            return false;
        } catch (java.util.concurrent.CancellationException cancelled) {
            System.out.println("    cancelled instead of " + code);
            return false;
        }
    }

    private interface Condition { boolean ok(); }

    private static void waitUntil(Condition condition, long timeoutMs) throws InterruptedException {
        long deadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(timeoutMs);
        while (System.nanoTime() < deadline && !condition.ok()) Thread.sleep(10);
    }

    private static String abbreviate(String value) {
        if (value == null) return "null";
        return value.length() <= 48 ? value : value.substring(0, 45) + "...";
    }
}
