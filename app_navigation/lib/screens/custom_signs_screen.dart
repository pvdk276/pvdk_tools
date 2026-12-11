import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../core/custom_signs.dart';
import '../core/location.dart';
import '../core/models.dart';
import '../core/road_tracker.dart';
import '../core/sync.dart';
import '../widgets/common.dart';
import '../widgets/sign_map_layer.dart';
import '../widgets/traffic_sign.dart';

/// Hình biển cho một loại biển + giá trị (dùng giá trị mẫu khi chưa nhập).
Widget signPreview(String code, String? value, {double size = 40}) {
  final t = signType(code);
  return switch (code) {
    'max_speed' => TrafficSign.maxSpeed(int.tryParse(value ?? '') ?? 50, size: size),
    'min_speed' => TrafficSign.minSpeed(int.tryParse(value ?? '') ?? 30, size: size),
    'no_stopping' || 'no_parking' || 'allowed' => TrafficSign.stopping(code, size: size),
    _ =>
      TrafficSign.fromRoadSign(
            RoadSign(
              code: code,
              value: t.kind == 'measure' ? '${value ?? (t.unit == 't' ? '10' : '3,5')} ${t.unit}' : null,
              label: t.label,
            ),
            size: size,
          ) ??
          Icon(Icons.signpost_rounded, size: size),
  };
}

/// Biển báo tự thêm / sửa / ẩn: bổ sung khi dữ liệu OpenStreetMap thiếu hoặc sai. Lưu trên máy, đồng bộ theo tài
/// khoản, áp dụng cả trên thanh thông tin, Chế độ lái xe và Android Auto.
class CustomSignsScreen extends StatelessWidget {
  const CustomSignsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sửa biển báo'),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SignsMapScreen())),
            icon: const Icon(Icons.map_rounded),
            label: const Text('Bản đồ'),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => editCustomSign(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Thêm biển'),
      ),
      body: FutureBuilder(
        future: CustomSigns.instance.load(),
        builder: (context, _) => ListenableBuilder(
          listenable: Listenable.merge([CustomSigns.instance, RoadTracker.instance]),
          builder: (context, _) {
            final items = CustomSigns.instance.items;
            final pos = RoadTracker.instance.position ?? LocationService.last;
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
                  child: Text(
                    'Thêm biển còn thiếu, sửa biển sai (vd tốc độ 50 → 60) hoặc ẩn biển đã dỡ ở một đoạn đường. '
                    'Biển của bạn được ưu tiên hơn dữ liệu OpenStreetMap, dùng được cả khi mất mạng và trên Android Auto.',
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
                  ),
                ),
                if (items.isEmpty)
                  const MessageView(icon: Icons.traffic_rounded, message: 'Chưa có biển nào. Bấm "Thêm biển" để thêm tại vị trí hiện tại.')
                else
                  SectionCard(
                    children: [
                      for (final s in items)
                        Dismissible(
                          key: ValueKey(s.id),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 20),
                            color: const Color(0xFFFF3B30),
                            child: const Icon(Icons.delete_rounded, color: Colors.white),
                          ),
                          onDismissed: (_) => _deleted(context, s),
                          child: ListTile(
                            leading: _SignIcon(sign: s),
                            title: Text(
                              s.hides ? 'Ẩn: ${signType(s.code).label}' : s.label,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            subtitle: Text(_describe(s, pos)),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => editCustomSign(context, existing: s),
                          ),
                        ),
                    ],
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  static String _describe(CustomSign s, Position? pos) {
    final where = s.scope == 'street' ? 'Cả tuyến ${s.street ?? ''}' : '${s.street ?? 'Đoạn đường'} · trong ${s.radius} m';
    final dir = s.scope == 'point' ? (s.heading == null ? ' · 2 chiều' : ' · 1 chiều') : '';
    final dist = pos == null ? '' : ' · cách ${_km(Geolocator.distanceBetween(pos.latitude, pos.longitude, s.lat, s.lng))}';
    return '$where$dir$dist';
  }

  static String _km(double m) => m < 1000 ? '${m.round()} m' : '${(m / 1000).toStringAsFixed(m < 10000 ? 1 : 0)} km';

  static void _deleted(BuildContext context, CustomSign s) {
    CustomSigns.instance.remove(s);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Đã xóa "${s.label}"'),
        duration: const Duration(seconds: 4),
        persist: false,
        action: SnackBarAction(label: 'Hoàn tác', onPressed: () => CustomSigns.instance.upsert(s.copyWith())),
      ),
    );
  }
}

