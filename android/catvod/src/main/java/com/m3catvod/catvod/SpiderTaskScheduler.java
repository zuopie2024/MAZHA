package com.m3catvod.catvod;

import java.util.ArrayDeque;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.Callable;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * Spider 调用调度器（SOURCE-P2-03）。
 *
 * <p>取代原来"每次调用都 new HandlerThread"的做法：线程仍然一次调用一条（Spider 实现跑在
 * 自己线程上，行为不变），但由本类统一排队、限并发、按来源串行，并让后台探针给前台让路。
 *
 * <p>不变量：
 * <ul>
 *   <li>同一个 key（站点）同一时刻最多只有一个调用在跑 —— 探针与前台不会同时进同一个 Spider。</li>
 *   <li>前台（用户操作）永远排在后台（探针）前面；后台不会抢占已开始的调用，只在新任务派发时让路。</li>
 *   <li>超时只让调用方放弃等待，不会强杀正在跑的任务；该 key 直到任务真正结束才释放，
 *       所以不会出现"超时后同一 Spider 又被并发进入"。</li>
 * </ul>
 */
final class SpiderTaskScheduler {

    interface Logger {
        void log(String line);
    }

    /**
     * 同 key 的上一次调用已超时放弃、但任务仍在跑：新请求**立即**失败，不再排队。
     *
     * <p>这是 SOURCE-P2-05-R2 的修复点：旧实现里新请求会排在 abandoned 任务后面，实测要多等
     * 12～29 秒。这里只改"新请求的行为"，不碰旧任务的互斥占用，也不强杀旧任务。
     */
    static final class BusyException extends Exception {
        /**
         * 已经被占用的 key 从「放弃等待」到现在过去了多久（毫秒）。
         *
         * <p>只用于诊断（探针 note / 日志），不参与任何重试或预算判断；
         * 排队阶段被连带丢弃的请求记 0。
         */
        final long waitedMs;

        BusyException(String message) {
            this(message, 0L);
        }

        BusyException(String message, long waitedMs) {
            super(message);
            this.waitedMs = Math.max(0L, waitedMs);
        }
    }

    static final String BUSY_MESSAGE = "源站忙：上一次请求仍在执行，请稍后重试";

    private static final class Task {
        final String key;
        final boolean foreground;
        final Callable<String> callable;
        final CompletableFuture<String> future = new CompletableFuture<>();
        final long submittedAt = System.currentTimeMillis();
        volatile boolean abandoned;

        Task(String key, boolean foreground, Callable<String> callable) {
            this.key = key;
            this.foreground = foreground;
            this.callable = callable;
        }
    }

    private final int maxRunning;
    private final int backgroundLimit;
    private final Logger logger;
    private final ArrayDeque<Task> foregroundQueue = new ArrayDeque<>();
    private final ArrayDeque<Task> backgroundQueue = new ArrayDeque<>();
    private final Set<String> runningKeys = ConcurrentHashMap.newKeySet();
    /** key → 放弃等待的时刻；用于 busy 诊断里的 since_abandon（真实占用时长）。 */
    private final Map<String, Long> abandonedAt = new ConcurrentHashMap<>();
    private final AtomicInteger running = new AtomicInteger();
    private final AtomicInteger runningBackground = new AtomicInteger();
    private final AtomicInteger seq = new AtomicInteger();
    private volatile boolean backgroundCancelled;
    private volatile long lastForegroundAt;

    /** 已放弃等待、但任务仍在跑的 key：新请求直接 busy，不再排队。 */
    private final Set<String> abandonedKeys = ConcurrentHashMap.newKeySet();

    SpiderTaskScheduler(int maxRunning, Logger logger) {
        this(maxRunning, 1, logger);
    }

    SpiderTaskScheduler(int maxRunning, int backgroundLimit, Logger logger) {
        this.maxRunning = Math.max(1, maxRunning);
        this.backgroundLimit = Math.max(0, Math.min(backgroundLimit, this.maxRunning));
        this.logger = logger;
    }

