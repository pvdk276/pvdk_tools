import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../core/api.dart';
import '../core/custom_signs.dart';
import '../core/models.dart';
import '../screens/custom_signs_screen.dart' show signPreview;
import 'places_map_layer.dart' show PopIn;
import 'traffic_sign.dart';

/// Trạng thái lớp biển báo (để màn hình tự hiển thị ở thanh trên cùng).
typedef SignLayerStatus = ({String text, IconData icon, bool loading});

/// Lớp biển báo đặt trong FlutterMap: biển OSM máy chủ đã lưu (tốc độ, cấm dừng đỗ, cấm vượt, tải trọng…),
/// camera tốc độ và biển bạn tự thêm / ẩn. Chỉ tải khi bản đồ phóng đủ to (≥ [minZoom]).
/// Marker được dựng sẵn khi dữ liệu đổi — kéo / phóng bản đồ không phải dựng lại.
class SignMapLayer extends StatefulWidget {
  const SignMapLayer({super.key, this.onOsmTap, this.onCustomTap, this.statusTop = 8, this.status, this.showDisabled = false});

  /// Bản đồ sửa biển: biển OSM bị biển của bạn vô hiệu (conflict / ẩn) vẫn hiện, dạng xám. Bản đồ khác: bỏ hẳn.
  final bool showDisabled;

  final void Function(RoadMapMarker marker)? onOsmTap;
  final void Function(CustomSign sign)? onCustomTap;

  /// Khoảng cách từ mép trên tới dòng trạng thái (khi lớp tự vẽ trạng thái).
  final double statusTop;

  /// Có thì lớp ghi trạng thái vào đây thay vì tự vẽ.
  final ValueNotifier<SignLayerStatus?>? status;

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
  bool _zoomed = false;
  String? _error;
  Timer? _debounce;
  List<Marker> _markers = const [];
  SignLayerStatus? _status;

  @override
  void initState() {
    super.initState();
    CustomSigns.instance.load();
    CustomSigns.instance.addListener(_refresh);
    _rebuild();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    CustomSigns.instance.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(_rebuild);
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
    setState(() {
      _loading = true;
      _updateStatus();
    });
    try {
      final data = await NavApi.instance.roadMap(south: box.south, west: box.west, north: box.north, east: box.east);
      if (!mounted) return;
      _data = data;
      _loaded = box;
      _error = null;
    } catch (e) {
      _error = e is ApiException && e.network ? 'Mất mạng — chưa tải được biển báo' : '$e';
    } finally {
      _pending = null;
      _loading = false;
      if (mounted) setState(_rebuild);
    }
  }

  /// Dựng lại danh sách marker + trạng thái (chỉ khi dữ liệu / mức phóng đổi).
  void _rebuild() {
    final data = _data;
    _markers = [
      if (_zoomed && data != null) ...[
        for (final c in data.cameras)
          Marker(
            key: ValueKey('cam:${c.lat}:${c.lng}'),
            point: LatLng(c.lat, c.lng),
            width: 26,
            height: 26,
            child: PopIn(
              child: _Bubble(
                child: TrafficSign.fromRoadSign(const RoadSign(code: 'speed_camera', label: 'Camera'), size: 20)!,
              ),
            ),
          ),
        for (final m in data.markers) ?_osmMarker(m),
      ],
      for (final s in CustomSigns.instance.items) _customMarker(s),
    ];
    _updateStatus();
  }

  void _updateStatus() {
    final data = _data;
    final custom = CustomSigns.instance.items.length;
    final String text;
    var icon = Icons.traffic_rounded;
    if (!_zoomed) {
      text = 'Phóng to để xem biển báo';
      icon = Icons.zoom_in_rounded;
    } else if (_error != null) {
      text = _error!;
      icon = Icons.cloud_off_rounded;
    } else if (data == null) {
      text = 'Đang tải biển báo…';
    } else {
      final missing = data.tilesTotal - data.tilesSaved;
      text = [
        '${data.markers.length} biển',
        if (data.cameras.isNotEmpty) '${data.cameras.length} camera',
        if (custom > 0) '$custom của bạn',
        if (missing > 0) '$missing ô chưa có dữ liệu',
        if (data.truncated) 'phóng to để xem hết',
      ].join(' · ');
    }
    _status = (text: text, icon: icon, loading: _loading);
    final notifier = widget.status;
    if (notifier != null && notifier.value != _status) {
      // Có thể đang trong lúc dựng khung hình → báo sau.
      final v = _status;
      scheduleMicrotask(() => notifier.value = v);
    }
  }

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final zoomed = camera.zoom >= SignMapLayer.minZoom;
    if (zoomed != _zoomed) {
      _zoomed = zoomed;
      scheduleMicrotask(_refresh);
    }
    if (zoomed) {
      final b = camera.visibleBounds;
      final view = (south: b.south, west: b.west, north: b.north, east: b.east);
      if (view.north - view.south <= SignMapLayer._maxSpan && view.east - view.west <= SignMapLayer._maxSpan) _schedule(view);
    }
    final layer = MarkerLayer(markers: _markers);
    if (widget.status != null || _status == null) return layer;
    return Stack(
      children: [
        layer,
        Positioned(
          top: widget.statusTop,
          left: 0,
          right: 0,
          child: Center(child: _pill(_status!)),
        ),
      ],
    );
  }

  /// null khi mọi biển của điểm này đã bị vô hiệu và bản đồ không hiện biển vô hiệu.
  Marker? _osmMarker(RoadMapMarker m) {
    final all = <(Widget, String, String?)>[
      if (m.maxSpeed != null) (TrafficSign.maxSpeed(m.maxSpeed!, size: 24), 'max_speed', '${m.maxSpeed}'),
      if (m.minSpeed != null) (TrafficSign.minSpeed(m.minSpeed!, size: 24), 'min_speed', '${m.minSpeed}'),
      if (m.stopping != null && m.stopping != 'allowed') (TrafficSign.stopping(m.stopping!, size: 24), m.stopping!, null),
      for (final s in m.signs)
        if (TrafficSign.fromRoadSign(s, size: 24) case final w?) (w, s.code, s.value),
    ];
    final cs = CustomSigns.instance;
    final icons = <Widget>[
      for (final (w, code, value) in all)
        if (!cs.disablesOsm(m.lat, m.lng, m.bearing, m.street, code, value)) w else if (widget.showDisabled) DisabledSign(child: w),
    ].take(3).toList();
    if (icons.isEmpty) return null;
    final arrow = m.bearing != null;
    return Marker(
      key: ValueKey('osm:${m.lat}:${m.lng}'),
      point: LatLng(m.lat, m.lng),
      width: icons.length * 26 + 8 + (arrow ? 16 : 0),
      height: 32,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onOsmTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                widget.onOsmTap!(m);
              },
        child: PopIn(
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
      ),
    );
  }

  Marker _customMarker(CustomSign s) => Marker(
    key: ValueKey('custom:${s.id}:${s.updatedAt.millisecondsSinceEpoch}'),
    point: LatLng(s.lat, s.lng),
    width: 40,
    height: 40,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onCustomTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              widget.onCustomTap!(s);
            },
      child: PopIn(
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

  Widget _pill(SignLayerStatus st) {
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
            if (st.loading)
              const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
            else
              Icon(st.icon, size: 16, color: const Color(0xFF3A3A3C)),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                st.text,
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
