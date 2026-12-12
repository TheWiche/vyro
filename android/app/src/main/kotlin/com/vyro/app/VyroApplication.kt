package com.vyro.app

import android.app.UiModeManager
import android.content.pm.PackageManager
import android.content.res.Configuration
import com.pravera.flutter_foreground_task.FlutterForegroundTaskLifecycleListener
import com.pravera.flutter_foreground_task.FlutterForegroundTaskPlugin
import com.pravera.flutter_foreground_task.FlutterForegroundTaskStarter
import io.flutter.app.FlutterApplication
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineGroup
import io.flutter.embedding.engine.FlutterEngineGroupCache

class VyroApplication : FlutterApplication() {
    companion object {
        const val ENGINE_GROUP_ID = "vyro_engine_group"
    }

    private var foregroundBridge: NativeBridge? = null

    private val foregroundLifecycleListener = object : FlutterForegroundTaskLifecycleListener {
        override fun onEngineCreate(flutterEngine: FlutterEngine?) {
            if (flutterEngine != null) {
                foregroundBridge?.detach()
                foregroundBridge = NativeBridge(applicationContext).also {
                    it.attachToEngine(flutterEngine)
                }
            }
        }

        override fun onTaskStart(starter: FlutterForegroundTaskStarter) {}

        override fun onTaskRepeatEvent() {}

        override fun onTaskDestroy() {}

        override fun onEngineWillDestroy() {
            foregroundBridge?.detach()
            foregroundBridge = null
        }
    }

    private fun isTelevision(): Boolean {
        val uiMode = getSystemService(UI_MODE_SERVICE) as? UiModeManager
        val byMode = uiMode?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION
        val byFeature = packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
        return byMode || byFeature
    }

    override fun onCreate() {
        super.onCreate()
        // Android TV boxes often ship weak/buggy Vulkan GPU drivers: Impeller
        // caused flicker/tearing (and display resets) on some of them. Use the
        // Skia renderer on TV only; phones keep the default.
        val group = if (isTelevision()) {
            FlutterEngineGroup(this, arrayOf("--enable-impeller=false"))
        } else {
            FlutterEngineGroup(this)
        }
        FlutterEngineGroupCache.getInstance().put(ENGINE_GROUP_ID, group)
        FlutterForegroundTaskPlugin.addTaskLifecycleListener(foregroundLifecycleListener)
    }
}
