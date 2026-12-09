package io.github.kholonkin_dacha.setlistplayer

import android.content.Context
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Keeps the phone quiet while it is connected to a Bluetooth audio device and
 * the app is alive.
 *
 * - On screen: ring/notification/alarm streams are set to 0 (silent).
 * - In the background (but alive): the ring/notification stream is set to a low
 *   volume (~15%) so calls still reach the user gently, and the alarm stream is
 *   muted.
 * - When no Bluetooth audio is connected, or the app is destroyed, the original
 *   volumes are restored.
 *
 * The media stream is never touched, so the app's backing tracks keep playing
 * (including over Bluetooth). Vibration is left untouched (the ringer mode is
 * not changed), so the phone still vibrates for calls even when sound is muted.
 */
class MainActivity : FlutterActivity() {
    private lateinit var audioManager: AudioManager
    private val prefs by lazy {
        getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    }

    private var foreground = true
    private var alive = true
    private var btConnected = false
    private var deviceCallback: AudioDeviceCallback? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        // A previous run may have ended without restoring (e.g. process killed).
        restore()
        registerAudioDeviceCallbackListener()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Media-volume control for the backing-track player. Only STREAM_MUSIC
        // is touched here; the quiet mode owns the ring/notification/alarm
        // streams.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, VOLUME_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getMusicVolume" -> result.success(getMusicVolumePercent())
                    "setMusicVolumePercent" -> {
                        val percent = call.argument<Int>("percent")
                        if (percent == null) {
                            result.error("bad_args", "percent is required", null)
                        } else {
                            setMusicVolumePercent(percent)
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun getMusicVolumePercent(): Int {
        val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        if (max <= 0) return 0
        val current = audioManager.getStreamVolume(AudioManager.STREAM_MUSIC)
        return Math.round(current * 100f / max)
    }

    private fun setMusicVolumePercent(percent: Int) {
        val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        if (max <= 0) return
        val clamped = percent.coerceIn(0, 100)
        val index = Math.round(max * clamped / 100f).coerceIn(0, max)
        audioManager.setStreamVolume(AudioManager.STREAM_MUSIC, index, 0)
    }

    override fun onResume() {
        super.onResume()
        foreground = true
        alive = true
        refreshBtState()
    }

    override fun onPause() {
        foreground = false
        refreshBtState()
        super.onPause()
    }

    override fun onDestroy() {
        alive = false
        unregisterAudioDeviceCallbackListener()
        onClose()
        super.onDestroy()
    }

    private fun registerAudioDeviceCallbackListener() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        val callback = object : AudioDeviceCallback() {
            override fun onAudioDevicesAdded(addedDevices: Array<AudioDeviceInfo>) {
                refreshBtState()
            }

            override fun onAudioDevicesRemoved(removedDevices: Array<AudioDeviceInfo>) {
                refreshBtState()
            }
        }
        deviceCallback = callback
        audioManager.registerAudioDeviceCallback(
            callback,
            Handler(Looper.getMainLooper()),
        )
    }

    private fun unregisterAudioDeviceCallbackListener() {
        deviceCallback?.let { audioManager.unregisterAudioDeviceCallback(it) }
        deviceCallback = null
    }

    private fun refreshBtState() {
        btConnected = hasBluetoothAudioOutput()
        evaluate()
    }

    private fun hasBluetoothAudioOutput(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        val outputs = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        return outputs.any { isBluetoothAudioType(it.type) }
    }

    private fun isBluetoothAudioType(type: Int): Boolean {
        // Literal ids to avoid touching constants absent on older API levels.
        return type == 7 || // TYPE_BLUETOOTH_SCO
            type == 8 || // TYPE_BLUETOOTH_A2DP
            type == 23 || // TYPE_HEARING_AID
            type == 26 || // TYPE_BLE_HEADSET
            type == 27 || // TYPE_BLE_SPEAKER
            type == 30 // TYPE_BLE_BROADCAST
    }
    private fun evaluate() {
        when {
            !alive -> restore()
            !btConnected -> restore()
            foreground -> applyQuiet(0)
            else -> applyQuiet(15)
        }
    }

    private fun applyQuiet(ringPercent: Int) {
        saveOriginalVolumesIfNeeded()

        val ring = if (ringPercent <= 0) {
            0
        } else {
            val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_RING)
            maxOf(1, Math.round(max * ringPercent / 100f))
        }

        audioManager.setStreamVolume(AudioManager.STREAM_RING, ring, 0)
        // On most devices the notification stream follows the ring stream; set
        // it explicitly anyway so the intent is clear.
        audioManager.setStreamVolume(AudioManager.STREAM_NOTIFICATION, ring, 0)
        audioManager.setStreamVolume(AudioManager.STREAM_ALARM, 0, 0)
    }

    private fun saveOriginalVolumesIfNeeded() {
        if (prefs.getBoolean(KEY_APPLIED, false)) return
        prefs.edit()
            .putInt(KEY_RING, audioManager.getStreamVolume(AudioManager.STREAM_RING))
            .putInt(KEY_NOTIF, audioManager.getStreamVolume(AudioManager.STREAM_NOTIFICATION))
            .putInt(KEY_ALARM, audioManager.getStreamVolume(AudioManager.STREAM_ALARM))
            .putBoolean(KEY_APPLIED, true)
            .apply()
    }

    private fun restore() {
        if (!prefs.getBoolean(KEY_APPLIED, false)) return
        val ring = prefs.getInt(
            KEY_RING,
            audioManager.getStreamVolume(AudioManager.STREAM_RING),
        )
        val notif = prefs.getInt(
            KEY_NOTIF,
            audioManager.getStreamVolume(AudioManager.STREAM_NOTIFICATION),
        )
        val alarm = prefs.getInt(
            KEY_ALARM,
            audioManager.getStreamVolume(AudioManager.STREAM_ALARM),
        )

        audioManager.setStreamVolume(AudioManager.STREAM_RING, ring, 0)
        audioManager.setStreamVolume(AudioManager.STREAM_NOTIFICATION, notif, 0)
        audioManager.setStreamVolume(AudioManager.STREAM_ALARM, alarm, 0)

        prefs.edit().putBoolean(KEY_APPLIED, false).apply()
    }

    /**
     * On close, if a Bluetooth audio device is still connected the user likely
     * still has loud speakers on: cap the ring/notification volume to ~50% so
     * calls still reach them without blasting, and restore the alarm stream. With
     * no Bluetooth audio, restore the original volumes. The saved originals are
     * kept so the next launch can still restore them.
     */
    private fun onClose() {
        if (!hasBluetoothAudioOutput()) {
            restore()
            return
        }

        saveOriginalVolumesIfNeeded()
        val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_RING)
        val half = maxOf(1, Math.round(max * 50f / 100f))
        audioManager.setStreamVolume(AudioManager.STREAM_RING, half, 0)
        audioManager.setStreamVolume(AudioManager.STREAM_NOTIFICATION, half, 0)
        audioManager.setStreamVolume(
            AudioManager.STREAM_ALARM,
            prefs.getInt(
                KEY_ALARM,
                audioManager.getStreamVolume(AudioManager.STREAM_ALARM),
            ),
            0,
        )
    }

    companion object {
        private const val PREFS_NAME = "datapocket_quiet"
        private const val KEY_APPLIED = "applied"
        private const val KEY_RING = "ring"
        private const val KEY_NOTIF = "notif"
        private const val KEY_ALARM = "alarm"
        private const val VOLUME_CHANNEL = "datapocket/volume"
    }


}
