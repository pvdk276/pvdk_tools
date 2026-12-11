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
/// Dùng chung cho [PlacesMapLayer] (icon trên bản đồ), [PlaceFilterChips] (bật / tắt nhóm) và [PlaceCard].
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

  /// Chế độ danh sách: tìm quanh vị trí xe (bán kính 3 km). Chỉ gọi mạng khi xe đi xa hơn nửa bán kính lần trước.
  void lookAround(LatLng center) {
    _center = center;
    _radius = 3000;
    _fetchAll(center, 3000);
  }

  /// Địa điểm của các nhóm đang bật (kể cả yêu thích, ghi chú) — cho danh sách gần nhất.
  List<({Place place, PlaceCategory category})> get places => [
    for (final c in PlaceCategory.all)
      if (enabled.contains(c.code))
        for (final p in _results[c.code]?.items ?? const <Place>[])
          if (p.hasLocation) (place: p, category: c),
    if (enabled.contains('favorites'))
      for (final p in Favorites.instance.items)
        if (p.hasLocation) (place: p, category: PlaceCategory.favorites),
    if (enabled.contains('notes'))
      for (final n in Notes.instance.items)
        (place: Place(id: n.id, name: n.text, address: n.street ?? '', lat: n.lat, lng: n.lng), category: PlaceCategory.notes),
  ];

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

/// Hàng nút bật / tắt nhóm địa điểm, nổi trên bản đồ.
class PlaceFilterChips extends StatelessWidget {
  const PlaceFilterChips({super.key, required this.controller});

  final PlacesController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => SizedBox(
      height: 40,
      child: ShaderMask(
        // Mờ dần ở hai mép để thấy là cuộn được.
        shaderCallback: (r) => const LinearGradient(
          colors: [Colors.transparent, Colors.black, Colors.black, Colors.transparent],
          stops: [0, .03, .94, 1],
        ).createShader(r),
        blendMode: BlendMode.dstIn,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: [
            for (final c in PlacesController.categories) ...[
              _Chip(
                category: c,
                on: controller.enabled.contains(c.code),
                loading: controller.loading.contains(c.code),
                onTap: () => controller.toggle(c.code),
              ),
              const SizedBox(width: 6),
            ],
          ],
        ),
      ),
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip({required this.category, required this.on, required this.loading, required this.onTap});

  final PlaceCategory category;
  final bool on;
  final bool loading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = on ? Colors.white : const Color(0xFF1C1C1E);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: on ? category.color : Colors.white.withValues(alpha: .92),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: on ? Colors.white.withValues(alpha: .35) : Colors.white, width: 1),
          boxShadow: const [BoxShadow(color: Color(0x1F000000), blurRadius: 8, offset: Offset(0, 2))],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 150),
              child: loading
                  ? SizedBox(
                      key: const ValueKey('l'),
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: fg),
                    )
                  : Icon(category.icon, key: ValueKey(on), size: 18, color: on ? Colors.white : category.color),
            ),
            const SizedBox(width: 6),
            Text(
              category.short,
              style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 13.5),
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
