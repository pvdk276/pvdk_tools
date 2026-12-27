package vn.pvdk.browser

import android.webkit.WebView
import androidx.webkit.ScriptHandler
import androidx.webkit.UserAgentMetadata
import androidx.webkit.WebSettingsCompat
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import java.util.WeakHashMap

/**
 * "Bản máy tính": ngoài tên trình duyệt (đặt ở phía Dart) còn phải đổi những chỗ khác mà trang dùng để nhận ra điện thoại:
 * client hints (Sec-CH-UA-Mobile…), bề ngang trang và số điểm chạm.
 */
class DesktopSite {
    private class Original(val metadata: UserAgentMetadata?) {
        var script: ScriptHandler? = null
    }

    private val originals = WeakHashMap<WebView, Original>()

    /** Gọi sau khi đặt tên trình duyệt; có tác dụng từ lần tải trang kế tiếp. */
    fun apply(web: WebView, on: Boolean) {
        if (!on && web !in originals) return
        val hints = WebViewFeature.isFeatureSupported(WebViewFeature.USER_AGENT_METADATA)
        val original = originals.getOrPut(web) {
            Original(if (hints) WebSettingsCompat.getUserAgentMetadata(web.settings) else null)
        }
        web.settings.useWideViewPort = on
        original.metadata?.let { old ->
            val data = if (!on) old else UserAgentMetadata.Builder(old)
                .setMobile(false)
                .setPlatform("Linux")
                .setPlatformVersion("")
                .setArchitecture("x86")
                .setBitness(64)
                .setModel("")
                .build()
            WebSettingsCompat.setUserAgentMetadata(web.settings, data)
        }
        original.script?.remove()
        original.script = if (on && WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) {
            WebViewCompat.addDocumentStartJavaScript(web, SCRIPT, setOf("*"))
        } else {
            null
        }
    }

    private companion object {
        /** Trình duyệt máy tính bỏ qua thẻ viewport; WebView thì không, nên sửa thẻ đó thành bề ngang của máy tính. */
        const val SCRIPT = """
(function(){
function set(k,v){try{Object.defineProperty(Navigator.prototype,k,{get:function(){return v},configurable:true})}catch(e){}}
set('maxTouchPoints',0);set('platform','Linux x86_64');
if(window!==window.top)return;
var want='width='+Math.max(1100,screen.width);
function fix(){document.querySelectorAll('meta[name="viewport" i]').forEach(function(m){if(m.content!==want)m.content=want})}
new MutationObserver(fix).observe(document,{childList:true,subtree:true,attributes:true,attributeFilter:['content']});
fix()})()"""
    }
}
