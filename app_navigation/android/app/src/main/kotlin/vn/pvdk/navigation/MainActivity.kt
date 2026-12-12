package vn.pvdk.navigation

import androidx.car.app.connection.CarConnection
import androidx.lifecycle.LiveData
import androidx.lifecycle.Observer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import android.content.Intent
import android.provider.Settings
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var carType: LiveData<Int>? = null
    private var carObserver: Observer<Int>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Trạng thái kết nối Android Auto → Flutter (tự mở "Chế độ lái xe" khi cắm xe).
        // Giá trị: 0 = không kết nối, 1 = Android Automotive (xe chạy Android), 2 = Android Auto (chiếu từ điện thoại).
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "vn.pvdk.navigation/car_connection")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    stop()
                    val live = CarConnection(this@MainActivity).type
                    carType = live
                    // Gắn theo vòng đời Activity: app ở nền thì tạm dừng, mở lại nhận ngay trạng thái mới nhất.
                    carObserver = Observer<Int> { type -> events.success(type) }.also { live.observe(this@MainActivity, it) }
                }

                override fun onCancel(arguments: Any?) = stop()
            })

        // Thông báo mới nhất của các app khác → Chế độ lái xe (NotifListener).
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "vn.pvdk.navigation/notifications")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    NotifListener.sink = { events.success(it) }
                    NotifListener.latest?.let { events.success(it) }
                }

                override fun onCancel(arguments: Any?) {
                    NotifListener.sink = null
                }
            })
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vn.pvdk.navigation/notification_access")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasAccess" -> result.success(NotifListener.hasAccess(this))
                    "openSettings" -> {
                        startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                        result.success(null)
                    }
                    "open" -> result.success(NotifListener.open(call.argument<String>("key")))
                    else -> result.notImplemented()
                }
            }
    }

    private fun stop() {
        carObserver?.let { carType?.removeObserver(it) }
        carObserver = null
        carType = null
    }
}