    String call(String key, boolean foreground, Callable<String> callable, int seconds)
            throws Exception {
        final String effectiveKey = key == null ? "" : key;
        synchronized (this) {
            if (abandonedKeys.contains(effectiveKey)) {
                long sinceAbandon = System.currentTimeMillis()
                        - abandonedAt.getOrDefault(effectiveKey, System.currentTimeMillis());
                log("SPIDER busy key=" + effectiveKey + " prio=" + priorityOf(foreground)
                        + " reason=abandoned-running since_abandon=" + sinceAbandon + "ms");
                throw new BusyException(BUSY_MESSAGE, sinceAbandon);
            }
        }
        Task task = submit(effectiveKey, foreground, callable);
        try {
            return task.future.get(seconds, TimeUnit.SECONDS);
        } catch (TimeoutException timeout) {
            int dropped;
            synchronized (this) {
                task.abandoned = true;
                abandonedKeys.add(effectiveKey);
                abandonedAt.put(effectiveKey, System.currentTimeMillis());
                // 已经排在后面的同 key 请求不必再陪跑：立刻以 busy 结束。
                dropped = failQueuedLocked(effectiveKey);
            }
            log("SPIDER timeout key=" + effectiveKey + " prio=" + priorityOf(foreground)
                    + " wait=" + (System.currentTimeMillis() - task.submittedAt) + "ms budget="
                    + seconds + "s queued_dropped=" + dropped
                    + " (任务不会被强杀，key 保持占用直到真正结束)");
            throw new IllegalStateException("源站 " + seconds + " 秒没有响应（站点可能已宕机或换域名）");
        } catch (ExecutionException error) {
            Throwable cause = error.getCause() == null ? error : error.getCause();
            if (cause instanceof Exception) {
                throw (Exception) cause;
            }
            throw new IllegalStateException(String.valueOf(cause.getMessage()), cause);
        }
    }

    private Task submit(String key, boolean foreground, Callable<String> callable) {
        Task task = new Task(key == null ? "" : key, foreground, callable);
        synchronized (this) {
            if (foreground) {
                lastForegroundAt = System.currentTimeMillis();
                foregroundQueue.addLast(task);
            } else {
                if (backgroundCancelled) {
                    task.future.completeExceptionally(
                            new IllegalStateException("后台探针已取消"));
                    return task;
                }
                backgroundQueue.addLast(task);
            }
            log("SPIDER queue key=" + task.key + " prio=" + priorityOf(foreground)
                    + " fg=" + foregroundQueue.size() + " bg=" + backgroundQueue.size()
                    + " running=" + running.get());
            dispatchLocked();
        }
        return task;
    }

    /**
     * 把某个 key 尚在排队的请求立刻以 busy 结束（不触碰正在跑的任务）。
     *
     * @return 被丢弃的排队请求数
     */
    private int failQueuedLocked(String key) {
        int dropped = 0;
        for (ArrayDeque<Task> queue : java.util.List.of(foregroundQueue, backgroundQueue)) {
            java.util.Iterator<Task> iterator = queue.iterator();
            while (iterator.hasNext()) {
                Task candidate = iterator.next();
                if (key.equals(candidate.key)) {
                    iterator.remove();
                    candidate.future.completeExceptionally(new BusyException(BUSY_MESSAGE));
                    dropped++;
                }
            }
        }
        return dropped;
    }

    private void dispatchLocked() {
        while (running.get() < maxRunning) {
            Task next = pollRunnableLocked();
            if (next == null) {
                return;
            }
            runningKeys.add(next.key);
            running.incrementAndGet();
            if (!next.foreground) {
                runningBackground.incrementAndGet();
            }
            final int slot = seq.incrementAndGet();
            Thread thread = new Thread(() -> execute(next, slot),
                    "spider-" + next.key + "-" + slot);
            thread.setDaemon(true);
            thread.start();
        }
    }

    private Task pollRunnableLocked() {
        Task picked = pollFrom(foregroundQueue);
        if (picked != null) {
            return picked;
        }
        // 后台最多占 runningBackground 条线程：给用户操作留出空闲槽位。
        if (runningBackground.get() >= backgroundLimit) {
            return null;
        }
        return pollFrom(backgroundQueue);
    }

    private Task pollFrom(ArrayDeque<Task> queue) {
        for (Task candidate : queue) {
            if (!runningKeys.contains(candidate.key)) {
                queue.remove(candidate);
                return candidate;
            }
        }
        return null;
    }

