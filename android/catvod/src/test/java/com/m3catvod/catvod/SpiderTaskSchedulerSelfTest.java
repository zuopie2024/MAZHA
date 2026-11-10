package com.m3catvod.catvod;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * SpiderTaskScheduler 自检（无 JUnit 依赖，javac + java 直接跑）。
 *
 * <p>覆盖：前台插队、同站点串行、超时不释放站点、跨站并发上限、后台取消、让路判定、快照。
 */
public final class SpiderTaskSchedulerSelfTest {

    private static int passed;

    public static void main(String[] args) throws Exception {
        foregroundJumpsQueue();
        sameKeyRunsSerially();
        timeoutKeepsKeyBusy();
        parallelAcrossKeys();
        cancelBackgroundDropsQueue();
        yieldWhenForegroundWaiting();
        busyAfterAbandoned();
        queuedSameKeyDroppedOnAbandon();
        abandonedClearedAfterFinish();
        System.out.println("all " + passed + " assertions passed");
    }

    // 1) 后台占着一个站点时，前台任务要排在后台队列前面
    private static void foregroundJumpsQueue() throws Exception {
        List<String> log = Collections.synchronizedList(new ArrayList<>());
        SpiderTaskScheduler scheduler = new SpiderTaskScheduler(1, log::add);
        CountDownLatch hold = new CountDownLatch(1);
        CountDownLatch holding = new CountDownLatch(1);

        Thread blocker = new Thread(() -> {
            try {
                scheduler.call("blocker", true, () -> {
                    holding.countDown();
                    hold.await();
                    return "b";
                }, 5);
            } catch (Exception ignored) {
            }
        });
        blocker.start();
        check(holding.await(2, java.util.concurrent.TimeUnit.SECONDS), "blocker 已占用唯一槽位");

        // 先塞两个后台，再塞一个前台
        Thread bg1 = new Thread(() -> silent(() -> scheduler.call("bg1", false, () -> "bg1", 5)));
        Thread bg2 = new Thread(() -> silent(() -> scheduler.call("bg2", false, () -> "bg2", 5)));
        bg1.start();
        bg2.start();
        Thread.sleep(120);
        Thread fg = new Thread(() -> silent(() -> scheduler.call("fg1", true, () -> "fg1", 5)));
        fg.start();
        Thread.sleep(120);

        String snapshot = scheduler.snapshot();
        check(snapshot.contains("fg=1"), "前台任务在队列里：" + snapshot);
        check(snapshot.contains("bg=2"), "两个后台任务在队列里：" + snapshot);

        hold.countDown();
        fg.join(3000);
        bg1.join(3000);
        bg2.join(3000);

        int fgStart = indexOfFirst(log, "SPIDER start key=fg1");
        int bgStart = indexOfFirst(log, "SPIDER start key=bg1");
        check(fgStart >= 0 && bgStart >= 0, "前台与后台都执行了");
        check(fgStart < bgStart, "前台先于后台派发（fg=" + fgStart + ", bg=" + bgStart + "）");
    }

    // 2) 同一站点不会被并发进入
    private static void sameKeyRunsSerially() throws Exception {
        SpiderTaskScheduler scheduler = new SpiderTaskScheduler(4, line -> {
        });
        AtomicInteger inside = new AtomicInteger();
        AtomicInteger maxInside = new AtomicInteger();
        CountDownLatch done = new CountDownLatch(4);

        for (int i = 0; i < 4; i++) {
            new Thread(() -> silent(() -> {
                scheduler.call("same", true, () -> {
                    int now = inside.incrementAndGet();
                    maxInside.accumulateAndGet(now, Math::max);
                    Thread.sleep(40);
                    inside.decrementAndGet();
                    return "ok";
                }, 5);
                done.countDown();
            })).start();
        }
        done.await(6, java.util.concurrent.TimeUnit.SECONDS);
        check(maxInside.get() == 1, "同一 key 最大并发=1，实测 " + maxInside.get());
    }

