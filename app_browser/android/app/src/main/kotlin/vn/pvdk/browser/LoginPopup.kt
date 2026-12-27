package vn.pvdk.browser

import android.annotation.SuppressLint
import android.app.Activity
import android.app.Dialog
import android.content.res.Configuration
import android.graphics.Bitmap
import android.net.Uri
import android.os.Message
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.webkit.ConsoleMessage
import android.webkit.GeolocationPermissions
import android.webkit.JsPromptResult
import android.webkit.JsResult
import android.webkit.PermissionRequest
import android.webkit.RenderProcessGoneDetail
import android.webkit.URLUtil
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import androidx.annotation.RequiresApi
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import io.flutter.plugins.webviewflutter.WebChromeClientProxyApi.SecureWebChromeClient

/**
 * Cửa sổ nhỏ do trang web mở, thường là đăng nhập (Google, Facebook…). Plugin mở nó đè lên trang gốc nên trang gốc mất,
 * không còn nơi nhận kết quả. Ở đây mở thành cửa sổ riêng, vẫn nối với trang gốc (window.opener).
 */
@RequiresApi(26)
class LoginPopups(private val activity: Activity) {
    private val open = mutableListOf<Popup>()

    fun attach(web: WebView) {
        val client = web.webChromeClient
        if (client is SecureWebChromeClient && client !is Client) web.webChromeClient = Client(client)
    }

    /** [profile] = null: đóng hết. */
    fun close(profile: String? = null) =
        open.filter { profile == null || it.profile == profile }.forEach { it.dialog.dismiss() }

    /** Bọc client của plugin webview_flutter: chuyển tiếp mọi việc, chỉ thay cách mở cửa sổ mới. */
    private inner class Client(private val inner: SecureWebChromeClient) : SecureWebChromeClient() {
        override fun onCreateWindow(view: WebView, isDialog: Boolean, isUserGesture: Boolean, resultMsg: Message): Boolean {
            if (!isUserGesture) return inner.onCreateWindow(view, isDialog, false, resultMsg)
            val popup = Popup(view)
            (resultMsg.obj as WebView.WebViewTransport).webView = popup.web
            resultMsg.sendToTarget()
            // isDialog: trang xin cửa sổ có kích thước riêng. Còn lại đợi biết địa chỉ rồi mới quyết định.
            if (isDialog) popup.show()
            return true
        }

        override fun setWebViewClient(webViewClient: WebViewClient) = inner.setWebViewClient(webViewClient)
        override fun onProgressChanged(view: WebView, progress: Int) = inner.onProgressChanged(view, progress)
        override fun onShowCustomView(view: View, callback: CustomViewCallback) = inner.onShowCustomView(view, callback)
        override fun onHideCustomView() = inner.onHideCustomView()
        override fun onGeolocationPermissionsShowPrompt(origin: String, callback: GeolocationPermissions.Callback) =
            inner.onGeolocationPermissionsShowPrompt(origin, callback)
        override fun onGeolocationPermissionsHidePrompt() = inner.onGeolocationPermissionsHidePrompt()
        override fun onShowFileChooser(
            view: WebView, callback: ValueCallback<Array<Uri>>, params: FileChooserParams,
        ) = inner.onShowFileChooser(view, callback, params)
        override fun onPermissionRequest(request: PermissionRequest) = inner.onPermissionRequest(request)
        override fun onConsoleMessage(message: ConsoleMessage) = inner.onConsoleMessage(message)
        override fun onJsAlert(view: WebView, url: String?, message: String?, result: JsResult) =
            inner.onJsAlert(view, url, message, result)
        override fun onJsConfirm(view: WebView, url: String?, message: String?, result: JsResult) =
            inner.onJsConfirm(view, url, message, result)
        override fun onJsPrompt(view: WebView, url: String?, message: String?, value: String?, result: JsPromptResult) =
            inner.onJsPrompt(view, url, message, value, result)
    }

