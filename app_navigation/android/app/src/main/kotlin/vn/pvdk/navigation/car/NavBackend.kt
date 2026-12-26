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
/** radius: bán kính tìm (m) lần đầu, maxRadius: mở rộng khi không có kết quả. */
enum class CarCategory(val code: String, val label: String, val icon: Int, val radius: Int, val maxRadius: Int) {
    FUEL("fuel", "Cây xăng", R.drawable.ic_car_fuel, 3000, 10000),
    PARKING("parking", "Bãi đỗ xe", R.drawable.ic_car_parking, 3000, 10000),
    // Trạm dừng nghỉ trên quốc lộ / cao tốc cách nhau hàng chục km.
    REST_STOP("rest_stop", "Trạm dừng nghỉ", R.drawable.ic_car_rest_stop, 20000, 50000),
}

data class CarSign(val code: String, val value: String?, val label: String)

/** Thông tin đoạn đường hiện tại (GET /navigation/road). */
data class CarRoadInfo(
    val street: String?,
    val ref: String?,
    val maxSpeed: Int?,
    val minSpeed: Int?,
    val stopping: String?,
    val signs: List<CarSign>,
    val source: String,
) {
    /** Tất cả biển theo thứ tự quan trọng: tốc độ → dừng đỗ → biển khác. */
    fun allSigns(): List<CarSign> = buildList {
        maxSpeed?.let { add(CarSign("max_speed", "$it", "Tối đa $it km/h")) }
        minSpeed?.let { add(CarSign("min_speed", "$it", "Tối thiểu $it km/h")) }
        stopping?.let {
            add(CarSign(it, null, when (it) { "no_stopping" -> "Cấm dừng, đỗ"; "no_parking" -> "Cấm đỗ"; else -> "Được đỗ" }))
        }
        addAll(signs)
    }
}

/** Một biển trên bản đồ của xe (biển OSM máy chủ đã lưu, camera, hoặc biển người dùng tự thêm). */
data class CarMapSign(
    val code: String,
    val value: String?,
    val label: String,
    val street: String?,
    val lat: Double,
    val lng: Double,
    val distanceM: Int,
    val mine: Boolean = false,
)

data class CarPlace(val name: String, val address: String, val lat: Double, val lng: Double, val distanceM: Int?)

/** Vị trí + gọi /api/navigation/nearby. Các hàm chặn luồng: chỉ gọi từ [io]. */
object NavBackend {
    val io = Executors.newSingleThreadExecutor()

    fun hasLocationPermission(ctx: Context) =
        ContextCompat.checkSelfPermission(ctx, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            ContextCompat.checkSelfPermission(ctx, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED

    /**
     * Vị trí hiện tại (chờ tối đa ~10 giây), không có thì lấy vị trí gần nhất hệ điều hành còn nhớ.
     * [maxAgeMs]: vị trí hệ điều hành còn nhớ đủ mới (vd Google Maps đang dẫn đường cập nhật liên tục) thì dùng luôn.
     */
    /** Vị trí hệ điều hành còn nhớ (bất kể cũ mới), không chờ GPS. */
    @SuppressLint("MissingPermission")
    fun lastKnown(ctx: Context): Location? {
        if (!hasLocationPermission(ctx)) return null
        val lm = ctx.getSystemService(LocationManager::class.java) ?: return null
        return listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER, LocationManager.PASSIVE_PROVIDER)
            .mapNotNull { runCatching { lm.getLastKnownLocation(it) }.getOrNull() }
            .maxByOrNull { it.time }
    }

    @SuppressLint("MissingPermission")
    fun location(ctx: Context, maxAgeMs: Long = 0): Location? {
        if (!hasLocationPermission(ctx)) return null
        val lm = ctx.getSystemService(LocationManager::class.java) ?: return null
        val providers = listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER).filter { lm.isProviderEnabled(it) }
        if (maxAgeMs > 0) {
            val recent = providers.mapNotNull { lm.getLastKnownLocation(it) }.maxByOrNull { it.time }
            if (recent != null && System.currentTimeMillis() - recent.time <= maxAgeMs) return recent
        }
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
        var items = fetch("$base/navigation/nearby?category=${category.code}&lat=$lat&lng=$lng&radius=${category.radius}")
        // Ngoại thành / cao tốc ít địa điểm: mở rộng bán kính một lần.
        if (items.isEmpty()) items = fetch("$base/navigation/nearby?category=${category.code}&lat=$lat&lng=$lng&radius=${category.maxRadius}")
        return items
    }

    fun road(ctx: Context, loc: Location): CarRoadInfo {
        val base = ctx.getString(R.string.nav_api_url).trimEnd('/')
        // Hướng chỉ tin được khi xe đang chạy.
        val heading = if (loc.hasBearing() && loc.hasSpeed() && loc.speed > 2) "&heading=${loc.bearing}" else ""
        // Timeout ngắn: sóng yếu (hầm) thì chuyển sớm sang dữ liệu tải trước (RoadTiles).
        val o = JSONObject(get("$base/navigation/road?lat=${loc.latitude}&lng=${loc.longitude}$heading", timeoutMs = 4_000))
        val arr = o.optJSONArray("signs")
        val signs = (0 until (arr?.length() ?: 0)).mapNotNull { i ->
            val x = arr!!.optJSONObject(i) ?: return@mapNotNull null
            CarSign(x.optString("code"), x.optStringOrNull("value"), x.optString("label"))
        }
        return CarRoadInfo(
            street = o.optStringOrNull("street"),
            ref = o.optStringOrNull("ref"),
            maxSpeed = if (o.isNull("max_speed")) null else o.optInt("max_speed"),
            minSpeed = if (o.isNull("min_speed")) null else o.optInt("min_speed"),
            stopping = o.optStringOrNull("stopping"),
            signs = signs,
            source = o.optString("source", "none"),
        )
    }

