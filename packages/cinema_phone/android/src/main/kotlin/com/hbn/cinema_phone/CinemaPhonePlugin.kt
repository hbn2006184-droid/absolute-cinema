package com.hbn.cinema_phone

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.FileProvider
import com.google.zxing.client.android.Intents
import com.journeyapps.barcodescanner.CaptureActivity
import com.journeyapps.barcodescanner.ScanOptions
import android.media.AudioAttributes
import android.media.SoundPool
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.io.File

/** The camera page. Upright, so it stands as the app does. */
class ScanActivity : CaptureActivity()

/** Lets Android's installer read the downloaded version, and nothing else. */
class UpdateFiles : FileProvider()

class CinemaPhonePlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler,
    PluginRegistry.NewIntentListener, PluginRegistry.ActivityResultListener, PluginRegistry.RequestPermissionsResultListener {
    private lateinit var context: Context
    private lateinit var phone: MethodChannel
    private lateinit var screen: MethodChannel
    private var binding: ActivityPluginBinding? = null
    private val activity: Activity? get() = binding?.activity
    private var scanning: MethodChannel.Result? = null
    private var asking: MethodChannel.Result? = null

    /** The title a pressed notification is about, until the app takes it. */
    private var opened: String? = null

    private var pool: SoundPool? = null
    private val sounds = mutableMapOf<String, Int>()
    private lateinit var assets: FlutterPlugin.FlutterAssets

    /** The first time a sound is asked for it is read and then played; afterwards it plays at once. */
    private fun sound(name: String) {
        val p = pool ?: SoundPool.Builder().setMaxStreams(2).setAudioAttributes(AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()).build().also {
            pool = it
            it.setOnLoadCompleteListener { from, id, status -> if (status == 0) from.play(id, 1f, 1f, 1, 0, 1f) }
        }
        val known = sounds[name]
        if (known != null) {
            p.play(known, 1f, 1f, 1, 0, 1f)
            return
        }
        try {
            context.assets.openFd(assets.getAssetFilePathByName(name)).use { sounds[name] = p.load(it, 1) }
        } catch (e: java.io.IOException) {
            // Without the sound, then.
        }
    }

    override fun onAttachedToEngine(b: FlutterPlugin.FlutterPluginBinding) {
        assets = b.flutterAssets
        context = b.applicationContext
        phone = MethodChannel(b.binaryMessenger, "absolute_cinema/phone").also { it.setMethodCallHandler(this) }
        screen = MethodChannel(b.binaryMessenger, "absolute_cinema/screen").also { it.setMethodCallHandler(::onScreen) }
    }

    override fun onDetachedFromEngine(b: FlutterPlugin.FlutterPluginBinding) {
        phone.setMethodCallHandler(null)
        pool?.release()
        pool = null
        sounds.clear()
        screen.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "name" -> {
                val make = Build.MANUFACTURER.replaceFirstChar { it.uppercase() }
                result.success(if (Build.MODEL.startsWith(make, true)) Build.MODEL else "$make ${Build.MODEL}")
            }
            "mayNotify" -> result.success(NotificationManagerCompat.from(context).areNotificationsEnabled())
            "askToNotify" -> askToNotify(result)
            "notify" -> {
                News.show(context, call.argument<String>("key")!!, call.argument<String>("title")!!, call.argument<String>("text")!!)
                result.success(null)
            }
            "clear" -> {
                NotificationManagerCompat.from(context).cancel(call.arguments as String, News.ID)
                result.success(null)
            }
            "sound" -> {
                sound(call.arguments as String)
                result.success(null)
            }
            "remind" -> {
                Reminder.set(context, call.arguments as List<Map<String, Any>>)
                result.success(null)
            }
            "watch" -> {
                EpisodeWorker.schedule(context, call.arguments as Boolean)
                result.success(null)
            }
            "watchNow" -> {
                EpisodeWorker.once(context, (call.arguments as? Int ?: 0).toLong())
                result.success(null)
            }
            "opened" -> {
                result.success(opened)
                opened = null
            }
            "scan" -> scan(call.arguments as String, result)
            "install" -> result.success(install(File(call.arguments as String)))
            else -> result.notImplemented()
        }
    }

    // Light belongs to this app's window alone, so leaving the app leaves the phone as it was.
    private fun onScreen(call: MethodCall, result: MethodChannel.Result) {
        val window = activity?.window ?: return result.success(null)
        when (call.method) {
            "light" -> {
                val own = window.attributes.screenBrightness
                val now = if (own >= 0) own.toDouble()
                else Settings.System.getInt(context.contentResolver, Settings.System.SCREEN_BRIGHTNESS, 128) / 255.0
                result.success(now.coerceIn(0.0, 1.0))
            }
            "setLight" -> {
                window.attributes = window.attributes.apply { screenBrightness = (call.arguments as Double).toFloat().coerceIn(0.02f, 1f) }
                result.success(null)
            }
            "resetLight" -> {
                window.attributes = window.attributes.apply { screenBrightness = -1f }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun askToNotify(result: MethodChannel.Result) {
        val a = activity ?: return result.success(false)
        if (NotificationManagerCompat.from(context).areNotificationsEnabled()) return result.success(true)
        val granted = Build.VERSION.SDK_INT < 33 ||
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        // Refused for good, or turned off in the settings: only the settings can bring it back.
        val refused = !granted && memory.getBoolean("asked", false) &&
            !ActivityCompat.shouldShowRequestPermissionRationale(a, Manifest.permission.POST_NOTIFICATIONS)
        if (granted || refused) {
            a.startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName))
            return result.success(false)
        }
        asking?.success(false)
        asking = result
        memory.edit().putBoolean("asked", true).apply()
        a.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), ASK)
    }

    private val memory get() = context.getSharedPreferences("cinema_phone", Context.MODE_PRIVATE)

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, grants: IntArray): Boolean {
        if (code != ASK) return false
        asking?.success(grants.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        asking = null
        return true
    }

    private fun scan(hint: String, result: MethodChannel.Result) {
        val a = activity ?: return result.success(null)
        scanning?.success(null)
        scanning = result
        val intent = ScanOptions()
            .setDesiredBarcodeFormats(ScanOptions.QR_CODE)
            .setCaptureActivity(ScanActivity::class.java)
            .setOrientationLocked(true).setBeepEnabled(false).setPrompt(hint)
            .createScanIntent(a)
        a.startActivityForResult(intent, SCAN)
    }

    override fun onActivityResult(code: Int, outcome: Int, data: Intent?): Boolean {
        if (code != SCAN) return false
        scanning?.success(if (outcome == Activity.RESULT_OK) data?.getStringExtra(Intents.Scan.RESULT) else null)
        scanning = null
        return true
    }

    private fun install(file: File): Boolean {
        val a = activity ?: return false
        return try {
            val uri = FileProvider.getUriForFile(context, "${context.packageName}.updates", file)
            a.startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
            true
        } catch (_: Exception) {
            false
        }
    }

    override fun onNewIntent(intent: Intent): Boolean {
        val key = intent.getStringExtra(News.KEY) ?: return false
        opened = key
        phone.invokeMethod("open", null)
        return true
    }

    override fun onAttachedToActivity(b: ActivityPluginBinding) {
        attach(b)
        // An old notification must not open again when Android brings the app back from the list of recent ones.
        val old = b.activity.intent?.let { it.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0 } ?: true
        if (!old) opened = b.activity.intent.getStringExtra(News.KEY)
    }

    private fun attach(b: ActivityPluginBinding) {
        binding = b
        b.addOnNewIntentListener(this)
        b.addActivityResultListener(this)
        b.addRequestPermissionsResultListener(this)
    }

    private fun detach() {
        binding?.removeOnNewIntentListener(this)
        binding?.removeActivityResultListener(this)
        binding?.removeRequestPermissionsResultListener(this)
        binding = null
    }

    override fun onReattachedToActivityForConfigChanges(b: ActivityPluginBinding) = attach(b)
    override fun onDetachedFromActivityForConfigChanges() = detach()
    override fun onDetachedFromActivity() = detach()

    private companion object {
        const val SCAN = 7301
        const val ASK = 7302
    }
}
