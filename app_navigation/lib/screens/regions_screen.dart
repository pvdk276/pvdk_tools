import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/auth.dart';
import '../core/location.dart';
import '../core/models.dart';
import '../core/road_area.dart';
import '../widgets/common.dart';
import '../widgets/sign_map_layer.dart';
import 'login_screen.dart';
import 'region_stats_screen.dart';

/// Vùng bản đồ đã chọn lưu: máy chủ tải sẵn dữ liệu đường (biển báo, tốc độ, camera) cho cả vùng để vẫn có
/// thông tin khi OpenStreetMap lỗi; app tải về máy để dùng khi mất mạng.
class RegionsScreen extends StatefulWidget {
  const RegionsScreen({super.key});

  @override
  State<RegionsScreen> createState() => _RegionsScreenState();
}

class _RegionsScreenState extends State<RegionsScreen> {
  List<RoadRegion>? _items;
  String? _error;
  Timer? _poll;

  /// Đang tải về máy: id vùng → (đã xong, tổng).
  final _downloads = <int, (int, int)>{};

  @override
  void initState() {
    super.initState();
    if (Auth.instance.loggedIn) _load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final items = await NavApi.instance.regions();
      if (!mounted) return;
      setState(() {
        _items = items;
        _error = null;
      });
      // Còn vùng máy chủ đang tải: cập nhật tiến độ mỗi 5 giây.
      _poll?.cancel();
      if (items.any((r) => !r.done)) _poll = Timer(const Duration(seconds: 5), _load);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _add() async {
    final region = await Navigator.push<RoadRegion>(
      context,
      MaterialPageRoute(builder: (_) => RegionPickScreen(existing: _items ?? const [])),
    );
    if (region != null) _load();
  }

  Future<void> _download(RoadRegion r) async {
    setState(() => _downloads[r.id] = (0, r.tilesDone));
    try {
      final n = await RoadArea.instance.downloadRegion(r, (done, total) {
        if (mounted) setState(() => _downloads[r.id] = (done, total));
      });
      _snack('Đã tải "${r.name}" về máy: $n ô. Dùng được cả khi mất mạng.');
    } catch (e) {
      _snack('Tải về máy lỗi: $e');
    } finally {
      if (mounted) setState(() => _downloads.remove(r.id));
    }
  }

  Future<void> _refresh(RoadRegion r) async {
    try {
      await NavApi.instance.refreshRegion(r.id);
      _load();
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _delete(RoadRegion r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Xóa vùng "${r.name}"?'),
        content: const Text('Dữ liệu đường đã tải về máy vẫn giữ (xóa trong Cài đặt → Xóa dữ liệu đã tải).'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Xóa', style: TextStyle(color: Color(0xFFFF3B30))),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await NavApi.instance.deleteRegion(r.id);
      _load();
    } catch (e) {
      _snack('$e');
    }
  }

  void _stats(RoadRegion r) => Navigator.push(context, MaterialPageRoute(builder: (_) => RegionStatsScreen(region: r)));

  void _snack(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Vùng bản đồ đã lưu')),
      floatingActionButton: Auth.instance.loggedIn
          ? FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.add_location_alt_rounded), label: const Text('Chọn vùng'))
          : null,
      body: !Auth.instance.loggedIn
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const MessageView(
                    icon: Icons.lock_outline_rounded,
                    message: 'Vùng bản đồ được lưu theo tài khoản trên máy chủ — hãy đăng nhập.',
                  ),
                  FilledButton(
                    onPressed: () async {
                      await Navigator.push(context, MaterialPageRoute(builder: (_) => const LoginScreen(canSkip: false)));
                      if (mounted && Auth.instance.loggedIn) {
                        setState(() {});
                        _load();
                      }
                    },
                    child: const Text('Đăng nhập'),
                  ),
                ],
              ),
            )
          : _error != null && _items == null
          ? Center(
              child: MessageView(icon: Icons.cloud_off_rounded, message: _error!, onRetry: _load),
            )
          : _items == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
                    child: Text(
                      'Chọn một vùng trên bản đồ: máy chủ tải sẵn tên đường, biển tốc độ, dừng đỗ, camera của các đường chính '
                      'trong vùng (chạy nền, vài phút). Sau đó "Tải về máy" để dùng cả khi mất mạng.',
                      style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
                    ),
                  ),
                  if (_items!.isEmpty)
                    const MessageView(icon: Icons.map_outlined, message: 'Chưa có vùng nào. Bấm "Chọn vùng" để chọn trên bản đồ.')
                  else
                    SectionCard(children: [for (final r in _items!) _tile(r, cs)]),
                ],
              ),
            ),
    );
  }

  Widget _tile(RoadRegion r, ColorScheme cs) {
    final dl = _downloads[r.id];
    final km = '${_km(r.north - r.south, 0)} × ${_km(r.east - r.west, (r.north + r.south) / 2)} km';
    final status = switch (r.status) {
      _ when dl != null => 'Đang tải về máy ${dl.$1} / ${dl.$2} ô…',
      'done' => 'Đã lưu trên máy chủ · ${r.tilesTotal} ô${r.finishedAt != null ? ' · ${_date(r.finishedAt!)}' : ''}',
      'running' => 'Máy chủ đang tải ${r.tilesDone} / ${r.tilesTotal} ô…',
      _ => 'Đang chờ máy chủ tải ${r.tilesTotal} ô…',
    };
    return ListTile(
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: (r.done ? const Color(0xFF34C759) : const Color(0xFF007AFF)).withValues(alpha: .15),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          r.done ? Icons.check_circle_rounded : Icons.cloud_download_rounded,
          color: r.done ? const Color(0xFF34C759) : const Color(0xFF007AFF),
        ),
      ),
      title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$km · $status'),
          if (r.error != null) Text(r.error!, style: const TextStyle(color: Color(0xFFFF9500))),
          if (dl != null || !r.done)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: LinearProgressIndicator(
                value: dl != null ? (dl.$2 == 0 ? null : dl.$1 / dl.$2) : r.progress,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
        ],
      ),
      trailing: PopupMenuButton<String>(
        enabled: dl == null,
        onSelected: (v) => switch (v) {
          'stats' => _stats(r),
          'download' => _download(r),
          'refresh' => _refresh(r),
          'map' => launchUrl(
            Uri.parse('https://www.openstreetmap.org/?minlon=${r.west}&minlat=${r.south}&maxlon=${r.east}&maxlat=${r.north}'),
            mode: LaunchMode.externalApplication,
          ),
          _ => _delete(r),
        },
        itemBuilder: (_) => [
          const PopupMenuItem(
            value: 'stats',
            child: ListTile(leading: Icon(Icons.bar_chart_rounded), title: Text('Thống kê dữ liệu')),
          ),
          PopupMenuItem(
            value: 'download',
            enabled: r.tilesDone > 0,
            child: const ListTile(leading: Icon(Icons.download_rounded), title: Text('Tải về máy')),
          ),
          const PopupMenuItem(
            value: 'refresh',
            child: ListTile(leading: Icon(Icons.refresh_rounded), title: Text('Cập nhật lại từ OSM')),
          ),
          const PopupMenuItem(
            value: 'map',
            child: ListTile(leading: Icon(Icons.map_rounded), title: Text('Xem trên bản đồ')),
          ),
          const PopupMenuItem(
            value: 'delete',
            child: ListTile(
              leading: Icon(Icons.delete_outline_rounded, color: Color(0xFFFF3B30)),
              title: Text('Xóa vùng'),
            ),
          ),
        ],
      ),
      onTap: () => _stats(r),
    );
  }

  static String _date(DateTime d) => '${d.day}/${d.month}/${d.year}';
}