class _SignIcon extends StatelessWidget {
  const _SignIcon({required this.sign});

  final CustomSign sign;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 44,
    height: 44,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Opacity(opacity: sign.hides ? .35 : 1, child: signPreview(sign.code, sign.value, size: 40)),
        if (sign.hides) const Icon(Icons.block_rounded, color: Color(0xFFFF3B30), size: 44),
      ],
    ),
  );
}

/// Mở bảng thêm / sửa biển. Không có [existing]: biển mới — theo [draft] (vd chọn từ bản đồ) hoặc tại vị trí xe.
Future<void> editCustomSign(BuildContext context, {CustomSign? existing, CustomSign? draft}) async {
  var sign = existing ?? draft;
  if (sign == null) {
    final tracker = RoadTracker.instance;
    Position? p = tracker.position ?? LocationService.last;
    try {
      p ??= await LocationService.current();
    } catch (_) {}
    if (p == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Chưa lấy được vị trí — hãy chọn trên bản đồ.')));
      }
    }
    sign = CustomSign(
      id: newUid(),
      code: 'max_speed',
      lat: p?.latitude ?? 21.0285,
      lng: p?.longitude ?? 105.8542,
      heading: p != null && p.speed > 2 && p.heading >= 0 ? p.heading : null,
      street: tracker.info?.street,
      createdAt: DateTime.now(),
      updatedAt: syncNow(),
    );
  }
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _SignEditor(initial: sign!, isNew: existing == null),
  );
}

class _SignEditor extends StatefulWidget {
  const _SignEditor({required this.initial, required this.isNew});

  final CustomSign initial;
  final bool isNew;

  @override
  State<_SignEditor> createState() => _SignEditorState();
}

class _SignEditorState extends State<_SignEditor> {
  late CustomSign _s = widget.initial;
  late final _value = TextEditingController(text: widget.initial.value ?? '');
  late final _street = TextEditingController(text: widget.initial.street ?? '');

  /// Hướng lúc đặt (giữ lại khi tắt "chỉ chiều này" rồi bật lại).
  late final double? _heading = widget.initial.heading;
  String? _error;

  SignType get _type => signType(_s.code);

  bool get _needsValue => !_s.hides && (_type.kind == 'speed' || _type.kind == 'measure');
  bool get _hasValue => !_s.hides && _type.kind != 'none';

  void _set(CustomSign s) => setState(() {
    _s = s;
    _error = null;
  });

