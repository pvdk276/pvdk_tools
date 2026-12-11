package vn.pvdk.navigation.car

import android.content.Context
import android.location.Location
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * Tra thông tin đoạn đường khi mất mạng (hầm, đèo) từ các ô đường app điện thoại đã tải trước
 * (lib/core/road_area.dart lưu ở filesDir/road_tiles/<ô>.json khi lái và filesDir/road_saved/<ô>.json khi tải vùng bản
 * đồ về máy — lấy bản mới hơn). Cùng quy tắc với RoadInfoService::nearest.
 */
object RoadTiles {
    private const val TILE = 0.02
    private var cachedId: String? = null
    private var cached: JSONObject? = null

    /** @param offline đang mất mạng (nguồn "offline"); có mạng thì "saved" — tra trên máy cho nhanh. */
    fun match(ctx: Context, loc: Location, offline: Boolean = true): CarRoadInfo? {
        val lat = loc.latitude
        val lng = loc.longitude
        val id = "${floor(lat / TILE).toInt()}_${floor(lng / TILE).toInt()}"
        val tile = if (id == cachedId && cached != null) cached else runCatching {
            val file = listOf(File(ctx.filesDir, "road_tiles/$id.json"), File(ctx.filesDir, "road_saved/$id.json"))
                .filter { it.exists() }.maxByOrNull { it.lastModified() } ?: return@runCatching null
            JSONObject(file.readText())
        }.getOrNull().also { cachedId = id; cached = it }
        val source = if (offline) "offline" else "saved"
        tile ?: return null
        val heading = if (loc.hasBearing() && loc.hasSpeed() && loc.speed > 2) loc.bearing.toDouble() else null

        var best: JSONObject? = null
        var bestForward = true
        var bestScore = Double.MAX_VALUE
        var bestDist = Double.MAX_VALUE
        val ways = tile.optJSONArray("ways") ?: JSONArray()
        for (i in 0 until ways.length()) {
            val w = ways.getJSONObject(i)
            val g = w.getJSONArray("g")
            for (j in 0 until g.length() - 1) {
                val a = g.getJSONArray(j)
                val b = g.getJSONArray(j + 1)
                val (d, bearing) = segment(lat, lng, a.getDouble(0), a.getDouble(1), b.getDouble(0), b.getDouble(1))
                var score = d
                var forward = true
                if (heading != null) {
                    val diff = abs((heading - bearing + 540) % 360 - 180)
                    forward = diff <= 90
                    score += min(diff, 180 - diff) / 90 * 25
                }
                if (score < bestScore) {
                    bestScore = score
                    best = w
                    bestForward = forward
                    bestDist = d
                }
            }
        }
        val way = best
        if (way == null || bestDist > 35) return CarRoadInfo(null, null, null, null, null, emptyList(), source)
        val dir = (if (bestForward) way.optJSONObject("fwd") else way.optJSONObject("bwd"))
            ?: way.optJSONObject("fwd") ?: way.optJSONObject("bwd") ?: JSONObject()
        val arr = dir.optJSONArray("signs") ?: JSONArray()
        val signs = (0 until arr.length()).map { i ->
            val s = arr.getJSONObject(i)
            CarSign(s.optString("code"), s.str("value"), s.optString("label"))
        } + listOfNotNull(cameraAhead(tile, lat, lng, heading))
        return CarRoadInfo(
            street = way.str("street"),
            ref = way.str("ref"),
            maxSpeed = if (dir.isNull("max_speed")) null else dir.optInt("max_speed"),
            minSpeed = if (dir.isNull("min_speed")) null else dir.optInt("min_speed"),
            stopping = dir.str("stopping"),
            signs = signs,
            source = source,
        )
    }

    private fun cameraAhead(tile: JSONObject, lat: Double, lng: Double, heading: Double?): CarSign? {
        heading ?: return null
        val cams = tile.optJSONArray("cameras") ?: return null
        var best: Pair<Float, Int?>? = null
        val res = FloatArray(2)
        for (i in 0 until cams.length()) {
            val c = cams.getJSONArray(i)
            Location.distanceBetween(lat, lng, c.getDouble(0), c.getDouble(1), res)
            val d = res[0]
            if (d < 15 || d > 600) continue
            val diff = abs((heading - res[1] + 540) % 360 - 180)
            if (diff <= 40 && (best == null || d < best.first)) best = d to (if (c.isNull(2)) null else c.getInt(2))
        }
        val (d, limit) = best ?: return null
        val value = "${(d / 50).roundToInt() * 50} m"
        return CarSign("speed_camera", value, "Camera tốc độ phía trước $value" + (limit?.let { " (giới hạn $it km/h)" } ?: ""))
    }

    /** (khoảng cách tới đoạn AB (m), hướng AB (độ)) — chiếu phẳng cục bộ. */
    private fun segment(lat: Double, lng: Double, aLat: Double, aLng: Double, bLat: Double, bLng: Double): Pair<Double, Double> {
        val k = cos(Math.toRadians(lat))
        val ax = (aLng - lng) * 111320 * k
        val ay = (aLat - lat) * 110540
        val bx = (bLng - lng) * 111320 * k
        val by = (bLat - lat) * 110540
        val dx = bx - ax
        val dy = by - ay
        val len2 = dx * dx + dy * dy
        val t = if (len2 > 0) (-(ax * dx + ay * dy) / len2).coerceIn(0.0, 1.0) else 0.0
        val px = ax + t * dx
        val py = ay + t * dy
        val bearing = (Math.toDegrees(atan2(dx, dy)) + 360) % 360
        return sqrt(px * px + py * py) to bearing
    }

    private fun JSONObject.str(key: String): String? = if (!has(key) || isNull(key)) null else optString(key).takeIf { it.isNotBlank() }
}
