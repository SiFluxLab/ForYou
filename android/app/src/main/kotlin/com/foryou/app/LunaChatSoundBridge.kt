package com.foryou.app

import android.app.Activity
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.SoundPool
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Activity-owned, best-effort local feedback; never requests audio focus. */
internal class LunaChatSoundBridge(private val activity: Activity) {
    private val context: Context get() = activity.applicationContext
    private val prefs by lazy { context.getSharedPreferences("foryou_chat_sounds", Context.MODE_PRIVATE) }
    private var channel: MethodChannel? = null
    private var pool: SoundPool? = null
    private var sendSample = 0
    private var receiveSample = 0
    private val loaded = mutableSetOf<Int>()
    private var resumed = false
    private var stream = 0

    fun configure(engine: FlutterEngine) {
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "com.foryou.app/chat_sounds")
        channel?.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "getSettings" -> {
                        val enabled = prefs.getBoolean("enabled", false)
                        if (enabled) prepare()
                        result.success(mapOf(
                            "enabled" to enabled,
                            "send" to prefs.getBoolean("send", true),
                            "receive" to prefs.getBoolean("receive", true)
                        ))
                    }
                    "setSettings" -> {
                        val enabled = call.argument<Boolean>("enabled")
                        val send = call.argument<Boolean>("send")
                        val receive = call.argument<Boolean>("receive")
                        if (enabled == null || send == null || receive == null) {
                            result.error("chat_sound_settings", "Expected three boolean settings", null)
                        } else {
                            prefs.edit().putBoolean("enabled", enabled)
                                .putBoolean("send", send).putBoolean("receive", receive).apply()
                            if (enabled) prepare() else releasePool()
                            result.success(true)
                        }
                    }
                    "play" -> {
                        play(call.arguments as? String)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: RuntimeException) {
                result.error("chat_sound_unavailable", "Local audio is unavailable", null)
            }
        }
    }

    private fun prepare() {
        if (pool != null) return
        try {
            val soundPool = SoundPool.Builder().setMaxStreams(1)
                .setAudioAttributes(AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build())
                .build()
            pool = soundPool
            soundPool.setOnLoadCompleteListener { source, sample, status ->
                if (source === pool && status == 0) loaded.add(sample)
            }
            sendSample = soundPool.load(context, R.raw.luna_chat_send, 1)
            receiveSample = soundPool.load(context, R.raw.luna_chat_receive, 1)
        } catch (_: RuntimeException) {
            releasePool()
        }
    }

    private fun play(effect: String?) {
        if (!resumed || !activity.hasWindowFocus() || !prefs.getBoolean("enabled", false)) return
        val sample = when (effect) {
            "send" -> sendSample
            "receive" -> receiveSample
            else -> return
        }
        if (!prefs.getBoolean(effect, true) || sample !in loaded) return
        // USAGE_MEDIA applies the system's media volume. Explicitly skip mute
        // as well, and never adjust the volume or override system audio policy.
        val audio = context.getSystemService(AudioManager::class.java) ?: return
        if (audio.isStreamMute(AudioManager.STREAM_MUSIC) ||
            audio.getStreamVolume(AudioManager.STREAM_MUSIC) == 0) return
        stream = pool?.play(sample, 0.56f, 0.56f, 1, 0, 1f) ?: 0
    }

    fun setResumed(value: Boolean) {
        resumed = value
        if (!value && stream != 0) {
            pool?.stop(stream)
            stream = 0
        }
    }

    private fun releasePool() {
        val previous = pool
        pool = null
        loaded.clear()
        sendSample = 0
        receiveSample = 0
        stream = 0
        previous?.release()
    }

    fun close() {
        resumed = false
        channel?.setMethodCallHandler(null)
        channel = null
        releasePool()
    }
}
