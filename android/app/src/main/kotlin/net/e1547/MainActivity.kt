package net.e1547

import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Rect
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import androidx.biometric.BiometricManager
import androidx.core.hardware.fingerprint.FingerprintManagerCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

class MainActivity : RetainedEngineActivity() {
    private var localNetworkResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        activeActivity = WeakReference(this)

        // Arm secure display flags on the activity's first frame before Dart
        // finishes booting so the system recents switcher never snapshots a frame.
        val secure = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
            .getBoolean("flutter.secureDisplay", false)
        if (secure) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                setRecentsScreenshotEnabled(false)
            }
        }

        (retainedEngine() ?: flutterEngine)?.let { ensurePlatformChannels(it) }
    }

    override fun onResume() {
        super.onResume()
        activeActivity = WeakReference(this)
    }

    override fun onDestroy() {
        if (activeActivity?.get() === this) {
            activeActivity = null
        }
        super.onDestroy()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (requestCode == LOCAL_NETWORK_REQUEST) {
            localNetworkResult?.let { pending ->
                runCatching {
                    pending.success(
                        grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED,
                    )
                }
            }
            localNetworkResult = null
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    private companion object {
        const val LOCAL_NETWORK_REQUEST = 15471
        private var registeredEngine: WeakReference<FlutterEngine>? = null
        private var activeActivity: WeakReference<MainActivity>? = null

        @Suppress("DEPRECATION")
        fun ensurePlatformChannels(engine: FlutterEngine) {
            if (registeredEngine?.get() === engine) return
            registeredEngine = WeakReference(engine)

            val messenger = engine.dartExecutor.binaryMessenger

            MethodChannel(messenger, "e1547/gesture").setMethodCallHandler { call, result ->
                if (call.method != "setGestureExclusionRects") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val activity = activeActivity?.get()
                if (activity == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                    result.success(false)
                    return@setMethodCallHandler
                }
                val raw = (call.arguments as? Map<*, *>)?.get("rects")
                val rects = ((raw as? List<*>) ?: emptyList<Nothing>())
                    .mapNotNull { entry ->
                        val map = entry as? Map<*, *> ?: return@mapNotNull null
                        val left = (map["left"] as? Number)?.toInt() ?: return@mapNotNull null
                        val top = (map["top"] as? Number)?.toInt() ?: return@mapNotNull null
                        val right = (map["right"] as? Number)?.toInt() ?: return@mapNotNull null
                        val bottom = (map["bottom"] as? Number)?.toInt() ?: return@mapNotNull null
                        Rect(left, top, right, bottom)
                    }
                activity.window.decorView.systemGestureExclusionRects = rects
                result.success(true)
            }

            MethodChannel(messenger, "e1547/biometrics").setMethodCallHandler { call, result ->
                val activity = activeActivity?.get()
                if (activity == null) {
                    result.success(null)
                    return@setMethodCallHandler
                }
                fun probe(block: () -> Any?): Any? =
                    try {
                        block()
                    } catch (_: Exception) {
                        null
                    }
                when (call.method) {
                    "systemProxy" -> {
                        val rawProxy = probe {
                            Settings.Global.getString(
                                activity.contentResolver,
                                Settings.Global.HTTP_PROXY,
                            )
                        } as String?
                        val parts = rawProxy?.split(":")
                        val host = parts?.firstOrNull()?.takeIf { it.isNotEmpty() }
                        val port = parts?.getOrNull(1)?.toIntOrNull()
                        result.success(mapOf("host" to host, "port" to port))
                    }
                    "fingerprintState" -> {
                        val framework: Any? =
                            if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.P) {
                                probe { activity.getSystemService("fingerprint") }
                            } else {
                                null
                            }
                        result.success(
                            mapOf(
                                "hardware" to probe {
                                    FingerprintManagerCompat.from(activity).isHardwareDetected
                                },
                                "enrolled" to probe {
                                    FingerprintManagerCompat.from(activity).hasEnrolledFingerprints()
                                },
                                "frameworkHardware" to probe {
                                    framework?.let { manager ->
                                        manager.javaClass
                                            .getMethod("isHardwareDetected")
                                            .invoke(manager) as? Boolean
                                    }
                                },
                                "frameworkEnrolled" to probe {
                                    framework?.let { manager ->
                                        manager.javaClass
                                            .getMethod("hasEnrolledFingerprints")
                                            .invoke(manager) as? Boolean
                                    }
                                },
                                "weak" to probe {
                                    BiometricManager.from(activity).canAuthenticate(
                                        BiometricManager.Authenticators.BIOMETRIC_WEAK,
                                    )
                                },
                                "strong" to probe {
                                    BiometricManager.from(activity).canAuthenticate(
                                        BiometricManager.Authenticators.BIOMETRIC_STRONG,
                                    )
                                },
                            ),
                        )
                    }
                    "requestLocalNetworkPermission" -> {
                        val permission = "android.permission.ACCESS_LOCAL_NETWORK"
                        if (Build.VERSION.SDK_INT < 37 ||
                            activity.checkSelfPermission(permission) ==
                                PackageManager.PERMISSION_GRANTED
                        ) {
                            result.success(true)
                        } else {
                            activity.localNetworkResult = result
                            activity.requestPermissions(arrayOf(permission), LOCAL_NETWORK_REQUEST)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

            MethodChannel(messenger, "e1547/player").setMethodCallHandler { call, result ->
                val activity = activeActivity?.get()
                if (activity == null) {
                    result.success(null)
                    return@setMethodCallHandler
                }
                when (call.method) {
                    "getBrightness" -> {
                        val lp = activity.window.attributes
                        val current = lp.screenBrightness
                        if (current >= 0f) {
                            result.success(current.toDouble())
                        } else {
                            val sys = try {
                                Settings.System.getInt(
                                    activity.contentResolver,
                                    Settings.System.SCREEN_BRIGHTNESS,
                                ) / 255.0
                            } catch (_: Exception) {
                                0.5
                            }
                            result.success(sys.coerceIn(0.0, 1.0))
                        }
                    }
                    "setBrightness" -> {
                        val value = (call.argument<Number>("value"))?.toFloat()
                        if (value == null) {
                            result.error("invalid_arguments", "value is required", null)
                            return@setMethodCallHandler
                        }
                        val lp = activity.window.attributes
                        lp.screenBrightness = if (value < 0f) -1f else value.coerceIn(0.01f, 1.0f)
                        activity.window.attributes = lp
                        result.success(true)
                    }
                    "getVolume" -> {
                        val audio = activity.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                        if (audio == null) {
                            result.success(1.0)
                            return@setMethodCallHandler
                        }
                        val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                        val cur = audio.getStreamVolume(AudioManager.STREAM_MUSIC)
                        result.success(if (max > 0) cur.toDouble() / max.toDouble() else 1.0)
                    }
                    "setVolume" -> {
                        val value = (call.argument<Number>("value"))?.toDouble()
                        if (value == null) {
                            result.error("invalid_arguments", "value is required", null)
                            return@setMethodCallHandler
                        }
                        val audio = activity.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                        if (audio != null) {
                            val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                            val target = (value.coerceIn(0.0, 1.0) * max).toInt()
                            audio.setStreamVolume(AudioManager.STREAM_MUSIC, target, 0)
                        }
                        result.success(audio != null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }
}
