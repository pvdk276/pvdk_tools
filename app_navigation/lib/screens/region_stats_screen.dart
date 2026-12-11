import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../widgets/common.dart';
import '../widgets/traffic_sign.dart';

/// Thống kê dữ liệu đường máy chủ đã tải cho một vùng: bao nhiêu ô, đường, km, biển tốc độ, dừng đỗ, biển khác, camera.
class RegionStatsScreen extends StatefulWidget {
  const RegionStatsScreen({super.key, required this.region});

  final RoadRegion region;

  @override
  State<RegionStatsScreen> createState() => _RegionStatsScreenState();
}

class _RegionStatsScreenState extends State<RegionStatsScreen> {
  Map<String, dynamic>? _s;
  String? _error;

  static const _highways = {
    'motorway': 'Cao tốc',
    'trunk': 'Quốc lộ / trục chính',
    'primary': 'Đường cấp 1',
    'secondary': 'Đường cấp 2',
    'tertiary': 'Đường cấp 3',
    'unclassified': 'Đường nhỏ',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final s = await NavApi.instance.regionStats(widget.region.id);
      if (mounted) setState(() => _s = s);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  static Map<String, dynamic> _map(Object? v) => v is Map ? Map<String, dynamic>.from(v) : const {};
  static int _int(Object? v) => (v as num?)?.toInt() ?? 0;
  static double _num(Object? v) => (v as num?)?.toDouble() ?? 0;
  static String _km(Object? v) => '${_num(v).toStringAsFixed(_num(v) >= 100 ? 0 : 1).replaceAll('.', ',')} km';
  static String _pct(double a, double b) => b <= 0 ? '0%' : '${(a / b * 100).round()}%';

  static String _date(Object? iso) {
    final d = DateTime.tryParse('${iso ?? ''}')?.toLocal();
    return d == null ? '—' : '${d.day}/${d.month}/${d.year}';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Thống kê · ${widget.region.name}')),
    body: _s == null
        ? Center(
            child: _error != null
                ? MessageView(icon: Icons.cloud_off_rounded, message: _error!, onRetry: _load)
                : const CircularProgressIndicator(),
          )
        : RefreshIndicator(onRefresh: _load, child: _body(context, _s!)),
  );

  Widget _body(BuildContext context, Map<String, dynamic> s) {
    final cs = Theme.of(context).colorScheme;
    final tiles = _map(s['tiles']);
    final roads = _map(s['roads']);
    final speed = _map(s['max_speed']);
    final stopping = _map(s['stopping']);
    final byHighway = _map(s['by_highway']);
    final byValue = _map(speed['by_value']);
    final signs = _map(s['signs']);
    final region = _map(s['region']);
    final total = _int(tiles['total']), saved = _int(tiles['saved']);
    final running = region['status'] != null && region['status'] != 'done';

    Widget row(String label, String value, {Widget? leading, String? sub}) => ListTile(
      leading: leading,
      title: Text(label),
      subtitle: sub == null ? null : Text(sub),
      trailing: Text(
        value,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, fontFeatures: [FontFeature.tabularFigures()]),
      ),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        if (running)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Máy chủ vẫn đang tải (${region['tiles_done']}/${region['tiles_total']} ô) — kéo xuống để cập nhật.',
              style: const TextStyle(color: Color(0xFFFF9500)),
            ),
          ),
        const SectionHeader('Ô dữ liệu (~2,2 × 2,2 km)'),
        SectionCard(
          children: [
            ListTile(
              title: const Text('Đã lưu trên máy chủ'),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: LinearProgressIndicator(value: total == 0 ? 0 : saved / total, borderRadius: BorderRadius.circular(4)),
              ),
              trailing: Text('$saved / $total', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ),
            row('Ô có đường', '${_int(tiles['with_roads'])}', sub: 'Ô còn lại là đồng, núi, sông… không có đường chính'),
            row(
              'Lấy từ OpenStreetMap',
              tiles['oldest'] == tiles['newest'] ? _date(tiles['newest']) : '${_date(tiles['oldest'])} – ${_date(tiles['newest'])}',
            ),
          ],
        ),
        const SectionHeader('Đường'),
        SectionCard(
          children: [
            row('Số đoạn đường', '${_int(roads['count'])}', sub: 'Tổng ${_km(roads['km'])}'),
            row('Có tên đường', '${_int(roads['named'])}'),
            row('Đường một chiều', '${_int(roads['oneway'])}'),
            for (final e in byHighway.entries)
              row(_highways[e.key] ?? e.key, _km(_map(e.value)['km']), sub: '${_int(_map(e.value)['count'])} đoạn'),
          ],
        ),
        const SectionHeader('Biển tốc độ'),
        SectionCard(
          children: [
            row(
              'Đoạn có tốc độ tối đa',
              '${_int(speed['ways'])}',
              sub: '${_km(speed['km'])} · ${_pct(_num(speed['km']), _num(roads['km']))} chiều dài đường',
            ),
            if (byValue.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final e in byValue.entries)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TrafficSign.maxSpeed(int.tryParse(e.key) ?? 0, size: 30),
                          const SizedBox(width: 4),
                          Text('× ${_int(e.value)}', style: const TextStyle(fontWeight: FontWeight.w600)),
                        ],
                      ),
                  ],
                ),
              ),
            row('Đoạn có tốc độ tối thiểu', '${_int(s['min_speed'])}', leading: TrafficSign.minSpeed(60, size: 30)),
          ],
        ),
        const SectionHeader('Dừng đỗ'),
        SectionCard(
          children: [
            row('Cấm dừng và đỗ', '${_int(stopping['no_stopping'])}', leading: TrafficSign.stopping('no_stopping', size: 30)),
            row('Cấm đỗ', '${_int(stopping['no_parking'])}', leading: TrafficSign.stopping('no_parking', size: 30)),
            row('Được đỗ', '${_int(stopping['allowed'])}', leading: TrafficSign.stopping('allowed', size: 30)),
          ],
        ),
        const SectionHeader('Biển khác & camera'),
        SectionCard(
          children: [
            row(
              'Camera tốc độ',
              '${_int(s['cameras'])}',
              leading: TrafficSign.fromRoadSign(const RoadSign(code: 'speed_camera', label: 'Camera'), size: 30),
            ),
            for (final e in signs.entries)
              row(
                '${_map(e.value)['label'] ?? e.key}',
                '${_int(_map(e.value)['count'])}',
                leading: TrafficSign.fromRoadSign(RoadSign(code: e.key, label: '${_map(e.value)['label'] ?? ''}'), size: 30),
                sub: 'đoạn đường',
              ),
            if (signs.isEmpty) const ListTile(title: Text('Chưa có biển cấm / hạn chế nào trong dữ liệu')),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
          child: Text(
            'Số liệu đếm theo đoạn đường OpenStreetMap (đường chính: cao tốc tới đường nhỏ). Đoạn không có biển nghĩa là OSM chưa '
            'ghi, không chắc ngoài đường không có — bạn có thể bổ sung trong Cài đặt → Sửa biển báo → Bản đồ.',
            style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
          ),
        ),
      ],
    );
  }
}
