import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../core/api.dart';
import '../core/custom_signs.dart';
import '../core/models.dart';
import '../screens/custom_signs_screen.dart' show signPreview;
import 'traffic_sign.dart';

/// Lớp biển báo đặt trong FlutterMap: biển OSM máy chủ đã lưu (tốc độ, cấm dừng đỗ, cấm vượt, tải trọng…),
/// camera tốc độ và biển bạn tự thêm / ẩn. Chỉ tải khi bản đồ phóng đủ to (≥ [minZoom]).
class SignMapLayer extends StatefulWidget {
  const SignMapLayer({super.key, this.onOsmTap, this.onCustomTap, this.statusTop = 8});

  final void Function(RoadMapMarker marker)? onOsmTap;
  final void Function(CustomSign sign)? onCustomTap;

  /// Khoảng cách từ mép trên tới dòng trạng thái.
  final double statusTop;

  static const minZoom = 14.0;

  /// Cạnh tối đa (độ) một lần tải — RoadMapService::MAX_SPAN.
  static const _maxSpan = 0.3;

  @override
  State<SignMapLayer> createState() => _SignMapLayerState();
}

typedef _Box = ({double south, double west, double north, double east});

class _SignMapLayerState extends State<SignMapLayer> {
  RoadMapData? _data;
  _Box? _loaded;
  _Box? _pending;
  bool _loading = false;
  String? _error;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    CustomSigns.instance.load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  static bool _inside(_Box a, _Box b) => a.south >= b.south && a.north <= b.north && a.west >= b.west && a.east <= b.east;

  /// Bản đồ đứng yên 400 ms thì tải khung đang xem (nới rộng ra để kéo nhẹ không phải tải lại).
  void _schedule(_Box view) {
    final loaded = _loaded;
    if (loaded != null && _inside(view, loaded) && _error == null) return;
    if (_pending == view) return;
    _pending = view;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () => _fetch(view));
  }

  Future<void> _fetch(_Box view) async {
    final h = view.north - view.south, w = view.east - view.west;
    final padY = math.min(h * .5, math.max(0, (SignMapLayer._maxSpan - h) / 2));
    final padX = math.min(w * .5, math.max(0, (SignMapLayer._maxSpan - w) / 2));
    double r(double v) => (v * 10000).roundToDouble() / 10000;
    final box = (south: r(view.south - padY), west: r(view.west - padX), north: r(view.north + padY), east: r(view.east + padX));
    setState(() => _loading = true);
    try {
      final data = await NavApi.instance.roadMap(south: box.south, west: box.west, north: box.north, east: box.east);
      if (!mounted) return;
      setState(() {
        _data = data;
        _loaded = box;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException && e.network ? 'Mất mạng — chưa tải được biển báo' : '$e');
    } finally {
      _pending = null;
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final zoomed = camera.zoom >= SignMapLayer.minZoom;
    if (zoomed) {
      final b = camera.visibleBounds;
      final view = (south: b.south, west: b.west, north: b.north, east: b.east);
      if (view.north - view.south <= SignMapLayer._maxSpan && view.east - view.west <= SignMapLayer._maxSpan) _schedule(view);
    }
    final data = _data;
    return ListenableBuilder(
      listenable: CustomSigns.instance,
      builder: (context, _) {
        final custom = CustomSigns.instance.items;
        return Stack(
          children: [
            MarkerLayer(
              markers: [
                if (zoomed && data != null) ...[
                  for (final c in data.cameras)
                    Marker(
                      point: LatLng(c.lat, c.lng),
                      width: 26,
                      height: 26,
                      child: Tooltip(
                        message: c.maxSpeed == null ? 'Camera tốc độ' : 'Camera tốc độ · ${c.maxSpeed} km/h',
                        child: _Bubble(
                          child: TrafficSign.fromRoadSign(const RoadSign(code: 'speed_camera', label: 'Camera'), size: 20)!,
                        ),
                      ),
                    ),
                  for (final m in data.markers) _osmMarker(m),
                ],
                for (final s in custom) _customMarker(s),
              ],
            ),
            Positioned(
              top: widget.statusTop,
              left: 0,
              right: 0,
              child: Center(child: _status(zoomed, data, custom.length)),
            ),
          ],
        );
      },
    );
  }

  Marker _osmMarker(RoadMapMarker m) {
    final icons = <Widget>[
      if (m.maxSpeed != null) TrafficSign.maxSpeed(m.maxSpeed!, size: 24),
      if (m.minSpeed != null) TrafficSign.minSpeed(m.minSpeed!, size: 24),
      if (m.stopping != null && m.stopping != 'allowed') TrafficSign.stopping(m.stopping!, size: 24),
      for (final s in m.signs) ?TrafficSign.fromRoadSign(s, size: 24),
    ].take(3).toList();
    final arrow = m.bearing != null;
    return Marker(
      point: LatLng(m.lat, m.lng),
      width: icons.length * 26 + 8 + (arrow ? 16 : 0),
      height: 32,
      child: GestureDetector(
        onTap: widget.onOsmTap == null ? null : () => widget.onOsmTap!(m),
        child: _Bubble(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (arrow)
                Transform.rotate(
                  angle: m.bearing! * math.pi / 180,
                  child: const Icon(Icons.navigation_rounded, size: 14, color: Color(0xFF3A3A3C)),
                ),
              for (final i in icons) Padding(padding: const EdgeInsets.symmetric(horizontal: 1), child: i),
            ],
          ),
        ),
      ),
    );
  }

  Marker _customMarker(CustomSign s) => Marker(
    point: LatLng(s.lat, s.lng),
    width: 40,
    height: 40,
    child: GestureDetector(
      onTap: widget.onCustomTap == null ? null : () => widget.onCustomTap!(s),
      child: Tooltip(
        message: '${s.hides ? 'Ẩn: ${signType(s.code).label}' : s.label} (biển của bạn)',
        child: Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFF007AFF), width: 2.5),
            boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 4, offset: Offset(0, 1))],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Opacity(opacity: s.hides ? .35 : 1, child: signPreview(s.code, s.value, size: 28)),
              if (s.hides) const Icon(Icons.block_rounded, color: Color(0xFFFF3B30), size: 30),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _status(bool zoomed, RoadMapData? data, int custom) {
    final String text;
    IconData icon = Icons.traffic_rounded;
    if (!zoomed) {
      text = 'Phóng to để xem biển báo đã lưu';
      icon = Icons.zoom_in_rounded;
    } else if (_error != null) {
      text = _error!;
      icon = Icons.cloud_off_rounded;
    } else if (data == null) {
      text = 'Đang tải biển báo…';
    } else {
      final missing = data.tilesTotal - data.tilesSaved;
      text = [
        '${data.markers.length} điểm biển OSM',
        if (data.cameras.isNotEmpty) '${data.cameras.length} camera',
        if (custom > 0) '$custom biển của bạn',
        if (missing > 0) '$missing/${data.tilesTotal} ô chưa có dữ liệu',
        if (data.truncated) 'quá nhiều — phóng to thêm',
      ].join(' · ');
    }
    return IgnorePointer(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 12),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .92),
          borderRadius: BorderRadius.circular(16),
          boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 6, offset: Offset(0, 2))],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_loading)
              const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
            else
              Icon(icon, size: 16, color: const Color(0xFF3A3A3C)),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                text,
                style: const TextStyle(fontSize: 12.5, color: Color(0xFF1C1C1E)),
                maxLines: 2,
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(2),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(8),
      boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 4, offset: Offset(0, 1))],
    ),
    child: child,
  );
}
