import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../core/api.dart';
import '../core/custom_signs.dart';
import '../core/format.dart';
import '../core/location.dart';
import '../core/models.dart';
import '../core/road_tracker.dart';
import '../screens/custom_signs_screen.dart' show signPreview;
import 'places_map_layer.dart';
import 'traffic_sign.dart';

/// Một dòng trong danh sách gần nhất: địa điểm (theo nhóm, yêu thích, ghi chú) hoặc biển báo.
class _Item {
  _Item({
    required this.key,
    required this.title,
    required this.subtitle,
    required this.lat,
    required this.lng,
    required this.leading,
    this.place,
    this.category,
    this.osm,
    this.custom,
  });

  final String key;
  final String title;
  final String subtitle;
  final double lat;
  final double lng;
  final Widget leading;
  final Place? place;
  final PlaceCategory? category;
  final RoadMapMarker? osm;
  final CustomSign? custom;

  bool get isSign => osm != null || custom != null || place == null;
  double distance = 0;
}

/// Danh sách mọi thứ quanh xe — cây xăng, bãi đỗ, nhà hàng, cửa hàng, dừng nghỉ, yêu thích, ghi chú (theo nhóm đang
/// bật) và tối đa [maxSigns] biển báo — sắp theo gần nhất, tự cập nhật khi vị trí đổi. Đi xa thì tự tìm lại.
class NearbyList extends StatefulWidget {
  const NearbyList({super.key, required this.places, this.onOsmTap, this.onCustomTap, this.padding = EdgeInsets.zero});

  final PlacesController places;
  final void Function(RoadMapMarker marker)? onOsmTap;
  final void Function(CustomSign sign)? onCustomTap;
  final EdgeInsets padding;

  static const maxSigns = 2;

  @override
  State<NearbyList> createState() => _NearbyListState();
}

class _NearbyListState extends State<NearbyList> {
  LatLng? _pos;
  RoadMapData? _signs;
  LatLng? _signsAt;
  bool _signsLoading = false;

  @override
  void initState() {
    super.initState();
    RoadTracker.instance.addListener(_onPosition);
    CustomSigns.instance.load();
    _onPosition();
    // Chưa có vị trí (bộ theo dõi đường chưa chạy): xin một lần.
    if (_pos == null) {
      LocationService.current().then((_) => _onPosition(), onError: (_) {});
    }
  }

  @override
  void dispose() {
    RoadTracker.instance.removeListener(_onPosition);
    super.dispose();
  }

  void _onPosition() {
    final p = RoadTracker.instance.position ?? LocationService.last;
    if (p == null || !mounted) return;
    final pos = LatLng(p.latitude, p.longitude);
    if (pos == _pos) return;
    setState(() => _pos = pos);
    widget.places.lookAround(pos);
    final at = _signsAt;
    if (!_signsLoading && (at == null || const Distance().as(LengthUnit.Meter, at, pos) > 400)) _loadSigns(pos);
  }

  /// Biển báo máy chủ đã lưu trong ~1,5 km quanh xe.
  Future<void> _loadSigns(LatLng pos) async {
    _signsLoading = true;
    const d = 0.0135;
    try {
      final data = await NavApi.instance.roadMap(
        south: pos.latitude - d,
        west: pos.longitude - d,
        north: pos.latitude + d,
        east: pos.longitude + d,
      );
      if (mounted) setState(() => _signs = data);
    } catch (_) {
      // Không có biển thì danh sách vẫn có địa điểm.
    } finally {
      _signsLoading = false;
      _signsAt = pos;
    }
  }

  List<_Item> _items() {
    final pos = _pos;
    final out = <_Item>[];
    for (final (:place, :category) in widget.places.places) {
      out.add(
        _Item(
          key: '${category.code}:${place.id}:${place.lat}:${place.lng}',
          title: place.name,
          subtitle: [category.label, if (place.address.isNotEmpty) place.address].join(' · '),
          lat: place.lat!,
          lng: place.lng!,
          leading: _dot(category),
          place: place,
          category: category,
        ),
      );
    }
    final signs = <_Item>[];
    for (final m in _signs?.markers ?? const <RoadMapMarker>[]) {
      final main = [
        if (m.maxSpeed != null) ('Tối đa ${m.maxSpeed} km/h', TrafficSign.maxSpeed(m.maxSpeed!, size: 36)),
        if (m.minSpeed != null) ('Tối thiểu ${m.minSpeed} km/h', TrafficSign.minSpeed(m.minSpeed!, size: 36)),
        if (m.stopping != null && m.stopping != 'allowed')
          (m.stopping == 'no_stopping' ? 'Cấm dừng, đỗ' : 'Cấm đỗ', TrafficSign.stopping(m.stopping!, size: 36)),
        for (final s in m.signs)
          if (TrafficSign.fromRoadSign(s, size: 36) case final w?) (s.label, w),
      ];
      if (main.isEmpty) continue;
      signs.add(
        _Item(
          key: 'osm:${m.lat}:${m.lng}',
          title: main.map((x) => x.$1).join(' · '),
          subtitle: m.street ?? 'Biển báo',
          lat: m.lat,
          lng: m.lng,
          leading: main.first.$2,
          osm: m,
        ),
      );
    }
    for (final c in _signs?.cameras ?? const []) {
      signs.add(
        _Item(
          key: 'cam:${c.lat}:${c.lng}',
          title: c.maxSpeed == null ? 'Camera tốc độ' : 'Camera tốc độ · ${c.maxSpeed} km/h',
          subtitle: 'Camera',
          lat: c.lat,
          lng: c.lng,
          leading: TrafficSign.fromRoadSign(const RoadSign(code: 'speed_camera', label: 'Camera'), size: 36)!,
        ),
      );
    }
    for (final s in CustomSigns.instance.items) {
      signs.add(
        _Item(
          key: 'custom:${s.id}',
          title: s.hides ? 'Ẩn: ${signType(s.code).label}' : s.label,
          subtitle: '${s.street ?? 'Biển của bạn'} · của bạn',
          lat: s.lat,
          lng: s.lng,
          leading: SizedBox(width: 36, height: 36, child: FittedBox(child: signPreview(s.code, s.value, size: 36))),
          custom: s,
        ),
      );
    }
    if (pos != null) {
      for (final i in [...out, ...signs]) {
        i.distance = Geolocator.distanceBetween(pos.latitude, pos.longitude, i.lat, i.lng);
      }
    }
    signs.sort((a, b) => a.distance.compareTo(b.distance));
    // Biển báo tối đa 2 dòng (gần nhất), còn lại dành cho địa điểm.
    final all = [...out, ...signs.where((s) => s.distance < 2000).take(NearbyList.maxSigns)]
      ..sort((a, b) => a.distance.compareTo(b.distance));
    return all.take(40).toList();
  }

