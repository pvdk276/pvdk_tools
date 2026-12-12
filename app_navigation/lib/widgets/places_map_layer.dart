import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api.dart';
import '../core/favorites.dart';
import '../core/format.dart';
import '../core/location.dart';
import '../core/map_launcher.dart';
import '../core/models.dart';
import '../core/nearby_cache.dart';
import '../core/notes.dart';
import 'glass.dart';

/// Địa điểm lân cận trên bản đồ: nhóm đang bật, kết quả tìm, địa điểm đang chọn.
/// Dùng chung cho [PlacesMapLayer] (icon trên bản đồ), [PlaceCategoryIcons] / [PlaceNearestPopup] và [PlaceCard].
class PlacesController extends ChangeNotifier {
  PlacesController() {
    Favorites.instance.load();
    Notes.instance.load();
    Favorites.instance.addListener(_rebuild);
    Notes.instance.addListener(_rebuild);
    SharedPreferences.getInstance().then((p) {
      final saved = p.getStringList(_prefKey);
      if (saved != null) {
        enabled = saved.toSet();
        _rebuild();
      }
    });
  }

  static const _prefKey = 'map_place_layers';
  static const categories = [PlaceCategory.favorites, PlaceCategory.notes, ...PlaceCategory.all];

  /// Phóng nhỏ hơn mức này thì không tìm (vùng quá rộng, tốn lượt tìm kiếm).
  static const minZoom = 13.0;

  Set<String> enabled = {'fuel', 'parking', 'rest_stop', 'favorites'};
  final loading = <String>{};
  final _results = <String, ({List<Place> items, LatLng center, int radius})>{};

  ({Place place, PlaceCategory category})? selected;

  /// Danh sách marker dựng sẵn — chỉ dựng lại khi dữ liệu / lựa chọn đổi, không dựng lại mỗi khung hình khi kéo bản đồ.
  List<Marker> markers = const [];
  bool _zoomed = true;

  Timer? _debounce;
  LatLng? _center;
  int _radius = 3000;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    Favorites.instance.removeListener(_rebuild);
    Notes.instance.removeListener(_rebuild);
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> toggle(String code) async {
    HapticFeedback.selectionClick();
    enabled.contains(code) ? enabled.remove(code) : enabled.add(code);
    if (selected != null && !enabled.contains(selected!.category.code)) selected = null;
    _rebuild();
    (await SharedPreferences.getInstance()).setStringList(_prefKey, enabled.toList());
    if (_center != null) _fetchAll(_center!, _radius);
  }

  void select(Place? p, [PlaceCategory? c]) {
    if (p == null && selected == null) return;
    if (p != null) HapticFeedback.selectionClick();
    selected = p == null ? null : (place: p, category: c!);
    _rebuild();
  }

