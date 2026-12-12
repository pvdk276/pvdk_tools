package vn.pvdk.navigation.car

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.location.Location
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.text.SpannableString
import android.text.SpannableStringBuilder
import android.text.Spanned
import androidx.car.app.CarContext
import androidx.car.app.CarToast
import androidx.car.app.Screen
import androidx.car.app.constraints.ConstraintManager
import androidx.car.app.model.Action
import androidx.car.app.model.ActionStrip
import androidx.car.app.model.CarColor
import androidx.car.app.model.CarIcon
import androidx.car.app.model.CarIconSpan
import androidx.car.app.model.CarLocation
import androidx.car.app.model.Distance
import androidx.car.app.model.DistanceSpan
import androidx.car.app.model.ItemList
import androidx.car.app.model.ListTemplate
import androidx.car.app.model.MessageTemplate
import androidx.car.app.model.Metadata
import androidx.car.app.model.Pane
import androidx.car.app.model.PaneTemplate
import androidx.car.app.model.Place
import androidx.car.app.model.PlaceListMapTemplate
import androidx.car.app.model.PlaceMarker
import androidx.car.app.model.Row
import androidx.car.app.model.Template
import androidx.core.content.ContextCompat
import androidx.core.graphics.drawable.IconCompat
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner

/**
 * Icon từ drawable của app, gửi sang Android Auto dưới dạng ảnh (không dùng id tài nguyên): Android Auto giữ bộ tài
 * nguyên của bản cài trước, nên sau khi cập nhật app (lúc Android Auto đang chạy) id cũ trỏ nhầm sang icon khác.
 */
private val iconCache = HashMap<Int, CarIcon>()

private fun icon(ctx: Context, res: Int): CarIcon = iconCache.getOrPut(res) {
    val d = ContextCompat.getDrawable(ctx, res)!!
    val px = 96
    val bmp = Bitmap.createBitmap(px, px, Bitmap.Config.ARGB_8888)
    d.setBounds(0, 0, px, px)
    d.draw(android.graphics.Canvas(bmp))
    CarIcon.Builder(IconCompat.createWithBitmap(bmp)).build()
}

private fun icon(bmp: Bitmap) = CarIcon.Builder(IconCompat.createWithBitmap(bmp)).build()

/**
 * Theo dõi thông tin đoạn đường khi màn hình đang hiện (onStart → onStop), làm mới mỗi 10 giây.
 * Chỉ gọi [onChange] khi nội dung khác đi để không làm mới template thừa.
 */
private class RoadWatcher(private val screen: Screen, private val onChange: () -> Unit) : DefaultLifecycleObserver {
    var info: CarRoadInfo? = null
        private set
    var error: String? = null
        private set

    /** Ghi chú của người dùng ở phía trước (≤ 200 m) và khoảng cách đã làm tròn 10 m. */
    var note: Pair<CarNote, Int>? = null
        private set

    /** Tốc độ xe hiện tại (km/h), null nếu không rõ. */
    var speedKmh: Int? = null
        private set

    /** Vị trí lần tra gần nhất (cho màn bản đồ). */
    var location: Location? = null
        private set

    /** Một lần tra đang chạy (lấy vị trí có thể chờ ~10 giây): không xếp thêm lượt mới. */
    @Volatile private var inFlight = false

    private val handler = Handler(Looper.getMainLooper())
    private var running = false

    /** Mất mạng: tra trên máy, không gọi mạng tới thời điểm này (tránh chờ timeout mỗi lần). */
    @Volatile private var offlineUntil = 0L
    private val tick = object : Runnable {
        override fun run() {
            refresh()
            // Chưa có thông tin (vừa cấp quyền / đang chờ GPS): thử lại nhanh hơn để màn xe tự cập nhật.
            handler.postDelayed(this, if (info == null) 2_000 else 5_000)
        }
    }

    override fun onStart(owner: LifecycleOwner) {
        running = true
        handler.post(tick)
    }

    override fun onStop(owner: LifecycleOwner) {
        running = false
        handler.removeCallbacks(tick)
    }