  Future<void> _save() async {
    final raw = _value.text.trim().replaceAll('.', ',');
    String? value = _hasValue && raw.isNotEmpty ? raw : null;
    if (_needsValue) {
      final n = double.tryParse((value ?? '').replaceAll(',', '.'));
      if (n == null || n <= 0) return setState(() => _error = 'Nhập ${_type.label.toLowerCase()} (${_type.unit})');
      if (_type.kind == 'speed') {
        if (n < 5 || n > 150) return setState(() => _error = 'Tốc độ từ 5 đến 150 km/h');
        value = '${n.round()}';
      }
    }
    if (_type.kind == 'limit' && value != null) value = int.tryParse(value)?.toString();
    final street = _street.text.trim();
    if (_s.scope == 'street' && street.isEmpty) return setState(() => _error = 'Nhập tên đường cho phạm vi "cả tuyến"');
    await CustomSigns.instance.upsert(
      CustomSign(
        id: _s.id,
        code: _s.code,
        value: value,
        action: _s.action,
        lat: _s.lat,
        lng: _s.lng,
        heading: _s.scope == 'street' ? null : _s.heading,
        street: street.isEmpty ? null : street,
        scope: _s.scope,
        radius: _s.radius,
        createdAt: _s.createdAt,
        updatedAt: syncNow(),
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  Future<void> _pickOnMap() async {
    final picked = await Navigator.push<LatLng>(
      context,
      MaterialPageRoute(builder: (_) => _PointPickScreen(start: LatLng(_s.lat, _s.lng))),
    );
    if (picked == null) return;
    // Vị trí chọn tay: không biết chiều đi → áp cả hai chiều.
    _set(
      CustomSign(
        id: _s.id,
        code: _s.code,
        value: _s.value,
        action: _s.action,
        lat: picked.latitude,
        lng: picked.longitude,
        street: _s.street,
        scope: _s.scope,
        radius: _s.radius,
        createdAt: _s.createdAt,
        updatedAt: _s.updatedAt,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          Text(widget.isNew ? 'Thêm biển báo' : 'Sửa biển báo', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 14),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'set', icon: Icon(Icons.add_circle_outline_rounded), label: Text('Thêm / sửa biển')),
              ButtonSegment(value: 'hide', icon: Icon(Icons.block_rounded), label: Text('Ẩn biển sai')),
            ],
            selected: {_s.action},
            onSelectionChanged: (v) => _set(_s.copyWith(action: v.first)),
          ),
          const SizedBox(height: 16),
          Text(
            _s.hides ? 'Biển cần ẩn ở đoạn này' : 'Loại biển',
            style: TextStyle(color: cs.onSurfaceVariant, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final t in signTypes)
                Tooltip(
                  message: t.label,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      if (t.code != _s.code) _value.clear();
                      _set(_s.copyWith(code: t.code, clearValue: true));
                    },
                    child: Container(
                      width: 60,
                      height: 60,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: t.code == _s.code ? cs.primary.withValues(alpha: .14) : cs.surfaceContainerHighest.withValues(alpha: .5),
                        border: Border.all(color: t.code == _s.code ? cs.primary : Colors.transparent, width: 2),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: signPreview(t.code, null, size: 40),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(_type.label, style: const TextStyle(fontWeight: FontWeight.w600)),
          if (_hasValue) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _value,
              keyboardType: _type.kind == 'time' ? TextInputType.text : const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: _type.kind == 'speed' || _type.kind == 'limit' ? [FilteringTextInputFormatter.digitsOnly] : null,
              decoration: InputDecoration(
                labelText: switch (_type.kind) {
                  'speed' => 'Tốc độ (km/h)',
                  'measure' => 'Giá trị (${_type.unit})',
                  'time' => 'Khung giờ cấm (tùy chọn)',
                  _ => 'Giới hạn km/h (tùy chọn)',
                },
                hintText: _type.kind == 'time' ? 'Vd 06:00–21:00' : null,
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() => _error = null),
            ),
          ],
          const SizedBox(height: 18),
          Text(
            'Áp dụng',
            style: TextStyle(color: cs.onSurfaceVariant, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'point', icon: Icon(Icons.place_rounded), label: Text('Đoạn quanh điểm')),
              ButtonSegment(value: 'street', icon: Icon(Icons.route_rounded), label: Text('Cả tuyến đường')),
            ],
            selected: {_s.scope},
            onSelectionChanged: (v) => _set(_s.copyWith(scope: v.first)),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _street,
            decoration: InputDecoration(
              labelText: _s.scope == 'street' ? 'Tên đường (trùng tên đường đang đi)' : 'Tên đường (ghi nhớ)',
              border: const OutlineInputBorder(),
            ),
          ),
          if (_s.scope == 'point') ...[
            const SizedBox(height: 4),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Trong bán kính'),
              trailing: DropdownButton<int>(
                value: CustomSigns.radiusOptions.contains(_s.radius) ? _s.radius : 300,
                underline: const SizedBox(),
                items: [
                  for (final r in CustomSigns.radiusOptions)
                    DropdownMenuItem(value: r, child: Text(r >= 1000 ? '${r ~/ 1000} km' : '$r m')),
                ],
                onChanged: (v) => v == null ? null : _set(_s.copyWith(radius: v)),
              ),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Chỉ chiều đang đi'),
              subtitle: Text(
                _heading == null ? 'Không rõ chiều đi (xe đứng yên / chọn trên bản đồ): áp cả hai chiều' : 'Tắt để áp cả hai chiều',
              ),
              value: _s.heading != null,
              onChanged: _heading == null ? null : (v) => _set(v ? _s.copyWith(heading: _heading) : _s.copyWith(clearHeading: true)),
            ),
          ] else
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Áp mọi đoạn có cùng tên đường trong ${CustomSigns.streetRange ~/ 1000} km quanh vị trí đặt, cả hai chiều.',
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
              ),
            ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.my_location_rounded),
            title: Text('${_s.lat.toStringAsFixed(5)}, ${_s.lng.toStringAsFixed(5)}'),
            subtitle: const Text('Vị trí đặt biển'),
            trailing: TextButton(onPressed: _pickOnMap, child: const Text('Chọn trên bản đồ')),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_error!, style: const TextStyle(color: Color(0xFFFF3B30))),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (!widget.isNew)
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await CustomSigns.instance.remove(widget.initial);
                      if (context.mounted) Navigator.pop(context);
                    },
                    icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFFF3B30)),
                    label: const Text('Xóa', style: TextStyle(color: Color(0xFFFF3B30))),
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  ),
                ),
              if (!widget.isNew) const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Lưu'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Chọn một điểm: điểm nằm dưới tâm ngắm giữa bản đồ.
