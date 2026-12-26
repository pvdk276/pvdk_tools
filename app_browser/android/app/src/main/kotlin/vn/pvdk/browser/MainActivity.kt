package vn.pvdk.browser

import android.app.DownloadManager
import android.app.UiModeManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.SystemClock
import android.provider.Settings
import android.view.InputDevice
import android.view.KeyCharacterMap
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.WindowManager
import android.webkit.CookieManager
import android.webkit.URLUtil
import android.webkit.WebView
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.webviewflutter.WebViewFlutterAndroidExternalApi

/**
 * Phần plugin webview không có: nhận biết TV, bắn chạm / cuộn / phím thật vào WebView (Chromium) theo lệnh
 * từ remote hay điện thoại, tải tệp và nhận link mở từ app khác. Phía Dart: lib/core/native.dart.
 */
class MainActivity : FlutterActivity() {
    private lateinit var channel: MethodChannel
    private var initialUrl: String? = null

    /** Đang xem web trên TV: phím remote chuyển hết cho Dart (di chuyển con trỏ) thay vì cho WebView. */
    private var captureKeys = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        initialUrl = webUrl(intent)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vn.pvdk.browser/native")
        channel.setMethodCallHandler { call, result ->
            try {
                result.success(handle(flutterEngine, call))
            } catch (e: Exception) {
                result.error("native", e.message, null)
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        webUrl(intent)?.let { channel.invokeMethod("openUrl", it) }
    }

    private fun webUrl(intent: Intent?): String? =
        intent?.takeIf { it.action == Intent.ACTION_VIEW }?.dataString
            ?.takeIf { URLUtil.isHttpUrl(it) || URLUtil.isHttpsUrl(it) }

    private fun handle(engine: FlutterEngine, call: MethodCall): Any? {
        fun num(name: String) = call.argument<Number>(name)!!.toFloat()
        @Suppress("DEPRECATION")
        fun web(): WebView? =
            WebViewFlutterAndroidExternalApi.getWebView(engine, call.argument<Number>("id")!!.toLong())

        return when (call.method) {
            "info" -> mapOf("tv" to isTv(), "name" to deviceName(), "url" to initialUrl.also { initialUrl = null })
            "attach" -> web()?.let { attachDownloads(it) }
            "captureKeys" -> {
                captureKeys = call.arguments as Boolean
                // Trả focus cho giao diện Flutter để remote chọn được nút.
                if (!captureKeys) findViewById<android.view.View>(FLUTTER_VIEW_ID)?.requestFocus()
                null
            }
            "suppressIme" -> {
                // Điện thoại đang kết nối thì gõ trên điện thoại: không bật bàn phím che màn hình TV.
                val flag = WindowManager.LayoutParams.FLAG_ALT_FOCUSABLE_IM
                if (call.arguments as Boolean) window.addFlags(flag) else window.clearFlags(flag)
                null
            }
            "tap" -> tap(num("x"), num("y"))
            "hover" -> web()?.let { hover(it, num("x"), num("y")) }
            "scroll" -> web()?.let { scroll(it, num("x"), num("y"), num("dx"), num("dy")) }
            "key" -> web()?.let { key(it, call.argument<Int>("code")!!, call.argument<Int>("times") ?: 1) }
            "type" -> web()?.let { type(it, call.argument<String>("text")!!) }
            "volume" -> volume(call.arguments as Int)
            else -> throw IllegalArgumentException("Không hỗ trợ ${call.method}")
        }.let { if (it is Unit) null else it }
    }

    private fun isTv(): Boolean {
        val mode = getSystemService(Context.UI_MODE_SERVICE) as UiModeManager
        return mode.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
    }

    private fun deviceName(): String =
        (if (Build.VERSION.SDK_INT >= 25) Settings.Global.getString(contentResolver, Settings.Global.DEVICE_NAME) else null)
            ?.takeIf { it.isNotBlank() } ?: Build.MODEL

    // ---- Phím remote ----

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (captureKeys && isRemoteKey(event)) {
            channel.invokeMethod(
                "key",
                mapOf("code" to event.keyCode, "down" to (event.action == KeyEvent.ACTION_DOWN), "repeat" to event.repeatCount),
            )
            return true
        }
        return super.dispatchKeyEvent(event)
    }

    private fun isRemoteKey(e: KeyEvent): Boolean = when (e.keyCode) {
        // Bàn phím thật cắm vào TV: Enter vẫn để gõ vào trang.
        KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER -> e.device?.keyboardType != InputDevice.KEYBOARD_TYPE_ALPHABETIC
        KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_DPAD_DOWN, KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_DPAD_RIGHT,
        KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_BACK, KeyEvent.KEYCODE_MENU,
        KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE, KeyEvent.KEYCODE_MEDIA_PLAY, KeyEvent.KEYCODE_MEDIA_PAUSE,
        KeyEvent.KEYCODE_MEDIA_REWIND, KeyEvent.KEYCODE_MEDIA_FAST_FORWARD -> true
        else -> false
    }

