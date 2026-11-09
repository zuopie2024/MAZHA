package com.m3catvod

import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import java.io.File

/**
 * PLAYER-FM-587-P1 最小验证原型（仅实验分支 proto/media3-engine）。
 *
 * 只用官方 Media3 的公开面：建引擎、设媒体项、播放/暂停/seek、
 * 读 position/duration/buffered、枚举真实轨道、销毁后重建。
 * 不接入正式播放链路（正式播放仍是 video_player）。
 */
object Media3Probe {

    private const val TAG = "M3P1"

    fun run(context: Context, url: String?) {
        val handler = Handler(Looper.getMainLooper())
        val file = File(context.getExternalFilesDir(null), "p1_probe.log")
        fun log(msg: String) {
            runCatching { file.appendText("P1PROBE $msg\n") }
            android.util.Log.i(TAG, msg)
        }

        log("start url=${url?.take(80) ?: "-"}")

        var exo: ExoPlayer? = ExoPlayer.Builder(context).build()
        log("create ok")

        exo?.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(state: Int) = log("state=$state")
            override fun onIsPlayingChanged(isPlaying: Boolean) = log("isPlaying=$isPlaying")
            override fun onTracksChanged(tracks: androidx.media3.common.Tracks) {
                var a = 0; var v = 0; var t = 0
                for (g in tracks.groups) {
                    when (g.type) {
                        C.TRACK_TYPE_AUDIO -> a += g.length
                        C.TRACK_TYPE_VIDEO -> v += g.length
                        C.TRACK_TYPE_TEXT -> t += g.length
                    }
                }
                log("tracks audio=$a video=$v text=$t")
            }
            override fun onPlayerError(error: androidx.media3.common.PlaybackException) {
                log("error code=${error.errorCodeName} msg=${error.message?.take(120)}")
            }
        })

        if (url.isNullOrBlank()) {
            log("no-url: engine-only mode")
            handler.postDelayed({ exo?.release(); exo = null; log("done") }, 1_200)
            return
        }

        exo?.setMediaItem(MediaItem.fromUri(url))
        exo?.prepare()
        exo?.playWhenReady = true
        log("prepare+play")

        handler.postDelayed({
            val p = exo
            log("snapshot pos=${p?.currentPosition} dur=${p?.duration} buf=${p?.bufferedPosition} playing=${p?.isPlaying}")
            p?.pause()
            log("pause pos=${p?.currentPosition}")
        }, 6_000)

        handler.postDelayed({
            exo?.seekTo(30_000)
            log("seekTo 30000 -> pos=${exo?.currentPosition} dur=${exo?.duration}")
            exo?.play()
        }, 10_000)

        handler.postDelayed({
            exo?.release(); exo = null
            log("release1 ok")
            val again = ExoPlayer.Builder(context).build()
            exo = again
            again.addListener(object : Player.Listener {
                override fun onPlaybackStateChanged(state: Int) = log("recreate.state=$state")
            })
            again.setMediaItem(MediaItem.fromUri(url))
            again.prepare()
            again.playWhenReady = true
            log("recreate ok prepare")
        }, 14_000)

        handler.postDelayed({
            val p = exo
            log("recreate.snapshot pos=${p?.currentPosition} dur=${p?.duration} buf=${p?.bufferedPosition} state=${p?.playbackState}")
            p?.release(); exo = null
            log("done")
        }, 21_000)
    }
}