class _PointPickScreen extends StatefulWidget {
  const _PointPickScreen({required this.start});

  final LatLng start;

  @override
  State<_PointPickScreen> createState() => _PointPickScreenState();
}

class _PointPickScreenState extends State<_PointPickScreen> {
  late LatLng _center = widget.start;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Chọn vị trí biển')),
    body: Stack(
      alignment: Alignment.center,
      children: [
        FlutterMap(
          options: MapOptions(
            initialCenter: widget.start,
            initialZoom: 17,
            maxZoom: 19,
            interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
            onPositionChanged: (camera, _) => _center = camera.center,
          ),
          children: [
            TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'vn.pvdk.navigation'),
            const SignMapLayer(),
            SimpleAttributionLayer.singleLink(text: '© OpenStreetMap contributors'),
          ],
        ),
        const IgnorePointer(
          child: Padding(
            padding: EdgeInsets.only(bottom: 40),
            child: Icon(Icons.location_on_rounded, size: 48, color: Color(0xFFFF3B30)),
          ),
        ),
      ],
    ),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton.icon(
          onPressed: () => Navigator.pop(context, _center),
          icon: const Icon(Icons.check_rounded),
          label: const Text('Đặt biển ở đây'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        ),
      ),
    ),
  );
}

/// Bản đồ biển báo: xem biển OSM máy chủ đã lưu + biển của bạn. Chạm biển OSM để sửa / ẩn, chạm biển của bạn để
/// sửa, nhấn giữ bản đồ để thêm biển tại điểm đó.
class SignsMapScreen extends StatefulWidget {
  const SignsMapScreen({super.key});

  @override
  State<SignsMapScreen> createState() => _SignsMapScreenState();
}

class _SignsMapScreenState extends State<SignsMapScreen> {
  final _map = MapController();

  static LatLng? get _here {
    final p = RoadTracker.instance.position ?? LocationService.last;
    return p == null ? null : LatLng(p.latitude, p.longitude);
  }

  LatLng get _start => _here ?? const LatLng(21.0285, 105.8542);

  Future<void> _recenter() async {
    var at = _here;
    if (at == null) {
      try {
        final p = await LocationService.current();
        at = LatLng(p.latitude, p.longitude);
      } catch (_) {}
    }
    if (at != null && mounted) _map.move(at, math.max(_map.camera.zoom, 16));
  }

  CustomSign _draft(LatLng at, {String code = 'max_speed', String? value, String action = 'set', double? heading, String? street}) =>
      CustomSign(
        id: newUid(),
        code: code,
        value: value,
        action: action,
        lat: at.latitude,
        lng: at.longitude,
        heading: heading,
        street: street,
        createdAt: DateTime.now(),
        updatedAt: syncNow(),
      );

  /// Giá trị biển OSM ("10 t", "4,5 m") → số nhập trong bảng sửa.
  static String? _number(String? v) => v == null ? null : RegExp(r'[0-9]+([.,][0-9]+)?').firstMatch(v)?.group(0);

