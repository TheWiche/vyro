package com.vyro.app

import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaMetadataRetriever
import android.media.audiofx.AudioEffect
import android.media.audiofx.BassBoost
import android.media.audiofx.Equalizer
import android.media.audiofx.LoudnessEnhancer
import android.media.audiofx.Virtualizer
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.os.Process
import android.provider.MediaStore
import android.util.Size
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes as Media3AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata as Media3MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.SonicAudioProcessor
import androidx.media3.common.util.UnstableApi
import androidx.media3.database.StandaloneDatabaseProvider
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.HttpDataSource
import androidx.media3.datasource.TransferListener
import androidx.media3.datasource.cache.CacheDataSink
import androidx.media3.datasource.cache.CacheDataSource
import androidx.media3.datasource.cache.ContentMetadata
import androidx.media3.datasource.cache.ContentMetadataMutations
import androidx.media3.datasource.cache.LeastRecentlyUsedCacheEvictor
import androidx.media3.datasource.cache.SimpleCache
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.exoplayer.audio.SilenceSkippingAudioProcessor
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import androidx.media3.extractor.DefaultExtractorsFactory
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArraySet
import java.util.concurrent.Executors

/**
 * VyroAudioEngine — Native Android Media3 ExoPlayer + SimpleCache (auto offline caching) +
 * MediaStore rapid scanner + hardware AudioFX DSP (Equalizer, BassBoost, Virtualizer, LoudnessEnhancer) +
 * AudioFocus + MediaSession notification sync.
 */
@OptIn(UnstableApi::class)
object VyroAudioEngine {
    private const val MIX_TAG = "VyroMix"
    private const val MANUAL_MIX_MS = 700L
    const val CHANNEL = "com.vyro.app/audio_player"
    private const val CACHE_PREFS = "vyro_audio_cache_prefs"
    private const val PREF_CACHE_LIMIT_MB = "cache_limit_mb"
    private const val PREF_CACHE_WRITES_ENABLED = "cache_writes_enabled"
    private const val DEFAULT_CACHE_LIMIT_MB = 500
    private const val EMBEDDED_ART_BUDGET_MS = 3_000L
    private const val STREAM_CACHE_PREFIX = "ytm_"
    private const val CACHE_DIR_NAME = "vyro_music_cache_v2"
    private const val LEGACY_CACHE_DIR_NAME = "vyro_music_cache"
    private const val META_STREAM_SIG = "vyro_sig"

    private val executor = Executors.newSingleThreadExecutor()
    private val prefetchExecutor = Executors.newFixedThreadPool(2)
    private val activePrefetchIds = ConcurrentHashMap.newKeySet<String>()
    private val streamCacheMetaLock = Any()
    @Volatile
    private var activePlaybackVideoId: String? = null
    @Volatile
    private var prefetchGeneration: Int = 0
    @Volatile
    private var isPrimaryPlaybackBuffering: Boolean = false
    private var pendingRemoteArtworkPath: String? = null
    private var pendingRemoteArtworkUrl: String? = null
    private var pendingRemoteArtworkFile: File? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val lock = Any()

    // Broadcast to ALL attached Flutter engines so ForegroundService / ShareModal
    // never hijack position updates from MainActivity UI!
    private val channels = CopyOnWriteArraySet<MethodChannel>()

    private var appContext: Context? = null
    private var exoPlayer: ExoPlayer? = null
    private var musicCache: SimpleCache? = null
    private var cacheDatabaseProvider: StandaloneDatabaseProvider? = null
    private var activeCacheLimitMb: Int = DEFAULT_CACHE_LIMIT_MB

    // False = "Usar caché" is off: the cache is read-only (nothing new is written).
    @Volatile private var cacheWritesEnabled: Boolean = true

    private var currentPath: String? = null
    private var currentTitle: String = "VYRO"
    private var currentArtist: String = ""
    private var currentAlbum: String = ""
    private var currentArtworkPath: String? = null
    private var currentFallbackDurationMs: Int = 0
    private var isPrepared = false
    private var isBuffering = false

    // Gapless hand-over: at most ONE preloaded "next" item lives in the player's playlist.
    private class PreloadedNext(
        val path: String,
        val mediaId: String,
        val title: String,
        val artist: String,
        val album: String,
        val artworkPath: String?,
        val durationMs: Int,
        val videoId: String?,
        val thumbnailUrl: String?,
        val isStream: Boolean,
        val userAgent: String?,
    )
    private var preloadedNext: PreloadedNext? = null

    // Optional fade between songs (0 = gapless only). Volume dip around the boundary on the
    // single ExoPlayer: no second player/codec is ever created (keeps TV memory low).
    @Volatile private var crossfadeMs: Long = 0L
    private var fadeInPending = false
    private var fadeInOverrideMs = 0L
    @Volatile private var manualFadeActive = false
    private var duckFactor = 1.0f

    // "Omitir silencios entre canciones": shortens LONG dead air (intro/outro silences, hidden
    // track gaps) via Media3's SilenceSkippingAudioProcessor. Enabled for the whole track but
    // with a conservative 1.2 s minimum, so normal musical pauses are never touched. The flag is
    // set once per player (not toggled mid-track): toggling reconfigures the sink's processor
    // pipeline, which could glitch the gapless hand-over.
    @Volatile private var skipSilenceBetweenTracks: Boolean = true

    // Real crossfade: the next song is prepared on its own silent player and takes
    // over while the previous one fades out. Low-RAM devices keep the single-player
    // volume dip instead.
    private var standbyPlayer: ExoPlayer? = null

    /** Builds [standbyPlayer] for the queued song, once it is due. */
    private var prepareStandby: (() -> Unit)? = null
    private var fadingPlayer: ExoPlayer? = null
    private var mixStartedAt = 0L
    private var mixOverlapMs = 0L
    private var mixIn = 1.0f
    private var mixOut = 1.0f
    private val levelTrackers = java.util.WeakHashMap<ExoPlayer, LevelTracker>()