/// Cạnh (độ) → km. [lat] = vĩ độ giữa khi tính theo kinh độ (0 khi là cạnh theo vĩ độ).
String _km(double deg, double lat) {
  final km = lat == 0 ? deg * 110.54 : deg * 111.32 * math.cos(lat * math.pi / 180);
  return km >= 10 ? km.toStringAsFixed(0) : km.toStringAsFixed(1);
}

/// Chọn vùng trên bản đồ: phần nằm trong khung là vùng sẽ lưu. Phóng to / thu nhỏ để chỉnh kích thước.
class RegionPickScreen extends StatefulWidget {
  const RegionPickScreen({super.key, this.existing = const []});

  /// Vùng đã lưu — vẽ mờ trên bản đồ để không chọn trùng.
  final List<RoadRegion> existing;

  @override
  State<RegionPickScreen> createState() => _RegionPickScreenState();
}

class _RegionPickScreenState extends State<RegionPickScreen> {
  /// Cạnh tối đa của vùng (độ) — RoadRegionService::MAX_SPAN.
  static const _maxSpan = 1.0;
  static const _inset = 28.0;

  final _map = MapController();
  Size? _size;
  ({double south, double west, double north, double east})? _box;
  bool _saving = false;

  LatLng get _start {
    final p = LocationService.last;
    return p != null ? LatLng(p.latitude, p.longitude) : const LatLng(21.0285, 105.8542);
  }