    private fun refresh() {
        if (inFlight) return
        inFlight = true
        val ctx = screen.carContext.applicationContext
        NavBackend.io.execute {
            var newNote: Pair<CarNote, Int>? = null
            var newLoc: Location? = null
            val result = runCatching {
                // Google Maps đang dẫn đường giữ vị trí hệ thống luôn mới: dùng lại nếu < 15 giây.
                val loc = NavBackend.location(ctx, maxAgeMs = 15_000)
                    ?: throw IllegalStateException(
                        if (NavBackend.hasLocationPermission(ctx)) "Chưa lấy được vị trí"
                        else "Mở app trên điện thoại để cấp quyền vị trí"
                    )
                newLoc = loc
                newNote = NotesStore.ahead(ctx, loc)?.let { (n, d) -> n to (d / 10) * 10 }
                val offline = System.currentTimeMillis() < offlineUntil
                // Tra trên máy trước (vài ms): mất mạng / máy chủ lỗi thì dùng luôn, không chờ.
                val local = RoadTiles.match(ctx, loc, offline)
                val base = if (offline) {
                    local ?: throw java.io.IOException("offline")
                } else try {
                    NavBackend.road(ctx, loc).let { r ->
                        if (r.source == "unavailable" && local?.street != null) local else r
                    }
                } catch (e: java.io.IOException) {
                    // Mất mạng (hầm, đèo): dữ liệu đường app điện thoại đã tải trước; thử lại mạng sau 10 giây.
                    offlineUntil = System.currentTimeMillis() + 10_000
                    local?.copy(source = "offline") ?: throw e
                }
                // Biển người dùng tự thêm / sửa / ẩn trên điện thoại.
                val road = CustomSignsStore.apply(ctx, loc, base)
                // Cài đặt trên điện thoại (lib/core/settings.dart): các biển người dùng đã ẩn.
                val hidden = ctx.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                    .getString("flutter.set_hidden_signs", null).orEmpty().split(',').filter { it.isNotEmpty() }.toSet()
                if (hidden.isEmpty()) road else road.copy(
                    maxSpeed = road.maxSpeed.takeUnless { "max_speed" in hidden },
                    minSpeed = road.minSpeed.takeUnless { "min_speed" in hidden },
                    stopping = road.stopping.takeUnless { it in hidden },
                    signs = road.signs.filter { it.code !in hidden },
                )
            }
            inFlight = false
            ContextCompat.getMainExecutor(ctx).execute {
                if (!running) return@execute
                newLoc?.let { location = it }
                speedKmh = newLoc?.takeIf { it.hasSpeed() }?.let { (it.speed * 3.6).toInt() }
                val newInfo = result.getOrNull() ?: info
                val newError = result.exceptionOrNull()?.let { if (it is java.io.IOException) "Mất kết nối mạng" else it.message }
                if (newInfo != info || newError != error || newNote != note) {
                    info = newInfo
                    error = if (newInfo == null) newError else null
                    note = newNote
                    onChange()
                }
            }
        }
    }
}

/** Màn đầu: đoạn đường hiện tại + yêu thích + các nhóm địa điểm. */
class CategoryScreen(carContext: CarContext) : Screen(carContext) {
    private val road = RoadWatcher(this) { invalidate() }

    init {
        lifecycle.addObserver(road)
    }