    private void execute(Task task, int slot) {
        long start = System.currentTimeMillis();
        String outcome = "ok";
        log("SPIDER start key=" + task.key + " prio=" + priorityOf(task.foreground)
                + " wait=" + (start - task.submittedAt) + "ms thread=" + Thread.currentThread().getName());
        try {
            String value = task.callable.call();
            task.future.complete(value);
        } catch (Throwable error) {
            outcome = "error:" + error.getClass().getSimpleName();
            task.future.completeExceptionally(error);
        } finally {
            long cost = System.currentTimeMillis() - start;
            boolean wasAbandoned;
            synchronized (this) {
                runningKeys.remove(task.key);
                wasAbandoned = abandonedKeys.remove(task.key);
                abandonedAt.remove(task.key);
                running.decrementAndGet();
                if (!task.foreground) {
                    runningBackground.decrementAndGet();
                }
                dispatchLocked();
            }
            log("SPIDER done key=" + task.key + " prio=" + priorityOf(task.foreground)
                    + " run=" + cost + "ms slot=" + slot + " result=" + outcome
                    + (task.abandoned ? " orphan=1" : ""));
            if (wasAbandoned) {
                log("SPIDER released key=" + task.key + " after_abandon=1 run=" + cost + "ms");
            }
        }
    }

    /**
     * 探针在阶段之间调用：有前台任务在排队或刚跑过，就让出一次调度机会。
     *
     * @return true 表示这一轮让路（调用方应直接进入下一阶段/下一站，不启动新调用）
     */
    boolean yieldToForeground() {
        boolean queued;
        synchronized (this) {
            queued = !foregroundQueue.isEmpty();
        }
        long sinceForeground = System.currentTimeMillis() - lastForegroundAt;
        if (queued || sinceForeground < 1500L) {
            log("SPIDER yield reason=" + (queued ? "fg-queued" : "fg-recent")
                    + " since_fg=" + sinceForeground + "ms");
            return true;
        }
        return false;
    }

    /** 前台有任务排队（用于探针决定是否继续下一站）。 */
    boolean hasForegroundWork() {
        synchronized (this) {
            return !foregroundQueue.isEmpty();
        }
    }

    /** 后台是否还有调用在跑（探针在阶段之间据此等待，避免与前台抢同一个来源）。 */
    boolean backgroundBusy() {
        return runningBackground.get() > 0;
    }

    /**
     * 等后台在跑的调用结束（最多等 maxMillis）。
     *
     * <p>探针在"前台正在用"的窗口里调用它，保证下一次溯源不会正好落在同一个 Spider 上。
     */
    void awaitBackgroundIdle(long maxMillis) {
        long deadline = System.currentTimeMillis() + Math.max(0L, maxMillis);
        while (runningBackground.get() > 0 && System.currentTimeMillis() < deadline) {
            try {
                Thread.sleep(50L);
            } catch (InterruptedException interrupted) {
                Thread.currentThread().interrupt();
                return;
            }
        }
    }

    /** 取消所有尚未开始的后台调用；已经开始的不受影响。 */
    void cancelBackground() {
        int dropped;
        synchronized (this) {
            backgroundCancelled = true;
            dropped = backgroundQueue.size();
            backgroundQueue.clear();
        }
        log("SPIDER bg cancel dropped=" + dropped);
    }

    /** 配置重载时恢复后台调度。 */
    void resumeBackground() {
        backgroundCancelled = false;
        log("SPIDER bg resume");
    }

    boolean isBackgroundCancelled() {
        return backgroundCancelled;
    }

    String snapshot() {
        synchronized (this) {
            return "SPIDER snapshot fg=" + foregroundQueue.size() + " bg=" + backgroundQueue.size()
                    + " running=" + running.get() + " running_bg=" + runningBackground.get()
                    + " bg_limit=" + backgroundLimit + " keys=" + runningKeys
                    + " abandoned=" + abandonedKeys
                    + " bg_cancelled=" + backgroundCancelled;
        }
    }

    private static String priorityOf(boolean foreground) {
        return foreground ? "fg" : "bg";
    }

    private void log(String line) {
        Logger sink = logger;
        if (sink != null) {
            sink.log(line);
        }
    }

    Map<String, Integer> debugQueues() {
        synchronized (this) {
            return Map.of("fg", foregroundQueue.size(), "bg", backgroundQueue.size(),
                    "running", running.get());
        }
    }
}
