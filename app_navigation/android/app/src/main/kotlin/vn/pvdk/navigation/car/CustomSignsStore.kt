package vn.pvdk.navigation.car

import android.content.Context
import android.location.Location
import org.json.JSONArray
import java.text.Normalizer
import kotlin.math.min

/**
 * Biển báo người dùng tự thêm / sửa / ẩn trên điện thoại: "FlutterSharedPreferences", khóa "flutter.custom_signs"
 * = JSON [{uid,code,value,action,label,lat,lng,heading,street,scope,radius,...}] (lib/core/custom_signs.dart).
 * Cùng quy tắc với CustomSigns.apply().
 */
object CustomSignsStore {
    private const val STREET_RANGE = 20_000f
    private val stoppingCodes = setOf("no_stopping", "no_parking", "allowed")

    private data class Sign(
        val code: String, val value: String?, val hide: Boolean, val label: String,
        val lat: Double, val lng: Double, val heading: Double?, val street: String?, val wholeStreet: Boolean, val radius: Float,
        /** Khung giờ có hiệu lực (phút trong ngày, bắt đầu → kết thúc; qua nửa đêm được), null = cả ngày. */
        val hours: Pair<Int, Int>?,
    ) {
        /** Như CustomSign.activeAtTime() bên Flutter: ngoài khung giờ biển không áp dụng. */
        fun activeNow(): Boolean {
            val (a, b) = hours ?: return true
            val now = java.util.Calendar.getInstance()
            val m = now.get(java.util.Calendar.HOUR_OF_DAY) * 60 + now.get(java.util.Calendar.MINUTE)
            return if (a < b) m in a until b else m >= a || m < b
        }
    }

    /** "06:00-21:00" → (360, 1260); null nếu không có / sai dạng. */
    private fun parseHours(h: String?): Pair<Int, Int>? {
        val m = Regex("^(\\d{2}):(\\d{2})-(\\d{2}):(\\d{2})$").matchEntire(h ?: return null) ?: return null
        val (h1, m1, h2, m2) = m.destructured
        val a = h1.toInt() * 60 + m1.toInt()
        val b = h2.toInt() * 60 + m2.toInt()
        return if (a >= 24 * 60 || b > 24 * 60 || a == b) null else a to b
    }

    /** [onlyActive]: bỏ biển đang ngoài khung giờ (khi áp lên thông tin đường). */
    private fun load(ctx: Context, onlyActive: Boolean = false): List<Sign> {
        val raw = ctx.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            .getString("flutter.custom_signs", null) ?: return emptyList()
        return runCatching {
            val arr = JSONArray(raw)
            (0 until arr.length()).mapNotNull { i ->
                val o = arr.optJSONObject(i) ?: return@mapNotNull null
                if (!o.has("lat") || !o.has("lng") || !o.has("code")) return@mapNotNull null
                Sign(
                    code = o.getString("code"),
                    value = o.str("value"),
                    hide = o.optString("action") == "hide",
                    label = o.optString("label"),
                    lat = o.getDouble("lat"),
                    lng = o.getDouble("lng"),
                    heading = if (o.isNull("heading")) null else o.optDouble("heading").takeUnless { it.isNaN() },
                    street = o.str("street"),
                    wholeStreet = o.optString("scope") == "street",
                    radius = o.optDouble("radius", 300.0).toFloat(),
                    hours = parseHours(o.str("hours")),
                )
            }
        }.getOrDefault(emptyList()).filter { !onlyActive || it.activeNow() }
    }

    /** Biển tự thêm trong bán kính [maxDistM] quanh [loc] (vẽ lên bản đồ trên xe). */
    fun near(ctx: Context, loc: Location, maxDistM: Float): List<CarMapSign> = load(ctx).mapNotNull { s ->
        val d = FloatArray(1)
        Location.distanceBetween(loc.latitude, loc.longitude, s.lat, s.lng, d)
        if (d[0] > maxDistM) return@mapNotNull null
        CarMapSign(
            code = s.code,
            value = s.value,
            label = (if (s.hide) "Ẩn: " else "") + s.label.ifBlank { s.code } + " (biển của bạn)",
            street = s.street,
            lat = s.lat,
            lng = s.lng,
            distanceM = d[0].toInt(),
            mine = true,
        )
    }