  /// Bản đồ đổi khung nhìn: đứng yên 600 ms thì tìm quanh tâm (bán kính ≈ nửa đường chéo khung, 1–5 km).
  void onCamera(MapCamera camera) {
    final zoomed = camera.zoom >= minZoom;
    if (zoomed != _zoomed) {
      _zoomed = zoomed;
      // Đang trong lúc dựng khung hình: dựng lại marker ngay sau đó.
      scheduleMicrotask(_rebuild);
    }
    if (!zoomed) return;
    final b = camera.visibleBounds;
    final r = (const Distance().as(LengthUnit.Meter, b.southWest, b.northEast) / 2).clamp(1000, 5000).round();
    if (_center == camera.center && _radius == r) return;
    _center = camera.center;
    _radius = r;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), () => _fetchAll(camera.center, r));
  }

  /// Số địa điểm trong popup gần nhất.
  static const nearestLimit = 5;

  /// [limit] địa điểm gần [at] nhất của nhóm [c]: yêu thích / ghi chú đọc trên máy; nhóm khác dùng kết quả đã tìm nếu
  /// vẫn phủ quanh [at], không thì tìm qua máy chủ (mất mạng: bản lưu trên máy).
  Future<List<({Place place, double distance})>> nearest(PlaceCategory c, LatLng at, {int limit = nearestLimit}) async {
    final List<Place> items;
    if (c.isFavorites) {
      await Favorites.instance.load();
      items = Favorites.instance.items;
    } else if (c.isNotes) {
      await Notes.instance.load();
      items = [for (final n in Notes.instance.items) Place(id: n.id, name: n.text, address: n.street ?? '', lat: n.lat, lng: n.lng)];
    } else {
      final prev = _results[c.code];
      if (prev != null && prev.radius >= c.radius && const Distance().as(LengthUnit.Meter, prev.center, at) < prev.radius / 2) {
        items = prev.items;
      } else {
        try {
          items = await NavApi.instance.nearby(category: c.code, lat: at.latitude, lng: at.longitude, radius: c.radius);
        } catch (_) {
          final cached = await NearbyCache.instance.load(c.code, at.latitude, at.longitude);
          if (cached == null) rethrow;
          return _sorted(cached.items, at, limit);
        }
        _results[c.code] = (items: items, center: at, radius: c.radius);
        _rebuild();
      }
    }
    return _sorted(items, at, limit);
  }

  static List<({Place place, double distance})> _sorted(List<Place> items, LatLng at, int limit) {
    final out = [
      for (final p in items)
        if (p.hasLocation) (place: p, distance: LocationService.distance(at.latitude, at.longitude, p.lat!, p.lng!)),
    ]..sort((a, b) => a.distance.compareTo(b.distance));
    return out.take(limit).toList();
  }

  void _fetchAll(LatLng center, int radius) {
    for (final c in PlaceCategory.all) {
      if (!enabled.contains(c.code) || loading.contains(c.code)) continue;
      // Trạm dừng nghỉ thưa (cách nhau hàng chục km): tìm rộng hơn khung đang xem.
      final r = c.code == 'rest_stop' ? math.max(radius, 10000) : radius;
      final prev = _results[c.code];
      if (prev != null && prev.radius >= r && const Distance().as(LengthUnit.Meter, prev.center, center) < prev.radius / 2) continue;
      _fetch(c.code, center, r);
    }
  }

  Future<void> _fetch(String code, LatLng center, int radius) async {
    loading.add(code);
    _notify();
    try {
      final items = await NavApi.instance.nearby(category: code, lat: center.latitude, lng: center.longitude, radius: radius);
      _results[code] = (items: items, center: center, radius: radius);
    } catch (_) {
      // Mất mạng: dùng kết quả đã lưu trên máy (nếu có).
      final cached = await NearbyCache.instance.load(code, center.latitude, center.longitude);
      if (cached != null) _results[code] = (items: cached.items, center: center, radius: radius);
    } finally {
      loading.remove(code);
      _rebuild();
    }
  }

  void _rebuild() {
    final sel = selected?.place;
    bool isSel(Place p) => sel != null && p.lat == sel.lat && p.lng == sel.lng && p.name == sel.name;
    final out = <Marker>[];
    void add(Place p, PlaceCategory c) {
      if (!p.hasLocation) return;
      final s = isSel(p);
      out.add(
        Marker(
          key: ValueKey('${c.code}:${p.id}:${p.lat}:${p.lng}'),
          point: LatLng(p.lat!, p.lng!),
          width: s ? 48 : 32,
          height: s ? 48 : 32,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => select(p, c),
            child: PopIn(
              child: _PlaceDot(category: c, selected: s),
            ),
          ),
        ),
      );
    }

    if (_zoomed) {
      for (final c in PlaceCategory.all) {
        if (!enabled.contains(c.code)) continue;
        for (final p in _results[c.code]?.items ?? const <Place>[]) {
          add(p, c);
        }
      }
    }
    if (enabled.contains('favorites')) {
      for (final p in Favorites.instance.items) {
        add(p, PlaceCategory.favorites);
      }
    }
    if (enabled.contains('notes')) {
      for (final n in Notes.instance.items) {
        add(Place(id: n.id, name: n.text, address: n.street ?? '', lat: n.lat, lng: n.lng), PlaceCategory.notes);
      }
    }
    // Địa điểm đang chọn vẽ sau cùng (nằm trên).
    out.sort((a, b) => (a.width > 40 ? 1 : 0) - (b.width > 40 ? 1 : 0));
    markers = out;
    _notify();
  }
}

/// Icon địa điểm trên bản đồ. Đặt trong FlutterMap.
class PlacesMapLayer extends StatelessWidget {
  const PlacesMapLayer({super.key, required this.controller});

  final PlacesController controller;

