package com.vyro.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.drawable.Icon
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.IBinder
import android.os.SystemClock
import java.io.File

/**
 * VyroPlaybackService — Android Foreground Service (mediaPlayback) providing a
 * standard system MediaSession, Notification.MediaStyle card with artwork,
 * live seekbar/timeline, Previous / Play-Pause / Next / Stop controls,
 * lockscreen media controls, and Bluetooth/headset media key routing.
 */
class VyroPlaybackService : Service() {
    companion object {
        const val ACTION_UPDATE = "com.vyro.app.PLAYBACK_UPDATE"
        const val ACTION_PLAY_PAUSE = "com.vyro.app.PLAYBACK_PLAY_PAUSE"
        const val ACTION_NEXT = "com.vyro.app.PLAYBACK_NEXT"
        const val ACTION_PREVIOUS = "com.vyro.app.PLAYBACK_PREVIOUS"
        const val ACTION_STOP = "com.vyro.app.PLAYBACK_STOP"
        const val ACTION_FAVORITE = "com.vyro.app.PLAYBACK_FAVORITE"

        private const val CHANNEL_ID = "vyro_music_playback"
        private const val NOTIFICATION_ID = 41096

        // Brand "Mint Pulse" #42DDB5.
        private const val BRAND_MINT = 0xFF42DDB5.toInt()
        private const val ART_SIZE = 512

        @Volatile
        private var instance: VyroPlaybackService? = null

        @Volatile
        private var currentTitle: String = "VYRO"

        @Volatile
        private var currentArtist: String = ""

        @Volatile
        private var currentAlbum: String = ""

        @Volatile
        private var currentArtworkPath: String? = null

        @Volatile
        private var currentDurationMs: Long = 0L

        @Volatile
        private var currentPositionMs: Long = 0L

        // When [currentPositionMs] was read. The system extrapolates the timeline
        // from this instant, so redrawing later (heart button) must reuse it.
        @Volatile
        private var positionReadAtMs: Long = 0L

        @Volatile
        private var currentIsPlaying: Boolean = false

        @Volatile
        private var currentSpeed: Float = 1.0f

        @Volatile
        private var currentIsFavorite: Boolean = false

        /** Heart state of the current song, pushed from Dart. */
        fun setFavorite(isFavorite: Boolean) {
            if (currentIsFavorite == isFavorite) return
            currentIsFavorite = isFavorite
            instance?.refreshSessionAndNotification()
        }

        fun syncNotification(
            context: Context,
            title: String,
            artist: String,
            album: String?,
            artworkPath: String?,
            durationMs: Long,
            positionMs: Long,
            isPlaying: Boolean,
            speed: Float,
        ) {
            currentTitle = title.ifBlank { "VYRO" }
            currentArtist = artist.ifBlank { "Artista desconocido" }
            currentAlbum = album ?: ""
            currentArtworkPath = artworkPath
            currentDurationMs = maxOf(0L, durationMs)
            currentPositionMs = maxOf(0L, positionMs)
            positionReadAtMs = SystemClock.elapsedRealtime()
            currentIsPlaying = isPlaying
            currentSpeed = speed

            val svc = instance
            if (svc != null) {
                svc.refreshSessionAndNotification()
            } else if (isPlaying) {
                val intent = Intent(context.applicationContext, VyroPlaybackService::class.java).apply {
                    action = ACTION_UPDATE
                }
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        context.applicationContext.startForegroundService(intent)
                    } else {
                        context.applicationContext.startService(intent)
                    }
                } catch (_: Exception) {}
            }
        }

        fun stopNotification(context: Context) {
            currentIsPlaying = false
            val svc = instance
            if (svc != null) {
                svc.shutdownSelf()
            } else {
                try {
                    context.applicationContext.stopService(
                        Intent(context.applicationContext, VyroPlaybackService::class.java)
                    )
                } catch (_: Exception) {}
            }
        }
    }

    private var mediaSession: MediaSession? = null
    private var lastArtworkPath: String? = null
    private var cachedArtwork: Bitmap? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
        ensureChannel()
        initMediaSession()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_PLAY_PAUSE -> VyroAudioEngine.handleMediaButtonPlayPause(this)
            ACTION_NEXT -> VyroAudioEngine.emitRemoteAction("next")
            ACTION_PREVIOUS -> VyroAudioEngine.emitRemoteAction("previous")
            ACTION_FAVORITE -> VyroAudioEngine.emitRemoteAction("favorite")
            ACTION_STOP -> {
                VyroAudioEngine.stopFromNotification(this)
                shutdownSelf()
                return START_NOT_STICKY
            }
            else -> {
                promoteForeground()
                refreshSessionAndNotification()
            }
        }
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        if (!currentIsPlaying) {
            shutdownSelf()
        }
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        if (instance === this) {
            instance = null
        }
        try {
            mediaSession?.isActive = false
            mediaSession?.release()
        } catch (_: Exception) {}
        mediaSession = null
        cachedArtwork = null
        super.onDestroy()
    }

    private fun initMediaSession() {
        val session = MediaSession(this, "VyroMusicSession")
        session.setCallback(object : MediaSession.Callback() {
            override fun onPlay() {
                VyroAudioEngine.resumeFromSession(this@VyroPlaybackService)
            }

            override fun onPause() {
                VyroAudioEngine.pauseFromSession(this@VyroPlaybackService)
            }

            override fun onSkipToNext() {
                VyroAudioEngine.emitRemoteAction("next")
            }

            override fun onSkipToPrevious() {
                VyroAudioEngine.emitRemoteAction("previous")
            }

            override fun onSeekTo(pos: Long) {
                VyroAudioEngine.seekFromSession(this@VyroPlaybackService, pos.toInt())
            }

            override fun onStop() {
                VyroAudioEngine.stopFromNotification(this@VyroPlaybackService)
                shutdownSelf()
            }

            override fun onCustomAction(action: String, extras: android.os.Bundle?) {
                if (action == ACTION_FAVORITE) {
                    VyroAudioEngine.emitRemoteAction("favorite")
                } else if (action == ACTION_STOP) {
                    VyroAudioEngine.stopFromNotification(this@VyroPlaybackService)
                    shutdownSelf()
                }
            }
        })

        val launchIntent = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val sessionPending = PendingIntent.getActivity(
            this,
            41090,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        session.setSessionActivity(sessionPending)
        session.isActive = true
        mediaSession = session
    }

    private fun promoteForeground() {
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun refreshSessionAndNotification() {
        val session = mediaSession ?: return
        val art = resolveArtworkBitmap()

        val metadata = MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, currentTitle)
            .putString(MediaMetadata.METADATA_KEY_ARTIST, currentArtist)
            .putString(MediaMetadata.METADATA_KEY_ALBUM, currentAlbum)
            .putLong(MediaMetadata.METADATA_KEY_DURATION, currentDurationMs)
            .apply {
                if (art != null) {
                    putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, art)
                    putBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON, art)
                }
            }
            .build()
        session.setMetadata(metadata)

        // Android 13+ draws the lock-screen / quick-settings player from these:
        // the first custom action takes the left slot, the second the right one.
        val favoriteCustomAction = PlaybackState.CustomAction.Builder(
            ACTION_FAVORITE,
            if (currentIsFavorite) "Quitar de favoritos" else "Añadir a favoritos",
            if (currentIsFavorite) R.drawable.ic_vyro_heart_filled else R.drawable.ic_vyro_heart,
        ).build()
        val stopCustomAction = PlaybackState.CustomAction.Builder(
            ACTION_STOP,
            "Cerrar",
            R.drawable.ic_vyro_close,
        ).build()

        val pbState = PlaybackState.Builder()
            .setActions(
                PlaybackState.ACTION_PLAY or
                    PlaybackState.ACTION_PAUSE or
                    PlaybackState.ACTION_PLAY_PAUSE or
                    PlaybackState.ACTION_SKIP_TO_NEXT or
                    PlaybackState.ACTION_SKIP_TO_PREVIOUS or
                    PlaybackState.ACTION_SEEK_TO or
                    PlaybackState.ACTION_STOP
            )
            .addCustomAction(favoriteCustomAction)
            .addCustomAction(stopCustomAction)
            .setState(
                if (currentIsPlaying) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                currentPositionMs,
                if (currentIsPlaying) currentSpeed else 0f,
                positionReadAtMs,
            )
            .build()
        session.setPlaybackState(pbState)
        session.isActive = true

        val nm = getSystemService(NotificationManager::class.java)
        val notification = buildNotification()
        if (currentIsPlaying) {
            promoteForeground()
        } else {
            nm.notify(NOTIFICATION_ID, notification)
        }
    }

    private fun shutdownSelf() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Exception) {}
        try {
            val nm = getSystemService(NotificationManager::class.java)
            nm.cancel(NOTIFICATION_ID)
        } catch (_: Exception) {}
        stopSelf()
    }

    private fun resolveArtworkBitmap(): Bitmap? {
        val path = currentArtworkPath
        if (path.isNullOrBlank()) {
            lastArtworkPath = null
            cachedArtwork = null
            return null
        }
        if (path == lastArtworkPath && cachedArtwork != null) {
            return cachedArtwork
        }
        return try {
            val file = File(path)
            if (!file.exists()) return null
            val opts = BitmapFactory.Options().apply {
                inJustDecodeBounds = true
            }
            BitmapFactory.decodeFile(path, opts)
            var sample = 1
            while (opts.outWidth / sample > 512 || opts.outHeight / sample > 512) {
                sample *= 2
            }
            val decoded = BitmapFactory.decodeFile(
                path,
                BitmapFactory.Options().apply { inSampleSize = sample }
            ) ?: return null
            val square = toSquareArtwork(decoded)
            lastArtworkPath = path
            cachedArtwork = square
            square
        } catch (_: Exception) {
            null
        }
    }

    /**
     * Square [ART_SIZE] cover for the notification and lock screen. Near-square
     * art is centre-cropped. 16:9 video frames are shown whole over a softened
     * copy of themselves, so the picture is not chopped or stretched.
     */
    private fun toSquareArtwork(src: Bitmap): Bitmap {
        if (src.width <= 0 || src.height <= 0) return src
        val ratio = src.width.toFloat() / src.height
        val out = Bitmap.createBitmap(ART_SIZE, ART_SIZE, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val paint = Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG)
        val dest = Rect(0, 0, ART_SIZE, ART_SIZE)
        if (ratio < 1.6f) {
            // Centre-crop to a square.
            val side = minOf(src.width, src.height)
            val left = (src.width - side) / 2
            val top = (src.height - side) / 2
            canvas.drawBitmap(src, Rect(left, top, left + side, top + side), dest, paint)
            return out
        }
        // Cheap blur: shrink hard, stretch back with filtering.
        val tiny = Bitmap.createScaledBitmap(src, 16, 16, true)
        canvas.drawBitmap(tiny, null, dest, paint)
        canvas.drawColor(Color.argb(110, 0, 0, 0))
        val inset = (ART_SIZE * 0.05f).toInt()
        val cardW = ART_SIZE - inset * 2
        val cardH = (cardW / ratio).toInt()
        val top = (ART_SIZE - cardH) / 2
        canvas.drawBitmap(src, null, Rect(inset, top, inset + cardW, top + cardH), paint)
        return out
    }

    private fun buildNotification(): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val contentPending = PendingIntent.getActivity(
            this,
            41091,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val prevPending = serviceActionPending(ACTION_PREVIOUS, 41092)
        val togglePending = serviceActionPending(ACTION_PLAY_PAUSE, 41093)
        val nextPending = serviceActionPending(ACTION_NEXT, 41094)
        val stopPending = serviceActionPending(ACTION_STOP, 41095)

        val prevAction = Notification.Action.Builder(
            Icon.createWithResource(this, R.drawable.ic_vyro_prev),
            "Anterior",
            prevPending,
        ).build()

        val playPauseAction = Notification.Action.Builder(
            Icon.createWithResource(
                this,
                if (currentIsPlaying) R.drawable.ic_vyro_pause
                else R.drawable.ic_vyro_play,
            ),
            if (currentIsPlaying) "Pausar" else "Reproducir",
            togglePending,
        ).build()

        val nextAction = Notification.Action.Builder(
            Icon.createWithResource(this, R.drawable.ic_vyro_next),
            "Siguiente",
            nextPending,
        ).build()

        val favoriteAction = Notification.Action.Builder(
            Icon.createWithResource(
                this,
                if (currentIsFavorite) R.drawable.ic_vyro_heart_filled
                else R.drawable.ic_vyro_heart,
            ),
            if (currentIsFavorite) "Quitar de favoritos" else "Añadir a favoritos",
            serviceActionPending(ACTION_FAVORITE, 41097),
        ).build()

        val stopAction = Notification.Action.Builder(
            Icon.createWithResource(this, R.drawable.ic_vyro_close),
            "Cerrar",
            stopPending,
        ).build()

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        val mediaStyle = Notification.MediaStyle()
            .setShowActionsInCompactView(0, 1, 2)
        mediaSession?.let { mediaStyle.setMediaSession(it.sessionToken) }

        val artwork = resolveArtworkBitmap()
        if (artwork != null) {
            builder.setLargeIcon(artwork)
        }
        // Cover-tinted card (Android 8-12 shade; 13+ tints its own player from the
        // artwork). Without art the card stays neutral with the Mint Pulse accent.
        val tint = artwork?.let { dominantDarkColor(it) }
        if (tint != null) {
            builder.setColor(tint)
            builder.setColorized(true)
        } else {
            builder.setColor(BRAND_MINT)
        }

        return builder
            // Monochrome VYRO glyph (the launcher icon is a full-colour mipmap,
            // which the system flattens to a grey blob) tinted Mint Pulse.
            .setSmallIcon(R.drawable.ic_vyro_notif_small)
            .setShowWhen(false)
            .setContentTitle(currentTitle)
            .setContentText(currentArtist)
            .setSubText(currentAlbum.ifBlank { "Música" })
            .setContentIntent(contentPending)
            .setDeleteIntent(stopPending)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(currentIsPlaying)
            .setOnlyAlertOnce(true)
            .addAction(prevAction)
            .addAction(playPauseAction)
            .addAction(nextAction)
            .addAction(favoriteAction)
            .addAction(stopAction)
            .setStyle(mediaStyle)
            .build()
    }

    /** Average colour of the cover, darkened so white text stays readable. */
    private fun dominantDarkColor(src: Bitmap): Int? {
        return try {
            val px = Bitmap.createScaledBitmap(src, 1, 1, true).getPixel(0, 0)
            val hsv = FloatArray(3)
            Color.colorToHSV(px, hsv)
            hsv[1] = hsv[1].coerceIn(0.25f, 0.85f)
            hsv[2] = hsv[2].coerceAtMost(0.38f).coerceAtLeast(0.18f)
            Color.HSVToColor(hsv)
        } catch (_: Exception) {
            null
        }
    }

    private fun serviceActionPending(action: String, requestCode: Int): PendingIntent {
        val intent = Intent(this, VyroPlaybackService::class.java).apply {
            this.action = action
        }
        return PendingIntent.getService(
            this,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java)
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    "Reproductor de música",
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    description = "Controles multimedia de VYRO"
                    setShowBadge(false)
                }
                nm.createNotificationChannel(ch)
            }
        }
    }
}