    override fun onGetTemplate(): Template {
        val list = ItemList.Builder()
        list.addItem(roadRow(carContext, road.info, road.error, road.note) { screenManager.push(RoadDetailScreen(carContext)) })
        list.addItem(
            Row.Builder()
                .setTitle("Yêu thích")
                .setImage(icon(carContext, vn.pvdk.navigation.R.drawable.ic_car_favorite))
                .setBrowsable(true)
                .setOnClickListener {
                    screenManager.push(
                        PlacesScreen(carContext, "Yêu thích", "Chưa có địa điểm yêu thích", localOnly = true) { ctx, loc ->
                            FavoritesStore.load(ctx)
                                .map { p ->
                                    val d = FloatArray(1)
                                    Location.distanceBetween(loc.latitude, loc.longitude, p.lat, p.lng, d)
                                    p.copy(distanceM = d[0].toInt())
                                }
                                .sortedBy { it.distanceM }
                        },
                    )
                }
                .build(),
        )
        list.addItem(
            Row.Builder()
                .setTitle("Ghi chú")
                .setImage(icon(carContext, vn.pvdk.navigation.R.drawable.ic_car_note))
                .setBrowsable(true)
                .setOnClickListener {
                    screenManager.push(
                        PlacesScreen(carContext, "Ghi chú", "Chưa có ghi chú", localOnly = true) { ctx, loc ->
                            NotesStore.load(ctx)
                                .map { n ->
                                    val d = FloatArray(1)
                                    Location.distanceBetween(loc.latitude, loc.longitude, n.lat, n.lng, d)
                                    CarPlace(n.text, n.street.orEmpty(), n.lat, n.lng, d[0].toInt())
                                }
                                .sortedBy { it.distanceM }
                        },
                    )
                }
                .build(),
        )
        CarCategory.entries.forEach { c ->
            list.addItem(
                Row.Builder()
                    .setTitle(c.label)
                    .setImage(icon(carContext, c.icon))
                    .setBrowsable(true)
                    .setOnClickListener {
                        screenManager.push(
                            PlacesScreen(carContext, "${c.label} gần bạn", "Không có ${c.label.lowercase()} gần đây") { ctx, loc ->
                                NavBackend.nearby(ctx, c, loc.latitude, loc.longitude)
                            },
                        )
                    }
                    .build(),
            )
        }
        return ListTemplate.Builder()
            .setTitle("KP Auto")
            .setHeaderAction(Action.APP_ICON)
            // Android Auto không cho đặt nút trong từng dòng danh sách → nút Bản đồ nằm trên đầu, ngay trên dòng đoạn đường.
            .setActionStrip(ActionStrip.Builder().addAction(mapAction(carContext) { screenManager.push(RoadMapScreen(carContext)) }).build())
            .setSingleList(list.build())
            .build()
    }
}

/**
 * Dòng "Đoạn đường hiện tại": ảnh = biển quan trọng nhất, dòng 1 = tên đường, dòng 2 = các biển còn lại.
 * Tiêu đề giữ cố định để mỗi lần cập nhật được Android Auto tính là "làm mới" (không tốn lượt chuyển màn).
 */
private fun roadRow(ctx: CarContext, info: CarRoadInfo?, error: String?, note: Pair<CarNote, Int>?, onClick: () -> Unit): Row {
    val signs = info?.allSigns().orEmpty()
    val first = signs.firstOrNull()?.let { SignBitmaps.draw(it.code, it.value) }
    val street = listOfNotNull(info?.street ?: if (info == null) null else "Đường chưa có tên", info?.ref).joinToString(" · ")
    val line1 = when {
        info != null -> street
        error != null -> error
        else -> "Đang lấy thông tin đường…"
    }
    val rest = signs.drop(if (first != null) 1 else 0)
    val line2: CharSequence = when {
        // Ghi chú phía trước được ưu tiên; biển chính vẫn hiện ở ảnh lớn, đủ biển ở màn chi tiết.
        note != null -> "📝 ${note.first.text} · ${note.second} m"
        info == null && error != null -> "Màn này tự cập nhật khi có vị trí"
        info == null -> "Theo OpenStreetMap"
        info.source == "unavailable" -> "Không lấy được dữ liệu đường lúc này"
        info.source == "offline" && signs.isEmpty() -> "Mất mạng — chưa có dữ liệu tải trước cho đoạn này"
        signs.isEmpty() -> "Chưa có dữ liệu biển báo cho đoạn này"
        rest.isEmpty() -> signs.first().label
        else -> signsText(rest, prefix = signs.first().label)
    }
    return Row.Builder()
        .setTitle("Đoạn đường hiện tại")
        .addText(line1)
        .addText(line2)
        .setImage(if (first != null) icon(first) else icon(ctx, vn.pvdk.navigation.R.drawable.ic_car_road), Row.IMAGE_TYPE_LARGE)
        .setOnClickListener(onClick)
        .build()
}

