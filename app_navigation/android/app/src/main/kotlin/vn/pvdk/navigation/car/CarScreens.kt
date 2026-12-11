package vn.pvdk.navigation.car

import android.content.Intent
import android.net.Uri
import android.text.SpannableString
import android.text.Spanned
import androidx.car.app.CarContext
import androidx.car.app.CarToast
import androidx.car.app.Screen
import androidx.car.app.constraints.ConstraintManager
import androidx.car.app.model.Action
import androidx.car.app.model.ActionStrip
import androidx.car.app.model.CarColor
import androidx.car.app.model.CarIcon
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

/** Màn đầu: chọn nhóm địa điểm. */
class CategoryScreen(carContext: CarContext) : Screen(carContext) {
    override fun onGetTemplate(): Template {
        val list = ItemList.Builder()
        CarCategory.entries.forEach { c ->
            list.addItem(
                Row.Builder()
                    .setTitle(c.label)
                    .setImage(CarIcon.Builder(IconCompat.createWithResource(carContext, c.icon)).build())
                    .setBrowsable(true)
                    .setOnClickListener { screenManager.push(PlacesScreen(carContext, c)) }
                    .build(),
            )
        }
        return ListTemplate.Builder()
            .setTitle("Dẫn Đường — tìm gần đây")
            .setHeaderAction(Action.APP_ICON)
            .setSingleList(list.build())
            .build()
    }
}

/** Danh sách địa điểm gần nhất trên bản đồ của xe. */
class PlacesScreen(carContext: CarContext, private val category: CarCategory) : Screen(carContext) {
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
            val result = runCatching {
                val loc = NavBackend.location(ctx)
                    ?: throw IllegalStateException(
                        if (NavBackend.hasLocationPermission(ctx)) "Chưa lấy được vị trí. Thử lại sau ít giây."
                        else "Mở app Dẫn Đường trên điện thoại và cấp quyền vị trí."
                    )
                NavBackend.nearby(ctx, category, loc.latitude, loc.longitude)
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
                .setTitle(category.label)
                .setHeaderAction(Action.BACK)
                .addAction(Action.Builder().setTitle("Thử lại").setOnClickListener { load() }.build())
                .build()
        }

        val builder = PlaceListMapTemplate.Builder()
            .setTitle("${category.label} gần bạn")
            .setHeaderAction(Action.BACK)
            .setActionStrip(
                ActionStrip.Builder()
                    .addAction(Action.Builder().setTitle("Làm mới").setOnClickListener { load() }.build())
                    .build(),
            )
            .setCurrentLocationEnabled(NavBackend.hasLocationPermission(carContext))

        val items = places
        if (loading || items == null) return builder.setLoading(true).build()

        val list = ItemList.Builder().setNoItemsMessage("Không có ${category.label.lowercase()} nào gần đây.")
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
