package vn.pvdk.navigation

import android.app.ActivityOptions
import android.app.Notification
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

/**
 * Đọc thông báo của các app khác (người dùng cấp quyền "Truy cập thông báo") để Chế độ lái xe hiện thông báo mới nhất.
 * Chỉ giữ thông báo mới nhất trong bộ nhớ, không lưu, không gửi đi đâu.
 * Bỏ qua: thông báo của chính app, thông báo thường trực (nhạc, dẫn đường, đang tải…), thông báo tóm tắt nhóm.
 */
class NotifListener : NotificationListenerService() {
    override fun onListenerConnected() {
        // Vừa bật quyền / mở lại máy: lấy thông báo mới nhất đang có.
        runCatching { activeNotifications }.getOrNull()
            ?.filter { accept(it) }
            ?.maxByOrNull { it.postTime }
            ?.let { publish(it) }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        if (accept(sbn)) publish(sbn)
    }

    private fun accept(sbn: StatusBarNotification): Boolean {
        if (sbn.packageName == packageName) return false
        val n = sbn.notification
        if (sbn.isOngoing || n.flags and Notification.FLAG_GROUP_SUMMARY != 0) return false
        if (n.category in skipCategories) return false
        val ex = n.extras
        return !ex.getCharSequence(Notification.EXTRA_TITLE).isNullOrBlank() || !text(n).isNullOrBlank()
    }

    private fun text(n: Notification): String? =
        (n.extras.getCharSequence(Notification.EXTRA_BIG_TEXT) ?: n.extras.getCharSequence(Notification.EXTRA_TEXT))?.toString()

    private fun publish(sbn: StatusBarNotification) {
        val n = sbn.notification
        val app = runCatching {
            packageManager.getApplicationLabel(packageManager.getApplicationInfo(sbn.packageName, 0)).toString()
        }.getOrDefault(sbn.packageName)
        val data = mapOf(
            "key" to sbn.key,
            "app" to app,
            "package" to sbn.packageName,
            "title" to n.extras.getCharSequence(Notification.EXTRA_TITLE)?.toString(),
            "text" to text(n),
            "time" to sbn.postTime,
        )
        latest = data
        latestIntent = n.contentIntent
        sink?.invoke(data)
    }

    companion object {
        private val skipCategories = setOf(
            Notification.CATEGORY_TRANSPORT,
            Notification.CATEGORY_NAVIGATION,
            Notification.CATEGORY_PROGRESS,
            Notification.CATEGORY_SERVICE,
            Notification.CATEGORY_SYSTEM,
        )

        /** Thông báo mới nhất (key, app, package, title, text, time) — null nếu chưa có. */
        @Volatile
        var latest: Map<String, Any?>? = null
            private set
        private var latestIntent: PendingIntent? = null

        /** Nơi nhận thông báo mới (MainActivity → Flutter); gọi trên luồng chính. */
        var sink: ((Map<String, Any?>) -> Unit)? = null

        fun hasAccess(ctx: Context): Boolean {
            val flat = Settings.Secure.getString(ctx.contentResolver, "enabled_notification_listeners") ?: return false
            val me = ComponentName(ctx, NotifListener::class.java)
            return flat.split(':').any { ComponentName.unflattenFromString(it) == me }
        }

        /** Mở nội dung thông báo mới nhất (vd khung chat Zalo) nếu đúng [key]. */
        fun open(key: String?): Boolean {
            if (key == null || latest?.get("key") != key) return false
            val pi = latestIntent ?: return false
            return runCatching {
                if (Build.VERSION.SDK_INT >= 34) {
                    // Android 14+: cho phép mở Activity của app gửi thông báo khi KP Auto đang ở trên cùng.
                    val opts = ActivityOptions.makeBasic()
                        .setPendingIntentBackgroundActivityStartMode(ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED)
                    pi.send(null, 0, null, null, null, null, opts.toBundle())
                } else {
                    pi.send()
                }
                true
            }.getOrDefault(false)
        }
    }
}