/** "Tối đa 50 km/h · [biển] Cấm đỗ · [biển] Cấm vượt" — biển nhỏ chèn trong dòng chữ. */
private fun signsText(signs: List<CarSign>, prefix: String): CharSequence {
    val sb = SpannableStringBuilder(prefix)
    signs.forEach { s ->
        sb.append("  ·  ")
        val bmp = SignBitmaps.draw(s.code, s.value, 96)
        if (bmp != null) {
            val start = sb.length
            sb.append(" ")
            sb.setSpan(CarIconSpan.create(icon(bmp), CarIconSpan.ALIGN_CENTER), start, start + 1, Spanned.SPAN_INCLUSIVE_EXCLUSIVE)
            sb.append(" ")
        }
        sb.append(s.label)
    }
    return sb
}

/** Chi tiết đoạn đường: mỗi biển một dòng (có ảnh), tự làm mới. */
class RoadDetailScreen(carContext: CarContext) : Screen(carContext) {
    private val road = RoadWatcher(this) { invalidate() }

    init {
        lifecycle.addObserver(road)
    }

    override fun onGetTemplate(): Template {
        val info = road.info
        val strip = ActionStrip.Builder().addAction(mapAction(carContext) { screenManager.push(RoadMapScreen(carContext)) }).build()
        if (info == null) {
            return PaneTemplate.Builder(Pane.Builder().setLoading(true).build())
                .setTitle("Đoạn đường hiện tại")
                .setHeaderAction(Action.BACK)
                .setActionStrip(strip)
                .build()
        }
        val pane = Pane.Builder()
        val signs = info.allSigns()
        var max = runCatching {
            carContext.getCarService(ConstraintManager::class.java).getContentLimit(ConstraintManager.CONTENT_LIMIT_TYPE_PANE)
        }.getOrDefault(4)
        road.note?.let { (n, d) ->
            pane.addRow(
                Row.Builder()
                    .setTitle("Ghi chú phía trước · $d m")
                    .addText(n.text)
                    .setImage(icon(carContext, vn.pvdk.navigation.R.drawable.ic_car_note), Row.IMAGE_TYPE_LARGE)
                    .build(),
            )
            max -= 1
        }
        if (signs.isEmpty()) {
            pane.addRow(
                Row.Builder()
                    .setTitle(if (info.source == "unavailable") "Không lấy được dữ liệu đường lúc này" else "Chưa có dữ liệu biển báo cho đoạn này")
                    .addText("Luôn tuân theo biển báo thực tế trên đường")
                    .setImage(icon(carContext, vn.pvdk.navigation.R.drawable.ic_car_road), Row.IMAGE_TYPE_SMALL)
                    .build(),
            )
            road.speedKmh?.let { v ->
                pane.addRow(Row.Builder().setTitle(if (v < 3) "Xe đang đứng yên" else "Tốc độ hiện tại: $v km/h").addText(sourceText(info.source)).build())
            }
            pane.addRow(
                Row.Builder()
                    .setTitle("Thiếu biển? Thêm trên điện thoại")
                    .addText("Cài đặt → Sửa biển báo → Bản đồ")
                    .build(),
            )
        } else {
            signs.take(max).forEach { s ->
                val row = Row.Builder().setTitle(s.label)
                SignBitmaps.draw(s.code, s.value)?.let { row.setImage(icon(it), Row.IMAGE_TYPE_LARGE) }
                pane.addRow(row.build())
            }
        }
        return PaneTemplate.Builder(pane.build())
            .setTitle(listOfNotNull(info.street ?: "Đường chưa có tên", info.ref).joinToString(" · "))
            .setHeaderAction(Action.BACK)
            .setActionStrip(strip)
            .build()
    }
}