    // Start and end of each song, decoded ahead of time (by song path).
    private val songEdges = object : LinkedHashMap<String, SongEdges>() {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, SongEdges>?) =
            size > 100
    }
    private val edgesPending = HashSet<String>()
    // Song analysis decodes audio: keep it behind playback so a slow chip never stutters it.
    private val edgeExecutor = java.util.concurrent.Executors.newSingleThreadExecutor { task ->
        Thread({
            android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_BACKGROUND)
            task.run()
        }, "vyro-edges").apply { isDaemon = true }
    }
    private var currentUserAgent: String? = null

    // Loudness levelling: YouTube says how loud each song is, loud ones are turned down.
    @Volatile private var normalizeVolume = true
    private val streamGains = HashMap<String, Float>()
    private var currentGain = 1.0f
    private var fadingGain = 1.0f

    // AudioFocus
    private var audioFocusRequest: AudioFocusRequest? = null
    private var pausedByTransientFocusLoss = false

    // Hardware AudioFX tied to the active ExoPlayer audioSessionId
    private var activeSessionId: Int = 0
    private var equalizer: Equalizer? = null
    private var bassBoost: BassBoost? = null
    private var virtualizer: Virtualizer? = null
    private var loudnessEnhancer: LoudnessEnhancer? = null

    private var eqSupported: Boolean = false
    private var bassSupported: Boolean = false
    private var virtualizerSupported: Boolean = false
    private var loudnessSupported: Boolean = false

    // Persisted in-memory effect settings automatically re-applied per track
    private var eqEnabled: Boolean = false
    private var desiredBandsMb: MutableList<Int> = mutableListOf(0, 0, 0, 0, 0)
    private var bassStrength: Int = 0       // 0..1000
    private var virtualizerStrength: Int = 0 // 0..1000
    private var loudnessGainMb: Int = 0     // 0..1500 mB
    private var playbackSpeed: Float = 1.0f // 0.5..2.0

    private var cachedCenterFreqsHz: List<Int> = listOf(60, 230, 910, 3600, 14000)
    private var cachedMinLevelMb: Int = -1500
    private var cachedMaxLevelMb: Int = 1500
    private var cachedDevicePresets: List<String> = emptyList()

    private val supportedExtensions = setOf(
        "mp3", "m4a", "aac", "opus", "webm", "ogg", "wav", "flac"
    )

    private val progressRunnable = object : Runnable {
        override fun run() {
            val shouldContinue: Boolean
            synchronized(lock) {
                val p = exoPlayer
                shouldContinue = isPrepared && p != null && (p.isPlaying || isBuffering)
            }
            emitState(completed = false)
            if (shouldContinue) {
                mainHandler.postDelayed(this, 250L)
            }
        }
    }

    private val fadeRunnable = object : Runnable {
        override fun run() {
            var again = false
            var overlap: Long? = null
            synchronized(lock) {
                val p = exoPlayer
                if (p != null && isPrepared && crossfadeMs > 0L) {
                    if (mixesWithTwoPlayers()) {
                        // An unknown duration reads as negative: not due.
                        if (p.isPlaying && MixPlanner.standbyDue(p.duration, p.currentPosition)) {
                            ensureStandbyLocked()
                        }
                        overlap = overlapToStartLocked(p)
                    } else {
                        applyFadeVolumeLocked(p)
                    }
                    again = p.isPlaying
                }
            }
            val ctx = appContext
            val start = overlap
            if (start != null && ctx != null) {
                startMix(ctx, start, autoAdvanced = true)
            }
            if (again) {
                mainHandler.postDelayed(this, 50L)
            }
        }
    }

    private val mixRunnable = object : Runnable {
        override fun run() {
            synchronized(lock) {
                if (fadingPlayer == null) return
                val elapsed = SystemClock.elapsedRealtime() - mixStartedAt
                if (elapsed >= mixOverlapMs) {
                    finishMixLocked()
                    return
                }
                val (outgoing, incoming) = MixPlanner.gains(elapsed, mixOverlapMs)
                mixOut = outgoing
                mixIn = incoming
                applyVolumeLocked()
            }
            mainHandler.postDelayed(this, 40L)
        }
    }

    private fun mixesWithTwoPlayers(): Boolean {
        if (crossfadeMs <= 0L) return false
        val ctx = appContext ?: return false
        // TV boxes often report "low RAM", but this engine already keeps their buffers
        // to ~10 s of audio, so a second silent player costs little there.
        if (isTvDevice(ctx)) return true
        val am = ctx.getSystemService(Context.ACTIVITY_SERVICE) as? android.app.ActivityManager
        return am?.isLowRamDevice == false
    }

    private fun overlapToStartLocked(player: ExoPlayer): Long? {
        val standby = standbyPlayer ?: return null
        if (preloadedNext == null || fadingPlayer != null || !player.isPlaying) return null
        if (standby.playbackState != Player.STATE_READY) return null
        val duration = player.duration
        if (duration == C.TIME_UNSET) return null
        return MixPlanner.overlapToStart(
            crossfadeMs = crossfadeMs,
            durationMs = duration,
            positionMs = player.currentPosition,
            quietForMs = levelTrackers[player]?.quietForMs ?: 0L,
            outroStartMs = currentPath?.let { songEdges[it]?.outroStartMs },
        )
    }

    /** Analyses a song in the background, once. */
    private fun requestEdges(context: Context, path: String, item: MediaItem, userAgent: String?) {
        val config = item.localConfiguration ?: return
        synchronized(lock) {
            if (songEdges.containsKey(path) || !edgesPending.add(path)) return
        }
        val appCtx = context.applicationContext
        edgeExecutor.execute {
            var edges: SongEdges? = null
            var copy: File? = null
            val began = SystemClock.elapsedRealtime()
            try {
                val key = config.customCacheKey
                if (key == null) {
                    edges = EdgeAnalyzer.analyze { it.setDataSource(appCtx, config.uri, null) }
                } else {
                    val file = File.createTempFile("edges_", ".audio", appCtx.cacheDir)
                    copy = file
                    val factory = buildCacheDataSourceFactory(getOrCreateCache(appCtx), userAgent)
                    if (copyStreamToFile(factory, config.uri, key, file)) {
                        Log.i(MIX_TAG, "edges read ${file.length() / 1024}KB in ${SystemClock.elapsedRealtime() - began}ms")
                        edges = EdgeAnalyzer.analyze { it.setDataSource(file.absolutePath) }
                    }
                }
            } catch (e: Exception) {
                Log.w(MIX_TAG, "edges failed for $path: $e")
            } finally {
                copy?.delete()
            }
            synchronized(lock) { edgesPending.remove(path) }
            val found = edges
            if (found == null) {
                Log.i(MIX_TAG, "edges unavailable $path")
                return@execute
            }
            Log.i(
                MIX_TAG,
                "edges intro=${found.introEndMs}ms outro=${found.outroStartMs}ms " +
                    "took=${SystemClock.elapsedRealtime() - began}ms $path",
            )
            mainHandler.post {
                synchronized(lock) {
                    songEdges[path] = found
                    if (preloadedNext?.path == path) cueStandbyLocked()
                }
            }
        }
    }

    /** Parks the prepared next song where it should come in. */
    private fun cueStandbyLocked() {
        val standby = standbyPlayer ?: return
        val intro = preloadedNext?.let { songEdges[it.path]?.introEndMs } ?: return
        val startAt = MixPlanner.incomingStartMs(intro, crossfadeMs)
        try {
            if (startAt > 0L) standby.seekTo(startAt)
        } catch (_: Exception) {}
    }

    /**
     * Makes the prepared next song the current one. With [overlapMs] > 0 the
     * previous song keeps playing underneath and fades out; with 0 it is dropped.
     */
    private fun startMix(context: Context, overlapMs: Long, autoAdvanced: Boolean): Boolean {
        val nextId: String
        synchronized(lock) {
            // The song ended before its turn to be prepared (seek to the very end).
            ensureStandbyLocked()
            val incoming = standbyPlayer ?: return false
            val next = preloadedNext ?: return false
            val outgoing = exoPlayer ?: return false
            releaseFadingLocked()
            standbyPlayer = null
            exoPlayer = incoming
            nextId = next.mediaId
            isPrepared = true
            if (overlapMs > 0L && outgoing.isPlaying) {
                fadingPlayer = outgoing
                fadingGain = currentGain
                mixOverlapMs = (overlapMs / playbackSpeed).toLong()
                mixStartedAt = SystemClock.elapsedRealtime()
                mixIn = 0f
                mixOut = 1f
            } else {
                releaseSecondaryPlayer(outgoing)
                mixIn = 1f
            }
            currentGain = gainForLocked(next.videoId)
            applyVolumeLocked()
            try {
                // A song the listener picked is heard from its first second.
                if (!autoAdvanced && incoming.currentPosition > 0L) incoming.seekTo(0L)
                incoming.play()
            } catch (_: Exception) {}
            Log.i(MIX_TAG, "mix overlap=${overlapMs}ms auto=$autoAdvanced gain=$currentGain next=${next.title}")
        }
        promotePreloadedNext(context, nextId, autoAdvanced)
        mainHandler.removeCallbacks(mixRunnable)
        mainHandler.post(mixRunnable)
        return true
    }

    private fun applyVolumeLocked() {
        try {
            exoPlayer?.volume = currentGain * mixIn * duckFactor
        } catch (_: Exception) {}
        try {
            fadingPlayer?.volume = fadingGain * mixOut * duckFactor
        } catch (_: Exception) {}
    }

    private fun gainForLocked(videoId: String?): Float =
        if (!normalizeVolume || videoId == null) 1f else streamGains[videoId] ?: 1f

    private fun releaseSecondaryPlayer(player: ExoPlayer) {
        try { player.stop() } catch (_: Exception) {}
        try { player.release() } catch (_: Exception) {}
    }

    private fun ensureStandbyLocked() {
        val prepare = prepareStandby ?: return
        prepareStandby = null
        try {
            prepare()
            cueStandbyLocked()
        } catch (_: Exception) {
            releaseStandbyLocked()
            preloadedNext = null
        }
    }

    private fun releaseStandbyLocked() {
        prepareStandby = null
        standbyPlayer?.let { releaseSecondaryPlayer(it) }
        standbyPlayer = null
    }

    private fun releaseFadingLocked() {
        fadingPlayer?.let { releaseSecondaryPlayer(it) }
        fadingPlayer = null
    }

    /** Ends an overlap at once: the current song at full level, the previous one gone. */
    private fun finishMixLocked() {
        mainHandler.removeCallbacks(mixRunnable)
        releaseFadingLocked()
        mixIn = 1f
        mixOut = 1f
        applyVolumeLocked()
    }

    /** A player that is not the current one failed: forget it, keep the music going. */
    private fun discardSecondaryLocked(player: ExoPlayer) {
        if (player === standbyPlayer) {
            releaseStandbyLocked()
            preloadedNext = null
        } else if (player === fadingPlayer) {
            finishMixLocked()
        }
    }

    private fun equalPower(t: Float): Float {
        val c = t.coerceIn(0f, 1f)
        return Math.sin(c.toDouble() * Math.PI / 2.0).toFloat()
    }

    private fun applyFadeVolumeLocked(player: ExoPlayer) {
        if (manualFadeActive) return
        var gain = 1.0f
        try {
            val half = crossfadeMs / 2L
            val pos = player.currentPosition
            val dur = player.duration
            if (preloadedNext != null && dur != C.TIME_UNSET && dur > 0L && half > 0L) {
                val remaining = dur - pos
                if (remaining < half) {
                    gain = minOf(gain, equalPower(remaining.toFloat() / half.toFloat()))
                }
            }
            if (fadeInPending) {
                val inMs = if (fadeInOverrideMs > 0L) fadeInOverrideMs else half
                if (inMs <= 0L || pos >= inMs) {
                    fadeInPending = false
                } else {
                    gain = minOf(gain, equalPower(pos.toFloat() / inMs.toFloat()))
                }
            }
            player.volume = gain * currentGain * duckFactor
        } catch (_: Exception) {}
    }

    private fun scheduleFadeTick() {
        mainHandler.removeCallbacks(fadeRunnable)
        if (crossfadeMs > 0L) {
            mainHandler.post(fadeRunnable)
        }
    }

    private fun isTvDevice(context: Context): Boolean {
        return try {
            val ui = context.getSystemService(Context.UI_MODE_SERVICE) as? android.app.UiModeManager
            ui?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
                context.packageManager.hasSystemFeature("android.software.leanback")
        } catch (_: Exception) {
            false
        }
    }

    private fun runOnMain(block: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            block()
        } else {
            mainHandler.post(block)
        }
    }

    private val audioFocusListener = AudioManager.OnAudioFocusChangeListener { change ->
        val ctx = appContext ?: return@OnAudioFocusChangeListener
        runOnMain {
            when (change) {
                AudioManager.AUDIOFOCUS_LOSS -> {
                    pausedByTransientFocusLoss = false
                    pause(ctx)
                }
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                    val wasPlaying = synchronized(lock) { isPrepared && exoPlayer?.isPlaying == true }
                    if (wasPlaying) {
                        pausedByTransientFocusLoss = true
                        pause(ctx)
                    }
                }
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                    synchronized(lock) {
                        duckFactor = 0.28f
                        applyVolumeLocked()
                    }
                }
                AudioManager.AUDIOFOCUS_GAIN -> {
                    synchronized(lock) {
                        duckFactor = 1.0f
                        applyVolumeLocked()
                    }
                    if (pausedByTransientFocusLoss) {
                        pausedByTransientFocusLoss = false
                        resume(ctx)
                    }
                }
            }
        }
    }

    fun attachChannel(channel: MethodChannel) {
        channels.add(channel)
    }

    fun detachChannel(channel: MethodChannel) {
        channels.remove(channel)
    }

    fun handleMediaButtonPlayPause(context: Context) {
        runOnMain {
            val playing = synchronized(lock) { isPrepared && exoPlayer?.isPlaying == true }
            if (playing) pause(context) else resume(context)
        }
    }

    fun pauseFromSession(context: Context) = runOnMain { pause(context) }
    fun resumeFromSession(context: Context) = runOnMain { resume(context) }
    fun seekFromSession(context: Context, posMs: Int) = runOnMain { seekTo(context, posMs) }
    fun stopFromNotification(context: Context) = runOnMain {
        stop(context, stopService = true)
        emitRemoteAction("stop")
    }

    fun emitRemoteAction(action: String) {
        mainHandler.post {
            for (ch in channels) {
                try {
                    ch.invokeMethod("onRemoteCommand", action)
                } catch (_: Exception) {}
            }
        }
    }

    private fun emitPlayerError(message: String) {
        mainHandler.post {
            for (ch in channels) {
                try {
                    ch.invokeMethod("onPlayerError", message)
                } catch (_: Exception) {}
            }
        }
    }

    fun handleCall(context: Context, call: MethodCall, result: MethodChannel.Result) {
        appContext = context.applicationContext
        when (call.method) {
            "playFile" -> {
                val path = call.argument<String>("path")?.trim()
                if (path.isNullOrEmpty()) {
                    result.error("INVALID_ARGS", "Missing path", null)
                    return
                }
                val title = call.argument<String>("title")?.trim()
                val artist = call.argument<String>("artist")?.trim()
                val album = call.argument<String>("album")?.trim()
                val artworkPath = call.argument<String>("artworkPath")?.trim()
                val hintDurationMs = call.argument<Number>("durationMs")?.toInt() ?: 0
                playFile(
                    context.applicationContext,
                    path = path,
                    title = title,
                    artist = artist,
                    album = album,
                    artworkPath = artworkPath,
                    hintDurationMs = hintDurationMs,
                    result = result,
                )
            }
            "pause" -> {
                pause(context.applicationContext)
                result.success(buildStateMap(completed = false))
            }
            "resume" -> {
                resume(context.applicationContext)
                result.success(buildStateMap(completed = false))
            }
            "seekTo" -> {
                val posMs = call.argument<Number>("positionMs")?.toInt() ?: 0
                seekTo(context.applicationContext, posMs)
                result.success(buildStateMap(completed = false))
            }
            "stop" -> {
                stop(context.applicationContext, stopService = true)
                result.success(buildStateMap(completed = false))
            }
            "getState" -> {
                result.success(buildStateMap(completed = false))
            }
            "getEqualizerInfo" -> {
                result.success(buildEqualizerInfoMap())
            }
            "setEqualizerEnabled" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                synchronized(lock) {
                    eqEnabled = enabled
                    syncEffectsStateLocked(context.applicationContext)
                }
                result.success(buildEqualizerInfoMap())
            }
            "setEqualizerBand" -> {
                val band = call.argument<Int>("band") ?: 0
                val levelMb = call.argument<Int>("levelMb") ?: 0
                synchronized(lock) {
                    if (band in desiredBandsMb.indices) {
                        desiredBandsMb[band] = levelMb.coerceIn(cachedMinLevelMb, cachedMaxLevelMb)
                        ensureEffectsAttachedLocked(context.applicationContext)
                        applySingleBandLocked(band, desiredBandsMb[band])
                    }
                }
                result.success(buildEqualizerInfoMap())
            }
            "setAllEqualizerBands" -> {
                val levels = call.argument<List<Number>>("levelsMb")?.map { it.toInt() }
                if (levels != null && levels.isNotEmpty()) {
                    synchronized(lock) {
                        desiredBandsMb = levels.map {
                            it.coerceIn(cachedMinLevelMb, cachedMaxLevelMb)
                        }.toMutableList()
                        syncEffectsStateLocked(context.applicationContext)
                    }
                }
                result.success(buildEqualizerInfoMap())
            }
            "applyDevicePreset" -> {
                val index = call.argument<Int>("presetIndex") ?: 0
                synchronized(lock) {
                    ensureEffectsAttachedLocked(context.applicationContext)
                    val eq = equalizer
                    if (eq != null && index in 0 until eq.numberOfPresets) {
                        try {
                            eq.usePreset(index.toShort())
                            val updated = mutableListOf<Int>()
                            for (b in 0 until eq.numberOfBands) {
                                updated.add(eq.getBandLevel(b.toShort()).toInt())
                            }
                            desiredBandsMb = updated
                        } catch (_: Exception) {}
                    }
                }
                result.success(buildEqualizerInfoMap())
            }
            "setBassBoost" -> {
                val strength = (call.argument<Number>("strength")?.toInt() ?: 0).coerceIn(0, 1000)
                synchronized(lock) {
                    bassStrength = strength
                    syncEffectsStateLocked(context.applicationContext)
                }
                result.success(buildEqualizerInfoMap())
            }
            "setVirtualizer" -> {
                val strength = (call.argument<Number>("strength")?.toInt() ?: 0).coerceIn(0, 1000)
                synchronized(lock) {
                    virtualizerStrength = strength
                    syncEffectsStateLocked(context.applicationContext)
                }
                result.success(buildEqualizerInfoMap())
            }
            "setLoudnessGain" -> {
                val gainMb = (call.argument<Number>("gainMb")?.toInt() ?: 0).coerceIn(0, 1500)
                synchronized(lock) {
                    loudnessGainMb = gainMb
                    syncEffectsStateLocked(context.applicationContext)
                }
                result.success(buildEqualizerInfoMap())
            }
            "setPlaybackSpeed" -> {
                val speed = (call.argument<Number>("speed")?.toFloat() ?: 1.0f).coerceIn(0.5f, 2.0f)
                synchronized(lock) {
                    playbackSpeed = speed
                    applyPlaybackSpeedLocked()
                }
                syncNotificationLocked(context.applicationContext)
                result.success(true)
            }
            "readAudioMetadata" -> {
                val path = call.argument<String>("path")?.trim()
                if (path.isNullOrEmpty()) {
                    result.error("INVALID_ARGS", "Missing path", null)
                    return
                }
                executor.execute {
                    val meta = extractMetadata(context.applicationContext, File(path))
                    mainHandler.post { result.success(meta) }
                }
            }
            "scanAudioFiles" -> {
                val dirs = call.argument<List<String>>("directories") ?: emptyList()
                executor.execute {
                    val scanned = scanAllDeviceAndDirectoryAudio(context.applicationContext, dirs)
                    mainHandler.post { result.success(scanned) }
                }
            }
            "playStream" -> {
                val videoId = call.argument<String>("videoId")?.trim()
                if (videoId.isNullOrEmpty()) {
                    result.error("INVALID_ARGS", "Missing videoId", null)
                    return
                }
                val streamUrl = call.argument<String>("streamUrl")?.trim()
                val userAgent = call.argument<String>("userAgent")?.trim()
                val title = call.argument<String>("title")?.trim()
                val artist = call.argument<String>("artist")?.trim()
                val album = call.argument<String>("album")?.trim()
                val thumbnailUrl = call.argument<String>("thumbnailUrl")?.trim()
                val hintDurationMs = call.argument<Number>("durationMs")?.toInt() ?: 0
                playStream(
                    context.applicationContext,
                    videoId = videoId,
                    streamUrl = streamUrl,
                    userAgent = userAgent,
                    title = title,
                    artist = artist,
                    album = album,
                    thumbnailUrl = thumbnailUrl,
                    hintDurationMs = hintDurationMs,
                    result = result,
                )
            }
            "preloadNext" -> {
                val ok = try {
                    preloadNext(
                        context.applicationContext,
                        videoId = call.argument<String>("videoId")?.trim(),
                        filePath = call.argument<String>("path")?.trim(),
                        streamUrl = call.argument<String>("streamUrl")?.trim(),
                        userAgent = call.argument<String>("userAgent")?.trim(),
                        title = call.argument<String>("title")?.trim(),
                        artist = call.argument<String>("artist")?.trim(),
                        album = call.argument<String>("album")?.trim(),
                        thumbnailUrl = call.argument<String>("thumbnailUrl")?.trim(),
                        artworkPath = call.argument<String>("artworkPath")?.trim(),
                        hintDurationMs = call.argument<Number>("durationMs")?.toInt() ?: 0,
                    )
                } catch (_: Exception) {
                    false
                }
                result.success(ok)
            }
            "clearPreloadedNext" -> {
                synchronized(lock) {
                    val p = exoPlayer
                    if (p != null) removeNextItemsLocked(p)
                    preloadedNext = null
                }
                result.success(true)
            }
            "setStreamGain" -> {
                val videoId = call.argument<String>("videoId")?.trim()
                val gain = call.argument<Number>("gain")?.toFloat()?.coerceIn(0.1f, 1f)
                if (!videoId.isNullOrEmpty() && gain != null) {
                    synchronized(lock) {
                        streamGains[videoId] = gain
                        if (currentPath == "ytm://$videoId") {
                            currentGain = gainForLocked(videoId)
                            applyVolumeLocked()
                        }
                    }
                }
                result.success(true)
            }
            "setNormalizeVolume" -> {
                val enabled = call.argument<Boolean>("enabled") ?: true
                synchronized(lock) {
                    normalizeVolume = enabled
                    currentGain = gainForLocked(currentPath?.takeIf { it.startsWith("ytm://") }?.removePrefix("ytm://"))
                    applyVolumeLocked()
                }
                result.success(true)
            }
            "setCrossfadeSeconds" -> {
                val seconds = (call.argument<Number>("seconds")?.toInt() ?: 0).coerceIn(0, 12)
                synchronized(lock) {
                    val changed = crossfadeMs != seconds * 1000L
                    crossfadeMs = seconds * 1000L
                    if (changed) {
                        // The next song is queued differently per mode; Dart queues it again.
                        exoPlayer?.let { removeNextItemsLocked(it) }
                        finishMixLocked()
                    }
                    if (crossfadeMs == 0L) {
                        fadeInPending = false
                        applyVolumeLocked()
                    }
                }
                scheduleFadeTick()
                result.success(true)
            }
            "setSkipSilence" -> {
                val enabled = call.argument<Boolean>("enabled") ?: true
                synchronized(lock) {
                    skipSilenceBetweenTracks = enabled
                    try {
                        exoPlayer?.skipSilenceEnabled = enabled
                        standbyPlayer?.skipSilenceEnabled = enabled
                    } catch (_: Exception) {}
                }
                result.success(true)
            }
            "skipToPreloaded" -> {
                val fade = call.argument<Boolean>("fade") ?: false
                skipToPreloaded(context.applicationContext, fade, result)
            }
            "setNotificationFavorite" -> {
                VyroPlaybackService.setFavorite(call.argument<Boolean>("isFavorite") == true)
                result.success(true)
            }
            "warmUp" -> {
                warmUpEngine(context.applicationContext)
                result.success(true)
            }
            "purgeStreamCache" -> {
                val videoId = call.argument<String>("videoId")?.trim()
                if (videoId.isNullOrEmpty()) {
                    result.success(false)
                    return
                }
                Thread {
                    try {
                        val cache = getOrCreateCache(context.applicationContext)
                        synchronized(streamCacheMetaLock) {
                            cache.removeResource("$STREAM_CACHE_PREFIX$videoId")
                        }
                    } catch (_: Exception) {}
                    mainHandler.post { result.success(true) }
                }.start()
            }
            "getCachedVideoIds" -> {
                executor.execute {
                    val ids = getCachedVideoIds(context.applicationContext)
                    mainHandler.post { result.success(ids) }
                }
            }
            "getMusicCacheStats" -> {
                executor.execute {
                    val stats = getMusicCacheStats(context.applicationContext)
                    mainHandler.post { result.success(stats) }
                }
            }
            "setMusicCacheLimitMb" -> {
                val rawLimitMb = call.argument<Number>("limitMb")?.toInt() ?: DEFAULT_CACHE_LIMIT_MB
                // limitMb <= 0 means the Dart "Usar caché" switch is off.
                val writesEnabled = rawLimitMb > 0
                cacheWritesEnabled = writesEnabled
                context.applicationContext.getSharedPreferences(CACHE_PREFS, Context.MODE_PRIVATE)
                    .edit()
                    .putBoolean(PREF_CACHE_WRITES_ENABLED, writesEnabled)
                    .apply()
                if (writesEnabled) {
                    setMusicCacheLimitMb(context.applicationContext, rawLimitMb.coerceIn(100, 4096))
                }
                result.success(true)
            }
            "clearMusicCache" -> {
                clearMusicCache(context.applicationContext)
                result.success(true)
            }
            "prefetchStream" -> {
                val videoId = call.argument<String>("videoId")?.trim()
                val streamUrl = call.argument<String>("streamUrl")?.trim()
                val userAgent = call.argument<String>("userAgent")?.trim()
                val maxBytes = (call.argument<Number>("maxBytes")?.toLong() ?: (192L * 1024L))
                    .coerceIn(32L * 1024L, 1024L * 1024L)
                if (videoId.isNullOrEmpty() || streamUrl.isNullOrEmpty()) {
                    result.success(false)
                    return
                }
                prefetchStream(
                    context.applicationContext,
                    videoId = videoId,
                    streamUrl = streamUrl,
                    userAgent = userAgent,
                    maxBytes = maxBytes,
                )
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun readConfiguredCacheLimitMb(context: Context): Int {
        val prefs = context.getSharedPreferences(CACHE_PREFS, Context.MODE_PRIVATE)
        return prefs.getInt(PREF_CACHE_LIMIT_MB, DEFAULT_CACHE_LIMIT_MB).coerceIn(100, 4096)
    }

    private var engineWarmed = false

    /**
     * First-song latency: the song-cache index (SQLite + cache folder scan), the
     * Media3 classes and the audio decoders are all built lazily, so the first tap
     * paid for them on the UI thread. Do the cache part on a worker thread and a
     * throwaway player build on an idle main-thread tick, never while playing.
     */
    private fun warmUpEngine(context: Context) {
        if (engineWarmed) return
        engineWarmed = true
        Thread {
            try {
                getOrCreateCache(context)
            } catch (_: Exception) {}
            mainHandler.post {
                try {
                    synchronized(lock) {
                        if (exoPlayer != null) return@post
                        val probe = createConfiguredExoPlayer(context)
                        probe.release()
                    }
                } catch (_: Exception) {}
            }
        }.start()
    }

    private fun getOrCreateCache(context: Context): SimpleCache {
        synchronized(lock) {
            val existing = musicCache
            if (existing != null) return existing
            val limitMb = readConfiguredCacheLimitMb(context)
            activeCacheLimitMb = limitMb
            cacheWritesEnabled = context.getSharedPreferences(CACHE_PREFS, Context.MODE_PRIVATE)
                .getBoolean(PREF_CACHE_WRITES_ENABLED, true)
            val cacheDir = File(context.filesDir, CACHE_DIR_NAME).apply {
                if (!exists()) mkdirs()
            }
            val legacyDir = File(context.filesDir, LEGACY_CACHE_DIR_NAME)
            if (legacyDir.exists()) {
                executor.execute {
                    try {
                        legacyDir.deleteRecursively()
                    } catch (_: Exception) {}
                }
            }
            val dbProvider = cacheDatabaseProvider ?: StandaloneDatabaseProvider(context.applicationContext).also {
                cacheDatabaseProvider = it
            }
            val evictor = LeastRecentlyUsedCacheEvictor(limitMb.toLong() * 1024L * 1024L)
            return SimpleCache(cacheDir, evictor, dbProvider).also {
                musicCache = it
            }
        }
    }

    private fun extractStreamSignature(streamUrl: String?): Pair<String, Long>? {
        if (streamUrl.isNullOrBlank()) return null
        return try {
            val uri = Uri.parse(streamUrl)
            val itag = uri.getQueryParameter("itag")?.trim().orEmpty()
            val clenStr = uri.getQueryParameter("clen")?.trim().orEmpty()
            val clen = clenStr.toLongOrNull() ?: -1L
            if (itag.isEmpty() && clen <= 0L) return null
            Pair("${itag}_${clen}", clen)
        } catch (_: Exception) {
            null
        }
    }

    /**
     * Ensures cached bytes for [cacheKey] strictly belong to the exact (itag, clen)
     * stream variant being opened. If another bitrate/container was cached earlier
     * under this key, removes it cleanly so ExoPlayer never splices mismatched streams.
     */
    private fun validateAndPrepareStreamCache(
        cache: SimpleCache,
        cacheKey: String,
        streamUrl: String?,
    ) {
        val sigInfo = extractStreamSignature(streamUrl) ?: return
        val (sig, expectedClen) = sigInfo
        synchronized(streamCacheMetaLock) {
            try {
                val meta = cache.getContentMetadata(cacheKey)
                val storedSig = meta.get(META_STREAM_SIG, "") ?: ""
                val storedLen = ContentMetadata.getContentLength(meta)
                val hasAnyData = try {
                    cache.keys.contains(cacheKey)
                } catch (_: Exception) {
                    false
                }
                val clenMismatch = expectedClen > 0L && storedLen > 0L && storedLen != expectedClen
                val sigMismatch = storedSig.isNotEmpty() && storedSig != sig
                if (hasAnyData && (sigMismatch || clenMismatch || storedSig.isEmpty())) {
                    try {
                        cache.removeResource(cacheKey)
                    } catch (_: Exception) {}
                }
                if (storedSig != sig) {
                    val mutations = ContentMetadataMutations().apply {
                        set(META_STREAM_SIG, sig)
                    }
                    cache.applyContentMetadataMutations(cacheKey, mutations)
                }
            } catch (_: Exception) {}
        }
    }

    private fun isKeyPlayableOffline(cache: SimpleCache, cacheKey: String): Boolean {
        return try {
            val metaLen = ContentMetadata.getContentLength(cache.getContentMetadata(cacheKey))
            if (metaLen <= 0L) return false
            val cachedBytes = cache.getCachedBytes(cacheKey, 0L, metaLen)
            cachedBytes >= (metaLen - 2048L).coerceAtLeast(1L)
        } catch (_: Exception) {
            false
        }
    }

    private fun getCachedVideoIds(context: Context): List<String> {
        val cache = getOrCreateCache(context)
        val ids = mutableListOf<String>()
        for (key in cache.keys) {
            if (key.startsWith(STREAM_CACHE_PREFIX) && isKeyPlayableOffline(cache, key)) {
                ids.add(key.removePrefix(STREAM_CACHE_PREFIX))
            }
        }
        return ids
    }

    private fun getMusicCacheStats(context: Context): Map<String, Any> {
        val cache = getOrCreateCache(context)
        val limitMb = readConfiguredCacheLimitMb(context)
        var count = 0
        for (key in cache.keys) {
            if (key.startsWith(STREAM_CACHE_PREFIX) && isKeyPlayableOffline(cache, key)) {
                count++
            }
        }
        return mapOf(
            "sizeBytes" to cache.cacheSpace,
            "limitMb" to limitMb,
            "count" to count,
        )
    }

    private fun setMusicCacheLimitMb(context: Context, limitMb: Int) {
        context.getSharedPreferences(CACHE_PREFS, Context.MODE_PRIVATE)
            .edit()
            .putInt(PREF_CACHE_LIMIT_MB, limitMb)
            .apply()
        synchronized(lock) {
            activeCacheLimitMb = limitMb
            val isStreamingNow = (currentPath?.startsWith("ytm://") == true ||
                preloadedNext?.isStream == true) && exoPlayer != null
            if (!isStreamingNow && musicCache != null) {
                try { musicCache?.release() } catch (_: Exception) {}
                musicCache = null
            }
        }
    }

    private fun clearMusicCache(context: Context) {
        mainHandler.removeCallbacks(progressRunnable)
        synchronized(lock) {
            if (currentPath?.startsWith("ytm://") == true || preloadedNext?.isStream == true) {
                releasePlayerLocked(context)
                currentPath = null
            }
            try { musicCache?.release() } catch (_: Exception) {}
            musicCache = null
            for (dirName in listOf(CACHE_DIR_NAME, LEGACY_CACHE_DIR_NAME)) {
                val cacheDir = File(context.filesDir, dirName)
                if (cacheDir.exists()) {
                    cacheDir.deleteRecursively()
                }
            }
        }
        emitState(completed = false)
    }

    private fun createConfiguredExoPlayer(context: Context): ExoPlayer {
        val appCtx = context.applicationContext
        val attrs = Media3AudioAttributes.Builder()
            .setUsage(C.USAGE_MEDIA)
            .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
            .build()
        val isTv = isTvDevice(appCtx)
        val loadControl = DefaultLoadControl.Builder()
            .setBufferDurationsMs(
                // TV boxes have little RAM: ~10 s ahead in total, which also bounds how much
                // of the preloaded next track is buffered (8-10 s).
                if (isTv) 8_000 else 15_000, // minBufferMs
                if (isTv) 10_000 else 45_000, // maxBufferMs
                900,    // bufferForPlaybackMs — fast start with safe AudioTrack/A2DP headroom
                1_800,  // bufferForPlaybackAfterRebufferMs
            )
            .setPrioritizeTimeOverSizeThresholds(true)
            .build()
        val levels = LevelTracker()
        val renderersFactory = object : DefaultRenderersFactory(appCtx) {
            // Same sink DefaultRenderersFactory builds, but with a music-tuned silence skipper
            // (the default one is tuned for speech). Speed (Sonic) stays in the chain, so
            // playback speed and the audio session id (equalizer) are unaffected.
            override fun buildAudioSink(
                context: Context,
                enableFloatOutput: Boolean,
                enableAudioTrackPlaybackParams: Boolean,
            ): AudioSink? {
                val silenceSkipper = SilenceSkippingAudioProcessor(
                    1_200_000L, // minimumSilenceDurationUs: only dead air >= 1.2 s is touched
                    0.15f,      // silenceRetentionRatio: keep 15% of the silence...
                    500_000L,   // maxSilenceToKeepDurationUs: ...but never more than 0.5 s
                    10,         // minVolumeToKeepPercentageWhenMuting
                    100.toShort(), // silenceThresholdLevel (~ -50 dBFS on 16-bit PCM)
                )
                return DefaultAudioSink.Builder(context)
                    .setEnableFloatOutput(enableFloatOutput)
                    .setEnableAudioTrackPlaybackParams(enableAudioTrackPlaybackParams)
                    .setAudioProcessorChain(
                        DefaultAudioSink.DefaultAudioProcessorChain(
                            arrayOf<AudioProcessor>(LevelTapProcessor(levels)),
                            silenceSkipper,
                            SonicAudioProcessor(),
                        ),
                    )
                    .build()
            }
        }.setEnableDecoderFallback(true)
        val player = ExoPlayer.Builder(appCtx, renderersFactory)
            .setAudioAttributes(attrs, false)
            .setHandleAudioBecomingNoisy(true)
            .setWakeMode(C.WAKE_MODE_NETWORK)
            .setLoadControl(loadControl)
            .build()
        levelTrackers[player] = levels
        // Gapless: never pause between playlist items (the preloaded next one).
        player.setPauseAtEndOfMediaItems(false)
        try {
            player.skipSilenceEnabled = skipSilenceBetweenTracks
        } catch (_: Exception) {}
        player.addAnalyticsListener(object : AnalyticsListener {
            override fun onAudioSinkError(
                eventTime: AnalyticsListener.EventTime,
                audioSinkError: Exception,
            ) {
                val ctx = appContext ?: appCtx
                mainHandler.post {
                    synchronized(lock) {
                        if (exoPlayer === player) {
                            isBuffering = false
                            releasePlayerLocked(ctx)
                            currentPath = null
                        } else {
                            discardSecondaryLocked(player)
                            return@post
                        }
                    }
                    emitPlayerError(audioSinkError.localizedMessage ?: "Error en la salida de audio")
                    emitState(completed = false)
                }
            }

            override fun onAudioCodecError(
                eventTime: AnalyticsListener.EventTime,
                audioCodecError: Exception,
            ) {
                val ctx = appContext ?: appCtx
                mainHandler.post {
                    synchronized(lock) {
                        if (exoPlayer === player) {
                            isBuffering = false
                            releasePlayerLocked(ctx)
                            currentPath = null
                        } else {
                            discardSecondaryLocked(player)
                            return@post
                        }
                    }
                    emitPlayerError(audioCodecError.localizedMessage ?: "Error de decodificación de audio")
                    emitState(completed = false)
                }
            }

            override fun onAudioUnderrun(
                eventTime: AnalyticsListener.EventTime,
                bufferSize: Int,
                bufferSizeMs: Long,
                elapsedSinceLastFeedMs: Long,
            ) {
                // Keep playback speed & volume healthy if AudioTrack briefly underruns on A2DP
                mainHandler.post {
                    synchronized(lock) {
                        if (exoPlayer === player && isPrepared) {
                            applyVolumeLocked()
                        }
                    }
                }
            }
        })
        player.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(playbackState: Int) {
                if (exoPlayer !== player) return
                val ctx = appContext ?: context.applicationContext
                when (playbackState) {
                    Player.STATE_BUFFERING -> {
                        synchronized(lock) { isBuffering = true }
                        emitState(completed = false)
                    }
                    Player.STATE_READY -> {
                        var artPathToFetch: String? = null
                        var artUrlToFetch: String? = null
                        var artFileToFetch: File? = null
                        synchronized(lock) {
                            isBuffering = false
                            isPrepared = true
                            isPrimaryPlaybackBuffering = false
                            applyVolumeLocked()
                            val sid = player.audioSessionId
                            if (sid > 0 && sid != activeSessionId) {
                                activeSessionId = sid
                                if (hasAnyActiveDspLocked()) {
                                    attachEffectsToSessionLocked(ctx, sid)
                                }
                            }
                            applyPlaybackSpeedLocked()
                            if (pendingRemoteArtworkPath == currentPath &&
                                !pendingRemoteArtworkUrl.isNullOrBlank() &&
                                pendingRemoteArtworkFile != null
                            ) {
                                artPathToFetch = pendingRemoteArtworkPath
                                artUrlToFetch = pendingRemoteArtworkUrl
                                artFileToFetch = pendingRemoteArtworkFile
                                pendingRemoteArtworkPath = null
                                pendingRemoteArtworkUrl = null
                                pendingRemoteArtworkFile = null
                            }
                        }
                        if (artPathToFetch != null && artUrlToFetch != null && artFileToFetch != null) {
                            cacheRemoteArtwork(ctx, artPathToFetch!!, artUrlToFetch!!, artFileToFetch!!)
                        }
                        syncNotificationLocked(ctx)
                        emitState(completed = false)
                    }
                    Player.STATE_ENDED -> {
                        // The mix point never came (unknown length, slow network):
                        // hand over now, exactly like a gapless change.
                        if (startMix(ctx, 0L, autoAdvanced = true)) return
                        mainHandler.removeCallbacks(progressRunnable)
                        synchronized(lock) { isBuffering = false }
                        emitState(completed = true)
                        syncNotificationLocked(ctx)
                    }
                    Player.STATE_IDLE -> {
                        synchronized(lock) { isBuffering = false }
                    }
                }
            }

            override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
                if (mediaItem == null || exoPlayer !== player) return
                if (reason == Player.MEDIA_ITEM_TRANSITION_REASON_AUTO ||
                    reason == Player.MEDIA_ITEM_TRANSITION_REASON_SEEK
                ) {
                    val ctx = appContext ?: context.applicationContext
                    promotePreloadedNext(
                        ctx,
                        mediaItem.mediaId,
                        reason == Player.MEDIA_ITEM_TRANSITION_REASON_AUTO,
                    )
                }
            }

            override fun onIsPlayingChanged(playing: Boolean) {
                if (exoPlayer !== player) return
                val ctx = appContext ?: context.applicationContext
                if (!playing && !player.playWhenReady) {
                    synchronized(lock) { if (fadingPlayer != null) finishMixLocked() }
                }
                if (playing) {
                    mainHandler.removeCallbacks(progressRunnable)
                    mainHandler.postDelayed(progressRunnable, 250L)
                    scheduleFadeTick()
                } else {
                    mainHandler.removeCallbacks(progressRunnable)
                }
                syncNotificationLocked(ctx)
                emitState(completed = false)
            }

            override fun onAudioSessionIdChanged(audioSessionId: Int) {
                if (exoPlayer !== player) return
                val ctx = appContext ?: context.applicationContext
                synchronized(lock) {
                    if (audioSessionId > 0 && audioSessionId != activeSessionId) {
                        activeSessionId = audioSessionId
                        if (hasAnyActiveDspLocked()) {
                            attachEffectsToSessionLocked(ctx, audioSessionId)
                        }
                    }
                }
            }

            override fun onPlayerError(error: PlaybackException) {
                if (exoPlayer !== player) {
                    synchronized(lock) { discardSecondaryLocked(player) }
                    return
                }
                val ctx = appContext ?: context.applicationContext
                mainHandler.removeCallbacks(progressRunnable)
                synchronized(lock) {
                    isBuffering = false
                    releasePlayerLocked(ctx)
                    currentPath = null
                }
                // "Source error" alone says nothing: add the code and, for HTTP
                // failures, the status so Dart can tell an expired URL apart.
                val status = (error.cause as? HttpDataSource.InvalidResponseCodeException)
                    ?.responseCode
                val detail = listOfNotNull(error.errorCodeName, status?.toString())
                    .joinToString(" ")
                emitPlayerError(
                    "${error.localizedMessage ?: "Error al reproducir audio"} [$detail]"
                )
                emitState(completed = false)
            }
        })
        return player
    }

    private fun acquireOrReusePlayerLocked(context: Context): ExoPlayer {
        // Recreate a clean ExoPlayer + AudioTrack session per track to avoid Xiaomi/HyperOS
        // & Bluetooth AudioSession HAL stalls where timeline continues while audio goes silent.
        releasePlayerLocked(context)
        return createConfiguredExoPlayer(context).also {
            exoPlayer = it
        }
    }

    private fun buildCacheDataSourceFactory(
        cache: SimpleCache,
        userAgent: String?,
    ): CacheDataSource.Factory {
        val httpFactory = DefaultHttpDataSource.Factory()
            .setAllowCrossProtocolRedirects(true)
            .setConnectTimeoutMs(8000)
            .setReadTimeoutMs(12000)
            .apply {
                if (!userAgent.isNullOrBlank()) {
                    setUserAgent(userAgent)
                }
            }
        val chunkedYoutubeFactory = DataSource.Factory {
            VyroYoutubeChunkedDataSource(httpFactory.createDataSource())
        }
        return CacheDataSource.Factory()
            .setCache(cache)
            .setUpstreamDataSourceFactory(chunkedYoutubeFactory)
            .setFlags(CacheDataSource.FLAG_IGNORE_CACHE_ON_ERROR)
            .setCacheWriteDataSinkFactory(
                // null = read-only cache (cache switch off): still serves saved songs.
                if (cacheWritesEnabled) {
                    CacheDataSink.Factory()
                        .setCache(cache)
                        .setFragmentSize(512L * 1024L)
                } else {
                    null
                }
            )
    }

    private fun playFile(
        context: Context,
        path: String,
        title: String?,
        artist: String?,
        album: String?,
        artworkPath: String?,
        hintDurationMs: Int,
        result: MethodChannel.Result,
    ) {
        val file = File(path)
        if (!file.exists()) {
            result.error("NOT_FOUND", "Archivo no encontrado: $path", null)
            return
        }

        mainHandler.removeCallbacks(progressRunnable)
        requestAudioFocus(context)
        activePlaybackVideoId = null
        prefetchGeneration++
        isPrimaryPlaybackBuffering = false
        pendingRemoteArtworkPath = null
        pendingRemoteArtworkUrl = null
        pendingRemoteArtworkFile = null

        synchronized(lock) {
            val player = acquireOrReusePlayerLocked(context)
            try {
                currentGain = 1f
                currentUserAgent = null
                currentPath = file.absolutePath
                currentTitle = title?.takeIf { it.isNotEmpty() } ?: file.nameWithoutExtension
                currentArtist = artist?.takeIf { it.isNotEmpty() } ?: "Artista desconocido"
                currentAlbum = album ?: ""
                currentArtworkPath = artworkPath
                currentFallbackDurationMs = maxOf(0, hintDurationMs)
                isPrepared = true
                isBuffering = false

                val mediaItem = MediaItem.fromUri(Uri.fromFile(file))
                player.setMediaItem(mediaItem)
                player.prepare()
                applyPlaybackSpeedLocked()
                player.play()
            } catch (e: Exception) {
                releasePlayerLocked(context)
                currentPath = null
                result.error("PLAY_ERROR", e.message ?: "No se pudo reproducir el archivo", null)
                return
            }
        }

        // Lazy-enrich cover art & duration in background if missing
        if (currentArtworkPath.isNullOrEmpty() || currentFallbackDurationMs <= 0) {
            executor.execute {
                val meta = extractMetadata(context, file)
                val art = meta["artworkPath"] as? String
                val metaDur = (meta["durationMs"] as? Number)?.toInt() ?: 0
                var updated = false
                synchronized(lock) {
                    if (currentPath == file.absolutePath) {
                        if (currentArtworkPath.isNullOrEmpty() && !art.isNullOrEmpty()) {
                            currentArtworkPath = art
                            updated = true
                        }
                        if (currentFallbackDurationMs <= 0 && metaDur > 0) {
                            currentFallbackDurationMs = metaDur
                            updated = true
                        }
                    }
                }
                if (updated) {
                    mainHandler.post {
                        syncNotificationLocked(context)
                        emitState(completed = false)
                    }
                }
            }
        }

        syncNotificationLocked(context)
        emitState(completed = false)
        mainHandler.postDelayed(progressRunnable, 250L)
        result.success(buildStateMap(completed = false))
    }

    private fun playStream(
        context: Context,
        videoId: String,
        streamUrl: String?,
        userAgent: String?,
        title: String?,
        artist: String?,
        album: String?,
        thumbnailUrl: String?,
        hintDurationMs: Int,
        result: MethodChannel.Result,
    ) {
        val cache = getOrCreateCache(context)
        val cacheKey = "$STREAM_CACHE_PREFIX$videoId"

        mainHandler.removeCallbacks(progressRunnable)
        requestAudioFocus(context)
        activePlaybackVideoId = videoId
        prefetchGeneration++

        if (!streamUrl.isNullOrBlank()) {
            validateAndPrepareStreamCache(cache, cacheKey, streamUrl)
        }

        val hasFullCached = isKeyPlayableOffline(cache, cacheKey)
        val hasWarmHead = try {
            cache.getCachedBytes(cacheKey, 0L, 64L * 1024L) > 0L
        } catch (_: Exception) {
            false
        }

        if (streamUrl.isNullOrBlank() && !hasFullCached) {
            result.error("NOT_CACHED", "Sin conexión y sin copia completa en caché para $videoId", null)
            return
        }

        isPrimaryPlaybackBuffering = !hasFullCached && !hasWarmHead

        val streamPathKey = "ytm://$videoId"
        val cachedArtFile = File(context.cacheDir, "thumb_ytm_${md5(videoId)}.jpg")

        synchronized(lock) {
            val player = acquireOrReusePlayerLocked(context)
            try {
                val cacheDataSourceFactory = buildCacheDataSourceFactory(cache, userAgent)
                val extractorsFactory = DefaultExtractorsFactory()

                val effectiveUri = streamUrl?.takeIf { it.isNotBlank() }
                    ?: "https://vyro.cache/$cacheKey"
                val mediaItem = MediaItem.Builder()
                    .setUri(effectiveUri)
                    .setMediaId(videoId)
                    .setCustomCacheKey(cacheKey)
                    .build()
                val mediaSource = ProgressiveMediaSource.Factory(
                    cacheDataSourceFactory,
                    extractorsFactory,
                ).createMediaSource(mediaItem)

                currentGain = gainForLocked(videoId)
                applyVolumeLocked()
                currentUserAgent = userAgent
                currentPath = streamPathKey
                currentTitle = title?.takeIf { it.isNotEmpty() } ?: "YouTube Music"
                currentArtist = artist?.takeIf { it.isNotEmpty() } ?: "Artista desconocido"
                currentAlbum = album ?: ""
                currentArtworkPath = if (cachedArtFile.exists() && cachedArtFile.length() > 0L) {
                    cachedArtFile.absolutePath
                } else {
                    null
                }
                currentFallbackDurationMs = maxOf(0, hintDurationMs)
                isPrepared = true
                isBuffering = !hasFullCached && !hasWarmHead

                player.setMediaSource(mediaSource)
                player.prepare()
                applyPlaybackSpeedLocked()
                player.play()
            } catch (e: Exception) {
                releasePlayerLocked(context)
                currentPath = null
                result.error("STREAM_ERROR", e.message ?: "No se pudo reproducir el stream", null)
                return
            }
        }

        // Defer remote artwork fetch while first audio chunks buffer, so 100% bandwidth serves playback
        if (!thumbnailUrl.isNullOrBlank() && (!cachedArtFile.exists() || cachedArtFile.length() == 0L)) {
            if (hasFullCached || hasWarmHead) {
                cacheRemoteArtwork(context, streamPathKey, thumbnailUrl, cachedArtFile)
            } else {
                synchronized(lock) {
                    pendingRemoteArtworkPath = streamPathKey
                    pendingRemoteArtworkUrl = thumbnailUrl
                    pendingRemoteArtworkFile = cachedArtFile
                }
            }
        } else {
            synchronized(lock) {
                pendingRemoteArtworkPath = null
                pendingRemoteArtworkUrl = null
                pendingRemoteArtworkFile = null
            }
        }

        syncNotificationLocked(context)
        emitState(completed = false)
        mainHandler.postDelayed(progressRunnable, 250L)
        result.success(buildStateMap(completed = false))
    }

    // ─── Gapless next-item preloading ───────────────────────────────────────────

    private fun removeNextItemsLocked(player: ExoPlayer) {
        try {
            val cur = player.currentMediaItemIndex
            val count = player.mediaItemCount
            if (cur >= 0 && count > cur + 1) {
                player.removeMediaItems(cur + 1, count)
            }
        } catch (_: Exception) {}
        preloadedNext = null
        releaseStandbyLocked()
    }

    private fun trimPlayedItemsLocked() {
        val p = exoPlayer ?: return
        try {
            val cur = p.currentMediaItemIndex
            if (cur > 0) {
                p.removeMediaItems(0, cur)
            }
        } catch (_: Exception) {}
    }

    /**
     * Appends the next track to the player's playlist (replacing any earlier one) so ExoPlayer
     * buffers it in memory (bounded by the load control) and switches gaplessly.
     * Returns false when it cannot be queued; Dart then plays it from scratch.
     */
    private fun preloadNext(
        context: Context,
        videoId: String?,
        filePath: String?,
        streamUrl: String?,
        userAgent: String?,
        title: String?,
        artist: String?,
        album: String?,
        thumbnailUrl: String?,
        artworkPath: String?,
        hintDurationMs: Int,
    ): Boolean {
        synchronized(lock) {
            val player = exoPlayer ?: return false
            val st = player.playbackState
            if (!isPrepared || currentPath == null ||
                st == Player.STATE_IDLE || st == Player.STATE_ENDED
            ) {
                return false
            }
        }

        val mediaSource: androidx.media3.exoplayer.source.MediaSource?
        val mediaItem: MediaItem
        val next: PreloadedNext
        if (!filePath.isNullOrEmpty()) {
            val file = File(filePath)
            if (!file.exists()) return false
            val metadata = Media3MediaMetadata.Builder()
                .setTitle(title?.takeIf { it.isNotEmpty() } ?: file.nameWithoutExtension)
                .setArtist(artist?.takeIf { it.isNotEmpty() } ?: "Artista desconocido")
                .setAlbumTitle(album ?: "")
                .build()
            mediaItem = MediaItem.Builder()
                .setUri(Uri.fromFile(file))
                .setMediaId(file.absolutePath)
                .setMediaMetadata(metadata)
                .build()
            mediaSource = null
            next = PreloadedNext(
                path = file.absolutePath,
                mediaId = file.absolutePath,
                title = title?.takeIf { it.isNotEmpty() } ?: file.nameWithoutExtension,
                artist = artist?.takeIf { it.isNotEmpty() } ?: "Artista desconocido",
                album = album ?: "",
                artworkPath = artworkPath,
                durationMs = maxOf(0, hintDurationMs),
                videoId = null,
                thumbnailUrl = null,
                isStream = false,
                userAgent = null,
            )
        } else if (!videoId.isNullOrEmpty()) {
            val cache = getOrCreateCache(context)
            val cacheKey = "$STREAM_CACHE_PREFIX$videoId"
            if (!streamUrl.isNullOrBlank()) {
                validateAndPrepareStreamCache(cache, cacheKey, streamUrl)
            }
            if (streamUrl.isNullOrBlank() && !isKeyPlayableOffline(cache, cacheKey)) return false
            val effectiveUri = streamUrl?.takeIf { it.isNotBlank() }
                ?: "https://vyro.cache/$cacheKey"
            val safeTitle = title?.takeIf { it.isNotEmpty() } ?: "YouTube Music"
            val safeArtist = artist?.takeIf { it.isNotEmpty() } ?: "Artista desconocido"
            val metadata = Media3MediaMetadata.Builder()
                .setTitle(safeTitle)
                .setArtist(safeArtist)
                .setAlbumTitle(album ?: "")
                .build()
            mediaItem = MediaItem.Builder()
                .setUri(effectiveUri)
                .setMediaId(videoId)
                .setCustomCacheKey(cacheKey)
                .setMediaMetadata(metadata)
                .build()
            mediaSource = ProgressiveMediaSource.Factory(
                buildCacheDataSourceFactory(cache, userAgent),
                DefaultExtractorsFactory(),
            ).createMediaSource(mediaItem)
            next = PreloadedNext(
                path = "ytm://$videoId",
                mediaId = videoId,
                title = safeTitle,
                artist = safeArtist,
                album = album ?: "",
                artworkPath = null,
                durationMs = maxOf(0, hintDurationMs),
                videoId = videoId,
                thumbnailUrl = thumbnailUrl,
                isStream = true,
                userAgent = userAgent,
            )
            // Fetch the cover now so the notification is complete at hand-over.
            val artFile = File(context.cacheDir, "thumb_ytm_${md5(videoId)}.jpg")
            if (!thumbnailUrl.isNullOrBlank() && (!artFile.exists() || artFile.length() == 0L)) {
                cacheRemoteArtwork(context, next.path, thumbnailUrl, artFile)
            }
        } else {
            return false
        }

        synchronized(lock) {
            val player = exoPlayer ?: return false
            val st = player.playbackState
            if (!isPrepared || st == Player.STATE_IDLE || st == Player.STATE_ENDED) return false
            removeNextItemsLocked(player)
            try {
                if (mixesWithTwoPlayers()) {
                    prepareStandby = {
                        val standby = createConfiguredExoPlayer(context)
                        standbyPlayer = standby
                        // Same audio session, so the equalizer keeps applying after the change.
                        val session = player.audioSessionId
                        if (session != C.AUDIO_SESSION_ID_UNSET) standby.setAudioSessionId(session)
                        standby.volume = 0f
                        if (mediaSource != null) {
                            standby.setMediaSource(mediaSource)
                        } else {
                            standby.setMediaItem(mediaItem)
                        }
                        standby.playbackParameters = PlaybackParameters(playbackSpeed)
                        standby.prepare()
                    }
                } else if (mediaSource != null) {
                    player.addMediaSource(mediaSource)
                } else {
                    player.addMediaItem(mediaItem)
                }
            } catch (_: Exception) {
                releaseStandbyLocked()
                return false
            }
            preloadedNext = next
            cueStandbyLocked()
        }
        val playing = synchronized(lock) {
            val path = currentPath
            val item = exoPlayer?.currentMediaItem
            if (prepareStandby != null && path != null && item != null) path to item else null
        }
        if (playing != null) {
            requestEdges(context, playing.first, playing.second, currentUserAgent)
            requestEdges(context, next.path, mediaItem, next.userAgent)
        }
        return true
    }

    /** The player moved (or was moved) onto the preloaded item: sync our state + notification. */
    private fun promotePreloadedNext(context: Context, mediaId: String, autoAdvanced: Boolean) {
        var artUrl: String? = null
        var artFile: File? = null
        var artPath: String? = null
        var enrichFile: File? = null
        synchronized(lock) {
            val next = preloadedNext ?: return
            if (next.mediaId != mediaId) return
            preloadedNext = null
            currentPath = next.path
            currentUserAgent = next.userAgent
            currentTitle = next.title
            currentArtist = next.artist
            currentAlbum = next.album
            currentFallbackDurationMs = maxOf(0, next.durationMs)
            isBuffering = false
            isPrimaryPlaybackBuffering = false
            prefetchGeneration++
            activePlaybackVideoId = next.videoId
            pendingRemoteArtworkPath = null
            pendingRemoteArtworkUrl = null
            pendingRemoteArtworkFile = null
            val vid = next.videoId
            if (next.isStream && vid != null) {
                val f = File(context.cacheDir, "thumb_ytm_${md5(vid)}.jpg")
                if (f.exists() && f.length() > 0L) {
                    currentArtworkPath = f.absolutePath
                } else {
                    currentArtworkPath = null
                    if (!next.thumbnailUrl.isNullOrBlank()) {
                        artUrl = next.thumbnailUrl
                        artFile = f
                        artPath = next.path
                    }
                }
            } else {
                currentArtworkPath = next.artworkPath
                if (currentArtworkPath.isNullOrEmpty() || currentFallbackDurationMs <= 0) {
                    enrichFile = File(next.path)
                }
            }
            currentGain = gainForLocked(next.videoId)
            fadeInPending = autoAdvanced && crossfadeMs > 0L && !mixesWithTwoPlayers()
            fadeInOverrideMs = 0L
        }

        val u = artUrl
        val f = artFile
        val p = artPath
        if (u != null && f != null && p != null) {
            cacheRemoteArtwork(context, p, u, f)
        }
        val ef = enrichFile
        if (ef != null) {
            executor.execute {
                val meta = extractMetadata(context, ef)
                val art = meta["artworkPath"] as? String
                val metaDur = (meta["durationMs"] as? Number)?.toInt() ?: 0
                var updated = false
                synchronized(lock) {
                    if (currentPath == ef.absolutePath) {
                        if (currentArtworkPath.isNullOrEmpty() && !art.isNullOrEmpty()) {
                            currentArtworkPath = art
                            updated = true
                        }
                        if (currentFallbackDurationMs <= 0 && metaDur > 0) {
                            currentFallbackDurationMs = metaDur
                            updated = true
                        }
                    }
                }
                if (updated) {
                    mainHandler.post {
                        syncNotificationLocked(context)
                        emitState(completed = false)
                    }
                }
            }
        }

        // Drop the finished item(s) so the playlist never holds more than current + next.
        mainHandler.post { synchronized(lock) { trimPlayedItemsLocked() } }
        syncNotificationLocked(context)
        emitState(completed = false, autoAdvanced = autoAdvanced)
        mainHandler.removeCallbacks(progressRunnable)
        mainHandler.postDelayed(progressRunnable, 250L)
        scheduleFadeTick()
    }

    /** Manual "next" onto the preloaded item: instant, with a short fade when a fade is enabled. */
    private fun skipToPreloaded(context: Context, fade: Boolean, result: MethodChannel.Result) {
        val canSkip = synchronized(lock) {
            val p = exoPlayer
            p != null && isPrepared && preloadedNext != null &&
                (standbyPlayer != null || p.hasNextMediaItem())
        }
        if (!canSkip) {
            result.success(null)
            return
        }
        val playing = synchronized(lock) { exoPlayer?.isPlaying == true }
        if (synchronized(lock) { standbyPlayer != null }) {
            // A quick blend instead of a cut, without making "next" feel slow.
            val overlap = if (fade && playing) MANUAL_MIX_MS else 0L
            val switched = startMix(context, overlap, autoAdvanced = false)
            result.success(if (switched) buildStateMap(completed = false) else null)
            return
        }
        if (fade && crossfadeMs > 0L && playing) {
            manualFadeActive = true
            val steps = floatArrayOf(0.66f, 0.33f, 0.0f)
            for (i in steps.indices) {
                mainHandler.postDelayed({
                    synchronized(lock) {
                        try {
                            exoPlayer?.volume = steps[i] * currentGain * duckFactor
                        } catch (_: Exception) {}
                    }
                }, 50L * i)
            }
            mainHandler.postDelayed({ performSkipToPreloaded(context, true, result) }, 150L)
        } else {
            performSkipToPreloaded(context, false, result)
        }
    }

    private fun performSkipToPreloaded(context: Context, fadeIn: Boolean, result: MethodChannel.Result) {
        var nextId: String? = null
        synchronized(lock) {
            val p = exoPlayer
            val next = preloadedNext
            if (p != null && next != null && p.hasNextMediaItem()) {
                nextId = next.mediaId
                try {
                    p.seekToNextMediaItem()
                } catch (_: Exception) {
                    nextId = null
                }
            }
        }
        val id = nextId
        manualFadeActive = false
        if (id == null) {
            synchronized(lock) {
                try {
                    applyVolumeLocked()
                } catch (_: Exception) {}
            }
            result.success(null)
            return
        }
        // Normally already promoted by onMediaItemTransition; promote is idempotent.
        promotePreloadedNext(context, id, autoAdvanced = false)
        if (fadeIn) {
            synchronized(lock) {
                fadeInPending = true
                fadeInOverrideMs = 150L
            }
            scheduleFadeTick()
        }
        result.success(buildStateMap(completed = false))
    }

    private fun prefetchStream(
        context: Context,
        videoId: String,
        streamUrl: String,
        userAgent: String?,
        maxBytes: Long,
    ) {
        if (videoId == activePlaybackVideoId || isPrimaryPlaybackBuffering) return
        if (!activePrefetchIds.add(videoId)) return
        val myGeneration = prefetchGeneration

        prefetchExecutor.execute {
            try {
                try {
                    Process.setThreadPriority(Process.THREAD_PRIORITY_BACKGROUND)
                } catch (_: Exception) {}

                if (myGeneration != prefetchGeneration ||
                    isPrimaryPlaybackBuffering ||
                    videoId == activePlaybackVideoId
                ) {
                    return@execute
                }
                val cache = getOrCreateCache(context)
                val cacheKey = "$STREAM_CACHE_PREFIX$videoId"
                validateAndPrepareStreamCache(cache, cacheKey, streamUrl)
                val alreadyCached = try {
                    cache.getCachedBytes(cacheKey, 0L, 128L * 1024L) >= 128L * 1024L
                } catch (_: Exception) {
                    false
                }
                if (alreadyCached) return@execute

                val dataSource = buildCacheDataSourceFactory(cache, userAgent).createDataSource()
                try {
                    val spec = DataSpec.Builder()
                        .setUri(streamUrl)
                        .setKey(cacheKey)
                        .setPosition(0L)
                        .setLength(maxBytes)
                        .build()
                    dataSource.open(spec)
                    val buf = ByteArray(16 * 1024)
                    var totalRead = 0L
                    while (totalRead < maxBytes &&
                        myGeneration == prefetchGeneration &&
                        !isPrimaryPlaybackBuffering &&
                        videoId != activePlaybackVideoId
                    ) {
                        val toRead = minOf(buf.size.toLong(), maxBytes - totalRead).toInt()
                        val n = dataSource.read(buf, 0, toRead)
                        if (n == C.RESULT_END_OF_INPUT) break
                        if (n > 0) totalRead += n
                    }
                } catch (_: Exception) {
                } finally {
                    try { dataSource.close() } catch (_: Exception) {}
                }
            } finally {
                activePrefetchIds.remove(videoId)
            }
        }
    }

    private fun cacheRemoteArtwork(
        context: Context,
        expectedPath: String,
        thumbnailUrl: String,
        targetFile: File,
    ) {
        executor.execute {
            try {
                val conn = (URL(thumbnailUrl).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 8000
                    readTimeout = 8000
                    instanceFollowRedirects = true
                }
                if (conn.responseCode in 200..299) {
                    val bytes = conn.inputStream.use { it.readBytes() }
                    if (bytes.isNotEmpty()) {
                        targetFile.writeBytes(bytes)
                        var shouldUpdate = false
                        synchronized(lock) {
                            if (currentPath == expectedPath) {
                                currentArtworkPath = targetFile.absolutePath
                                shouldUpdate = true
                            }
                        }
                        if (shouldUpdate) {
                            mainHandler.post { syncNotificationLocked(context) }
                        }
                    }
                }
                conn.disconnect()
            } catch (_: Exception) {}
        }
    }

    private fun hasAnyActiveDspLocked(): Boolean =
        eqEnabled || bassStrength > 0 || virtualizerStrength > 0 || loudnessGainMb > 0

    private fun ensureEffectsAttachedLocked(context: Context) {
        val sid = exoPlayer?.audioSessionId ?: activeSessionId
        if (sid > 0 && equalizer == null && bassBoost == null && virtualizer == null && loudnessEnhancer == null) {
            attachEffectsToSessionLocked(context, sid)
        }
    }

    private fun syncEffectsStateLocked(context: Context) {
        if (!hasAnyActiveDspLocked()) {
            releaseEffectsLocked(context)
            return
        }
        ensureEffectsAttachedLocked(context)
        applyAudioEffectsLocked()
    }

    private fun attachEffectsToSessionLocked(context: Context, sessionId: Int) {
        releaseEffectsLocked(context)
        if (sessionId <= 0 || !hasAnyActiveDspLocked()) return

        try {
            val openIntent = Intent(AudioEffect.ACTION_OPEN_AUDIO_EFFECT_CONTROL_SESSION).apply {
                putExtra(AudioEffect.EXTRA_AUDIO_SESSION, sessionId)
                putExtra(AudioEffect.EXTRA_PACKAGE_NAME, context.packageName)
                putExtra(AudioEffect.EXTRA_CONTENT_TYPE, AudioEffect.CONTENT_TYPE_MUSIC)
            }
            context.sendBroadcast(openIntent)
        } catch (_: Exception) {}

        try {
            val eq = Equalizer(100, sessionId)
            val bandsCount = eq.numberOfBands.toInt()
            val range = eq.bandLevelRange
            if (range.size >= 2) {
                cachedMinLevelMb = range[0].toInt()
                cachedMaxLevelMb = range[1].toInt()
            }
            val freqs = mutableListOf<Int>()
            for (i in 0 until bandsCount) {
                freqs.add(eq.getCenterFreq(i.toShort()) / 1000)
            }
            if (freqs.isNotEmpty()) {
                cachedCenterFreqsHz = freqs
            }
            val presets = mutableListOf<String>()
            for (p in 0 until eq.numberOfPresets) {
                presets.add(eq.getPresetName(p.toShort()))
            }
            cachedDevicePresets = presets

            if (desiredBandsMb.size != bandsCount) {
                desiredBandsMb = MutableList(bandsCount) { 0 }
            }
            equalizer = eq
            eqSupported = true
        } catch (_: Exception) {
            equalizer = null
            eqSupported = false
        }

        try {
            val bb = BassBoost(100, sessionId)
            bassBoost = bb
            bassSupported = bb.strengthSupported
        } catch (_: Exception) {
            bassBoost = null
            bassSupported = false
        }

        try {
            val virt = Virtualizer(100, sessionId)
            virtualizer = virt
            virtualizerSupported = virt.strengthSupported
        } catch (_: Exception) {
            virtualizer = null
            virtualizerSupported = false
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT) {
            try {
                loudnessEnhancer = LoudnessEnhancer(sessionId)
                loudnessSupported = true
            } catch (_: Exception) {
                loudnessEnhancer = null
                loudnessSupported = false
            }
        }

        applyAudioEffectsLocked()
    }

    private fun applySingleBandLocked(band: Int, levelMb: Int) {
        val eq = equalizer ?: return
        try {
            eq.enabled = eqEnabled
            if (band < eq.numberOfBands) {
                eq.setBandLevel(band.toShort(), levelMb.toShort())
            }
        } catch (_: Exception) {}
    }

    private fun applyAudioEffectsLocked() {
        try {
            equalizer?.let { eq ->
                eq.enabled = eqEnabled
                val count = minOf(eq.numberOfBands.toInt(), desiredBandsMb.size)
                for (i in 0 until count) {
                    eq.setBandLevel(
                        i.toShort(),
                        desiredBandsMb[i].coerceIn(cachedMinLevelMb, cachedMaxLevelMb).toShort()
                    )
                }
            }
        } catch (_: Exception) {}

        try {
            bassBoost?.let { bb ->
                bb.enabled = eqEnabled && bassStrength > 0
                if (bb.strengthSupported) {
                    bb.setStrength(bassStrength.coerceIn(0, 1000).toShort())
                }
            }
        } catch (_: Exception) {}

        try {
            virtualizer?.let { virt ->
                virt.enabled = eqEnabled && virtualizerStrength > 0
                if (virt.strengthSupported) {
                    virt.setStrength(virtualizerStrength.coerceIn(0, 1000).toShort())
                }
            }
        } catch (_: Exception) {}

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT) {
            try {
                loudnessEnhancer?.let { le ->
                    le.enabled = eqEnabled && loudnessGainMb > 0
                    le.setTargetGain(loudnessGainMb.coerceIn(0, 1500))
                }
            } catch (_: Exception) {}
        }
    }

    private fun applyPlaybackSpeedLocked() {
        val player = exoPlayer ?: return
        if (!isPrepared) return
        try {
            player.playbackParameters = PlaybackParameters(playbackSpeed)
            standbyPlayer?.playbackParameters = PlaybackParameters(playbackSpeed)
        } catch (_: Exception) {}
    }

    private fun buildEqualizerInfoMap(): Map<String, Any?> {
        synchronized(lock) {
            return mapOf(
                "supported" to (eqSupported || equalizer == null),
                "bassSupported" to bassSupported,
                "virtualizerSupported" to virtualizerSupported,
                "loudnessSupported" to loudnessSupported,
                "enabled" to eqEnabled,
                "numberOfBands" to cachedCenterFreqsHz.size,
                "minLevelMb" to cachedMinLevelMb,
                "maxLevelMb" to cachedMaxLevelMb,
                "centerFreqsHz" to cachedCenterFreqsHz,
                "bandLevelsMb" to desiredBandsMb.toList(),
                "devicePresets" to cachedDevicePresets,
                "bassStrength" to bassStrength,
                "virtualizerStrength" to virtualizerStrength,
                "loudnessGainMb" to loudnessGainMb,
                "playbackSpeed" to playbackSpeed.toDouble(),
            )
        }
    }

    private fun pause(context: Context) {
        mainHandler.removeCallbacks(progressRunnable)
        synchronized(lock) {
            val player = exoPlayer ?: return
            finishMixLocked()
            if (isPrepared && player.isPlaying) {
                player.pause()
            }
        }
        syncNotificationLocked(context)
        emitState(completed = false)
    }

    private fun resume(context: Context) {
        requestAudioFocus(context)
        synchronized(lock) {
            val player = exoPlayer ?: return
            applyVolumeLocked()
            if (isPrepared && !player.isPlaying) {
                player.play()
            }
        }
        syncNotificationLocked(context)
        emitState(completed = false)
        mainHandler.removeCallbacks(progressRunnable)
        mainHandler.postDelayed(progressRunnable, 250L)
    }

    private fun seekTo(context: Context, positionMs: Int) {
        synchronized(lock) {
            val player = exoPlayer ?: return
            if (isPrepared) {
                val rawDur = try {
                    val d = player.duration
                    if (d == C.TIME_UNSET || d < 0L) 0 else d.toInt()
                } catch (_: Exception) {
                    0
                }
                val maxDur = maxOf(rawDur, currentFallbackDurationMs)
                val safePos = if (maxDur > 0) positionMs.coerceIn(0, maxDur) else maxOf(0, positionMs)
                finishMixLocked()
                player.seekTo(safePos.toLong())
            }
        }
        syncNotificationLocked(context)
        emitState(completed = false)
    }

    private fun stop(context: Context, stopService: Boolean) {
        mainHandler.removeCallbacks(progressRunnable)
        abandonAudioFocus(context)
        synchronized(lock) {
            releasePlayerLocked(context)
            currentPath = null
        }
        if (stopService) {
            VyroPlaybackService.stopNotification(context)
        }
        emitState(completed = false)
    }

    private fun syncNotificationLocked(context: Context) {
        val state = buildStateMap(completed = false)
        val path = state["path"] as? String
        if (path == null) return
        VyroPlaybackService.syncNotification(
            context = context,
            title = currentTitle,
            artist = currentArtist,
            album = currentAlbum,
            artworkPath = currentArtworkPath,
            durationMs = ((state["durationMs"] as? Number)?.toLong() ?: 0L),
            positionMs = ((state["positionMs"] as? Number)?.toLong() ?: 0L),
            isPlaying = state["isPlaying"] as? Boolean ?: false,
            speed = playbackSpeed,
        )
    }

    // Focus is tracked per AudioManager instance, and the activity and the
    // service each get their own. Asking through a second one takes the focus
    // away from our own first request, which pauses the song just resumed.
    private fun focusManager(context: Context) =
        context.applicationContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    private fun requestAudioFocus(context: Context) {
        try {
            val am = focusManager(context)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val req = audioFocusRequest ?: AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                            .build()
                    )
                    .setAcceptsDelayedFocusGain(true)
                    .setOnAudioFocusChangeListener(audioFocusListener)
                    .build()
                    .also { audioFocusRequest = it }
                am.requestAudioFocus(req)
            } else {
                @Suppress("DEPRECATION")
                am.requestAudioFocus(
                    audioFocusListener,
                    AudioManager.STREAM_MUSIC,
                    AudioManager.AUDIOFOCUS_GAIN,
                )
            }
        } catch (_: Exception) {}
    }

    private fun abandonAudioFocus(context: Context) {
        try {
            val am = focusManager(context)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                audioFocusRequest?.let { am.abandonAudioFocusRequest(it) }
            } else {
                @Suppress("DEPRECATION")
                am.abandonAudioFocus(audioFocusListener)
            }
        } catch (_: Exception) {}
    }

    private fun releaseEffectsLocked(context: Context) {
        if (activeSessionId > 0) {
            try {
                val closeIntent = Intent(AudioEffect.ACTION_CLOSE_AUDIO_EFFECT_CONTROL_SESSION).apply {
                    putExtra(AudioEffect.EXTRA_AUDIO_SESSION, activeSessionId)
                    putExtra(AudioEffect.EXTRA_PACKAGE_NAME, context.packageName)
                }
                context.sendBroadcast(closeIntent)
            } catch (_: Exception) {}
            activeSessionId = 0
        }
        try { equalizer?.release() } catch (_: Exception) {}
        try { bassBoost?.release() } catch (_: Exception) {}
        try { virtualizer?.release() } catch (_: Exception) {}
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT) {
            try { loudnessEnhancer?.release() } catch (_: Exception) {}
        }
        equalizer = null
        bassBoost = null
        virtualizer = null
        loudnessEnhancer = null
    }

    private fun releasePlayerLocked(context: Context) {
        releaseEffectsLocked(context)
        try { exoPlayer?.stop() } catch (_: Exception) {}
        try { exoPlayer?.release() } catch (_: Exception) {}
        exoPlayer = null
        releaseStandbyLocked()
        mainHandler.removeCallbacks(mixRunnable)
        releaseFadingLocked()
        mixIn = 1f
        mixOut = 1f
        currentGain = 1f
        isPrepared = false
        isBuffering = false
        preloadedNext = null
        fadeInPending = false
        fadeInOverrideMs = 0L
        manualFadeActive = false
        mainHandler.removeCallbacks(fadeRunnable)
    }

    private fun buildStateMap(completed: Boolean, autoAdvanced: Boolean = false): Map<String, Any?> {
        synchronized(lock) {
            val player = exoPlayer
            val playing = try {
                isPrepared && player?.isPlaying == true
            } catch (_: Exception) {
                false
            }
            val rawDurationMs = try {
                if (isPrepared && player != null) {
                    val d = player.duration
                    if (d == C.TIME_UNSET || d < 0L) 0 else d.toInt()
                } else {
                    0
                }
            } catch (_: Exception) {
                0
            }
            val durationMs = maxOf(rawDurationMs, currentFallbackDurationMs)
            val positionMs = try {
                if (completed) {
                    durationMs
                } else if (isPrepared && player != null) {
                    maxOf(0, player.currentPosition.toInt())
                } else {
                    0
                }
            } catch (_: Exception) {
                0
            }

            return mapOf(
                "path" to currentPath,
                "isPlaying" to playing,
                "isBuffering" to isBuffering,
                "positionMs" to positionMs,
                "durationMs" to durationMs,
                "completed" to completed,
                "autoAdvanced" to autoAdvanced,
                "playbackSpeed" to playbackSpeed.toDouble(),
            )
        }
    }

    private fun emitState(completed: Boolean, autoAdvanced: Boolean = false) {
        val state = buildStateMap(completed = completed, autoAdvanced = autoAdvanced)
        mainHandler.post {
            for (ch in channels) {
                try {
                    ch.invokeMethod("onPlayerStateChanged", state)
                } catch (_: Exception) {}
            }
        }
    }

    /**
     * Ultra-fast 500+ song scanner: queries Android MediaStore.Audio.Media SQLite index
     * first (~15ms for 500 songs) instead of running blocking MediaMetadataRetriever on every file,
     * then checks priority download directories for any brand-new unindexed files.
     */
    private fun scanAllDeviceAndDirectoryAudio(
        context: Context,
        dirs: List<String>,
    ): List<Map<String, Any?>> {
        val results = LinkedHashMap<String, Map<String, Any?>>()
        val artDir = File(context.cacheDir, "vyro_art").apply { mkdirs() }
        // Songs in VYRO's own folders carry their cover inside the file. Reading
        // it costs a few ms each, so one scan only spends this long on the ones
        // not cached yet; the next scan picks up the rest.
        val artDeadline = System.currentTimeMillis() + EMBEDDED_ART_BUDGET_MS
        val ownDirs = dirs.map { it.trimEnd('/') + "/" }

        // 1. Fast MediaStore query (indexes 500–5,000+ songs in ~15ms)
        val projection = arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.DATA,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.ALBUM,
            MediaStore.Audio.Media.DURATION,
            MediaStore.Audio.Media.SIZE,
            MediaStore.Audio.Media.DATE_MODIFIED,
            MediaStore.Audio.Media.ALBUM_ID,
        )

        val selection =
            "${MediaStore.Audio.Media.IS_MUSIC} != 0 OR ${MediaStore.Audio.Media.DATA} LIKE '%/VYRO/%'"
        val sortOrder = "${MediaStore.Audio.Media.DATE_MODIFIED} DESC"

        try {
            context.contentResolver.query(
                MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                projection,
                selection,
                null,
                sortOrder,
            )?.use { cursor ->
                val idCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
                val dataCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DATA)
                val titleCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
                val artistCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
                val albumCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM)
                val durCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
                val sizeCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.SIZE)
                val modCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DATE_MODIFIED)
                val albumIdCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM_ID)

                while (cursor.moveToNext()) {
                    val path = cursor.getString(dataCol) ?: continue
                    val file = File(path)
                    if (!file.exists() || file.length() <= 1024L) continue
                    val ext = file.extension.lowercase()
                    if (ext !in supportedExtensions) continue

                    val sizeBytes = cursor.getLong(sizeCol).takeIf { it > 0 } ?: file.length()
                    val modifiedMs = (cursor.getLong(modCol) * 1000L).takeIf { it > 0 } ?: file.lastModified()
                    val durationMs = cursor.getLong(durCol).coerceAtLeast(0L)
                    val title = cursor.getString(titleCol)?.trim()?.takeIf { it.isNotEmpty() }
                        ?: file.nameWithoutExtension
                    val rawArtist = cursor.getString(artistCol)?.trim()
                    val artist = if (rawArtist.isNullOrEmpty() || rawArtist == "<unknown>") null else rawArtist
                    val rawAlbum = cursor.getString(albumCol)?.trim()
                    val album = if (rawAlbum.isNullOrEmpty() || rawAlbum == "<unknown>") null else rawAlbum
                    val albumId = cursor.getLong(albumIdCol)
                    val mediaId = cursor.getLong(idCol)

                    // Only attach already-cached small artwork file if present (0 blocking I/O for 500 songs)
                    val artKey = md5("${file.absolutePath}_$modifiedMs")
                    val cachedArt = File(artDir, "$artKey.jpg")
                    val albumArtKey = "album_$albumId"
                    val cachedAlbumArt = File(artDir, "$albumArtKey.jpg")
                    val artPath = if (path.contains("/VYRO/") || ownDirs.any { path.startsWith(it) }) {
                        // Never the per-album fallbacks here: without an album tag
                        // MediaStore files a whole folder under one "album", and
                        // every song would show the same cover.
                        embeddedArt(file, cachedArt, artDeadline)
                    } else when {
                        cachedArt.exists() -> cachedArt.absolutePath
                        cachedAlbumArt.exists() -> cachedAlbumArt.absolutePath
                        else -> {
                            // Lightweight fast thumbnail extraction only up to first 40 items or on-demand
                            if (results.size < 35 && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                tryCacheMediaStoreThumb(context, mediaId, albumId, cachedAlbumArt)
                            } else null
                        }
                    }

                    results[file.absolutePath] = mapOf(
                        "path" to file.absolutePath,
                        "fileName" to file.name,
                        "title" to title,
                        "artist" to artist,
                        "album" to album,
                        "durationMs" to durationMs,
                        "sizeBytes" to sizeBytes,
                        "modifiedMs" to modifiedMs,
                        "artworkPath" to artPath,
                    )
                }
            }
        } catch (_: Exception) {}

        // 2. Also include any newly downloaded files in VYRO/custom directories not yet in MediaStore
        for (rawDir in dirs) {
            val dir = File(rawDir)
            if (!dir.exists() || !dir.isDirectory) continue
            val files = dir.listFiles() ?: continue
            for (file in files) {
                if (!file.isFile) continue
                val name = file.name
                if (name.startsWith(".")) continue
                val ext = file.extension.lowercase()
                if (ext !in supportedExtensions) continue
                if (file.length() <= 1024L) continue
                val abs = file.absolutePath
                if (results.containsKey(abs)) continue

                // Only parse brand-new unindexed files with MediaMetadataRetriever
                results[abs] = extractMetadata(context, file)
            }
        }

        return results.values.sortedByDescending {
            (it["modifiedMs"] as? Number)?.toLong() ?: 0L
        }
    }

    private fun embeddedArt(file: File, cachedArt: File, deadlineMs: Long): String? {
        if (cachedArt.exists()) return cachedArt.absolutePath
        // Keyed by size too: adding a cover later changes it.
        val none = File("${cachedArt.path}.${file.length()}.none")
        if (none.exists() || System.currentTimeMillis() > deadlineMs) return null
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(file.absolutePath)
            val bytes = retriever.embeddedPicture
            if (bytes == null || bytes.isEmpty()) {
                none.createNewFile()
                null
            } else {
                cachedArt.writeBytes(bytes)
                cachedArt.absolutePath
            }
        } catch (_: Exception) {
            null
        } finally {
            try { retriever.release() } catch (_: Exception) {}
        }
    }

    private fun tryCacheMediaStoreThumb(
        context: Context,
        mediaId: Long,
        albumId: Long,
        targetFile: File,
    ): String? {
        if (albumId <= 0 || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        return try {
            val uri = Uri.withAppendedPath(
                MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                mediaId.toString(),
            )
            val bmp = context.contentResolver.loadThumbnail(uri, Size(160, 160), null)
            targetFile.outputStream().use { fos ->
                bmp.compress(android.graphics.Bitmap.CompressFormat.JPEG, 82, fos)
            }
            bmp.recycle()
            targetFile.absolutePath
        } catch (_: Exception) {
            null
        }
    }

    private fun extractMetadata(context: Context, file: File): Map<String, Any?> {
        val retriever = MediaMetadataRetriever()
        var title: String? = null
        var artist: String? = null
        var album: String? = null
        var durationMs = 0L
        var artworkPath: String? = null

        try {
            retriever.setDataSource(file.absolutePath)
            title = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE)
                ?.trim()?.takeIf { it.isNotEmpty() }
            artist = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ARTIST)
                ?.trim()?.takeIf { it.isNotEmpty() }
                ?: retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ALBUMARTIST)
                    ?.trim()?.takeIf { it.isNotEmpty() }
            album = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ALBUM)
                ?.trim()?.takeIf { it.isNotEmpty() }
            durationMs = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull() ?: 0L

            val artBytes = retriever.embeddedPicture
            if (artBytes != null && artBytes.isNotEmpty()) {
                val artDir = File(context.cacheDir, "vyro_art").apply { mkdirs() }
                val key = md5("${file.absolutePath}_${file.lastModified()}")
                val artFile = File(artDir, "$key.jpg")
                if (!artFile.exists()) {
                    artFile.writeBytes(artBytes)
                }
                artworkPath = artFile.absolutePath
            }
        } catch (_: Exception) {
        } finally {
            try { retriever.release() } catch (_: Exception) {}
        }

        return mapOf(
            "path" to file.absolutePath,
            "fileName" to file.name,
            "title" to (title ?: file.nameWithoutExtension),
            "artist" to artist,
            "album" to album,
            "durationMs" to durationMs,
            "sizeBytes" to file.length(),
            "modifiedMs" to file.lastModified(),
            "artworkPath" to artworkPath,
        )
    }

    private fun md5(input: String): String {
        val digest = MessageDigest.getInstance("MD5").digest(input.toByteArray())
        return digest.joinToString("") { "%02x".format(it) }
    }
}

