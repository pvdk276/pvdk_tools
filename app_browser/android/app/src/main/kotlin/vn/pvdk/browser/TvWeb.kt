package vn.pvdk.browser

import android.graphics.Bitmap
import android.net.Uri
import android.net.http.SslError
import android.os.Build
import android.os.Message
import android.view.KeyEvent
import android.webkit.ClientCertRequest
import android.webkit.HttpAuthHandler
import android.webkit.RenderProcessGoneDetail
import android.webkit.SafeBrowsingResponse
import android.webkit.SslErrorHandler
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.annotation.RequiresApi
import androidx.webkit.JavaScriptReplyProxy
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import org.json.JSONObject
import java.io.ByteArrayInputStream

/** Nói chuyện với mã chạy trong mọi khung của trang (trình phát phim trên TV) và chặn máy chủ quảng cáo. */
class TvWeb(private val onMessage: (String) -> Unit) {
    /** Khung (mã do trang tự sinh) → đường trả lời. Giữ các khung gần nhất, khung đã đóng thì gửi tới không sao. */
    private val frames = object : LinkedHashMap<String, JavaScriptReplyProxy>(16, .75f, true) {
        override fun removeEldestEntry(eldest: Map.Entry<String, JavaScriptReplyProxy>) = size > 40
    }

    /** 0 tắt, 1 cửa sổ bật ra, 2 thêm máy chủ quảng cáo, 3 thêm máy chủ theo dõi. Đọc từ luồng mạng của WebView. */
    @Volatile
    private var level = 0
    private var config = "{}"

    fun configure(level: Int, config: String) {
        this.level = level
        this.config = config
        send(null, config)
    }

    /** Gọi trước khi trang đầu tiên được tải. */
    fun attach(web: WebView, script: String) {
        if (WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER) &&
            WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)
        ) {
            WebViewCompat.addWebMessageListener(web, "KPMedia", setOf("*")) { _, message, _, _, reply ->
                val data = message.data?.takeIf { it.length <= 16_384 } ?: return@addWebMessageListener
                val json = try {
                    JSONObject(data)
                } catch (e: org.json.JSONException) {
                    return@addWebMessageListener
                }
                val frame = json.optString("f")
                if (frame.isEmpty() || frame.length > 20) return@addWebMessageListener
                frames[frame] = reply
                if (json.optString("t") == "hello") reply.postMessage(config) else onMessage(data)
            }
            WebViewCompat.addDocumentStartJavaScript(web, script, setOf("*"))
        }
        if (Build.VERSION.SDK_INT >= 26) web.webViewClient = AdBlockClient(web.webViewClient)
    }

    /** frame = null: gửi mọi khung. */
    fun send(frame: String?, data: String) {
        val to = if (frame == null) frames.values.toList() else listOfNotNull(frames[frame])
        for (f in to) f.postMessage(data)
    }

    /** Bọc client của plugin webview_flutter: chuyển tiếp mọi việc, chỉ thêm chặn quảng cáo. */
    @RequiresApi(26)
    @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
    private inner class AdBlockClient(private val inner: WebViewClient) : WebViewClient() {
        override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
            if (level >= 2 && !request.isForMainFrame && AdHosts.contains(request.url, trackers = level >= 3)) {
                return WebResourceResponse("text/plain", "utf-8", ByteArrayInputStream(ByteArray(0)))
            }
            return inner.shouldInterceptRequest(view, request)
        }

        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) =
            inner.shouldOverrideUrlLoading(view, request)

        override fun onPageStarted(view: WebView, url: String?, favicon: Bitmap?) = inner.onPageStarted(view, url, favicon)
        override fun onPageFinished(view: WebView, url: String?) = inner.onPageFinished(view, url)
        override fun onLoadResource(view: WebView, url: String?) = inner.onLoadResource(view, url)
        override fun onPageCommitVisible(view: WebView, url: String?) = inner.onPageCommitVisible(view, url)
        override fun onTooManyRedirects(view: WebView, cancel: Message?, cont: Message?) =
            inner.onTooManyRedirects(view, cancel, cont)

        // Không gọi lại bản mặc định cũ (onReceivedError 3 tham số): bản mới của client gốc tự lo.
        override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) =
            inner.onReceivedError(view, request, error)

        override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, response: WebResourceResponse) =
            inner.onReceivedHttpError(view, request, response)

        override fun onFormResubmission(view: WebView, dont: Message, resend: Message) =
            inner.onFormResubmission(view, dont, resend)

        override fun doUpdateVisitedHistory(view: WebView, url: String?, reload: Boolean) =
            inner.doUpdateVisitedHistory(view, url, reload)

        override fun onReceivedSslError(view: WebView, handler: SslErrorHandler, error: SslError) =
            inner.onReceivedSslError(view, handler, error)

        override fun onReceivedClientCertRequest(view: WebView, request: ClientCertRequest) =
            inner.onReceivedClientCertRequest(view, request)

        override fun onReceivedHttpAuthRequest(view: WebView, handler: HttpAuthHandler, host: String?, realm: String?) =
            inner.onReceivedHttpAuthRequest(view, handler, host, realm)

        override fun shouldOverrideKeyEvent(view: WebView, event: KeyEvent) = inner.shouldOverrideKeyEvent(view, event)
        override fun onUnhandledKeyEvent(view: WebView, event: KeyEvent) = inner.onUnhandledKeyEvent(view, event)
        override fun onScaleChanged(view: WebView, old: Float, new: Float) = inner.onScaleChanged(view, old, new)
        override fun onReceivedLoginRequest(view: WebView, realm: String?, account: String?, args: String?) =
            inner.onReceivedLoginRequest(view, realm, account, args)

        override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail) =
            inner.onRenderProcessGone(view, detail)

        @RequiresApi(27)
        override fun onSafeBrowsingHit(
            view: WebView, request: WebResourceRequest, threatType: Int, callback: SafeBrowsingResponse,
        ) = inner.onSafeBrowsingHit(view, request, threatType, callback)
    }
}