  @override
  Widget build(BuildContext context) {
    controller.onCamera(MapCamera.of(context));
    return ListenableBuilder(
      listenable: controller,
      builder: (_, _) => MarkerLayer(markers: controller.markers),
    );
  }
}

class _PlaceDot extends StatelessWidget {
  const _PlaceDot({required this.category, required this.selected});

  final PlaceCategory category;
  final bool selected;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 220),
    curve: Curves.easeOutBack,
    decoration: BoxDecoration(
      color: category.color,
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white, width: selected ? 3.5 : 2.5),
      boxShadow: [
        BoxShadow(
          color: category.color.withValues(alpha: selected ? .55 : .25),
          blurRadius: selected ? 14 : 5,
          offset: const Offset(0, 2),
        ),
      ],
    ),
    child: Icon(category.icon, color: Colors.white, size: selected ? 24 : 17),
  );
}

/// Phóng nhẹ từ nhỏ ra khi marker mới xuất hiện (chỉ lần đầu).
class PopIn extends StatelessWidget {
  const PopIn({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: .4, end: 1),
    duration: const Duration(milliseconds: 260),
    curve: Curves.easeOutBack,
    builder: (_, v, c) => Transform.scale(
      scale: v,
      child: Opacity(opacity: ((v - .4) / .6).clamp(0, 1), child: c),
    ),
    child: child,
  );
}

/// Hàng icon nhóm địa điểm (yêu thích, ghi chú, cây xăng…) nổi trên bản đồ. Bấm một icon để xem các địa điểm gần nhất
/// của nhóm đó ([PlaceNearestPopup]). Chấm nhỏ dưới icon = nhóm đang hiện trên bản đồ.
class PlaceCategoryIcons extends StatelessWidget {
  const PlaceCategoryIcons({super.key, required this.controller, required this.onTap, this.open});

  final PlacesController controller;
  final ValueChanged<PlaceCategory> onTap;

  /// Nhóm đang mở popup.
  final String? open;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => Center(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Glass(
          borderRadius: BorderRadius.circular(26),
          padding: const EdgeInsets.all(4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final c in PlacesController.categories)
                _CategoryIcon(
                  category: c,
                  open: open == c.code,
                  onMap: controller.enabled.contains(c.code),
                  loading: controller.loading.contains(c.code),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onTap(c);
                  },
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _CategoryIcon extends StatelessWidget {
  const _CategoryIcon({required this.category, required this.open, required this.onMap, required this.loading, required this.onTap});

  final PlaceCategory category;
  final bool open;
  final bool onMap;
  final bool loading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: category.label,
    child: GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Stack(
          alignment: Alignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: open ? category.color : Colors.transparent,
                shape: BoxShape.circle,
                boxShadow: open
                    ? [BoxShadow(color: category.color.withValues(alpha: .45), blurRadius: 8, offset: const Offset(0, 2))]
                    : null,
              ),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 150),
                child: loading && !open
                    ? SizedBox(
                        key: const ValueKey('l'),
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: category.color),
                      )
                    : Icon(category.icon, key: ValueKey(open), size: 21, color: open ? Colors.white : category.color),
              ),
            ),
            if (onMap && !open)
              Positioned(
                bottom: 2,
                child: Container(
                  width: 4,
                  height: 4,
                  decoration: BoxDecoration(color: category.color, shape: BoxShape.circle),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Popup nổi trên bản đồ: [PlacesController.nearestLimit] địa điểm gần [origin] nhất của một nhóm, bật / tắt nhóm trên
/// bản đồ. Chạm một dòng → [onPick].
class PlaceNearestPopup extends StatefulWidget {
  const PlaceNearestPopup({
    super.key,
    required this.controller,
    required this.category,
    required this.origin,
    required this.onPick,
    required this.onClose,
  });

  final PlacesController controller;
  final PlaceCategory category;
  final LatLng origin;
  final void Function(Place place, PlaceCategory category) onPick;
  final VoidCallback onClose;

  @override
  State<PlaceNearestPopup> createState() => _PlaceNearestPopupState();
}

class _PlaceNearestPopupState extends State<PlaceNearestPopup> {
  late Future<List<({Place place, double distance})>> _future;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() => _future = widget.controller.nearest(widget.category, widget.origin);

  @override
  Widget build(BuildContext context) {
    final c = widget.category;
    return Glass(
      borderRadius: BorderRadius.circular(26),
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.label, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, height: 1.2)),
                    const Text('Gần bạn nhất', style: TextStyle(fontSize: 12, color: Color(0xFF6C6C70))),
                  ],
                ),
              ),
              const Text('Trên bản đồ', style: TextStyle(fontSize: 12.5, color: Color(0xFF3A3A3C))),
              ListenableBuilder(
                listenable: widget.controller,
                builder: (_, _) => Switch.adaptive(
                  value: widget.controller.enabled.contains(c.code),
                  activeTrackColor: c.color,
                  onChanged: (_) => widget.controller.toggle(c.code),
                ),
              ),
              IconButton(
                tooltip: 'Đóng',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded, color: Color(0xFF8E8E93)),
                onPressed: widget.onClose,
              ),
            ],
          ),
          const SizedBox(height: 4),
          FutureBuilder(
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4))),
                );
              }
              if (snap.hasError) {
                return _message(
                  'Không tải được. Kiểm tra kết nối mạng.',
                  action: TextButton(onPressed: () => setState(_load), child: const Text('Thử lại')),
                );
              }
              final items = snap.data!;
              if (items.isEmpty) {
                return _message(
                  c.isFavorites
                      ? 'Chưa có địa điểm yêu thích.'
                      : c.isNotes
                      ? 'Chưa có ghi chú.'
                      : 'Không có ${c.label.toLowerCase()} gần đây.',
                );
              }
              return Column(
                children: [
                  for (final (n, i) in items.indexed) ...[
                    if (n > 0) const Divider(height: 1, thickness: .5, indent: 50, endIndent: 8, color: Color(0x22000000)),
                    _row(i.place, i.distance),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _message(String text, {Widget? action}) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 14, 8, 10),
    child: Column(
      children: [
        Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFF6C6C70)),
        ),
        ?action,
      ],
    ),
  );

  Widget _row(Place p, double distance) {
    final c = widget.category;
    final dist = formatDistance(distance);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => widget.onPick(p, c),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 8, 8, 8),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: c.color, borderRadius: BorderRadius.circular(11)),
              child: Icon(c.icon, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, height: 1.25),
                  ),
                  if (p.address.isNotEmpty)
                    Text(
                      p.address,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0xFF6C6C70), fontSize: 12.5),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(
              dist,
              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()]),
            ),
          ],
        ),
      ),
    );
  }
}