    // ---- Thao tác vào trang web ----

    /** Chạm qua cửa sổ (không gọi thẳng WebView) để đúng cả khi video đang toàn màn hình. */
    private fun tap(x: Float, y: Float) {
        val decor = window.decorView
        val start = SystemClock.uptimeMillis()
        fun send(action: Int, time: Long) {
            val e = pointerEvent(start, time, action, x, y, MotionEvent.TOOL_TYPE_FINGER, InputDevice.SOURCE_TOUCHSCREEN)
            decor.dispatchTouchEvent(e)
            e.recycle()
        }
        send(MotionEvent.ACTION_DOWN, start)
        decor.postDelayed({ send(MotionEvent.ACTION_UP, SystemClock.uptimeMillis()) }, 60)
    }

    private fun hover(web: WebView, x: Float, y: Float) {
        val now = SystemClock.uptimeMillis()
        val e = pointerEvent(
            now, now, MotionEvent.ACTION_HOVER_MOVE, x * web.width, y * web.height,
            MotionEvent.TOOL_TYPE_MOUSE, InputDevice.SOURCE_MOUSE,
        )
        web.dispatchGenericMotionEvent(e)
        e.recycle()
    }

    /** Cuộn như con lăn chuột: cuộn đúng khung nằm dưới con trỏ. dx, dy: số nấc lăn. */
    private fun scroll(web: WebView, x: Float, y: Float, dx: Float, dy: Float) {
        val now = SystemClock.uptimeMillis()
        val e = pointerEvent(
            now, now, MotionEvent.ACTION_SCROLL, x * web.width, y * web.height,
            MotionEvent.TOOL_TYPE_MOUSE, InputDevice.SOURCE_MOUSE, dx, dy,
        )
        web.dispatchGenericMotionEvent(e)
        e.recycle()
    }

    private fun pointerEvent(
        down: Long, time: Long, action: Int, x: Float, y: Float, tool: Int, source: Int, h: Float = 0f, v: Float = 0f,
    ): MotionEvent {
        val props = MotionEvent.PointerProperties().apply { id = 0; toolType = tool }
        val coords = MotionEvent.PointerCoords().apply {
            this.x = x
            this.y = y
            pressure = 1f
            size = 1f
            setAxisValue(MotionEvent.AXIS_HSCROLL, h)
            setAxisValue(MotionEvent.AXIS_VSCROLL, v)
        }
        return MotionEvent.obtain(down, time, action, 1, arrayOf(props), arrayOf(coords), 0, 0, 1f, 1f, 0, 0, source, 0)
    }

    private fun key(web: WebView, code: Int, times: Int) {
        web.requestFocus()
        repeat(times.coerceIn(1, 500)) {
            web.dispatchKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, code))
            web.dispatchKeyEvent(KeyEvent(KeyEvent.ACTION_UP, code))
        }
    }

    /** Gõ bằng phím (chỉ ký tự có trên bàn phím) — dùng khi ô nhập nằm trong khung của trang khác. */
    private fun type(web: WebView, text: String) {
        web.requestFocus()
        val map = KeyCharacterMap.load(KeyCharacterMap.VIRTUAL_KEYBOARD)
        for (c in text) map.getEvents(charArrayOf(c))?.forEach { web.dispatchKeyEvent(it) }
    }

    private fun volume(direction: Int) {
        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val adjust = when {
            direction > 0 -> AudioManager.ADJUST_RAISE
            direction < 0 -> AudioManager.ADJUST_LOWER
            else -> AudioManager.ADJUST_TOGGLE_MUTE
        }
        audio.adjustStreamVolume(AudioManager.STREAM_MUSIC, adjust, AudioManager.FLAG_SHOW_UI)
    }

    // ---- Tải tệp ----

    private fun attachDownloads(web: WebView) {
        web.setDownloadListener { url, userAgent, disposition, mime, _ ->
            if (!URLUtil.isNetworkUrl(url)) {
                channel.invokeMethod("download", null)
                return@setDownloadListener
            }
            try {
                val name = URLUtil.guessFileName(url, disposition, mime)
                val request = DownloadManager.Request(Uri.parse(url))
                    .setTitle(name)
                    .setMimeType(mime)
                    .addRequestHeader("User-Agent", userAgent)
                    .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                CookieManager.getInstance().getCookie(url)?.let { request.addRequestHeader("Cookie", it) }
                // Android 10+ ghi vào Download chung không cần quyền; máy cũ lưu trong thư mục của app.
                if (Build.VERSION.SDK_INT >= 29) {
                    request.setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, name)
                } else {
                    request.setDestinationInExternalFilesDir(this, Environment.DIRECTORY_DOWNLOADS, name)
                }
                (getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager).enqueue(request)
                channel.invokeMethod("download", name)
            } catch (e: Exception) {
                channel.invokeMethod("download", null)
            }
        }
    }
}