  void _update(MapCamera camera) {
    final size = _size;
    if (size == null) return;
    final a = camera.screenOffsetToLatLng(const Offset(_inset, _inset));
    final b = camera.screenOffsetToLatLng(Offset(size.width - _inset, size.height - _inset));
    final box = (
      south: math.min(a.latitude, b.latitude),
      west: math.min(a.longitude, b.longitude),
      north: math.max(a.latitude, b.latitude),
      east: math.max(a.longitude, b.longitude),
    );
    if (box != _box) setState(() => _box = box);
  }

  bool get _tooBig => _box != null && (_box!.north - _box!.south > _maxSpan || _box!.east - _box!.west > _maxSpan);

  /// Số ô ~2,2 km máy chủ sẽ tải.
  int get _tiles {
    final b = _box!;
    const t = 0.02;
    return (((b.north / t).floor() - (b.south / t).floor() + 1) * ((b.east / t).floor() - (b.west / t).floor() + 1));
  }

  Future<void> _save() async {
    final b = _box;
    if (b == null || _tooBig) return;
    final now = DateTime.now();
    final ctrl = TextEditingController(text: 'Vùng ${now.day}/${now.month} ${now.hour}:${now.minute.toString().padLeft(2, '0')}');
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Tên vùng'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 100,
          decoration: const InputDecoration(hintText: 'Vd: Hà Nội, Đèo Hải Vân'),
          onSubmitted: (v) => Navigator.pop(c, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: const Text('Lưu')),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    setState(() => _saving = true);
    try {
      double r(double v) => (v * 100000).roundToDouble() / 100000;
      final region = await NavApi.instance.createRegion(
        name.trim(),
        south: r(b.south),
        west: r(b.west),
        north: r(b.north),
        east: r(b.east),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Đã lưu vùng. Máy chủ đang tải dữ liệu đường…')));
        Navigator.pop(context, region);
      }
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final b = _box;
    final frameColor = _tooBig ? const Color(0xFFFF3B30) : const Color(0xFF007AFF);
    return Scaffold(
      appBar: AppBar(title: const Text('Chọn vùng bản đồ')),
      body: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, c) {
                final first = _size == null;
                _size = Size(c.maxWidth, c.maxHeight);
                if (first) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _update(_map.camera) : null);
                return Stack(
                  children: [
                    FlutterMap(
                      mapController: _map,
                      options: MapOptions(
                        initialCenter: _start,
                        initialZoom: 11,
                        minZoom: 6,
                        maxZoom: 16,
                        interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
                        onPositionChanged: (camera, _) => _update(camera),
                      ),
                      children: [
                        TileLayer(
                          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName: 'vn.pvdk.navigation',
                        ),
                        PolygonLayer(
                          polygons: [
                            for (final r in widget.existing)
                              Polygon(
                                points: [
                                  LatLng(r.south, r.west),
                                  LatLng(r.south, r.east),
                                  LatLng(r.north, r.east),
                                  LatLng(r.north, r.west),
                                ],
                                color: const Color(0xFF34C759).withValues(alpha: .18),
                                borderColor: const Color(0xFF34C759),
                                borderStrokeWidth: 1.5,
                                label: r.name,
                              ),
                          ],
                        ),
                        const SignMapLayer(statusTop: _inset + 8),
                        SimpleAttributionLayer.singleLink(text: '© OpenStreetMap contributors'),
                      ],
                    ),
                    // Khung chọn: phần bên trong là vùng sẽ lưu.
                    IgnorePointer(
                      child: Padding(
                        padding: const EdgeInsets.all(_inset),
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border.all(color: frameColor, width: 3),
                            borderRadius: BorderRadius.circular(6),
                            color: frameColor.withValues(alpha: .06),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    b == null
                        ? 'Kéo / phóng to bản đồ để đặt vùng vào trong khung'
                        : _tooBig
                        ? 'Vùng quá lớn (tối đa ~110 × 110 km) — hãy phóng to bản đồ'
                        : 'Vùng ${_km(b.north - b.south, 0)} × ${_km(b.east - b.west, (b.north + b.south) / 2)} km · $_tiles ô dữ liệu đường',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: _tooBig ? const Color(0xFFFF3B30) : cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: b == null || _tooBig || _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.cloud_upload_rounded),
                    label: const Text('Lưu vùng này về máy chủ'),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
