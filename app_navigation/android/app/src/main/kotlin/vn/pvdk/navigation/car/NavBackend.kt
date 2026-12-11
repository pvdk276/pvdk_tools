package vn.pvdk.navigation.car

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationManager
import androidx.core.content.ContextCompat
import androidx.core.location.LocationManagerCompat
import androidx.core.os.CancellationSignal
import org.json.JSONObject
import vn.pvdk.navigation.R
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

/** Nhóm địa điểm trên màn hình xe (mã khớp VietmapService::CATEGORIES). */
enum class CarCategory(val code: String, val label: String, val icon: Int) {
    FUEL("fuel", "Cây xăng", R.drawable.ic_car_fuel),
    PARKING("parking", "Bãi đỗ xe", R.drawable.ic_car_parking),
}

data class CarPlace(val name: String, val address: String, val lat: Double, val lng: Double, val distanceM: Int?)

/** Vị trí + gọi /api/navigation/nearby. Các hàm chặn luồng: chỉ gọi từ [io]. */
object NavBackend {
    val io = Executors.newSingleThreadExecutor()

    fun hasLocationPermission(ctx: Context) =
        ContextCompat.checkSelfPermission(ctx, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            ContextCompat.checkSelfPermission(ctx, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED

    /** Vị trí hiện tại (chờ tối đa ~10 giây), không có thì lấy vị trí gần nhất hệ điều hành còn nhớ. */
    @SuppressLint("MissingPermission")
    fun location(ctx: Context): Location? {
        if (!hasLocationPermission(ctx)) return null
        val lm = ctx.getSystemService(LocationManager::class.java) ?: return null
        val providers = listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER).filter { lm.isProviderEnabled(it) }
        val result = AtomicReference<Location?>()
        val done = java.util.concurrent.CountDownLatch(1)
        val provider = providers.firstOrNull()
        if (provider != null) {
            LocationManagerCompat.getCurrentLocation(lm, provider, CancellationSignal(), Executors.newSingleThreadExecutor()) {
                result.set(it)
                done.countDown()
            }
            done.await(10, TimeUnit.SECONDS)
        }
        return result.get() ?: providers.mapNotNull { lm.getLastKnownLocation(it) }.maxByOrNull { it.time }
    }

    fun nearby(ctx: Context, category: CarCategory, lat: Double, lng: Double): List<CarPlace> {
        val base = ctx.getString(R.string.nav_api_url).trimEnd('/')
        var items = fetch("$base/navigation/nearby?category=${category.code}&lat=$lat&lng=$lng&radius=3000")
        // Ngoại thành / cao tốc ít địa điểm: mở rộng bán kính một lần.
        if (items.isEmpty()) items = fetch("$base/navigation/nearby?category=${category.code}&lat=$lat&lng=$lng&radius=10000")
        return items
    }

    private fun fetch(url: String): List<CarPlace> {
        val conn = URL(url).openConnection() as HttpURLConnection
        try {
            conn.connectTimeout = 10_000
            conn.readTimeout = 30_000
            conn.setRequestProperty("Accept", "application/json")
            val code = conn.responseCode
            val body = (if (code in 200..299) conn.inputStream else conn.errorStream)?.bufferedReader()?.use { it.readText() } ?: ""
            if (code !in 200..299) {
                val msg = runCatching { JSONObject(body).optString("message") }.getOrNull()
                throw IllegalStateException(if (msg.isNullOrBlank()) "Lỗi máy chủ ($code)" else msg)
            }
            val arr = JSONObject(body).optJSONArray("items") ?: return emptyList()
            return (0 until arr.length()).mapNotNull { i ->
                val o = arr.optJSONObject(i) ?: return@mapNotNull null
                if (!o.has("lat") || !o.has("lng")) return@mapNotNull null
                CarPlace(
                    name = o.optString("name"),
                    address = o.optString("address"),
                    lat = o.getDouble("lat"),
                    lng = o.getDouble("lng"),
                    distanceM = if (o.isNull("distance_m")) null else o.optInt("distance_m"),
                )
            }
        } finally {
            conn.disconnect()
        }
    }

}