/** Danh sách địa điểm trên bản đồ của xe; [loader] chạy ở luồng nền với vị trí hiện tại. */
class PlacesScreen(
    carContext: CarContext,
    private val title: String,
    private val emptyMessage: String,
    /** Danh sách trên máy (yêu thích, ghi chú): dùng vị trí đã biết, không chờ GPS (mở ngay). */
    private val localOnly: Boolean = false,
    private val loader: (Context, Location) -> List<CarPlace>,
) : Screen(carContext) {
    private var places: List<CarPlace>? = null
    private var error: String? = null
    private var loading = false

    init {
        lifecycle.addObserver(object : DefaultLifecycleObserver {
            override fun onCreate(owner: LifecycleOwner) = load()
        })
    }

    private fun load() {
        if (loading) return
        loading = true
        error = null
        invalidate()
        val ctx = carContext.applicationContext
        NavBackend.io.execute {
            var newNote: Pair<CarNote, Int>? = null
            val result = runCatching {
                val loc = (if (localOnly) NavBackend.lastKnown(ctx) else null) ?: NavBackend.location(ctx, maxAgeMs = 30_000)
                    ?: throw IllegalStateException(
                        if (NavBackend.hasLocationPermission(ctx)) "Chưa lấy được vị trí. Thử lại sau ít giây."
                        else "Mở app KP Auto trên điện thoại và cấp quyền vị trí."
                    )
                loader(ctx, loc)
            }
            ContextCompat.getMainExecutor(ctx).execute {
                loading = false
                result.onSuccess { places = it }.onFailure {
                    error = if (it is java.io.IOException) "Không kết nối được máy chủ. Kiểm tra mạng điện thoại."
                    else it.message ?: "Có lỗi xảy ra."
                }
                if (lifecycle.currentState.isAtLeast(Lifecycle.State.CREATED)) invalidate()
            }
        }
    }

    override fun onGetTemplate(): Template {
        error?.let { msg ->
            return MessageTemplate.Builder(msg)
                .setTitle(title)
                .setHeaderAction(Action.BACK)
                .addAction(Action.Builder().setTitle("Thử lại").setOnClickListener { load() }.build())
                .build()
        }

        val builder = PlaceListMapTemplate.Builder()
            .setTitle(title)
            .setHeaderAction(Action.BACK)
            .setActionStrip(
                ActionStrip.Builder()
                    .addAction(Action.Builder().setTitle("Làm mới").setOnClickListener { load() }.build())
                    .build(),
            )
            .setCurrentLocationEnabled(NavBackend.hasLocationPermission(carContext))

        val items = places
        if (loading || items == null) return builder.setLoading(true).build()

        val list = ItemList.Builder().setNoItemsMessage(emptyMessage)
        items.take(maxItems()).forEachIndexed { i, p ->
            val text = SpannableString(if (p.distanceM != null) "  ·  ${p.address}" else p.address)
            if (p.distanceM != null) {
                val km = p.distanceM / 1000.0
                val distance = if (km < 1) Distance.create(p.distanceM.toDouble(), Distance.UNIT_METERS)
                else Distance.create(km, Distance.UNIT_KILOMETERS)
                text.setSpan(DistanceSpan.create(distance), 0, 1, Spanned.SPAN_INCLUSIVE_INCLUSIVE)
            }
            val place = Place.Builder(CarLocation.create(p.lat, p.lng))
                .setMarker(PlaceMarker.Builder().setLabel("${i + 1}").setColor(CarColor.BLUE).build())
                .build()
            list.addItem(
                Row.Builder()
                    .setTitle(p.name)
                    .addText(text)
                    .setMetadata(Metadata.Builder().setPlace(place).build())
                    .setOnClickListener { screenManager.push(PlaceDetailScreen(carContext, p)) }
                    .build(),
            )
        }
        return builder.setItemList(list.build()).build()
    }

    /** Số dòng tối đa xe cho phép (thường 6). */
    private fun maxItems(): Int = runCatching {
        carContext.getCarService(ConstraintManager::class.java)
            .getContentLimit(ConstraintManager.CONTENT_LIMIT_TYPE_PLACE_LIST)
    }.getOrDefault(6)
}

/** Chi tiết địa điểm + nút dẫn đường (mở app dẫn đường mặc định của xe). */
class PlaceDetailScreen(carContext: CarContext, private val place: CarPlace) : Screen(carContext) {
    override fun onGetTemplate(): Template {
        val pane = Pane.Builder()
            .addRow(Row.Builder().setTitle(place.address.ifBlank { "Không có địa chỉ" }).build())
            .addAction(
                Action.Builder()
                    .setTitle("Dẫn đường")
                    .setBackgroundColor(CarColor.BLUE)
                    .setOnClickListener { navigate() }
                    .build(),
            )
        return PaneTemplate.Builder(pane.build())
            .setTitle(place.name)
            .setHeaderAction(Action.BACK)
            .build()
    }