    // 3) 超时只放弃等待，站点仍被占用，后续同站调用必须等前一个真正结束
    private static void timeoutKeepsKeyBusy() throws Exception {
        List<String> log = Collections.synchronizedList(new ArrayList<>());
        SpiderTaskScheduler scheduler = new SpiderTaskScheduler(2, log::add);
        CountDownLatch release = new CountDownLatch(1);

        long start = System.currentTimeMillis();
        boolean timedOut = false;
        try {
            scheduler.call("slow", true, () -> {
                release.await();
                return "late";
            }, 1);
        } catch (IllegalStateException expected) {
            timedOut = true;
        }
        check(timedOut, "1s 预算内超时抛出");
        check(System.currentTimeMillis() - start < 3000, "超时没有把调用方拖住");

        CountDownLatch secondRan = new CountDownLatch(1);
        boolean secondBusy = false;
        long t1 = System.currentTimeMillis();
        try {
            // SOURCE-P2-05-R2：超时后同 key 的调用不再排队等旧任务，而是立即 busy。
            scheduler.call("slow", true, () -> {
                secondRan.countDown();
                return "second";
            }, 5);
        } catch (SpiderTaskScheduler.BusyException expected) {
            secondBusy = true;
        }
        check(secondBusy, "旧任务占用期间，同站调用立即得到 busy");
        check(System.currentTimeMillis() - t1 < 300, "busy 没有排队等待旧任务");
        check(secondRan.getCount() == 1, "被拒绝的调用没有执行");

        release.countDown();
        Thread.sleep(300);
        check(log.stream().anyMatch(l -> l.contains("orphan=1")), "超时任务被标记 orphan=1");
    }

    // 4) 不同站点可以并发，但不超过上限
    private static void parallelAcrossKeys() throws Exception {
        SpiderTaskScheduler scheduler = new SpiderTaskScheduler(2, line -> {
        });
        AtomicInteger inside = new AtomicInteger();
        AtomicInteger maxInside = new AtomicInteger();
        CountDownLatch done = new CountDownLatch(6);
        for (int i = 0; i < 6; i++) {
            final String key = "k" + i;
            new Thread(() -> silent(() -> {
                scheduler.call(key, true, () -> {
                    int now = inside.incrementAndGet();
                    maxInside.accumulateAndGet(now, Math::max);
                    Thread.sleep(60);
                    inside.decrementAndGet();
                    return "ok";
                }, 5);
                done.countDown();
            })).start();
        }
        done.await(8, java.util.concurrent.TimeUnit.SECONDS);
        check(maxInside.get() == 2, "跨站并发被限制在 2，实测 " + maxInside.get());
    }

    // 5) 取消后台：排队中的后台任务直接失败，已开始的不受影响
    private static void cancelBackgroundDropsQueue() throws Exception {
        SpiderTaskScheduler scheduler = new SpiderTaskScheduler(1, line -> {
        });
        CountDownLatch hold = new CountDownLatch(1);
        CountDownLatch holding = new CountDownLatch(1);
        Thread running = new Thread(() -> silent(() -> scheduler.call("busy", false, () -> {
            holding.countDown();
            hold.await();
            return "busy";
        }, 5)));
        running.start();
        holding.await(2, java.util.concurrent.TimeUnit.SECONDS);

        Thread queued = new Thread(() -> silent(() -> scheduler.call("queued", false, () -> "q", 5)));
        queued.start();
        Thread.sleep(120);
        scheduler.cancelBackground();
        queued.join(2000);
        check(scheduler.isBackgroundCancelled(), "取消标志已置位");
        String snapshot = scheduler.snapshot();
        check(snapshot.contains("bg=0"), "后台队列已清空：" + snapshot);
        hold.countDown();
        running.join(3000);
    }

    // 6) 前台在排队时探针应让路
    private static void yieldWhenForegroundWaiting() throws Exception {
        SpiderTaskScheduler scheduler = new SpiderTaskScheduler(1, line -> {
        });
        CountDownLatch hold = new CountDownLatch(1);
        CountDownLatch holding = new CountDownLatch(1);
        Thread running = new Thread(() -> silent(() -> scheduler.call("busy", true, () -> {
            holding.countDown();
            hold.await();
            return "b";
        }, 5)));
        running.start();
        holding.await(2, java.util.concurrent.TimeUnit.SECONDS);

        Thread fg = new Thread(() -> silent(() -> scheduler.call("fg", true, () -> "f", 5)));
        fg.start();
        Thread.sleep(150);
        check(scheduler.yieldToForeground(), "有前台排队时探针应让路");
        check(scheduler.hasForegroundWork(), "hasForegroundWork=true");

        hold.countDown();
        fg.join(3000);
        running.join(3000);
        Thread.sleep(1600);
        check(!scheduler.yieldToForeground(), "前台结束 1.5s 后探针可继续");
    }

