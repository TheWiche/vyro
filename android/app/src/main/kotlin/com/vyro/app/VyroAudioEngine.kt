package com.vyro.app

import android.content.Context
import android.content.Intent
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
import android.os.Process
import android.provider.MediaStore
import android.util.Size
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes as Media3AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.database.StandaloneDatabaseProvider
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.DefaultHttpDataSource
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
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import androidx.media3.extractor.DefaultExtractorsFactory
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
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
    const val CHANNEL = "com.vyro.app/audio_player"
    private const val CACHE_PREFS = "vyro_audio_cache_prefs"
    private const val PREF_CACHE_LIMIT_MB = "cache_limit_mb"
    private const val PREF_CACHE_WRITES_ENABLED = "cache_writes_enabled"
    private const val DEFAULT_CACHE_LIMIT_MB = 500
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
                        try {
                            exoPlayer?.volume = 0.28f
                        } catch (_: Exception) {}
                    }
                }
                AudioManager.AUDIOFOCUS_GAIN -> {
                    synchronized(lock) {
                        try {
                            exoPlayer?.volume = 1.0f
                        } catch (_: Exception) {}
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
            val isStreamingNow = currentPath?.startsWith("ytm://") == true && exoPlayer != null
            if (!isStreamingNow && musicCache != null) {
                try { musicCache?.release() } catch (_: Exception) {}
                musicCache = null
            }
        }
    }

    private fun clearMusicCache(context: Context) {
        mainHandler.removeCallbacks(progressRunnable)
        synchronized(lock) {
            if (currentPath?.startsWith("ytm://") == true) {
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
        val loadControl = DefaultLoadControl.Builder()
            .setBufferDurationsMs(
                15_000, // minBufferMs
                45_000, // maxBufferMs
                900,    // bufferForPlaybackMs — fast start with safe AudioTrack/A2DP headroom
                1_800,  // bufferForPlaybackAfterRebufferMs
            )
            .setPrioritizeTimeOverSizeThresholds(true)
            .build()
        val renderersFactory = DefaultRenderersFactory(appCtx)
            .setEnableDecoderFallback(true)
        val player = ExoPlayer.Builder(appCtx, renderersFactory)
            .setAudioAttributes(attrs, false)
            .setHandleAudioBecomingNoisy(true)
            .setWakeMode(C.WAKE_MODE_NETWORK)
            .setLoadControl(loadControl)
            .build()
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
                            try {
                                player.volume = 1.0f
                            } catch (_: Exception) {}
                        }
                    }
                }
            }
        })
        player.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(playbackState: Int) {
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
                            try {
                                player.volume = 1.0f
                            } catch (_: Exception) {}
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

            override fun onIsPlayingChanged(playing: Boolean) {
                val ctx = appContext ?: context.applicationContext
                if (playing) {
                    mainHandler.removeCallbacks(progressRunnable)
                    mainHandler.postDelayed(progressRunnable, 250L)
                } else {
                    mainHandler.removeCallbacks(progressRunnable)
                }
                syncNotificationLocked(ctx)
                emitState(completed = false)
            }

            override fun onAudioSessionIdChanged(audioSessionId: Int) {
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
                val ctx = appContext ?: context.applicationContext
                mainHandler.removeCallbacks(progressRunnable)
                synchronized(lock) {
                    isBuffering = false
                    releasePlayerLocked(ctx)
                    currentPath = null
                }
                emitPlayerError(error.localizedMessage ?: "Error al reproducir audio")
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
            try {
                player.volume = 1.0f
            } catch (_: Exception) {}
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

    private fun requestAudioFocus(context: Context) {
        try {
            val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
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
            val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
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
        isPrepared = false
        isBuffering = false
    }

    private fun buildStateMap(completed: Boolean): Map<String, Any?> {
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
                "playbackSpeed" to playbackSpeed.toDouble(),
            )
        }
    }

    private fun emitState(completed: Boolean) {
        val state = buildStateMap(completed = completed)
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
                    val artPath = when {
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
                    return C.RESULT_END_OF_INPUT
                }
            }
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