    private fun navigate() {
        val uri = Uri.parse("geo:${place.lat},${place.lng}?q=${place.lat},${place.lng}(${Uri.encode(place.name)})")
        try {
            carContext.startCarApp(Intent(CarContext.ACTION_NAVIGATE, uri))
        } catch (e: Exception) {
            CarToast.makeText(carContext, "Không mở được app dẫn đường trên xe.", CarToast.LENGTH_LONG).show()
        }
    }
}

private fun mapAction(ctx: CarContext, onClick: () -> Unit) = Action.Builder()
    .setIcon(icon(ctx, vn.pvdk.navigation.R.drawable.ic_car_map))
    .setTitle("Bản đồ")
    .setOnClickListener(onClick)
    .build()

private fun sourceText(source: String) = when (source) {
    "osm" -> "Dữ liệu OpenStreetMap"
    "saved" -> "Dữ liệu đường đã lưu"
    "offline" -> "Mất mạng — dữ liệu tải trước"
    "unavailable" -> "Không lấy được dữ liệu đường"
    else -> "Không có đường OpenStreetMap ở gần"
}

/** Một dòng trên màn Bản đồ: địa điểm (cây xăng, bãi đỗ, dừng nghỉ, yêu thích, ghi chú) hoặc biển báo. */
private data class MapItem(
    val key: String,
    val title: String,
    /** Loại (Biển báo, Ghi chú, Cây xăng…). */
    val subtitle: String,
    val lat: Double,
    val lng: Double,
    /** Icon nhóm (null = biển báo, vẽ bằng hình biển). */
    val iconRes: Int?,
    val color: Int,
    val sign: CarMapSign? = null,
    val place: CarPlace? = null,
    /** Tên đường của mục: chỉ hiện khi khác đường đang đi (đường đang đi đã có ở dòng đầu). */
    val street: String? = null,
)

/**
 * Bản đồ quanh xe: bản đồ của xe + vị trí hiện tại + danh sách gộp mọi thứ quanh đây — cây xăng, bãi đỗ, trạm dừng
 * nghỉ, yêu thích, ghi chú, biển báo — sắp theo gần nhất, khoảng cách tự cập nhật khi xe chạy (mỗi 5 giây). Đi xa thì
 * tự tải lại. Dòng đầu là đoạn đường đang đi. Android Auto chỉ cho vài dòng (thường 6) và chỉ vẽ marker cho các dòng đó.
 */
class RoadMapScreen(carContext: CarContext) : Screen(carContext) {
    private val road = RoadWatcher(this) { onRoad() }

    /** Dữ liệu theo nguồn + vị trí đã tải (tải lại khi xe đi xa hơn [reloadM] mét). */
    private class Source(val reloadM: Float) {
        var items: List<MapItem> = emptyList()
        var at: Location? = null
        var loading = false
        var error: String? = null
    }

    private val signs = Source(400f)
    private val places = Source(1000f)
    private val local = Source(0f) // yêu thích + ghi chú + biển của bạn: đọc lại mỗi lần (trên máy, nhanh)
    private var shown: List<String> = emptyList()

    init {
        lifecycle.addObserver(road)
    }