  Future<void> _osmTap(RoadMapMarker m) async {
    final at = LatLng(m.lat, m.lng);
    final items = <({Widget icon, String label, String code, String? value})>[
      if (m.maxSpeed != null)
        (
          icon: TrafficSign.maxSpeed(m.maxSpeed!, size: 34),
          label: 'Tốc độ tối đa ${m.maxSpeed} km/h',
          code: 'max_speed',
          value: '${m.maxSpeed}',
        ),
      if (m.minSpeed != null)
        (
          icon: TrafficSign.minSpeed(m.minSpeed!, size: 34),
          label: 'Tốc độ tối thiểu ${m.minSpeed} km/h',
          code: 'min_speed',
          value: '${m.minSpeed}',
        ),
      if (m.stopping != null)
        (icon: TrafficSign.stopping(m.stopping!, size: 34), label: signType(m.stopping!).label, code: m.stopping!, value: null),
      for (final s in m.signs)
        (
          icon: TrafficSign.fromRoadSign(s, size: 34) ?? const Icon(Icons.signpost_rounded),
          label: s.label,
          code: s.code,
          value: _number(s.value),
        ),
    ];
    final picked = await showModalBottomSheet<(String, String, String?)>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text(m.street ?? 'Đoạn đường', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            Text(
              'Dữ liệu OpenStreetMap máy chủ đã lưu · ${m.bearing == null ? 'cả hai chiều' : 'một chiều (theo mũi tên)'}',
              style: TextStyle(color: Theme.of(ctx).colorScheme.onSurfaceVariant, fontSize: 13),
            ),
            const SizedBox(height: 8),
            for (final i in items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: SizedBox(width: 40, child: Center(child: i.icon)),
                title: Text(i.label),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (signTypes.any((t) => t.code == i.code))
                      IconButton(
                        tooltip: 'Sửa',
                        icon: const Icon(Icons.edit_rounded),
                        onPressed: () => Navigator.pop(ctx, ('set', i.code, i.value)),
                      ),
                    IconButton(
                      tooltip: 'Ẩn biển sai',
                      icon: const Icon(Icons.block_rounded, color: Color(0xFFFF3B30)),
                      onPressed: () => Navigator.pop(ctx, ('hide', i.code, null)),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(ctx, ('set', 'max_speed', null)),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Thêm biển khác ở đoạn này'),
            ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final (action, code, value) = picked;
    final known = signTypes.any((t) => t.code == code);
    await editCustomSign(
      context,
      draft: _draft(at, code: known ? code : 'max_speed', value: value, action: action, heading: m.bearing, street: m.street),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Bản đồ biển báo')),
    floatingActionButton: FloatingActionButton.small(
      tooltip: 'Về vị trí của tôi',
      onPressed: _recenter,
      child: const Icon(Icons.my_location_rounded),
    ),
    body: FlutterMap(
      mapController: _map,
      options: MapOptions(
        initialCenter: _start,
        initialZoom: 16,
        maxZoom: 19,
        interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
        onLongPress: (_, at) => editCustomSign(context, draft: _draft(at)),
      ),
      children: [
        TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'vn.pvdk.navigation'),
        SignMapLayer(
          onOsmTap: _osmTap,
          onCustomTap: (s) => editCustomSign(context, existing: s),
        ),
        // Vị trí xe hiện tại (chấm xanh, mũi tên theo hướng đi khi xe chạy).
        ListenableBuilder(
          listenable: RoadTracker.instance,
          builder: (context, _) {
            final p = RoadTracker.instance.position ?? LocationService.last;
            if (p == null) return const SizedBox.shrink();
            final moving = p.speed > 2 && p.heading >= 0;
            return MarkerLayer(
              markers: [
                Marker(
                  point: LatLng(p.latitude, p.longitude),
                  width: 30,
                  height: 30,
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF007AFF),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 3),
                      boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 6)],
                    ),
                    child: moving
                        ? Transform.rotate(
                            angle: p.heading * math.pi / 180,
                            child: const Icon(Icons.navigation_rounded, color: Colors.white, size: 16),
                          )
                        : null,
                  ),
                ),
              ],
            );
          },
        ),
        SimpleAttributionLayer.singleLink(text: '© OpenStreetMap contributors'),
      ],
    ),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
        child: Text(
          'Chạm biển để sửa / ẩn · nhấn giữ bản đồ để thêm biển · viền xanh = biển của bạn',
          textAlign: TextAlign.center,
          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13),
        ),
      ),
    ),
  );
}
