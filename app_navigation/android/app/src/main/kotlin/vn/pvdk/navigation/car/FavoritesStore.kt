package vn.pvdk.navigation.car

import android.content.Context
import org.json.JSONArray

/**
 * Địa điểm yêu thích do app điện thoại (Flutter) lưu: shared_preferences ghi vào file
 * "FlutterSharedPreferences", khóa "flutter.favorites" = JSON [{id,name,address,lat,lng}].
 */
object FavoritesStore {
    fun load(ctx: Context): List<CarPlace> {
        val raw = ctx.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            .getString("flutter.favorites", null) ?: return emptyList()
        return runCatching {
            val arr = JSONArray(raw)
            (0 until arr.length()).mapNotNull { i ->
                val o = arr.optJSONObject(i) ?: return@mapNotNull null
                if (!o.has("lat") || !o.has("lng")) return@mapNotNull null
                CarPlace(o.optString("name"), o.optString("address"), o.getDouble("lat"), o.getDouble("lng"), null)
            }
        }.getOrDefault(emptyList())
    }
}