    @SuppressLint("SetJavaScriptEnabled")
    private inner class Popup(private val opener: WebView) {
        private val night = activity.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK ==
            Configuration.UI_MODE_NIGHT_YES
        val dialog = Dialog(
            activity,
            if (night) android.R.style.Theme_DeviceDefault_NoActionBar else android.R.style.Theme_DeviceDefault_Light_NoActionBar,
        )
        val web = WebView(activity)
        val profile: String?

        /** Tên miền thật, để người dùng biết đang nhập mật khẩu ở đâu. */
        private val host = TextView(activity)
        private var shown = false

        init {
            // Cùng kho cookie với trang gốc; phải gọi trước mọi thao tác khác với web.
            profile = if (WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)) {
                WebViewCompat.getProfile(opener).name.also { WebViewCompat.setProfile(web, it) }
            } else {
                null
            }
            web.settings.apply {
                javaScriptEnabled = true
                domStorageEnabled = true
                userAgentString = opener.settings.userAgentString
            }
            web.webChromeClient = object : WebChromeClient() {
                /** Trang tự đóng sau khi đăng nhập xong. */
                override fun onCloseWindow(window: WebView) = dialog.dismiss()
            }
            web.webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                    val url = request.url.toString()
                    if (shown) return !URLUtil.isNetworkUrl(url) && request.url.scheme != "about"
                    if (LOGIN.containsMatchIn(url)) {
                        show()
                        return false
                    }
                    // Trang thường: mở trong tab hiện tại như trước.
                    if (!opener.webViewClient.shouldOverrideUrlLoading(opener, request)) opener.loadUrl(url)
                    release()
                    return true
                }

                override fun onPageStarted(view: WebView, url: String?, favicon: Bitmap?) {
                    host.text = url?.let { Uri.parse(it).host }.orEmpty()
                }

                override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                    if (shown) dialog.dismiss() else release()
                    return true
                }
            }
        }

        fun show() {
            if (shown || activity.isFinishing) return
            shown = true
            val dp = activity.resources.displayMetrics.density
            val bar = LinearLayout(activity).apply {
                gravity = Gravity.CENTER_VERTICAL
                setPadding((16 * dp).toInt(), 0, (4 * dp).toInt(), 0)
                host.textSize = 16f
                host.isSingleLine = true
                // Tên miền dài thì giữ phần cuối, là phần cho biết trang của ai.
                host.ellipsize = TextUtils.TruncateAt.START
                addView(host, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
                addView(
                    Button(activity, null, android.R.attr.borderlessButtonStyle).apply {
                        text = "Đóng"
                        isAllCaps = false
                        setOnClickListener { dialog.dismiss() }
                    },
                )
            }
            val root = LinearLayout(activity).apply {
                orientation = LinearLayout.VERTICAL
                fitsSystemWindows = true
                addView(bar, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
                addView(web, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
            }
            dialog.setContentView(root)
            dialog.window?.apply {
                setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
                @Suppress("DEPRECATION")
                setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
                // Đang chặn chụp màn hình (riêng tư) thì cửa sổ này cũng chặn.
                addFlags(activity.window.attributes.flags and WindowManager.LayoutParams.FLAG_SECURE)
            }
            dialog.setOnDismissListener {
                open.remove(this)
                release()
            }
            open.add(this)
            dialog.show()
        }

        /** Đợi lượt sau: có thể đang được gọi từ chính trang này. */
        private fun release() {
            activity.window.decorView.post {
                (web.parent as? ViewGroup)?.removeView(web)
                web.destroy()
            }
        }
    }

    private companion object {
        /** Địa chỉ đăng nhập qua Google, Facebook, Microsoft, Apple, GitHub, Firebase… Giống lib/core/urls.dart. */
        val LOGIN = Regex("^https://[^?#]*/(gsi/|__/auth/|[^/?#]*(oauth|authorize))", RegexOption.IGNORE_CASE)
    }
}
