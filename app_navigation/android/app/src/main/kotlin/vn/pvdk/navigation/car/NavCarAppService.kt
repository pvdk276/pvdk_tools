package vn.pvdk.navigation.car

import android.content.Intent
import android.content.pm.ApplicationInfo
import androidx.car.app.CarAppService
import androidx.car.app.Screen
import androidx.car.app.Session
import androidx.car.app.validation.HostValidator

/** Điểm vào Android Auto. */
class NavCarAppService : CarAppService() {
    override fun createHostValidator(): HostValidator =
        if (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0) {
            // Bản debug: cho phép Desktop Head Unit (DHU) khi thử trên máy tính.
            HostValidator.ALLOW_ALL_HOSTS_VALIDATOR
        } else {
            // Bản phát hành: chỉ các host chính thức (Android Auto / Android Automotive của Google).
            HostValidator.Builder(applicationContext)
                .addAllowedHosts(androidx.car.app.R.array.hosts_allowlist_sample)
                .build()
        }

    override fun onCreateSession(): Session = object : Session() {
        override fun onCreateScreen(intent: Intent): Screen = CategoryScreen(carContext)
    }
}
