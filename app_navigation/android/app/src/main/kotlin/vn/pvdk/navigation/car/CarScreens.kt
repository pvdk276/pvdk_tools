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

private fun icon(ctx: Context, res: Int) = CarIcon.Builder(IconCompat.createWithResource(ctx, res)).build()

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

    private val handler = Handler(Looper.getMainLooper())
    private var running = false

    /** Mất mạng: tra trên máy, không gọi mạng tới thời điểm này (tránh chờ timeout mỗi lần). */
    @Volatile private var offlineUntil = 0L
    private val tick = object : Runnable {
        override fun run() {
            refresh()
            handler.postDelayed(this, 5_000)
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
        val ctx = screen.carContext.applicationContext
        NavBackend.io.execute {
            var newNote: Pair<CarNote, Int>? = null
            val result = runCatching {
                // Google Maps đang dẫn đường giữ vị trí hệ thống luôn mới: dùng lại nếu < 15 giây.
                val loc = NavBackend.location(ctx, maxAgeMs = 15_000)
                    ?: throw IllegalStateException(
                        if (NavBackend.hasLocationPermission(ctx)) "Chưa lấy được vị trí"
                        else "Mở app trên điện thoại để cấp quyền vị trí"
                    )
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
            ContextCompat.getMainExecutor(ctx).execute {
                if (!running) return@execute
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
                        PlacesScreen(carContext, "Yêu thích", "Chưa có địa điểm yêu thích. Lưu trên điện thoại bằng nút ☆.") { ctx, loc ->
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
                        PlacesScreen(carContext, "Ghi chú", "Chưa có ghi chú. Trên điện thoại, nói \"ghi chú đoạn đường này hay có ổ gà\".") { ctx, loc ->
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
                            PlacesScreen(carContext, "${c.label} gần bạn", "Không có ${c.label.lowercase()} nào gần đây.") { ctx, loc ->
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
        if (info == null) {
            return PaneTemplate.Builder(Pane.Builder().setLoading(true).build())
                .setTitle("Đoạn đường hiện tại")
                .setHeaderAction(Action.BACK)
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
            .build()
    }
}

/** Danh sách địa điểm trên bản đồ của xe; [loader] chạy ở luồng nền với vị trí hiện tại. */
class PlacesScreen(
    carContext: CarContext,
    private val title: String,
    private val emptyMessage: String,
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
                val loc = NavBackend.location(ctx, maxAgeMs = 30_000)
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