    /**
     * Biển báo quanh [loc] (≈ [radiusM]) từ dữ liệu đường máy chủ đã lưu (GET /navigation/road/map): mỗi đoạn đường
     * lấy biển quan trọng nhất (tốc độ → dừng đỗ → biển khác), kèm camera tốc độ. Gần nhất trước.
     */
    fun roadMap(ctx: Context, loc: Location, radiusM: Double = 1500.0): List<CarMapSign> {
        val base = ctx.getString(R.string.nav_api_url).trimEnd('/')
        val dLat = radiusM / 111_320.0
        val dLng = radiusM / (111_320.0 * Math.cos(Math.toRadians(loc.latitude)))
        val f = { v: Double -> "%.5f".format(java.util.Locale.US, v) }
        val o = JSONObject(
            get(
                "$base/navigation/road/map?south=${f(loc.latitude - dLat)}&west=${f(loc.longitude - dLng)}" +
                    "&north=${f(loc.latitude + dLat)}&east=${f(loc.longitude + dLng)}",
                timeoutMs = 10_000,
            ),
        )
        fun dist(lat: Double, lng: Double): Int {
            val d = FloatArray(1)
            Location.distanceBetween(loc.latitude, loc.longitude, lat, lng, d)
            return d[0].toInt()
        }
        val out = mutableListOf<CarMapSign>()
        // Biển OSM bị biển của bạn vô hiệu (conflict / ẩn) không hiện trên xe.
        val disabled = CustomSignsStore.osmDisabledFilter(ctx)
        val markers = o.optJSONArray("markers")
        for (i in 0 until (markers?.length() ?: 0)) {
            val m = markers!!.optJSONObject(i) ?: continue
            val lat = m.optDouble("lat"); val lng = m.optDouble("lng")
            val bearing = if (m.isNull("bearing")) null else m.optDouble("bearing").takeUnless { it.isNaN() }
            val street = m.optStringOrNull("street")
            val list = buildList {
                if (!m.isNull("max_speed")) add(CarSign("max_speed", "${m.optInt("max_speed")}", "Tối đa ${m.optInt("max_speed")} km/h"))
                if (!m.isNull("min_speed")) add(CarSign("min_speed", "${m.optInt("min_speed")}", "Tối thiểu ${m.optInt("min_speed")} km/h"))
                m.optStringOrNull("stopping")?.takeIf { it != "allowed" }?.let {
                    add(CarSign(it, null, if (it == "no_stopping") "Cấm dừng, đỗ" else "Cấm đỗ"))
                }
                val arr = m.optJSONArray("signs")
                for (j in 0 until (arr?.length() ?: 0)) {
                    val x = arr!!.optJSONObject(j) ?: continue
                    add(CarSign(x.optString("code"), x.optStringOrNull("value"), x.optString("label")))
                }
            }.filterNot { disabled(lat, lng, bearing, street, it.code, it.value) }
            val first = list.firstOrNull() ?: continue
            out += CarMapSign(
                code = first.code,
                value = first.value,
                label = list.joinToString(" · ") { it.label },
                street = street,
                lat = lat,
                lng = lng,
                distanceM = dist(lat, lng),
            )
        }
        val cams = o.optJSONArray("cameras")
        for (i in 0 until (cams?.length() ?: 0)) {
            val c = cams!!.optJSONObject(i) ?: continue
            val lat = c.optDouble("lat"); val lng = c.optDouble("lng")
            val speed = if (c.isNull("max_speed")) "" else " · ${c.optInt("max_speed")} km/h"
            out += CarMapSign("speed_camera", null, "Camera tốc độ$speed", null, lat, lng, dist(lat, lng))
        }
        return out.sortedBy { it.distanceM }
    }

    private fun JSONObject.optStringOrNull(key: String): String? =
        if (!has(key) || isNull(key)) null else optString(key).takeIf { it.isNotBlank() }

    private fun fetch(url: String): List<CarPlace> {
        val arr = JSONObject(get(url)).optJSONArray("items") ?: return emptyList()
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
    }

    /** GET trả body (2xx) hoặc ném lỗi kèm thông báo của máy chủ. */
    private fun get(url: String, timeoutMs: Int = 30_000): String {
        val conn = URL(url).openConnection() as HttpURLConnection
        try {
            conn.connectTimeout = minOf(10_000, timeoutMs)
            conn.readTimeout = timeoutMs
            conn.setRequestProperty("Accept", "application/json")
            val code = conn.responseCode
            val body = (if (code in 200..299) conn.inputStream else conn.errorStream)?.bufferedReader()?.use { it.readText() } ?: ""
            // 500: message có thể chứa câu SQL / chi tiết nội bộ — không hiện lên màn hình xe.
            if (code == 500) throw IllegalStateException("Máy chủ đang gặp lỗi, thử lại sau.")
            if (code !in 200..299) {
                val msg = runCatching { JSONObject(body).optString("message") }.getOrNull()
                throw IllegalStateException(if (msg.isNullOrBlank()) "Lỗi máy chủ ($code)" else msg)
            }
            return body
        } finally {
            conn.disconnect()
        }
    }
}
