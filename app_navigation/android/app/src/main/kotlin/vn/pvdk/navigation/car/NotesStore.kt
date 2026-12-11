package vn.pvdk.navigation.car

import android.content.Context
import android.location.Location
import org.json.JSONArray
import kotlin.math.abs
import kotlin.math.min

/** Ghi chú đoạn đường (ổ gà, đường hẹp...) do app điện thoại lưu. */
data class CarNote(val text: String, val street: String?, val lat: Double, val lng: Double, val heading: Double?)

/**
 * Đọc ghi chú từ "FlutterSharedPreferences", khóa "flutter.road_notes"
 * = JSON [{id,text,lat,lng,street,heading,created_at}] (xem lib/core/notes.dart).
 */
object NotesStore {
    fun load(ctx: Context): List<CarNote> {
        val raw = ctx.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            .getString("flutter.road_notes", null) ?: return emptyList()
        return runCatching {
            val arr = JSONArray(raw)
            (0 until arr.length()).mapNotNull { i ->
                val o = arr.optJSONObject(i) ?: return@mapNotNull null
                if (!o.has("lat") || !o.has("lng")) return@mapNotNull null
                CarNote(
                    o.optString("text"),
                    o.optString("street").takeIf { it.isNotBlank() && !o.isNull("street") },
                    o.getDouble("lat"),
                    o.getDouble("lng"),
                    if (o.isNull("heading")) null else o.optDouble("heading").takeUnless { it.isNaN() },
                )
            }
        }.getOrDefault(emptyList())
    }

    /** Ghi chú gần nhất ở phía trước xe (≤ 200 m, cùng chiều) và khoảng cách (m) — cùng quy tắc với Notes.ahead(). */
    fun ahead(ctx: Context, loc: Location): Pair<CarNote, Int>? {
        // Cài đặt trên điện thoại (lib/core/settings.dart): tắt nhắc / khoảng cách nhắc (mặc định 200 m).
        val prefs = ctx.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        if (!prefs.getBoolean("flutter.set_note_alerts", true)) return null
        val alertDistance = runCatching { prefs.getLong("flutter.set_note_distance", 200L) }.getOrDefault(200L).toFloat()
        val heading = if (loc.hasSpeed() && loc.speed > 2 && loc.hasBearing()) loc.bearing.toDouble() else null
        var best: Pair<CarNote, Int>? = null
        val res = FloatArray(2)
        for (n in load(ctx)) {
            Location.distanceBetween(loc.latitude, loc.longitude, n.lat, n.lng, res)
            val d = res[0]
            if (d > alertDistance) continue
            if (heading != null && d >= 40) {
                if (n.heading != null && diff(heading, n.heading) > 75) continue
                if (diff(heading, res[1].toDouble()) > 60) continue
            }
            if (best == null || d < best.second) best = n to d.toInt()
        }
        return best
    }

    private fun diff(a: Double, b: Double): Double {
        val d = ((a - b) % 360 + 360) % 360
        return min(d, 360 - d).let(::abs)
    }
}
