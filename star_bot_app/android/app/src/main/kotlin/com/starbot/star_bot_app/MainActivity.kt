package com.starbot.star_bot_app

import android.app.UiModeManager
import android.media.MediaPlayer
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var audioChannel: MethodChannel? = null
    private var player: MediaPlayer? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val audio = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "starbot/audio")
        audioChannel = audio
        audio.setMethodCallHandler { call, result ->
            when (call.method) {
                "play" -> {
                    val path = call.argument<String>("path")
                    if (path.isNullOrBlank()) {
                        result.error("bad_path", "audio path is missing", null)
                    } else {
                        try {
                            playAudio(path)
                            result.success(true)
                        } catch (error: Exception) {
                            result.error("playback_failed", error.message, null)
                        }
                    }
                }
                "stop" -> {
                    stopAudio()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "starbot/system")
            .setMethodCallHandler { call, result ->
                if (call.method == "applyNightMode") {
                    applyNightMode(call.arguments as? Boolean)
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
    }

    // The system resolves the launch window from the app's night configuration,
    // so the in-app theme has to be mirrored here for the native splash to match.
    private fun applyNightMode(dark: Boolean?) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        val mode = when (dark) {
            true -> UiModeManager.MODE_NIGHT_YES
            false -> UiModeManager.MODE_NIGHT_NO
            null -> UiModeManager.MODE_NIGHT_AUTO
        }
        getSystemService(UiModeManager::class.java).setApplicationNightMode(mode)
    }

    private fun playAudio(path: String) {
        stopAudio()
        val mp = MediaPlayer()
        player = mp
        mp.setOnPreparedListener { it.start() }
        mp.setOnCompletionListener {
            if (player === it) {
                stopAudio()
                audioChannel?.invokeMethod("completed", null)
            }
        }
        mp.setOnErrorListener { failed, _, _ ->
            if (player === failed) {
                stopAudio()
                audioChannel?.invokeMethod("error", null)
            }
            true
        }
        mp.setDataSource(path)
        mp.prepareAsync()
    }

    private fun stopAudio() {
        val mp = player ?: return
        player = null
        try {
            if (mp.isPlaying) mp.stop()
        } catch (_: IllegalStateException) {
        }
        try {
            mp.reset()
            mp.release()
        } catch (_: Exception) {
        }
    }

    override fun onDestroy() {
        stopAudio()
        super.onDestroy()
    }
}
