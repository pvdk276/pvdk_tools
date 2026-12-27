package vn.pvdk.browser

import android.app.DownloadManager
import android.app.UiModeManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.SystemClock
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import android.view.InputDevice
import android.view.KeyCharacterMap
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.WindowManager
import android.webkit.CookieManager
import android.webkit.MimeTypeMap
import android.webkit.URLUtil
import android.webkit.WebView
import androidx.core.content.FileProvider
import androidx.webkit.ProfileStore
import androidx.webkit.WebStorageCompat
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.webviewflutter.WebViewFlutterAndroidExternalApi
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

/**
 * Phần plugin webview không có: nhận biết TV, bắn chạm / cuộn / phím thật vào WebView (Chromium) theo lệnh
 * từ remote hay điện thoại, tải tệp và nhận link mở từ app khác. Phía Dart: lib/core/native.dart.
 */
class MainActivity : FlutterActivity() {
    private lateinit var channel: MethodChannel
    private var initialUrl: String? = null

    /** Đang xem web trên TV: phím remote chuyển hết cho Dart (di chuyển con trỏ) thay vì cho WebView. */
    private var captureKeys = false

    /** Trên TV không dùng: con trỏ điều khiển từ xa chỉ bấm được vào cửa sổ chính. */
    private val popups by lazy { if (Build.VERSION.SDK_INT >= 26 && !isTv()) LoginPopups(this) else null }

    private val desktopSite = DesktopSite()