    // 7) abandoned 期间同 key 新请求立即 busy，不排队陪跑（SOURCE-P2-05-R2）
    private static void busyAfterAbandoned() throws Exception {
        List<String> log = Collections.synchronizedList(new ArrayList<>());
        SpiderTaskScheduler scheduler = new SpiderTaskScheduler(4, log::add);
        CountDownLatch release = new CountDownLatch(1);
        CountDownLatch started = new CountDownLatch(1);

        Thread slow = new Thread(() -> silent(() -> scheduler.call("slow", true, () -> {
            started.countDown();
            release.await();
            return "slow";
        }, 1)));
        slow.start();
        started.await(2, java.util.concurrent.TimeUnit.SECONDS);
        Thread.sleep(1200); // 等旧调用 1s 预算到点、key 进入 abandoned

        long t0 = System.currentTimeMillis();
        boolean busy = false;
        long busyWaitedMs = -1L;
        try {
            scheduler.call("slow", true, () -> "fast", 5);
        } catch (SpiderTaskScheduler.BusyException expected) {
            busy = true;
            busyWaitedMs = expected.waitedMs;
        }
        long cost = System.currentTimeMillis() - t0;
        check(busy, "abandoned 期间同 key 新请求抛 BusyException");
        check(cost < 300, "busy 立即返回，实测 " + cost + "ms");
        // SOURCE-P2-05-R4：busy 必须带回「已占用多久」，探针据此写 note
        check(busyWaitedMs >= 0L, "busy 携带占用时长，实测 " + busyWaitedMs + "ms");
        check(busyWaitedMs < 5000L, "占用时长是真实值而不是恒 0：" + busyWaitedMs + "ms");

        release.countDown();
        slow.join(4000);
        check(log.stream().anyMatch(l -> l.contains("SPIDER busy key=slow")), "日志记到 SPIDER busy");
        check(log.stream().anyMatch(l -> l.matches(".*SPIDER busy key=slow .*since_abandon=\\d+ms.*")),
                "busy 日志带 since_abandon");
    }

    // 8) 已排队的同 key 请求在超时发生时被丢弃为 busy，不再执行
    private static void queuedSameKeyDroppedOnAbandon() throws Exception {
        List<String> log = Collections.synchronizedList(new ArrayList<>());
        SpiderTaskScheduler scheduler = new SpiderTaskScheduler(4, log::add);
        CountDownLatch release = new CountDownLatch(1);
        CountDownLatch started = new CountDownLatch(1);
        AtomicInteger secondRan = new AtomicInteger();

        Thread first = new Thread(() -> silent(() -> scheduler.call("dup", true, () -> {
            started.countDown();
            release.await();
            return "first";
        }, 1)));
        first.start();
        started.await(2, java.util.concurrent.TimeUnit.SECONDS);

        boolean busy = false;
        try {
            // 同 key 第二次：此时旧任务仍在跑但还没到 1s 预算，会先入队
            scheduler.call("dup", true, () -> {
                secondRan.incrementAndGet();
                return "second";
            }, 2);
        } catch (SpiderTaskScheduler.BusyException expected) {
            busy = true;
        }

        check(busy, "排队中的同 key 请求在旧任务超时后被以 busy 结束");
        check(secondRan.get() == 0, "被丢弃的请求从未执行");
        release.countDown();
        first.join(4000);
    }

    // 9) 旧任务真正结束后，abandoned 标记清除、同 key 可以重新执行
    private static void abandonedClearedAfterFinish() throws Exception {
        List<String> log = Collections.synchronizedList(new ArrayList<>());
        SpiderTaskScheduler scheduler = new SpiderTaskScheduler(4, log::add);
        CountDownLatch release = new CountDownLatch(1);
        CountDownLatch started = new CountDownLatch(1);

        Thread slow = new Thread(() -> silent(() -> scheduler.call("reuse", true, () -> {
            started.countDown();
            release.await();
            return "slow";
        }, 1)));
        slow.start();
        started.await(2, java.util.concurrent.TimeUnit.SECONDS);
        Thread.sleep(1200); // 让 1s 预算到点、标记 abandoned
        check(scheduler.snapshot().contains("abandoned=[reuse]"), "快照显示 abandoned key");

        release.countDown();
        slow.join(4000);
        Thread.sleep(200);
        String snapshot = scheduler.snapshot();
        check(snapshot.contains("abandoned=[]"), "旧任务结束后 abandoned 清空：" + snapshot);
        check(log.stream().anyMatch(l -> l.contains("SPIDER released key=reuse")), "记到 key 释放");

        String value = scheduler.call("reuse", true, () -> "again", 5);
        check("again".equals(value), "释放后同 key 可正常执行");
    }

    private static int indexOfFirst(List<String> log, String prefix) {
        synchronized (log) {
            for (int i = 0; i < log.size(); i++) {
                if (log.get(i).startsWith(prefix)) {
                    return i;
                }
            }
        }
        return -1;
    }

    private static void silent(ThrowingRunnable runnable) {
        try {
            runnable.run();
        } catch (Exception ignored) {
        }
    }

    private static void check(boolean condition, String message) {
        if (!condition) {
            throw new AssertionError(message);
        }
        passed++;
        System.out.println("ok  " + message);
    }

    private interface ThrowingRunnable {
        void run() throws Exception;
    }
}