/**
 * Bypass YouTube CDN bandwidth throttling on googlevideo.com streams:
 * DefaultHttpDataSource normally issues open-ended `Range: bytes=0-` headers,
 * which causes YouTube CDNs to throttle download rate to ~40 KB/s.
 * Rewriting requests to a single large bounded `&range=start-end` query parameter
 * (16 MB max per HTTP GET, omitting HTTP `Range:` header) yields HTTP 200 responses
 * at full CDN speed (>750 KB/s+) in one continuous stream without mid-song chunk
 * socket seams, staying seamless to ExoPlayer & SimpleCache.
 */
@OptIn(UnstableApi::class)
private class VyroYoutubeChunkedDataSource(
    private val upstream: DataSource,
) : DataSource {
    companion object {
        private const val MAX_SEGMENT_BYTES = 16L * 1024L * 1024L
    }

    private var activeBaseUri: Uri? = null
    private var cleanBaseUri: Uri? = null
    private var activeHeaders: Map<String, String> = emptyMap()
    private var activeFlags: Int = 0
    private var passthroughMode: Boolean = false

    private var totalKnownLength: Long = -1L
    private var currentOffset: Long = 0L
    private var requestedRemaining: Long = -1L
    private var chunkBytesRemainingExpected: Long = 0L
    private var chunkBytesRead: Long = 0L
    private var upstreamOpened: Boolean = false

    override fun addTransferListener(transferListener: TransferListener) {
        upstream.addTransferListener(transferListener)
    }

    override fun open(dataSpec: DataSpec): Long {
        activeBaseUri = dataSpec.uri
        val host = dataSpec.uri.host?.lowercase().orEmpty()
        if (!host.contains("googlevideo.com")) {
            passthroughMode = true
            upstreamOpened = true
            return upstream.open(dataSpec)
        }

        passthroughMode = false
        val clen = dataSpec.uri.getQueryParameter("clen")?.toLongOrNull()
        totalKnownLength = if (clen != null && clen > 0L) clen else -1L
        val startPos = dataSpec.position.coerceAtLeast(0L)
        if (totalKnownLength > 0L && startPos >= totalKnownLength) {
            currentOffset = startPos
            requestedRemaining = 0L
            return 0L
        }

        currentOffset = startPos
        requestedRemaining = if (dataSpec.length != C.LENGTH_UNSET.toLong()) dataSpec.length else -1L
        cleanBaseUri = stripRangeQueryParam(dataSpec.uri)
        activeHeaders = dataSpec.httpRequestHeaders.filterKeys { !it.equals("Range", ignoreCase = true) }
        activeFlags = dataSpec.flags and DataSpec.FLAG_ALLOW_GZIP.inv()
        upstreamOpened = false

        if (!openNextChunk()) {
            return 0L
        }

        return when {
            requestedRemaining >= 0L -> requestedRemaining
            totalKnownLength > 0L -> (totalKnownLength - startPos).coerceAtLeast(0L)
            else -> C.LENGTH_UNSET.toLong()
        }
    }

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        if (passthroughMode) {
            return upstream.read(buffer, offset, length)
        }
        if (length == 0) return 0

        for (attempt in 0..1) {
            if (requestedRemaining == 0L || (totalKnownLength > 0L && currentOffset >= totalKnownLength)) {
                return C.RESULT_END_OF_INPUT
            }
            if (!upstreamOpened && !openNextChunk()) {
                return C.RESULT_END_OF_INPUT
            }

            val bytesRead = upstream.read(buffer, offset, length)
            if (bytesRead > 0) {
                currentOffset += bytesRead
                chunkBytesRead += bytesRead
                if (requestedRemaining > 0L) {
                    requestedRemaining = (requestedRemaining - bytesRead).coerceAtLeast(0L)
                }
                return bytesRead
            }

            if (bytesRead == C.RESULT_END_OF_INPUT) {
                val madeProgress = chunkBytesRead > 0L
                val finishedExpectedSegment =
                    chunkBytesRemainingExpected > 0L && chunkBytesRead >= chunkBytesRemainingExpected
                val hasMoreKnownBytes =
                    totalKnownLength > 0L && currentOffset < totalKnownLength &&
                        (requestedRemaining < 0L || requestedRemaining > 0L)
                closeUpstreamSafely()
                if (!finishedExpectedSegment && !(madeProgress && hasMoreKnownBytes)) {
                    return endOfSong()
                }
            }
        }
        return endOfSong()
    }

    /**
     * A connection cut before the last byte must be an error, so the player asks
     * again from where it was. Reported as a normal end, the song would stop
     * halfway and the cache would keep that short length as the whole song.
     */
    private fun endOfSong(): Int {
        if (totalKnownLength > 0L && currentOffset < totalKnownLength && requestedRemaining != 0L) {
            throw IOException("Stream cut at $currentOffset of $totalKnownLength bytes")
        }
        return C.RESULT_END_OF_INPUT
    }

    override fun getUri(): Uri? = activeBaseUri ?: upstream.uri

    override fun getResponseHeaders(): Map<String, List<String>> = upstream.responseHeaders

    override fun close() {
        activeBaseUri = null
        cleanBaseUri = null
        if (upstreamOpened || passthroughMode) {
            closeUpstreamSafely()
        }
        passthroughMode = false
    }

    private fun openNextChunk(): Boolean {
        val base = cleanBaseUri ?: return false
        var chunkLen = MAX_SEGMENT_BYTES
        if (requestedRemaining > 0L) {
            chunkLen = minOf(chunkLen, requestedRemaining)
        }
        if (totalKnownLength > 0L) {
            val left = totalKnownLength - currentOffset
            if (left <= 0L) return false
            chunkLen = minOf(chunkLen, left)
        }
        if (chunkLen <= 0L) return false

        val chunkEnd = currentOffset + chunkLen - 1L
        val chunkUri = base.buildUpon()
            .appendQueryParameter("range", "$currentOffset-$chunkEnd")
            .build()
        val chunkSpec = DataSpec.Builder()
            .setUri(chunkUri)
            .setHttpRequestHeaders(activeHeaders)
            .setFlags(activeFlags)
            .build()

        val openedLen = upstream.open(chunkSpec)
        chunkBytesRemainingExpected = if (openedLen > 0L) minOf(chunkLen, openedLen) else chunkLen
        chunkBytesRead = 0L
        upstreamOpened = true
        return true
    }

    private fun closeUpstreamSafely() {
        upstreamOpened = false
        try {
            upstream.close()
        } catch (_: Exception) {}
    }

    private fun stripRangeQueryParam(uri: Uri): Uri {
        if (!uri.queryParameterNames.contains("range")) return uri
        val builder = uri.buildUpon().clearQuery()
        for (name in uri.queryParameterNames) {
            if (name != "range") {
                for (value in uri.getQueryParameters(name)) {
                    builder.appendQueryParameter(name, value)
                }
            }
        }
        return builder.build()
    }
}