    private fun onRoad() {
        val loc = road.location ?: return invalidate()
        maybeLoad(signs, loc) { ctx ->
            NavBackend.roadMap(ctx, loc).map { s ->
                MapItem("s:${s.lat}:${s.lng}", s.label, "Biển báo", s.lat, s.lng, null, 0xFF8E8E93.toInt(), sign = s, street = s.street)
            }
        }
        maybeLoad(places, loc) { ctx ->
            CarCategory.entries.flatMap { c ->
                // Một nhóm lỗi không làm hỏng các nhóm khác.
                runCatching { NavBackend.nearby(ctx, c, loc.latitude, loc.longitude) }.getOrDefault(emptyList()).map { p ->
                    MapItem("p:${c.code}:${p.lat}:${p.lng}", p.name, c.label, p.lat, p.lng, c.icon, categoryColor(c.code), place = p)
                }
            }
        }
        maybeLoad(local, loc, always = true) { ctx ->
            FavoritesStore.load(ctx).map { p ->
                MapItem("f:${p.lat}:${p.lng}", p.name, "Yêu thích", p.lat, p.lng, vn.pvdk.navigation.R.drawable.ic_car_favorite, 0xFFFFB300.toInt(), place = p)
            } + NotesStore.load(ctx).map { n ->
                MapItem(
                    "n:${n.lat}:${n.lng}", n.text, "Ghi chú", n.lat, n.lng,
                    vn.pvdk.navigation.R.drawable.ic_car_note, 0xFFE6A700.toInt(),
                    place = CarPlace(n.text, n.street.orEmpty(), n.lat, n.lng, null), street = n.street,
                )
            } + CustomSignsStore.near(ctx, loc, 1500f).map { s ->
                MapItem("c:${s.lat}:${s.lng}:${s.code}", s.label, "Biển của bạn", s.lat, s.lng, null, 0xFF007AFF.toInt(), sign = s, street = s.street)
            }
        }
        refreshIfChanged()
    }

    private fun maybeLoad(src: Source, loc: Location, always: Boolean = false, loader: (Context) -> List<MapItem>) {
        if (src.loading) return
        val at = src.at
        if (!always && at != null && loc.distanceTo(at) < src.reloadM) return
        src.loading = true
        val ctx = carContext.applicationContext
        NavBackend.io.execute {
            val result = runCatching { loader(ctx) }
            ContextCompat.getMainExecutor(ctx).execute {
                src.loading = false
                src.at = loc
                result.onSuccess {
                    src.items = it
                    src.error = null
                }.onFailure { src.error = friendlyError(it) }
                refreshIfChanged()
            }
        }
    }

    /** Danh sách gần nhất hiện tại (đã sắp theo khoảng cách tới xe). */
    private fun nearest(loc: Location?, limit: Int): List<Pair<MapItem, Int>> {
        val all = (local.items + places.items + signs.items).distinctBy { it.key }
        if (loc == null) return all.filter { it.sign == null }.take(limit).map { it to 0 }
        val d = FloatArray(1)
        val sorted = all.map {
            Location.distanceBetween(loc.latitude, loc.longitude, it.lat, it.lng, d)
            it to d[0].toInt()
        }.sortedBy { it.second }
        // Biển báo tối đa 2 dòng: luôn còn chỗ cho địa điểm, yêu thích, ghi chú.
        var signRows = 0
        return sorted.filter { (i, _) -> i.sign == null || signRows++ < MAX_SIGN_ROWS }.take(limit)
    }

    /** Chỉ làm mới màn khi thứ tự / khoảng cách (làm tròn) đổi — đỡ tốn lượt làm mới của Android Auto. */
    private fun refreshIfChanged() {
        if (!lifecycle.currentState.isAtLeast(Lifecycle.State.CREATED)) return
        val key = nearest(road.location, maxRows() - 1).map { (i, d) -> "${i.key}@${roundDist(d)}" } +
            listOf("${road.info}", "${road.speedKmh}", "${signs.error}", "${places.loading}")
        if (key != shown) {
            shown = key
            invalidate()
        }
    }

    private fun maxRows() = runCatching {
        carContext.getCarService(ConstraintManager::class.java).getContentLimit(ConstraintManager.CONTENT_LIMIT_TYPE_PLACE_LIST)
    }.getOrDefault(6)

