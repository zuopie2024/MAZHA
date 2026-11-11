import java.util.concurrent.*;
import java.util.*;

public class PoolSaturationProbe {
    static int total = 0, passed = 0;

    public static void main(String[] a) throws Exception {
        burst("media core4/max8/queue24 (zero completion, tight burst)", 4, 8, 24, 0);
        burst("media core4/max8/queue24 (zero completion, 20ms gap)", 4, 8, 24, 20);
        burst("manifest core2/max2/queue8 (zero completion, tight burst)", 2, 2, 8, 0);

        System.out.println("== idempotent close ==");
        AtomicClose c1 = new AtomicClose();
        eq("first close returns true", c1.close(), true);
        eq("second close returns false", c1.close(), false);
        eq("close side effect ran once", c1.count, 1);
        System.out.println();
        System.out.println("RESULT: " + passed + "/" + total + " assertions passed");
        if (passed != total) System.exit(1);
    }

    static void burst(String name, int core, int max, int queue, int gapMs) throws Exception {
        System.out.println("== " + name + " ==");
        final CountDownLatch release = new CountDownLatch(1);
        ThreadPoolExecutor ex = new ThreadPoolExecutor(core, max, 60, TimeUnit.SECONDS,
                new ArrayBlockingQueue<Runnable>(queue), new ThreadPoolExecutor.AbortPolicy());
        int firstReject = -1;
        for (int i = 1; i <= 200; i++) {
            try {
                ex.execute(() -> { try { release.await(); } catch (InterruptedException ignored) {} });
            } catch (RejectedExecutionException rej) {
                firstReject = i;
                System.out.println("  submit#" + i + " REJECTED  pool=" + ex.getPoolSize() + " queue=" + ex.getQueue().size());
                break;
            }
            if (gapMs > 0) Thread.sleep(gapMs);
        }
        int cap = max + queue;
        int optimistic = cap + 1;                    // workers dequeue eagerly
        int worst = cap + (max - core) + 1;          // workers never dequeue before next submit
        System.out.println("  capacity(max+queue)=" + cap + "  accepted=" + (firstReject - 1)
                + "  first_reject=" + firstReject + "  range=[" + optimistic + "," + worst + "]");
        System.out.println("  at reject: pool=" + ex.getPoolSize() + " queue=" + ex.getQueue().size());
        assertTrue("first reject within executor-legal range", firstReject >= optimistic && firstReject <= worst);
        assertTrue("pool == max at first reject", ex.getPoolSize() == max);
        assertTrue("queue == queue_cap at first reject", ex.getQueue().size() == queue);
        release.countDown();
        Thread.sleep(200);
        System.out.println("  after release: pool=" + ex.getPoolSize() + " queue=" + ex.getQueue().size());
        assertTrue("queue drains after release", ex.getQueue().size() == 0);
        ex.shutdownNow();
        ex.awaitTermination(2, TimeUnit.SECONDS);
        assertTrue("terminated after shutdownNow", ex.isTerminated());
        System.out.println();
    }

    static void eq(String name, Object actual, Object expected) {
        total++;
        boolean ok = Objects.equals(actual, expected);
        if (ok) passed++; else System.out.println("  FAIL " + name + " actual=" + actual + " expected=" + expected);
    }
    static void assertTrue(String name, boolean ok) {
        total++;
        if (ok) passed++; else System.out.println("  FAIL " + name);
    }

    static final class AtomicClose {
        final java.util.concurrent.atomic.AtomicBoolean closed = new java.util.concurrent.atomic.AtomicBoolean();
        int count = 0;
        boolean close() { if (closed.compareAndSet(false, true)) { count++; return true; } return false; }
    }
}