  static Widget _dot(PlaceCategory c) => Container(
    width: 36,
    height: 36,
    decoration: BoxDecoration(color: c.color, borderRadius: BorderRadius.circular(11)),
    child: Icon(c.icon, color: Colors.white, size: 20),
  );

  void _tap(_Item i) {
    HapticFeedback.selectionClick();
    if (i.place != null) return widget.places.select(i.place, i.category);
    if (i.osm != null) return widget.onOsmTap?.call(i.osm!);
    if (i.custom != null) return widget.onCustomTap?.call(i.custom!);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([widget.places, CustomSigns.instance, RoadTracker.instance]),
      builder: (context, _) {
        final items = _items();
        final loading = widget.places.loading.isNotEmpty || _signsLoading;
        return ListView(
          padding: widget.padding,
          children: [
            _RoadHeader(),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
              child: Row(
                children: [
                  Text(
                    'GẦN NHẤT',
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.5, fontWeight: FontWeight.w600, letterSpacing: .4),
                  ),
                  const Spacer(),
                  if (loading) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                ],
              ),
            ),
            if (_pos == null)
              const _Empty(icon: Icons.location_searching_rounded, text: 'Đang lấy vị trí…')
            else if (items.isEmpty && !loading)
              const _Empty(icon: Icons.travel_explore_rounded, text: 'Chưa có gì quanh đây.\nBật thêm nhóm ở hàng nút phía trên.')
            else
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(color: cs.surfaceContainerLowest, borderRadius: BorderRadius.circular(20)),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final (n, i) in items.indexed) ...[
                      if (n > 0) Divider(height: 1, thickness: .5, indent: 66, color: cs.outlineVariant.withValues(alpha: .6)),
                      _Row(key: ValueKey(i.key), item: i, onTap: () => _tap(i)),
                    ],
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({super.key, required this.item, required this.onTap});

  final _Item item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dist = formatDistance(item.distance);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
        child: Row(
          children: [
            SizedBox(width: 40, child: Center(child: item.leading)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, height: 1.25),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            // Khoảng cách đổi khi xe chạy: chuyển mượt.
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: Text(
                dist,
                key: ValueKey(dist),
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()]),
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant.withValues(alpha: .5)),
          ],
        ),
      ),
    );
  }
}

/// Thẻ đầu danh sách: đoạn đường đang đi, tốc độ, các biển đang áp dụng.
class _RoadHeader extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = RoadTracker.instance;
    final info = t.info;
    final speed = t.speedKmh;
    final signs = <Widget>[
      if (info?.maxSpeed != null) TrafficSign.maxSpeed(info!.maxSpeed!, size: 38),
      if (info?.minSpeed != null) TrafficSign.minSpeed(info!.minSpeed!, size: 38),
      if (info?.stopping != null) TrafficSign.stopping(info!.stopping!, size: 38),
      ...?info?.signs.map((x) => TrafficSign.fromRoadSign(x, size: 38)).nonNulls,
    ];
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(color: cs.surfaceContainerLowest, borderRadius: BorderRadius.circular(20)),
      child: Row(
        children: [
          SizedBox(
            width: 54,
            child: Column(
              children: [
                Text(
                  speed == null ? '–' : '${speed.round()}',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    height: 1.05,
                    color: t.exceeding ? const Color(0xFFFF3B30) : cs.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text('km/h', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ĐANG ĐI',
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11.5, fontWeight: FontWeight.w600, letterSpacing: .4),
                ),
                Text(
                  [
                    info?.street ?? (t.position == null ? 'Đang chờ vị trí…' : 'Đường chưa có tên'),
                    if (info?.ref != null && info!.ref != info.street) info.ref,
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, height: 1.2),
                ),
                if (signs.isEmpty && info != null)
                  Text('Chưa có dữ liệu biển báo cho đoạn này', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
              ],
            ),
          ),
          for (final s in signs.take(3)) Padding(padding: const EdgeInsets.only(left: 6), child: s),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 36, 32, 36),
      child: Column(
        children: [
          Icon(icon, size: 40, color: cs.onSurfaceVariant.withValues(alpha: .6)),
          const SizedBox(height: 10),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