    override fun onGetTemplate(): Template {
        val info = road.info
        val loc = road.location
        // Tiêu đề cố định: Android Auto coi mỗi lần cập nhật là "làm mới", không tính là chuyển màn.
        val builder = PlaceListMapTemplate.Builder()
            .setTitle("Quanh đây")
            .setHeaderAction(Action.BACK)
            .setCurrentLocationEnabled(NavBackend.hasLocationPermission(carContext))
            .setActionStrip(
                ActionStrip.Builder()
                    .addAction(
                        Action.Builder().setTitle("Làm mới").setOnClickListener {
                            signs.at = null
                            places.at = null
                            onRoad()
                        }.build(),
                    )
                    .build(),
            )
        if (info == null && loc == null) return builder.setLoading(true).build()
        loc?.let { l ->
            builder.setAnchor(
                Place.Builder(CarLocation.create(l.latitude, l.longitude))
                    .setMarker(PlaceMarker.Builder().setColor(CarColor.BLUE).build())
                    .build(),
            )
        }

        val list = ItemList.Builder().setNoItemsMessage("Chưa có gì quanh đây")
        // Dòng đầu: đoạn đường đang đi.
        info?.let { i ->
            val all = i.allSigns()
            val img = all.firstOrNull()?.let { SignBitmaps.draw(it.code, it.value) }
            list.addItem(
                Row.Builder()
                    .setTitle(listOfNotNull(i.street ?: "Đường chưa có tên", i.ref).joinToString(" · "))
                    .addText(
                        listOfNotNull(
                            road.speedKmh?.takeIf { it >= 3 }?.let { "$it km/h" },
                            all.takeIf { it.isNotEmpty() }?.joinToString(" · ") { it.label } ?: "Chưa có biển",
                        ).joinToString(" · "),
                    )
                    // Màn danh sách + bản đồ chỉ cho ảnh nhỏ; dòng không có khoảng cách phải là dòng "mở tiếp".
                    .setImage(if (img != null) icon(img) else icon(carContext, vn.pvdk.navigation.R.drawable.ic_car_road), Row.IMAGE_TYPE_SMALL)
                    .setBrowsable(true)
                    .setOnClickListener { screenManager.push(RoadDetailScreen(carContext)) }
                    .build(),
            )
        }

        val rows = nearest(loc, maxRows() - 1)
        if (rows.isEmpty() && (places.loading || signs.loading)) return builder.setLoading(true).build()
        rows.forEach { (item, dist) ->
            val bmp = item.sign?.let { SignBitmaps.draw(it.code, it.value) }
            val marker = PlaceMarker.Builder()
            when {
                bmp != null -> marker.setIcon(icon(bmp), PlaceMarker.TYPE_IMAGE)
                item.iconRes != null -> marker.setIcon(icon(carContext, item.iconRes), PlaceMarker.TYPE_ICON)
                    .setColor(CarColor.createCustom(item.color, item.color))
            }
            val sub = listOfNotNull(item.subtitle, item.street?.takeUnless { it == info?.street }).joinToString(" · ")
            val text = SpannableString("  ·  $sub")
            text.setSpan(DistanceSpan.create(distanceOf(dist)), 0, 1, Spanned.SPAN_INCLUSIVE_INCLUSIVE)
            val row = Row.Builder()
                .setTitle(item.title)
                .addText(text)
                // Dòng có marker không được kèm ảnh: Android Auto tự hiện icon marker cạnh dòng.
                .setMetadata(Metadata.Builder().setPlace(Place.Builder(CarLocation.create(item.lat, item.lng)).setMarker(marker.build()).build()).build())
            item.place?.let { p -> row.setOnClickListener { screenManager.push(PlaceDetailScreen(carContext, p.copy(distanceM = dist))) } }
            list.addItem(row.build())
        }
        signs.error?.let { builder.setTitle("Quanh đây · $it") }
        return builder.setItemList(list.build()).build()
    }
}

private const val MAX_SIGN_ROWS = 2

private fun roundDist(m: Int) = when {
    m < 100 -> m / 10 * 10
    m < 1000 -> m / 50 * 50
    else -> m / 100 * 100
}

private fun distanceOf(m: Int): Distance =
    if (m < 1000) Distance.create(roundDist(m).toDouble(), Distance.UNIT_METERS)
    else Distance.create(m / 1000.0, Distance.UNIT_KILOMETERS)

private fun categoryColor(code: String) = when (code) {
    "fuel" -> 0xFFFF9500.toInt()
    "parking" -> 0xFF007AFF.toInt()
    "rest_stop" -> 0xFF8E5CD9.toInt()
    else -> 0xFF34C759.toInt()
}

private fun friendlyError(e: Throwable): String = when {
    e is java.io.IOException -> "mất mạng"
    e.message?.contains("could not be found") == true -> "máy chủ chưa cập nhật"
    else -> e.message ?: "lỗi"
}