    private val tvWeb = TvWeb { channel.invokeMethod("media", it) }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        initialUrl = webUrl(intent)
        // Kênh thông báo tin nhắn (Firebase dùng khi app đã đóng).
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(android.app.NotificationManager::class.java).createNotificationChannel(
                android.app.NotificationChannel("chat", "Tin nhắn", android.app.NotificationManager.IMPORTANCE_HIGH),
            )
        }
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vn.pvdk.browser/native")
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "pickFiles" -> pickFiles(call, result)
                    "saveToDownloads" -> inBackground(result) {
                        saveToDownloads(File(call.argument<String>("path")!!), call.argument<String>("name")!!)
                    }
                    else -> result.success(handle(flutterEngine, call))
                }
            } catch (e: Exception) {
                result.error("native", e.message, null)
            }
        }
    }

    override fun onDestroy() {
        if (Build.VERSION.SDK_INT >= 26) popups?.close()
        super.onDestroy()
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
            "attach" -> web()?.let {
                attachDownloads(it, call.argument<String>("privateFolder"))
                if (Build.VERSION.SDK_INT >= 26) popups?.attach(it)
            }
            "desktopSite" -> web()?.let { desktopSite.apply(it, call.argument<Boolean>("on")!!) }
            "privateSupported" -> privateSupported()
            "usePrivate" -> {
                val web = web()
                if (web == null || !privateSupported()) false
                else {
                    WebViewCompat.setProfile(web, call.argument<String>("profile")!!)
                    true
                }
            }
            "endPrivate" -> {
                if (Build.VERSION.SDK_INT >= 26) popups?.close(call.arguments as String)
                clearProfile(call.arguments as String)
            }
            "sweepPrivate" -> sweepPrivate()
            "sweepSpaces" -> sweepSpaces(call.arguments<List<String>>()!!)
            "secure" -> {
                val flag = WindowManager.LayoutParams.FLAG_SECURE
                if (call.arguments as Boolean) window.addFlags(flag) else window.clearFlags(flag)
                null
            }
            "openPrivateFile" ->
                openFile(FileProvider.getUriForFile(this, "$packageName.files", File(call.arguments as String)).toString())
            "attachMedia" -> web()?.let { tvWeb.attach(it, call.argument<String>("script")!!) }
            "mediaSend" -> tvWeb.send(call.argument<String>("frame"), call.argument<String>("data")!!)
            "configurePages" -> tvWeb.configure(call.argument<Int>("level")!!, call.argument<String>("config")!!)
            "webActive" -> web()?.let { if (call.argument<Boolean>("on")!!) it.onResume() else it.onPause() }
            "openInApp" -> openInApp(call.argument<String>("url")!!, call.argument<List<String>>("packages")!!)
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
            "openFile" -> openFile(call.arguments as String)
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
        KeyEvent.KEYCODE_MEDIA_REWIND, KeyEvent.KEYCODE_MEDIA_FAST_FORWARD, KeyEvent.KEYCODE_MEDIA_STOP,
        // Remote Sony Bravia có nút phụ đề và chuyển đoạn riêng.
        KeyEvent.KEYCODE_MEDIA_NEXT, KeyEvent.KEYCODE_MEDIA_PREVIOUS, KeyEvent.KEYCODE_CAPTIONS -> true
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

    // ---- Chọn, lưu, mở tệp ----

    private var pickResult: MethodChannel.Result? = null

    private fun inBackground(result: MethodChannel.Result, work: () -> Any?) {
        thread {
            try {
                val value = work()
                runOnUiThread { result.success(value) }
            } catch (e: Exception) {
                runOnUiThread { result.error("file", e.message, null) }
            }
        }
    }

    private fun pickFiles(call: MethodCall, result: MethodChannel.Result) {
        pickResult?.success(emptyList<Any>())
        pickResult = null
        val types = call.argument<List<String>>("types").orEmpty()
        val intent = Intent(Intent.ACTION_GET_CONTENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType(types.singleOrNull() ?: "*/*")
            .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, call.argument<Boolean>("multiple") == true)
        if (types.size > 1) intent.putExtra(Intent.EXTRA_MIME_TYPES, types.toTypedArray())
        @Suppress("DEPRECATION")
        startActivityForResult(intent, PICK_FILES)
        pickResult = result
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != PICK_FILES) {
            @Suppress("DEPRECATION")
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = pickResult ?: return
        pickResult = null
        val clip = data?.clipData
        val uris = when {
            resultCode != RESULT_OK -> emptyList()
            clip != null -> List(clip.itemCount) { clip.getItemAt(it).uri }
            else -> listOfNotNull(data?.data)
        }
        inBackground(result) { uris.map { copyPicked(it) } }
    }

    /** Chép theo luồng vào bộ nhớ đệm (cache/share, được dọn khi mở app): quyền đọc URI chỉ là tạm thời. */
    private fun copyPicked(uri: Uri): Map<String, Any> {
        // Chỉ nhận content:// — app khác không thể trỏ về tệp riêng của app này.
        require(uri.scheme == "content") { "URI không hợp lệ" }
        val name = contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null }
            ?.replace(Regex("[/\\\\\\x00-\\x1f]"), "_")?.takeIf { it.trim('.').isNotBlank() } ?: "tep"
        val dir = File(cacheDir, "share/pick-${System.nanoTime()}").apply { mkdirs() }
        val file = File(dir, name)
        contentResolver.openInputStream(uri)!!.use { input -> file.outputStream().use { input.copyTo(it, 256 * 1024) } }
        return mapOf("path" to file.path, "name" to name, "size" to file.length())
    }

    private fun saveToDownloads(source: File, name: String): String {
        val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substringAfterLast('.', "").lowercase())
            ?: "application/octet-stream"
        if (Build.VERSION.SDK_INT < 29) {
            // Android cũ: thư mục Download riêng của app, không cần xin quyền bộ nhớ.
            val dir = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)!!
            var target = File(dir, name)
            var i = 1
            while (target.exists()) target = File(dir, "${name.substringBeforeLast('.')} (${i++}).${name.substringAfterLast('.', "")}".trimEnd('.'))
            source.copyTo(target)
            source.delete()
            return FileProvider.getUriForFile(this, "$packageName.files", target).toString()
        }
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, name)
            put(MediaStore.Downloads.MIME_TYPE, mime)
            put(MediaStore.Downloads.IS_PENDING, 1)
        }
        val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)!!
        try {
            contentResolver.openOutputStream(uri)!!.use { out -> source.inputStream().use { it.copyTo(out, 256 * 1024) } }
            contentResolver.update(uri, ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) }, null, null)
        } catch (e: Exception) {
            contentResolver.delete(uri, null, null)
            throw e
        }
        source.delete()
        return uri.toString()
    }

    private fun openInApp(url: String, packages: List<String>): Boolean = packages.any {
        try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).setPackage(it).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        } catch (e: android.content.ActivityNotFoundException) {
            false
        }
    }

    private fun openFile(uri: String): Boolean = try {
        val u = Uri.parse(uri)
        startActivity(
            Intent(Intent.ACTION_VIEW).setDataAndType(u, contentResolver.getType(u))
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK),
        )
        true
    } catch (e: Exception) {
        false
    }

    // ---- Tải tệp ----

    private fun attachDownloads(web: WebView, privateFolder: String?) {
        web.setDownloadListener { url, userAgent, disposition, mime, _ ->
            if (!URLUtil.isNetworkUrl(url)) {
                channel.invokeMethod("download", null)
                return@setDownloadListener
            }
            if (privateFolder != null) {
                downloadPrivate(web, url, userAgent, disposition, mime, File(privateFolder))
                return@setDownloadListener
            }
            try {
                val name = URLUtil.guessFileName(url, disposition, mime)
                val request = DownloadManager.Request(Uri.parse(url))
                    .setTitle(name)
                    .setMimeType(mime)
                    .addRequestHeader("User-Agent", userAgent)
                    .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                // Tab trong space dùng kho cookie riêng.
                val cookies = if (privateSupported()) WebViewCompat.getProfile(web).cookieManager else CookieManager.getInstance()
                cookies.getCookie(url)?.let { request.addRequestHeader("Cookie", it) }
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

    // ---- Chế độ riêng tư ----

    private fun privateSupported() = WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)

    /** WebView không cho xóa hẳn kho đang nạp: xóa sạch nội dung ngay, kho rỗng được bỏ ở lần mở app sau. */
    private fun clearProfile(name: String) {
        val profile = ProfileStore.getInstance().getProfile(name) ?: return
        profile.cookieManager.removeAllCookies(null)
        profile.cookieManager.flush()
        profile.geolocationPermissions.clearAll()
        if (WebViewFeature.isFeatureSupported(WebViewFeature.DELETE_BROWSING_DATA)) {
            WebStorageCompat.deleteBrowsingData(profile.webStorage) {}
        } else {
            profile.webStorage.deleteAllData()
        }
    }

    /** Bỏ kho của các space đã xóa; gọi lúc mở app, khi chưa kho nào được nạp. */
    private fun sweepSpaces(keep: List<String>) {
        if (!privateSupported()) return
        val store = ProfileStore.getInstance()
        for (name in store.allProfileNames.filter { it.startsWith("space-") && it !in keep }) {
            try {
                store.deleteProfile(name)
            } catch (e: IllegalStateException) {
                clearProfile(name)
            }
        }
    }

    private fun sweepPrivate(): Boolean {
        if (!privateSupported()) return true
        val store = ProfileStore.getInstance()
        var clean = true
        for (name in store.allProfileNames.filter { it.startsWith("private-") }) {
            try {
                store.deleteProfile(name)
            } catch (e: IllegalStateException) {
                // Tiến trình cũ còn sống (dịch vụ nền) nên kho vẫn đang nạp.
                clearProfile(name)
                clean = false
            }
        }
        return clean
    }

    /** Tự tải vào thư mục riêng của app: DownloadManager chỉ ghi được ra bộ nhớ chung và để lại dấu vết trong hệ thống. */
    private fun downloadPrivate(
        web: WebView, url: String, userAgent: String, disposition: String?, mime: String?, dir: File,
    ) {
        val name = URLUtil.guessFileName(url, disposition, mime).replace(Regex("[/\\\\\\x00-\\x1f]"), "_")
        val cookies = WebViewCompat.getProfile(web).cookieManager
        val referer = web.url
        fun report(state: String) =
            runOnUiThread { channel.invokeMethod("privateDownload", mapOf("name" to name, "state" to state)) }
        report("start")
        thread {
            var part: File? = null
            try {
                dir.mkdirs()
                part = File.createTempFile("tai", ".part", dir)
                fetch(url, userAgent, referer, cookies, part)
                synchronized(PRIVATE_LOCK) {
                    var target = File(dir, name)
                    val ext = name.substringAfterLast('.', "").let { if (it.isEmpty()) "" else ".$it" }
                    var i = 1
                    while (target.exists()) target = File(dir, "${name.removeSuffix(ext)} (${i++})$ext")
                    if (!part.renameTo(target)) throw IOException("rename")
                }
                report("done")
            } catch (e: Exception) {
                part?.delete()
                report("failed")
            }
        }
    }

    private fun fetch(first: String, userAgent: String, referer: String?, cookies: CookieManager, target: File) {
        var url = first
        repeat(10) {
            if (!URLUtil.isNetworkUrl(url)) throw IOException("url")
            val c = URL(url).openConnection() as HttpURLConnection
            try {
                // Tự đi theo chuyển hướng để gửi đúng cookie của từng trang.
                c.instanceFollowRedirects = false
                c.connectTimeout = 20_000
                c.readTimeout = 60_000
                c.setRequestProperty("User-Agent", userAgent)
                c.setRequestProperty("Accept-Encoding", "identity")
                // Không gửi địa chỉ trang https sang http.
                if (referer != null && !(URLUtil.isHttpsUrl(referer) && URLUtil.isHttpUrl(url))) {
                    val r = Uri.parse(referer)
                    c.setRequestProperty("Referer", if (r.host == Uri.parse(url).host) referer.substringBefore('#') else "${r.scheme}://${r.authority}/")
                }
                cookies.getCookie(url)?.let { c.setRequestProperty("Cookie", it) }
                val code = c.responseCode
                if (code in 300..399) {
                    url = URL(URL(url), c.getHeaderField("Location") ?: throw IOException("location")).toString()
                    return@repeat
                }
                if (code !in 200..299) throw IOException("HTTP $code")
                val size = c.contentLengthLong
                val copied = c.inputStream.use { input -> target.outputStream().use { input.copyTo(it, 256 * 1024) } }
                if (size >= 0 && copied != size) throw IOException("thiếu dữ liệu")
                return
            } finally {
                c.disconnect()
            }
        }
        throw IOException("chuyển hướng quá nhiều")
    }

    private companion object {
        val PRIVATE_LOCK = Any()
        const val PICK_FILES = 4107
    }
}