    /**
     * Bộ lọc biển OSM trên bản đồ xe: true nếu biển ([code], [value]) tại điểm (lat, lng, chiều [bearing], đường
     * [street]) bị biển của bạn vô hiệu — cùng nhóm khác loại / khác giá trị, hoặc bạn đã ẩn đúng biển đó.
     * Cùng quy tắc với CustomSigns.disablesOsm() bên Flutter. Biển vô hiệu không hiện trên xe.
     */
    fun osmDisabledFilter(ctx: Context): (Double, Double, Double?, String?, String, String?) -> Boolean {
        val all = load(ctx, onlyActive = true)
        if (all.isEmpty()) return { _, _, _, _, _, _ -> false }
        val res = FloatArray(1)
        fun group(x: String) = if (x in stoppingCodes) "stopping" else x
        return { lat, lng, bearing, street, code, value ->
            val name = street?.let(::unaccent)
            all.any { s ->
                Location.distanceBetween(lat, lng, s.lat, s.lng, res)
                val here = if (s.wholeStreet) {
                    name != null && s.street != null && res[0] <= STREET_RANGE && unaccent(s.street) == name
                } else {
                    res[0] <= s.radius && (s.heading == null || bearing == null || diff(bearing, s.heading) <= 60)
                }
                here && group(s.code) == group(code) &&
                    (if (s.hide) s.code == code else s.code != code || norm(s.value) != norm(value))
            }
        }
    }

    /** "3,5 t" / "3.5" / "60 km/h" → "3,5" / "3,5" / "60" (như CustomSigns.normValue). */
    private fun norm(v: String?): String? =
        v?.replace(Regex("\\s"), "")?.lowercase()?.replace('.', ',')?.replaceFirst(Regex("(km/h|t|m)$"), "")?.ifEmpty { null }

    /** Áp biển tự thêm lên thông tin đường của vị trí [loc]. */
    fun apply(ctx: Context, loc: Location, road: CarRoadInfo): CarRoadInfo {
        val all = load(ctx, onlyActive = true)
        if (all.isEmpty()) return road
        val heading = if (loc.hasSpeed() && loc.speed > 2 && loc.hasBearing()) loc.bearing.toDouble() else null
        val name = road.street?.let(::unaccent)
        val res = FloatArray(1)
        val active = all.filter { s ->
            Location.distanceBetween(loc.latitude, loc.longitude, s.lat, s.lng, res)
            if (s.wholeStreet) {
                name != null && s.street != null && res[0] <= STREET_RANGE && unaccent(s.street) == name
            } else {
                res[0] <= s.radius && (s.heading == null || heading == null || diff(heading, s.heading) <= 60)
            }
        }.sortedBy { if (it.wholeStreet) 0 else 1 } // "Cả tuyến" trước, "tại điểm" sau (cụ thể hơn thì thắng).
        if (active.isEmpty()) return road
        var max = road.maxSpeed
        var minSpeed = road.minSpeed
        var stopping = road.stopping
        val signs = road.signs.toMutableList()
        for (s in active) {
            when {
                s.code == "max_speed" -> max = if (s.hide) null else s.value?.toIntOrNull() ?: max
                s.code == "min_speed" -> minSpeed = if (s.hide) null else s.value?.toIntOrNull() ?: minSpeed
                s.code in stoppingCodes -> stopping = if (s.hide) stopping.takeUnless { it == s.code } else s.code
                else -> {
                    signs.removeAll { it.code == s.code }
                    if (!s.hide) signs.add(CarSign(s.code, s.value, s.label))
                }
            }
        }
        return road.copy(maxSpeed = max, minSpeed = minSpeed, stopping = stopping, signs = signs)
    }

    private fun unaccent(s: String): String =
        Normalizer.normalize(s.lowercase().replace('đ', 'd'), Normalizer.Form.NFD).replace(Regex("\\p{Mn}+"), "").trim()

    private fun org.json.JSONObject.str(key: String): String? =
        if (!has(key) || isNull(key)) null else optString(key).takeIf { it.isNotBlank() }

    private fun diff(a: Double, b: Double): Double {
        val d = ((a - b) % 360 + 360) % 360
        return min(d, 360 - d)
    }
}