/** Máy chủ quảng cáo / theo dõi phổ biến. Không gồm imasdk.googleapis.com: thiếu nó nhiều trình phát không chạy. */
object AdHosts {
    private val hosts = """
        doubleclick.net googlesyndication.com googleadservices.com adservice.google.com googletagservices.com
        amazon-adsystem.com adnxs.com adsrvr.org rubiconproject.com pubmatic.com openx.net
        criteo.com criteo.net casalemedia.com smartadserver.com taboola.com outbrain.com mgid.com adskeeper.com
        revcontent.com media.net teads.tv sharethrough.com yieldmo.com contextweb.com bidswitch.net 3lift.com
        adform.net adcolony.com applovin.com unityads.unity3d.com
        propellerads.com propellerclick.com propu.sh onclickads.net onclickalgo.com onclkds.com onclicka.com
        popads.net popcash.net popmyads.com popunder.net poptm.com adsterra.com adsterratech.com
        profitabledisplaynetwork.com highperformanceformat.com highrevenuenetwork.com effectivegatecpm.com
        profitablegatecpm.com exoclick.com exosrv.com exdynsrv.com magsrv.com realsrv.com juicyads.com
        trafficjunky.net trafficjunky.com trafficstars.com tsyndicate.com clickadu.com clickaine.com hilltopads.net
        hilltopads.com adcash.com ad-maven.com admaven.com bidvertiser.com yllix.com adf.ly zeroredirect1.com
        monetag.com evadav.com richpush.co galaksion.com plugrush.com ero-advertising.com
        adnium.com admixer.net adspyglass.com a-ads.com coinzillatag.com coinzilla.io bitmedia.io
        adtng.com clickdaly.com mybid.io rtmark.net
        admicro.vn admicro.com adtima.vn adtimaserver.vn eclick.vn ants.vn anymind360.com blueseed.tv innity.com
        innity.net ambientplatform.vn novanet.vn adnetwork.vn urekamedia.com
    """.words()

    private val trackers = """
        google-analytics.com googletagmanager.com scorecardresearch.com quantserve.com moatads.com pushwoosh.com
        onesignal.com dtscout.com dtscdn.com histats.com hotjar.com clarity.ms mixpanel.com segment.io segment.com
        chartbeat.com chartbeat.net connect.facebook.net analytics.tiktok.com mc.yandex.ru newrelic.com nr-data.net
        crwdcntrl.net bluekai.com demdex.net krxd.net
    """.words()

    private fun String.words() = split(Regex("\\s+")).filter { it.isNotEmpty() }.toHashSet()

    fun contains(url: Uri, trackers: Boolean): Boolean {
        var host = url.host?.lowercase() ?: return false
        while (true) {
            if (host in hosts || (trackers && host in this.trackers)) return true
            val dot = host.indexOf('.')
            if (dot < 0) return false
            host = host.substring(dot + 1)
        }
    }
}