/// Thẻ nổi ở đáy bản đồ cho địa điểm đang chọn: tên, khoảng cách, nút mở Google Maps / Vietmap.
class PlaceCard extends StatelessWidget {
  const PlaceCard({super.key, required this.controller});

  final PlacesController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final sel = controller.selected;
      return AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, a) => SlideTransition(
          position: Tween(begin: const Offset(0, .35), end: Offset.zero).animate(a),
          child: FadeTransition(opacity: a, child: child),
        ),
        child: sel == null ? const SizedBox.shrink() : _card(context, sel.place, sel.category),
      );
    },
  );

  Widget _card(BuildContext context, Place p, PlaceCategory c) {
    final pos = LocationService.last;
    final dist = pos == null ? null : LocationService.distance(pos.latitude, pos.longitude, p.lat!, p.lng!);
    Future<void> open(MapApp app) async {
      HapticFeedback.lightImpact();
      if (!await MapLauncher.open(p, app) && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Không tìm thấy app bản đồ nào trên máy.')));
      }
    }

    return Glass(
      key: ValueKey('${p.lat}:${p.lng}:${p.name}'),
      borderRadius: BorderRadius.circular(26),
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: c.color, borderRadius: BorderRadius.circular(13)),
                child: Icon(c.icon, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, height: 1.2),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [c.label, if (dist != null) formatDistance(dist), if (p.address.isNotEmpty) p.address].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0xFF6C6C70), fontSize: 13),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Đóng',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded, color: Color(0xFF8E8E93)),
                onPressed: () => controller.select(null),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => open(MapApp.google),
                    icon: const Icon(Icons.navigation_rounded, size: 20),
                    label: const Text('Google Maps'),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46), shape: const StadiumBorder()),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: () => open(MapApp.other),
                    icon: const Icon(Icons.map_rounded, size: 20),
                    label: const Text('Vietmap'),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46), shape: const StadiumBorder()),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
