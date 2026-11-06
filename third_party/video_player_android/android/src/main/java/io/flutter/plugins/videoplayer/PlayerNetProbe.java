package io.flutter.plugins.videoplayer;

import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import androidx.annotation.NonNull;
import androidx.media3.common.C;
import androidx.media3.datasource.DataSource;
import androidx.media3.datasource.DataSpec;
import androidx.media3.datasource.TransferListener;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStreamWriter;
import java.io.Writer;
import java.nio.charset.StandardCharsets;
import java.util.Locale;
import java.util.concurrent.atomic.AtomicLong;

/**
 * P3.6-A read-only transfer probe.
 *
 * <p>Diagnostic only: appends Media3 DataSource transfer events (start / bytes / end) into the
 * app's existing source_03_b.log. It never changes request behavior - it only reads DataSpec
 * fields and Media3 callback arguments; no header, Range, retry or timeout is touched.
 *
 * <p>Disk strategy: byte callbacks only accumulate in memory (fired on every read); a line is
 * written only on start / end / every 5 s tick, so the playback thread is not slowed down.
 */
final class PlayerNetProbe implements TransferListener {

  private static final String LOG_NAME = "source_03_b.log";
  private static final long TICK_MS = 5_000L;

  private static final AtomicLong NEXT_ID = new AtomicLong(1);
  private static volatile PlayerNetProbe shared;

  private final File logFile;
  private final Handler handler = new Handler(Looper.getMainLooper());
  private final Runnable ticker;

  private PlayerNetProbe(@NonNull File logFile) {
    this.logFile = logFile;
    this.ticker =
        new Runnable() {
          @Override
          public void run() {
            emitTick();
            handler.postDelayed(this, TICK_MS);
          }
        };
    handler.postDelayed(ticker, TICK_MS);
  }

  static synchronized PlayerNetProbe get(@NonNull Context context) {
    if (shared == null) {
      File dir = context.getExternalFilesDir(null);
      File target = dir != null ? new File(dir, LOG_NAME) : new File(context.getFilesDir(), LOG_NAME);
      shared = new PlayerNetProbe(target);
    }
    return shared;
  }

  /** Injection point used by HttpVideoAsset: Factory().setTransferListener(listener(context)). */
  @NonNull
  static TransferListener listener(@NonNull Context context) {
    return get(context);
  }

  // ---- per-transfer state ----

  private static final class Transfer {
    final long id = NEXT_ID.getAndIncrement();
    final long startedAt = SystemClock.elapsedRealtime();
    final long position;
    final long length;
    final String host;
    long bytes;
    int readCalls;

    Transfer(DataSpec dataSpec) {
      this.position = dataSpec.position;
      this.length = dataSpec.length;
      String h = "";
      if (dataSpec.uri != null && dataSpec.uri.getHost() != null) {
        h = dataSpec.uri.getHost();
      }
      this.host = h;
    }
  }

  private final Object lock = new Object();
  private Transfer active;

  @Override
  public void onTransferInitializing(
      @NonNull DataSource source, @NonNull DataSpec dataSpec, boolean isNetwork) {
    // Recorded through the other callbacks; nothing to do here.
  }

  @Override
  public void onTransferStart(
      @NonNull DataSource source, @NonNull DataSpec dataSpec, boolean isNetwork) {
    Transfer t = new Transfer(dataSpec);
    synchronized (lock) {
      active = t;
    }
    append(
        "net.start id="
            + t.id
            + " pos="
            + t.position
            + " len="
            + (t.length == C.LENGTH_UNSET ? "-1" : String.valueOf(t.length))
            + " host="
            + t.host
            + " net="
            + isNetwork);
  }

  @Override
  public void onBytesTransferred(
      @NonNull DataSource source, @NonNull DataSpec dataSpec, boolean isNetwork, int bytesTransferred) {
    synchronized (lock) {
      if (active == null) {
        return;
      }
      active.bytes += bytesTransferred;
      active.readCalls++;
    }
  }

  @Override
  public void onTransferEnd(
      @NonNull DataSource source, @NonNull DataSpec dataSpec, boolean isNetwork) {
    Transfer t;
    synchronized (lock) {
      t = active;
      active = null;
    }
    if (t == null) {
      return;
    }
    long ms = Math.max(1L, SystemClock.elapsedRealtime() - t.startedAt);
    double kbps = t.bytes / 1024.0 / (ms / 1000.0);
    append(
        "net.end id="
            + t.id
            + " bytes="
            + t.bytes
            + " ms="
            + ms
            + " avgKBps="
            + String.format(Locale.US, "%.1f", kbps)
            + " calls="
            + t.readCalls
            + " pos="
            + t.position
            + " host="
            + t.host);
  }

  private void emitTick() {
    Transfer t;
    synchronized (lock) {
      t = active;
    }
    if (t == null) {
      return;
    }
    long ms = Math.max(1L, SystemClock.elapsedRealtime() - t.startedAt);
    double kbps = t.bytes / 1024.0 / (ms / 1000.0);
    append(
        "net.tick id="
            + t.id
            + " bytes="
            + t.bytes
            + " ms="
            + ms
            + " avgKBps="
            + String.format(Locale.US, "%.1f", kbps)
            + " calls="
            + t.readCalls);
  }

  // ---- append: single line, failures swallowed so playback is never affected ----

  private void append(@NonNull String line) {
    String row = line + "\n";
    try (FileOutputStream out = new FileOutputStream(logFile, true);
        Writer w = new OutputStreamWriter(out, StandardCharsets.UTF_8)) {
      w.write(row);
      w.flush();
    } catch (IOException | RuntimeException e) {
      // Diagnostic failure only means "no diagnostic log".
    }
  }
}
