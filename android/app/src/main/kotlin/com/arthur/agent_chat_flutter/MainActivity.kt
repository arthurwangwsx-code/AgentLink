package com.arthur.agent_chat_flutter

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.SoundPool
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.ParcelFileDescriptor
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors
import kotlin.math.roundToInt

class MainActivity : FlutterActivity() {
    companion object {
        private const val NOTIFY_CHANNEL = "agent_chat/notifications"
        private const val FEEL_CHANNEL = "agent_chat/feel"
        private const val PERM_CHANNEL = "agent_chat/permissions"
        private const val ANDROID_CHANNEL_ID = "agent_chat_turns"
        private const val REQ_NOTIFICATION = 4101
        private const val REQ_MICROPHONE = 4102
    }

    private val pdfExecutor = Executors.newSingleThreadExecutor()
    private var soundPool: SoundPool? = null
    private val loadedSounds = mutableMapOf<String, Int>()
    private var pendingPermResult: MethodChannel.Result? = null
    private var pendingPermKind: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "adaptive_ui/platform").setMethodCallHandler { _, result ->
            val seed = if (Build.VERSION.SDK_INT >= 31) getColor(android.R.color.system_accent1_500).toLong() and 0xffffffffL else null
            result.success(mapOf("seed" to seed))
        }

        MethodChannel(messenger, "agent_chat/content_preview").setMethodCallHandler { call, result ->
            when (call.method) {
                "openWeb" -> {
                    val url = call.argument<String>("url")
                    val external = call.argument<Boolean>("external") == true
                    result.success(url != null && openPreviewUrl(url, external))
                }
                "renderPdfPage" -> {
                    val path = call.argument<String>("path")
                    val index = call.argument<Int>("page")
                    if (path == null || index == null || pdfExecutor.isShutdown) {
                        result.success(null)
                    } else {
                        pdfExecutor.execute {
                            val page = runCatching { renderPdfPage(path, index) }.getOrNull()
                            runOnUiThread { result.success(page) }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, NOTIFY_CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "showNotification") {
                val title = call.argument<String>("title") ?: getString(R.string.app_name)
                val body = call.argument<String>("body") ?: ""
                showTurnNotification(title, body)
                result.success(null)
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(messenger, FEEL_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "probe" -> {
                    val vib = resolveVibrator()
                    val hasVib = vib?.hasVibrator() == true
                    val fine = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        vib?.hasAmplitudeControl() == true
                    } else false
                    result.success(
                        mapOf(
                            "haptics" to hasVib,
                            "sounds" to true,
                            "fineMotor" to fine
                        )
                    )
                }
                "haptic" -> {
                    val beats = call.argument<List<List<Number>>>("beats") ?: emptyList()
                    playHapticBeats(beats)
                    result.success(null)
                }
                "sound" -> {
                    val cue = call.argument<String>("cue")
                    if (!cue.isNullOrEmpty()) playSoundCue(cue)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, PERM_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "checkAll" -> {
                    result.success(
                        mapOf(
                            "notifications" to checkNotificationsStatus(),
                            "microphone" to checkMicrophoneStatus()
                        )
                    )
                }
                "requestPermission" -> {
                    val kind = call.argument<String>("kind") ?: ""
                    handleRequestPermission(kind, result)
                }
                "openAppSettings" -> {
                    openAppDetailsSettings()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun renderPdfPage(path: String, index: Int): Map<String, Any>? {
        val file = File(path).canonicalFile
        val directory = file.parentFile ?: return null
        if (directory.parentFile != cacheDir.canonicalFile ||
            !directory.name.startsWith("agentlink-preview-") ||
            !file.isFile || !file.extension.equals("pdf", ignoreCase = true) ||
            file.length() > 25L * 1024L * 1024L
        ) return null

        val descriptor = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        val renderer = try {
            PdfRenderer(descriptor)
        } catch (exception: Exception) {
            descriptor.close()
            throw exception
        }
        renderer.use {
            if (index !in 0 until renderer.pageCount) return null
            renderer.openPage(index).use { page ->
                val scale = minOf(1200.0 / page.width, 1600.0 / page.height)
                val width = (page.width * scale).roundToInt().coerceAtLeast(1)
                val height = (page.height * scale).roundToInt().coerceAtLeast(1)
                val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
                try {
                    bitmap.eraseColor(Color.WHITE)
                    page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                    val output = ByteArrayOutputStream()
                    if (!bitmap.compress(Bitmap.CompressFormat.JPEG, 92, output)) return null
                    return mapOf("count" to renderer.pageCount, "image" to output.toByteArray())
                } finally {
                    bitmap.recycle()
                }
            }
        }
    }

    private fun openPreviewUrl(url: String, external: Boolean): Boolean {
        val uri = Uri.parse(url)
        if (uri.scheme !in setOf("http", "https") || uri.host.isNullOrEmpty() || uri.userInfo != null) {
            return false
        }
        val intent = Intent(Intent.ACTION_VIEW, uri)
        if (!external) {
            // A null session enables an Android Custom Tab without pre-warming a browser.
            val extras = Bundle().apply {
                putBinder("android.support.customtabs.extra.SESSION", null as IBinder?)
            }
            intent.putExtras(extras)
        }
        return try {
            startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: SecurityException) {
            false
        }
    }

    private fun resolveVibrator(): Vibrator? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                vm?.defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun playHapticBeats(beats: List<List<Number>>) {
        val vib = resolveVibrator() ?: return
        if (!vib.hasVibrator() || beats.isEmpty()) return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val timings = mutableListOf<Long>()
                val amps = mutableListOf<Int>()
                var cursor = 0L
                for (beat in beats) {
                    val at = beat.getOrNull(0)?.toLong() ?: 0L
                    val intensity = (beat.getOrNull(1)?.toDouble() ?: 0.5).coerceIn(0.05, 1.0)
                    val gap = (at - cursor).coerceAtLeast(0L)
                    if (gap > 0L) {
                        timings.add(gap)
                        amps.add(0)
                    }
                    val dur = (12L + (intensity * 18.0).toLong()).coerceIn(10L, 35L)
                    val amp = if (vib.hasAmplitudeControl()) {
                        (intensity * 255.0).toInt().coerceIn(20, 255)
                    } else {
                        VibrationEffect.DEFAULT_AMPLITUDE
                    }
                    timings.add(dur)
                    amps.add(amp)
                    cursor = at + dur
                }
                if (timings.isNotEmpty()) {
                    vib.vibrate(
                        VibrationEffect.createWaveform(
                            timings.toLongArray(),
                            amps.toIntArray(),
                            -1
                        )
                    )
                }
            } else {
                @Suppress("DEPRECATION")
                vib.vibrate(18L)
            }
        } catch (_: Throwable) {
        }
    }

    private fun ensureSoundPool(): SoundPool {
        soundPool?.let { return it }
        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val sp = SoundPool.Builder()
            .setMaxStreams(4)
            .setAudioAttributes(attrs)
            .build()
        soundPool = sp
        return sp
    }

    private fun playSoundCue(cue: String) {
        try {
            val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            if (am != null && am.ringerMode != AudioManager.RINGER_MODE_NORMAL) {
                return
            }
            val sp = ensureSoundPool()
            val existing = loadedSounds[cue]
            if (existing != null) {
                sp.play(existing, 0.7f, 0.7f, 1, 0, 1.0f)
                return
            }
            val afd = assets.openFd("flutter_assets/assets/sounds/$cue.wav")
            val soundId = sp.load(afd, 1)
            afd.close()
            loadedSounds[cue] = soundId
            sp.setOnLoadCompleteListener { pool, sampleId, status ->
                if (status == 0 && sampleId == soundId) {
                    pool.play(sampleId, 0.7f, 0.7f, 1, 0, 1.0f)
                }
            }
        } catch (_: Throwable) {
        }
    }

    private fun checkNotificationsStatus(): String {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
        val enabled = manager?.areNotificationsEnabled() ?: true
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
            return if (granted && enabled) "granted" else "denied"
        }
        return if (enabled) "granted" else "denied"
    }

    private fun checkMicrophoneStatus(): String {
        val granted = checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED
        return if (granted) "granted" else "denied"
    }

    private fun handleRequestPermission(kind: String, result: MethodChannel.Result) {
        if (kind == "notifications") {
            if (checkNotificationsStatus() == "granted") {
                result.success("granted")
                return
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pendingPermResult = result
                pendingPermKind = kind
                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_NOTIFICATION)
            } else {
                openAppDetailsSettings()
                result.success(checkNotificationsStatus())
            }
        } else if (kind == "microphone") {
            if (checkMicrophoneStatus() == "granted") {
                result.success("granted")
                return
            }
            pendingPermResult = result
            pendingPermKind = kind
            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQ_MICROPHONE)
        } else {
            result.success("unknown")
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        val callback = pendingPermResult ?: return
        val kind = pendingPermKind
        pendingPermResult = null
        pendingPermKind = null
        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        if (granted) {
            callback.success("granted")
        } else {
            val perm = if (kind == "notifications" && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                Manifest.permission.POST_NOTIFICATIONS
            } else {
                Manifest.permission.RECORD_AUDIO
            }
            val canAskAgain = shouldShowRequestPermissionRationale(perm)
            callback.success(if (canAskAgain) "denied" else "permanentlyDenied")
        }
    }

    private fun openAppDetailsSettings() {
        try {
            val intent = Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", packageName, null)
            )
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
        } catch (_: Throwable) {
        }
    }

    private fun showTurnNotification(title: String, body: String) {
        try {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val channel = NotificationChannel(
                    ANDROID_CHANNEL_ID,
                    "Agent Turns & Approvals",
                    NotificationManager.IMPORTANCE_DEFAULT
                )
                manager.createNotificationChannel(channel)
            }
            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                android.app.Notification.Builder(this, ANDROID_CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                android.app.Notification.Builder(this)
            }
            val notification = builder
                .setSmallIcon(android.R.drawable.stat_notify_chat)
                .setContentTitle(title)
                .setContentText(body)
                .setAutoCancel(true)
                .build()
            manager.notify((System.currentTimeMillis() % 100000).toInt(), notification)
        } catch (_: SecurityException) {
        } catch (_: Throwable) {
        }
    }

    override fun onDestroy() {
        pdfExecutor.shutdownNow()
        soundPool?.release()
        soundPool = null
        super.onDestroy()
    }
}
