package com.vyro.app

import android.app.Activity
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.content.pm.ResolveInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Drawable
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.media.MediaRecorder
import android.media.MediaScannerConnection
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.util.concurrent.Executors

class NativeBridge(
    private val context: Context,
    private var activity: Activity? = null,
    private val sharePayloadProvider: (() -> String?)? = null,
    private val onCloseShareModal: (() -> Unit)? = null,
    private val mainOpenUrlProvider: (() -> String?)? = null,
    private val quickActionProvider: (() -> String?)? = null,
) {
    companion object {
        const val AUDIO_CHANNEL = "com.vyro.app/audio_extractor"
        const val NATIVE_CHANNEL = "com.vyro.app/native"
        const val REQUEST_PICK_DIRECTORY = 41091
        const val EXTRA_OPEN_URL = "com.vyro.app.EXTRA_OPEN_URL"
        const val ACTION_PASTE_AND_ANALYZE = "com.vyro.app.ACTION_PASTE_AND_ANALYZE"
        const val ACTION_LISTEN_MUSIC = "com.vyro.app.ACTION_LISTEN_MUSIC"

        private val backgroundExecutor = Executors.newSingleThreadExecutor()

        /** Converting a song takes seconds: it must not hold up the rest. */
        private val conversionExecutor = Executors.newSingleThreadExecutor()

        // Waveform decoding can take seconds; keep it off the shared executor so
        // saves/captures are never queued behind it.
        private val waveformExecutor = Executors.newSingleThreadExecutor()
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var audioChannel: MethodChannel? = null
    private var nativeChannel: MethodChannel? = null
    private var playerChannel: MethodChannel? = null
    private var pendingDirectoryResult: MethodChannel.Result? = null

    private val captureLock = Any()
    @Volatile
    private var isCapturingAudio = false
    private var audioCaptureThread: Thread? = null
    private var activeAudioRecord: AudioRecord? = null
    private var activeCaptureFile: File? = null
    private var captureStartTimeMs: Long = 0L
    private var capturedByteCount: Long = 0L

    private val floatingCaptureListener: (Map<String, Any>) -> Unit = { payload ->
        mainHandler.post {
            nativeChannel?.invokeMethod("onFloatingCaptureReady", payload)
        }
    }

    fun attachToEngine(flutterEngine: FlutterEngine) {
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        audioChannel = MethodChannel(messenger, AUDIO_CHANNEL).apply {
            setMethodCallHandler { call, result -> handleAudioCall(call, result) }
        }

        nativeChannel = MethodChannel(messenger, NATIVE_CHANNEL).apply {
            setMethodCallHandler { call, result -> handleNativeCall(call, result) }
        }

        playerChannel = MethodChannel(messenger, VyroAudioEngine.CHANNEL).apply {
            setMethodCallHandler { call, result ->
                VyroAudioEngine.handleCall(context, call, result)
            }
            VyroAudioEngine.attachChannel(this)
        }

        VyroFloatingBubbleService.addCaptureCallback(floatingCaptureListener)
    }

    fun detach() {
        VyroFloatingBubbleService.removeCaptureCallback(floatingCaptureListener)
        cancelAudioCaptureInternal(deleteFile = true)
        audioChannel?.setMethodCallHandler(null)
        nativeChannel?.setMethodCallHandler(null)
        playerChannel?.let {
            it.setMethodCallHandler(null)
            VyroAudioEngine.detachChannel(it)
        }
        audioChannel = null
        nativeChannel = null
        playerChannel = null
        activity = null
        pendingDirectoryResult = null
    }

    fun notifyNewShareIntent(sharedText: String) {
        mainHandler.post {
            nativeChannel?.invokeMethod("onNewShareIntent", sharedText)
        }
    }

    fun notifyOpenMainUrl(url: String) {
        mainHandler.post {
            nativeChannel?.invokeMethod("onOpenMainUrl", url)
        }
    }

    fun notifyQuickAction(action: String) {
        mainHandler.post {
            nativeChannel?.invokeMethod("onQuickAction", action)
        }
    }

    fun handleActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_PICK_DIRECTORY) return false
        val pending = pendingDirectoryResult
        pendingDirectoryResult = null

        if (pending == null) return true

        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            pending.success(null)
            return true
        }

        val treeUri = data.data!!
        try {
            val takeFlags =
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
            context.contentResolver.takePersistableUriPermission(treeUri, takeFlags)
        } catch (_: Exception) {
        }

        val resolvedPath = resolveTreeUriToPath(treeUri)
        pending.success(resolvedPath)
        return true
    }

    private fun handleAudioCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "extractAudio" -> {
                val inputPath = call.argument<String>("inputPath")
                val outputPath = call.argument<String>("outputPath")
                if (inputPath == null || outputPath == null) {
                    result.error("INVALID_ARGS", "inputPath and outputPath are required", null)
                    return
                }

                conversionExecutor.execute {
                    try {
                        // A .mp3 has to be re-encoded; anything else only
                        // changes container.
                        val success = if (outputPath.endsWith(".mp3", ignoreCase = true)) {
                            AudioToMp3.convert(inputPath, outputPath)
                        } else {
                            extractAudioTrack(inputPath, outputPath)
                        }
                        mainHandler.post {
                            if (success) {
                                result.success(true)
                            } else {
                                result.error("FAILED", "Could not extract audio track", null)
                            }
                        }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error("ERROR", e.message, null)
                        }
                    }
                }
            }

            "muxVideoAndAudio" -> {
                val videoPath = call.argument<String>("videoPath")
                val audioPath = call.argument<String>("audioPath")
                val outputPath = call.argument<String>("outputPath")
                val containerFormat = call.argument<String>("containerFormat") ?: "mp4"
                if (videoPath == null || audioPath == null || outputPath == null) {
                    result.error("INVALID_ARGS", "videoPath, audioPath and outputPath are required", null)
                    return
                }

                backgroundExecutor.execute {
                    try {
                        val success = muxVideoAndAudioTracks(
                            videoPath = videoPath,
                            audioPath = audioPath,
                            outputPath = outputPath,
                            containerFormat = containerFormat
                        )
                        mainHandler.post {
                            if (success) {
                                result.success(true)
                            } else {
                                result.error("FAILED", "Could not mux video and audio tracks", null)
                            }
                        }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error("ERROR", e.message, null)
                        }
                    }
                }
            }

            else -> result.notImplemented()
        }
    }

    private fun handleNativeCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "setKeepScreenOn" -> {
                // Android TV standby/screensaver kicks in after a while without
                // remote input even while music plays; hold the screen on only
                // while a track is actually playing.
                val keepOn = call.argument<Boolean>("keepOn") == true
                val host = activity
                if (host != null) {
                    host.runOnUiThread {
                        if (keepOn) {
                            host.window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            host.window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                    }
                }
                result.success(host != null)
            }

            "isTelevision" -> {
                val uiMode = context.getSystemService(Context.UI_MODE_SERVICE) as? android.app.UiModeManager
                val byMode = uiMode?.currentModeType == android.content.res.Configuration.UI_MODE_TYPE_TELEVISION
                val byFeature = context.packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
                result.success(byMode || byFeature)
            }

            "pickDirectory" -> {
                val host = activity
                if (host == null) {
                    result.error("NO_ACTIVITY", "Directory picker requires an active Activity", null)
                    return
                }
                if (pendingDirectoryResult != null) {
                    pendingDirectoryResult?.success(null)
                    pendingDirectoryResult = null
                }
                pendingDirectoryResult = result
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                    addFlags(
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or
                            Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                            Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                            Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
                    )
                }
                try {
                    host.startActivityForResult(intent, REQUEST_PICK_DIRECTORY)
                } catch (e: Exception) {
                    pendingDirectoryResult = null
                    result.error("PICKER_ERROR", e.message, null)
                }
            }

            "computeWaveform" -> {
                val path = call.argument<String>("path")
                val buckets = call.argument<Int>("buckets") ?: 200
                if (path.isNullOrBlank()) {
                    result.success(null)
                    return
                }
                waveformExecutor.execute {
                    val peaks = try {
                        VyroWaveformDecoder.compute(context, path, buckets)
                    } catch (_: Throwable) {
                        null
                    }
                    mainHandler.post { result.success(peaks) }
                }
            }

            "scanMediaFile" -> {
                val path = call.argument<String>("path")
                val mimeType = call.argument<String>("mimeType")
                if (path.isNullOrBlank()) {
                    result.success(false)
                    return
                }
                try {
                    val mimeArray = if (mimeType != null) arrayOf(mimeType) else null
                    MediaScannerConnection.scanFile(
                        context.applicationContext,
                        arrayOf(path),
                        mimeArray,
                        null
                    )
                    result.success(true)
                } catch (_: Exception) {
                    result.success(false)
                }
            }

            "getInstalledMediaPlayers" -> {
                val mediaType = call.argument<String>("mediaType") ?: "audio"
                backgroundExecutor.execute {
                    val players = queryMediaPlayers(mediaType)
                    mainHandler.post {
                        result.success(players)
                    }
                }
            }

            "openMediaFile" -> {
                val path = call.argument<String>("path")
                val mimeType = call.argument<String>("mimeType") ?: "*/*"
                val packageName = call.argument<String>("packageName")
                if (path.isNullOrBlank()) {
                    result.success(false)
                    return
                }
                result.success(launchMediaFile(path, mimeType, packageName))
            }

            "isMusicActive" -> {
                val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
                result.success(audio.isMusicActive)
            }
            "isWifiConnected" -> {
                result.success(checkWifiConnected())
            }

            "getAppVersion" -> {
                result.success(readAppVersion())
            }

            "getAndroidSdkInt" -> {
                result.success(Build.VERSION.SDK_INT)
            }

            "getSupportedAbis" -> {
                result.success(Build.SUPPORTED_ABIS.toList())
            }

            "getCacheDir" -> {
                result.success(context.cacheDir.absolutePath)
            }

            "canRequestPackageInstalls" -> {
                val canInstall = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.packageManager.canRequestPackageInstalls()
                } else {
                    true
                }
                result.success(canInstall)
            }

            "openInstallUnknownAppsSettings" -> {
                result.success(openUnknownAppSourcesSettings())
            }

            "installApk" -> {
                val path = call.argument<String>("path")
                result.success(if (path != null) installApkFile(path) else "invalid_path")
            }

            "openFolder" -> {
                val path = call.argument<String>("path")
                result.success(if (path != null) launchFolderViewer(path) else false)
            }

            "getSharePayload" -> {
                result.success(sharePayloadProvider?.invoke())
            }

            "closeShareModal" -> {
                onCloseShareModal?.invoke()
                result.success(null)
            }

            "openMainApp" -> {
                val url = call.argument<String>("url")
                val mainIntent = Intent(context, MainActivity::class.java).apply {
                    addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP or
                            Intent.FLAG_ACTIVITY_SINGLE_TOP
                    )
                    if (!url.isNullOrBlank()) {
                        putExtra(EXTRA_OPEN_URL, url)
                    }
                }
                context.startActivity(mainIntent)
                onCloseShareModal?.invoke()
                result.success(null)
            }

            "getMainOpenUrl" -> {
                result.success(mainOpenUrlProvider?.invoke())
            }

            "getPendingQuickAction" -> {
                result.success(quickActionProvider?.invoke())
            }

            "saveToMediaStore" -> {
                val sourcePath = call.argument<String>("sourcePath")
                val fileName = call.argument<String>("fileName")
                val mediaType = call.argument<String>("mediaType") ?: "audio"
                val relativeSubdir = call.argument<String>("relativeSubdir")
                val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                if (sourcePath.isNullOrBlank() || fileName.isNullOrBlank()) {
                    result.success(null)
                    return
                }
                backgroundExecutor.execute {
                    val savedPath = writeViaMediaStore(
                        sourcePath = sourcePath,
                        fileName = fileName,
                        mediaType = mediaType,
                        relativeSubdir = relativeSubdir,
                        mimeType = mimeType,
                    )
                    mainHandler.post {
                        result.success(savedPath)
                    }
                }
            }

            "startAudioCapture" -> {
                val sampleRate = call.argument<Int>("sampleRate") ?: 44100
                startAudioCapture(sampleRate, result)
            }

            "stopAudioCapture" -> {
                backgroundExecutor.execute {
                    val info = stopAudioCaptureInternal()
                    mainHandler.post {
                        result.success(info)
                    }
                }
            }

            "cancelAudioCapture" -> {
                backgroundExecutor.execute {
                    cancelAudioCaptureInternal(deleteFile = true)
                    mainHandler.post {
                        result.success(true)
                    }
                }
            }

            "canDrawOverlays" -> {
                result.success(Settings.canDrawOverlays(context))
            }

            "requestOverlayPermission" -> {
                val opened = openOverlaySettings()
                result.success(opened)
            }

            "isFloatingBubbleActive" -> {
                result.success(VyroFloatingBubbleService.isServiceRunning)
            }

            "startFloatingBubble" -> {
                val minimizeApp = call.argument<Boolean>("minimizeApp") ?: true
                if (!Settings.canDrawOverlays(context)) {
                    result.error("OVERLAY_PERMISSION_DENIED", "Falta permiso Mostrar sobre otras apps", null)
                } else if (context.checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) !=
                    PackageManager.PERMISSION_GRANTED
                ) {
                    result.error("PERMISSION_DENIED", "Falta permiso de micrófono", null)
                } else {
                    VyroFloatingBubbleService.start(context)
                    if (minimizeApp) {
                        mainHandler.post {
                            activity?.moveTaskToBack(true)
                        }
                    }
                    result.success(true)
                }
            }

            "stopFloatingBubble" -> {
                VyroFloatingBubbleService.stop(context)
                result.success(true)
            }

            "updateFloatingBubbleResult" -> {
                val title = call.argument<String>("title") ?: ""
                val artist = call.argument<String>("artist") ?: ""
                val youtubeUrl = call.argument<String>("youtubeUrl")
                val error = call.argument<String>("error")
                VyroFloatingBubbleService.showResult(context, title, artist, youtubeUrl, error)
                result.success(true)
            }

            else -> result.notImplemented()
        }
    }

    private fun queryMediaPlayers(mediaType: String): List<Map<String, Any>> {
        val pm = context.packageManager
        val isAudio = mediaType == "audio"
        val mime = if (isAudio) "audio/*" else "video/*"
        val sampleUri = if (isAudio) {
            Uri.parse("content://media/external/audio/media/1")
        } else {
            Uri.parse("content://media/external/video/media/1")
        }

        val intents = listOf(
            Intent(Intent.ACTION_VIEW).apply { setDataAndType(sampleUri, mime) },
            Intent(Intent.ACTION_VIEW).apply { type = mime },
        )

        val resolvedMap = LinkedHashMap<String, ResolveInfo>()
        for (queryIntent in intents) {
            val matches = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.queryIntentActivities(
                    queryIntent,
                    PackageManager.ResolveInfoFlags.of(PackageManager.MATCH_DEFAULT_ONLY.toLong())
                )
            } else {
                @Suppress("DEPRECATION")
                pm.queryIntentActivities(queryIntent, PackageManager.MATCH_DEFAULT_ONLY)
            }

            for (info in matches) {
                val pkg = info.activityInfo?.packageName ?: continue
                if (pkg == context.packageName) continue
                if (!resolvedMap.containsKey(pkg)) {
                    resolvedMap[pkg] = info
                }
            }
        }

        val list = mutableListOf<Map<String, Any>>()
        for ((pkg, info) in resolvedMap) {
            val label = try {
                info.loadLabel(pm).toString().trim()
            } catch (_: Exception) {
                pkg
            }
            if (label.isEmpty()) continue

            val iconBytes = try {
                drawableToPngBytes(info.loadIcon(pm), 72)
            } catch (_: Exception) {
                ByteArray(0)
            }

            list.add(
                mapOf(
                    "packageName" to pkg,
                    "appName" to label,
                    "iconBytes" to iconBytes,
                )
            )
        }

        list.sortBy { (it["appName"] as String).lowercase() }
        return list
    }

    private fun drawableToPngBytes(drawable: Drawable, sizePx: Int): ByteArray {
        val bitmap = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        drawable.setBounds(0, 0, sizePx, sizePx)
        drawable.draw(canvas)
        val stream = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG, 90, stream)
        bitmap.recycle()
        return stream.toByteArray()
    }

    private fun launchMediaFile(path: String, mimeType: String, packageName: String?): Boolean {
        return try {
            val file = File(path)
            if (!file.exists()) return false

            val authority = "${context.packageName}.vyro.fileprovider"
            val contentUri = FileProvider.getUriForFile(context, authority, file)

            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(contentUri, mimeType)
                addFlags(
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                        Intent.FLAG_ACTIVITY_NEW_TASK
                )
                if (!packageName.isNullOrBlank()) {
                    setPackage(packageName)
                }
            }

            val host = activity ?: context
            host.startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun checkWifiConnected(): Boolean {
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            ?: return true
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val network = cm.activeNetwork ?: return false
            val caps = cm.getNetworkCapabilities(network) ?: return false
            return caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
        } else {
            @Suppress("DEPRECATION")
            val info = cm.activeNetworkInfo ?: return false
            @Suppress("DEPRECATION")
            return info.isConnected && (
                info.type == ConnectivityManager.TYPE_WIFI ||
                    info.type == ConnectivityManager.TYPE_ETHERNET
                )
        }
    }

    private fun readAppVersion(): String {
        return try {
            val pm = context.packageManager
            val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getPackageInfo(
                    context.packageName,
                    PackageManager.PackageInfoFlags.of(0)
                )
            } else {
                @Suppress("DEPRECATION")
                pm.getPackageInfo(context.packageName, 0)
            }
            val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                pkgInfo.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                pkgInfo.versionCode.toLong()
            }
            "${pkgInfo.versionName ?: "1.5.2"}+$code"
        } catch (_: Exception) {
            "1.5.2+14"
        }
    }

    private fun resolveTreeUriToPath(treeUri: Uri): String? {
        return try {
            val docId = DocumentsContract.getTreeDocumentId(treeUri) ?: return null
            val parts = docId.split(":", limit = 2)
            val volume = parts.getOrNull(0) ?: return null
            val relative = parts.getOrNull(1)?.trimStart('/') ?: ""

            if (volume.equals("primary", ignoreCase = true)) {
                val base = Environment.getExternalStorageDirectory().absolutePath
                if (relative.isEmpty()) base else "$base/$relative"
            } else if (volume.equals("home", ignoreCase = true)) {
                val docs = Environment.getExternalStoragePublicDirectory(
                    Environment.DIRECTORY_DOCUMENTS
                ).absolutePath
                if (relative.isEmpty()) docs else "$docs/$relative"
            } else {
                val sdRoot = "/storage/$volume"
                if (File(sdRoot).exists()) {
                    if (relative.isEmpty()) sdRoot else "$sdRoot/$relative"
                } else {
                    null
                }
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun launchFolderViewer(path: String): Boolean {
        return try {
            val dir = File(path)
            if (!dir.exists()) {
                dir.mkdirs()
            }
            val primaryRoot = Environment.getExternalStorageDirectory().absolutePath
            if (path.startsWith(primaryRoot)) {
                val relative = path.removePrefix(primaryRoot).trimStart('/')
                val docId = if (relative.isEmpty()) "primary:" else "primary:$relative"
                val uri = DocumentsContract.buildDocumentUri(
                    "com.android.externalstorage.documents",
                    docId
                )
                val intent = Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri, DocumentsContract.Document.MIME_TYPE_DIR)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                context.startActivity(intent)
                return true
            }
            false
        } catch (_: Exception) {
            false
        }
    }

    private fun writeViaMediaStore(
        sourcePath: String,
        fileName: String,
        mediaType: String,
        relativeSubdir: String?,
        mimeType: String,
    ): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        val srcFile = File(sourcePath)
        if (!srcFile.exists() || srcFile.length() == 0L) return null

        return try {
            val resolver = context.contentResolver
            val defaultRel = if (mediaType == "audio") {
                "${Environment.DIRECTORY_DOWNLOADS}/VYRO/Audio"
            } else {
                "${Environment.DIRECTORY_DOWNLOADS}/VYRO/Video"
            }
            val relPath = (relativeSubdir?.takeIf { it.isNotBlank() } ?: defaultRel)
                .trim('/')

            val collection: Uri = when {
                relPath.startsWith(Environment.DIRECTORY_MUSIC) && mediaType == "audio" ->
                    MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
                (relPath.startsWith(Environment.DIRECTORY_MOVIES) ||
                    relPath.startsWith(Environment.DIRECTORY_DCIM)) && mediaType == "video" ->
                    MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                else -> MediaStore.Downloads.EXTERNAL_CONTENT_URI
            }

            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                put(MediaStore.MediaColumns.RELATIVE_PATH, relPath)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }

            val itemUri = resolver.insert(collection, values) ?: return null
            try {
                resolver.openOutputStream(itemUri)?.use { out ->
                    FileInputStream(srcFile).use { input ->
                        input.copyTo(out, 64 * 1024)
                    }
                    out.flush()
                } ?: return null

                val clearPending = ContentValues().apply {
                    put(MediaStore.MediaColumns.IS_PENDING, 0)
                }
                resolver.update(itemUri, clearPending, null, null)

                // Query physical DATA path if exposed on this Android version
                var resolvedPath: String? = null
                resolver.query(
                    itemUri,
                    arrayOf(MediaStore.MediaColumns.DATA),
                    null,
                    null,
                    null
                )?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val idx = cursor.getColumnIndex(MediaStore.MediaColumns.DATA)
                        if (idx >= 0) {
                            resolvedPath = cursor.getString(idx)
                        }
                    }
                }
                resolvedPath ?: "${Environment.getExternalStorageDirectory().absolutePath}/$relPath/$fileName"
            } catch (e: Exception) {
                try {
                    resolver.delete(itemUri, null, null)
                } catch (_: Exception) {
                }
                null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun extractAudioTrack(inputPath: String, outputPath: String): Boolean {
        val extractor = MediaExtractor()
        var muxer: MediaMuxer? = null
        var muxerStarted = false
        val outputFile = File(outputPath)

        try {
            extractor.setDataSource(inputPath)

            var audioTrackIndex = -1
            var audioFormat: MediaFormat? = null

            for (i in 0 until extractor.trackCount) {
                val format = extractor.getTrackFormat(i)
                val mime = format.getString(MediaFormat.KEY_MIME) ?: ""
                if (mime.startsWith("audio/")) {
                    audioTrackIndex = i
                    audioFormat = format
                    break
                }
            }

            if (audioTrackIndex == -1 || audioFormat == null) {
                return false
            }

            extractor.selectTrack(audioTrackIndex)

            outputFile.parentFile?.let { parent ->
                if (!parent.exists()) parent.mkdirs()
            }
            if (outputFile.exists()) {
                outputFile.delete()
            }

            val m = MediaMuxer(outputPath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            muxer = m
            val muxerAudioTrack = m.addTrack(audioFormat)
            m.start()
            muxerStarted = true

            val maxBufferSize = try {
                if (audioFormat.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) {
                    audioFormat.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE)
                } else {
                    128 * 1024
                }
            } catch (_: Exception) {
                128 * 1024
            }
            var buffer = ByteBuffer.allocate(maxOf(maxBufferSize, 128 * 1024))
            val bufferInfo = MediaCodec.BufferInfo()
            var samplesWritten = 0
            var lastPts = -1L

            while (true) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    val needed = extractor.sampleSize
                    if (needed > buffer.capacity() && needed <= 4 * 1024 * 1024) {
                        buffer = ByteBuffer.allocate(needed.toInt())
                    }
                }
                val sampleSize = extractor.readSampleData(buffer, 0)
                if (sampleSize < 0) {
                    break
                }
                val rawTime = maxOf(0L, extractor.sampleTime)
                val pts = if (rawTime <= lastPts) lastPts + 1 else rawTime
                lastPts = pts

                bufferInfo.offset = 0
                bufferInfo.size = sampleSize
                bufferInfo.presentationTimeUs = pts
                bufferInfo.flags =
                    if ((extractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0) {
                        MediaCodec.BUFFER_FLAG_KEY_FRAME
                    } else {
                        0
                    }
                m.writeSampleData(muxerAudioTrack, buffer, bufferInfo)
                samplesWritten++
                extractor.advance()
            }

            if (samplesWritten == 0) {
                return false
            }

            muxerStarted = false
            m.stop()
            return outputFile.exists() && outputFile.length() > 0L
        } catch (_: Exception) {
            if (outputFile.exists()) {
                outputFile.delete()
            }
            return false
        } finally {
            if (muxerStarted) {
                try {
                    muxer?.stop()
                } catch (_: Exception) {
                }
            }
            try {
                muxer?.release()
            } catch (_: Exception) {
            }
            try {
                extractor.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun muxVideoAndAudioTracks(
        videoPath: String,
        audioPath: String,
        outputPath: String,
        containerFormat: String,
    ): Boolean {
        val videoExtractor = MediaExtractor()
        val audioExtractor = MediaExtractor()
        var muxer: MediaMuxer? = null
        var muxerStarted = false
        val outputFile = File(outputPath)

        try {
            videoExtractor.setDataSource(videoPath)
            audioExtractor.setDataSource(audioPath)

            var videoTrackIndex = -1
            var videoFormat: MediaFormat? = null
            for (i in 0 until videoExtractor.trackCount) {
                val fmt = videoExtractor.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: ""
                if (mime.startsWith("video/")) {
                    videoTrackIndex = i
                    videoFormat = fmt
                    break
                }
            }

            var audioTrackIndex = -1
            var audioFormat: MediaFormat? = null
            for (i in 0 until audioExtractor.trackCount) {
                val fmt = audioExtractor.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: ""
                if (mime.startsWith("audio/")) {
                    audioTrackIndex = i
                    audioFormat = fmt
                    break
                }
            }

            if (videoTrackIndex == -1 || videoFormat == null ||
                audioTrackIndex == -1 || audioFormat == null
            ) {
                return false
            }

            videoExtractor.selectTrack(videoTrackIndex)
            audioExtractor.selectTrack(audioTrackIndex)

            outputFile.parentFile?.let { parent ->
                if (!parent.exists()) parent.mkdirs()
            }
            if (outputFile.exists()) {
                outputFile.delete()
            }

            val outputFormat = if (containerFormat.equals("webm", ignoreCase = true)) {
                MediaMuxer.OutputFormat.MUXER_OUTPUT_WEBM
            } else {
                MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4
            }

            val m = MediaMuxer(outputPath, outputFormat)
            muxer = m
            val muxerVideoTrack = m.addTrack(videoFormat)
            val muxerAudioTrack = m.addTrack(audioFormat)
            m.start()
            muxerStarted = true

            val videoMax = try {
                if (videoFormat.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) {
                    videoFormat.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE)
                } else {
                    1024 * 1024
                }
            } catch (_: Exception) {
                1024 * 1024
            }
            val audioMax = try {
                if (audioFormat.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) {
                    audioFormat.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE)
                } else {
                    128 * 1024
                }
            } catch (_: Exception) {
                128 * 1024
            }

            var buffer = ByteBuffer.allocate(maxOf(videoMax, audioMax, 1024 * 1024))
            val bufferInfo = MediaCodec.BufferInfo()

            var videoDone = false
            var audioDone = false
            var videoSamples = 0
            var audioSamples = 0
            var lastAudioPts = -1L

            fun readSampleSafe(extractor: MediaExtractor): Int {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    val needed = extractor.sampleSize
                    if (needed > buffer.capacity() && needed <= 16 * 1024 * 1024) {
                        buffer = ByteBuffer.allocate(needed.toInt())
                    }
                }
                return try {
                    extractor.readSampleData(buffer, 0)
                } catch (_: IllegalArgumentException) {
                    val nextCap = minOf(buffer.capacity() * 2, 16 * 1024 * 1024)
                    if (nextCap <= buffer.capacity()) throw IllegalStateException("Frame exceeds 16MB buffer")
                    buffer = ByteBuffer.allocate(nextCap)
                    extractor.readSampleData(buffer, 0)
                }
            }

            while (!videoDone || !audioDone) {
                val rawVTime = if (videoDone) Long.MAX_VALUE else videoExtractor.sampleTime
                val rawATime = if (audioDone) Long.MAX_VALUE else audioExtractor.sampleTime
                val vTime = if (rawVTime < 0) Long.MAX_VALUE else rawVTime
                val aTime = if (rawATime < 0) Long.MAX_VALUE else rawATime

                if (!videoDone && (audioDone || vTime <= aTime)) {
                    val sampleSize = readSampleSafe(videoExtractor)
                    if (sampleSize < 0) {
                        videoDone = true
                    } else {
                        bufferInfo.offset = 0
                        bufferInfo.size = sampleSize
                        bufferInfo.presentationTimeUs = maxOf(0L, rawVTime)
                        bufferInfo.flags =
                            if ((videoExtractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0) {
                                MediaCodec.BUFFER_FLAG_KEY_FRAME
                            } else {
                                0
                            }
                        m.writeSampleData(muxerVideoTrack, buffer, bufferInfo)
                        videoSamples++
                        videoExtractor.advance()
                    }
                } else if (!audioDone) {
                    val sampleSize = readSampleSafe(audioExtractor)
                    if (sampleSize < 0) {
                        audioDone = true
                    } else {
                        val safeRaw = maxOf(0L, rawATime)
                        val audioPts = if (safeRaw <= lastAudioPts) lastAudioPts + 1 else safeRaw
                        lastAudioPts = audioPts

                        bufferInfo.offset = 0
                        bufferInfo.size = sampleSize
                        bufferInfo.presentationTimeUs = audioPts
                        bufferInfo.flags =
                            if ((audioExtractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0) {
                                MediaCodec.BUFFER_FLAG_KEY_FRAME
                            } else {
                                0
                            }
                        m.writeSampleData(muxerAudioTrack, buffer, bufferInfo)
                        audioSamples++
                        audioExtractor.advance()
                    }
                } else {
                    break
                }
            }

            if (videoSamples == 0 || audioSamples == 0) {
                return false
            }

            muxerStarted = false
            m.stop()
            return outputFile.exists() && outputFile.length() > 0L
        } catch (_: Exception) {
            if (outputFile.exists()) {
                outputFile.delete()
            }
            return false
        } finally {
            if (muxerStarted) {
                try {
                    muxer?.stop()
                } catch (_: Exception) {
                }
            }
            try {
                muxer?.release()
            } catch (_: Exception) {
            }
            try {
                videoExtractor.release()
            } catch (_: Exception) {
            }
            try {
                audioExtractor.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun startAudioCapture(sampleRate: Int, result: MethodChannel.Result) {
        if (context.checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            result.error("PERMISSION_DENIED", "Microphone permission not granted", null)
            return
        }

        synchronized(captureLock) {
            if (isCapturingAudio) {
                result.error("ALREADY_RECORDING", "Audio capture already in progress", null)
                return
            }

            val channelConfig = AudioFormat.CHANNEL_IN_MONO
            val audioFormat = AudioFormat.ENCODING_PCM_16BIT
            val minBuffer = AudioRecord.getMinBufferSize(sampleRate, channelConfig, audioFormat)
            if (minBuffer == AudioRecord.ERROR || minBuffer == AudioRecord.ERROR_BAD_VALUE) {
                result.error("RECORDER_UNSUPPORTED", "AudioRecord configuration unsupported", null)
                return
            }

            val bufferSize = maxOf(minBuffer * 2, 4096)
            val sources = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                listOf(MediaRecorder.AudioSource.UNPROCESSED, MediaRecorder.AudioSource.MIC)
            } else {
                listOf(MediaRecorder.AudioSource.MIC)
            }

            var recorder: AudioRecord? = null
            var lastError: Exception? = null
            for (src in sources) {
                try {
                    val candidate = AudioRecord(
                        src,
                        sampleRate,
                        channelConfig,
                        audioFormat,
                        bufferSize
                    )
                    if (candidate.state == AudioRecord.STATE_INITIALIZED) {
                        recorder = candidate
                        break
                    }
                    candidate.release()
                } catch (e: SecurityException) {
                    result.error("PERMISSION_DENIED", e.message, null)
                    return
                } catch (e: Exception) {
                    lastError = e
                }
            }

            if (recorder == null) {
                result.error("RECORDER_INIT_FAILED", lastError?.message ?: "AudioRecord failed to initialize", null)
                return
            }

            val outFile = File(context.cacheDir, "vyro_rec_${System.currentTimeMillis()}.pcm")
            if (outFile.exists()) {
                outFile.delete()
            }

            activeAudioRecord = recorder
            activeCaptureFile = outFile
            capturedByteCount = 0L
            captureStartTimeMs = System.currentTimeMillis()
            isCapturingAudio = true

            val worker = Thread({
                val readBuffer = ByteArray(minOf(bufferSize, 4096))
                var lastLevelEmitMs = 0L
                try {
                    recorder.startRecording()
                    outFile.outputStream().buffered().use { fos ->
                        while (isCapturingAudio) {
                            val read = recorder.read(readBuffer, 0, readBuffer.size)
                            if (read > 0) {
                                fos.write(readBuffer, 0, read)
                                capturedByteCount += read

                                val now = System.currentTimeMillis()
                                if (now - lastLevelEmitMs >= 65L) {
                                    lastLevelEmitMs = now
                                    val level = computeNormalizedAmplitude(readBuffer, read)
                                    mainHandler.post {
                                        nativeChannel?.invokeMethod("onAudioAmplitude", level)
                                    }
                                }
                            } else if (read < 0) {
                                break
                            }
                        }
                        fos.flush()
                    }
                } catch (_: Exception) {
                } finally {
                    try {
                        if (recorder.recordingState == AudioRecord.RECORDSTATE_RECORDING) {
                            recorder.stop()
                        }
                    } catch (_: Exception) {
                    }
                    try {
                        recorder.release()
                    } catch (_: Exception) {
                    }
                }
            }, "VyroAudioCapture")

            audioCaptureThread = worker
            worker.start()
            result.success(true)
        }
    }

    private fun computeNormalizedAmplitude(pcmBytes: ByteArray, length: Int): Double {
        if (length < 2) return 0.0
        var sumSquares = 0.0
        var sampleCount = 0
        var i = 0
        while (i + 1 < length) {
            val low = pcmBytes[i].toInt() and 0xFF
            val high = pcmBytes[i + 1].toInt()
            val sample = (high shl 8) or low
            val normalized = sample / 32768.0
            sumSquares += normalized * normalized
            sampleCount++
            i += 2
        }
        if (sampleCount == 0) return 0.0
        val rms = kotlin.math.sqrt(sumSquares / sampleCount)
        return (rms * 3.5).coerceIn(0.0, 1.0)
    }

    private fun stopAudioCaptureInternal(): Map<String, Any>? {
        val thread: Thread?
        val file: File?
        val startMs: Long

        synchronized(captureLock) {
            if (!isCapturingAudio && activeCaptureFile == null) {
                return null
            }
            isCapturingAudio = false
            thread = audioCaptureThread
            file = activeCaptureFile
            startMs = captureStartTimeMs
            try {
                activeAudioRecord?.stop()
            } catch (_: Exception) {
            }
        }

        try {
            thread?.join(1500L)
        } catch (_: Exception) {
        }

        val durationMs = maxOf(0L, System.currentTimeMillis() - startMs)
        synchronized(captureLock) {
            audioCaptureThread = null
            activeAudioRecord = null
            activeCaptureFile = null
        }

        if (file == null || !file.exists()) {
            return null
        }

        return mapOf(
            "path" to file.absolutePath,
            "sampleRate" to 44100,
            "channels" to 1,
            "durationMs" to durationMs,
            "byteCount" to file.length(),
        )
    }

    private fun openOverlaySettings(): Boolean {
        return try {
            val intent = Intent(
                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                Uri.parse("package:${context.packageName}"),
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun openUnknownAppSourcesSettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        return try {
            val intent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:${context.packageName}"),
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun installApkFile(apkPath: String): String {
        val apkFile = File(apkPath)
        if (!apkFile.exists() || apkFile.length() <= 0L) {
            return "file_not_found"
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !context.packageManager.canRequestPackageInstalls()
        ) {
            return "permission_required"
        }
        return try {
            val authority = "${context.packageName}.vyro.fileprovider"
            val contentUri = FileProvider.getUriForFile(context, authority, apkFile)
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(contentUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val launcherContext = activity ?: context
            if (activity != null) {
                intent.flags = Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_GRANT_READ_URI_PERMISSION
            }
            // Go straight to the system installer: without this Android asks
            // "open with..." when file managers or APK tools are installed.
            val installer = systemInstallerPackage(intent)
            if (installer != null) {
                intent.setPackage(installer)
                try {
                    launcherContext.startActivity(intent)
                    return "launched"
                } catch (_: Exception) {
                    intent.setPackage(null)
                }
            }
            launcherContext.startActivity(intent)
            "launched"
        } catch (_: Exception) {
            "launch_failed"
        }
    }

    /** The preinstalled package installer that handles [intent], if any. */
    private fun systemInstallerPackage(intent: Intent): String? {
        return try {
            val system = context.packageManager
                .queryIntentActivities(intent, PackageManager.MATCH_DEFAULT_ONLY)
                .mapNotNull { it.activityInfo }
                .filter { it.applicationInfo.flags and ApplicationInfo.FLAG_SYSTEM != 0 }
                .map { it.packageName }
            system.firstOrNull { it.contains("packageinstaller", ignoreCase = true) }
                ?: system.firstOrNull()
        } catch (_: Exception) {
            null
        }
    }

    private fun cancelAudioCaptureInternal(deleteFile: Boolean) {
        val thread: Thread?
        val file: File?

        synchronized(captureLock) {
            isCapturingAudio = false
            thread = audioCaptureThread
            file = activeCaptureFile
            try {
                activeAudioRecord?.stop()
            } catch (_: Exception) {
            }
        }

        try {
            thread?.join(1000L)
        } catch (_: Exception) {
        }

        synchronized(captureLock) {
            audioCaptureThread = null
            activeAudioRecord = null
            activeCaptureFile = null
        }

        if (deleteFile && file != null && file.exists()) {
            try {
                file.delete()
            } catch (_: Exception) {
            }
        }
    }
}
