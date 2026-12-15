import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/custom_signs.dart';
import '../core/location.dart';
import '../core/models.dart';
import '../core/road_tracker.dart';
import '../core/sync.dart';
import '../widgets/common.dart';
import '../widgets/glass.dart';
import '../widgets/note_actions.dart';
import '../widgets/places_map_layer.dart';
import '../widgets/quick_sign_bar.dart';
import '../widgets/road_info_bar.dart';
import '../widgets/sign_map_layer.dart';

/// Hình biển cho một loại biển + giá trị (dùng giá trị mẫu khi chưa nhập). Luôn vừa ô [size] × [size]
/// (biển chỉ dẫn làn đường rộng theo số làn thì thu nhỏ lại).
Widget signPreview(String code, String? value, {double size = 40}) {
  final t = signType(code);
  return switch (code) {
    'max_speed' => TrafficSign.maxSpeed(int.tryParse(value ?? '') ?? 50, size: size),
    'min_speed' => TrafficSign.minSpeed(int.tryParse(value ?? '') ?? 30, size: size),
    'no_stopping' || 'no_parking' || 'allowed' => TrafficSign.stopping(code, size: size),
    'lanes' => SizedBox(
      width: size,
      height: size,
      child: FittedBox(
        child: TrafficSign.fromRoadSign(
          RoadSign(code: code, value: parseLanes(value).isEmpty ? null : value, label: t.label),
          size: size,
        ),
      ),
    ),
    _ =>
      TrafficSign.fromRoadSign(
            RoadSign(
              code: code,
              value: switch (t.kind) {
                'measure' => '${value ?? (t.unit == 't' ? '10' : '3,5')} ${t.unit}',
                'vehicle' => value,
                _ => null,
              },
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

  /// Các làn của biển chỉ dẫn làn đường (trái → phải).
  late List<Lane> _lanes = parseLanes(widget.initial.code == 'lanes' ? widget.initial.value : null);

  static const List<Lane> _defaultLanes = [
    (turns: ['L'], speed: null, vehicles: ''),
    (turns: ['S'], speed: null, vehicles: ''),
    (turns: ['S', 'R'], speed: null, vehicles: ''),
  ];

  /// Loại xe của biển làn đường dành riêng / hết làn dành riêng (mã trong reservedLaneVehicles).
  late String _vehicle = reservedLaneVehicle(widget.initial.value)?.code ?? 'bus';

  SignType get _type => signType(_s.code);

  bool get _isLanes => _type.kind == 'lanes';
  bool get _isVehicle => _type.kind == 'vehicle';
  bool get _needsValue => !_s.hides && (_type.kind == 'speed' || _type.kind == 'measure');
  bool get _hasValue => !_s.hides && _type.kind != 'none' && !_isLanes && !_isVehicle;

  void _pickType(SignType t) {
    if (t.code != _s.code) _value.clear();
    if (t.kind == 'lanes' && _lanes.isEmpty) _lanes = [..._defaultLanes];
    _set(_s.copyWith(code: t.code, clearValue: true));
  }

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
    if (_isLanes && !_s.hides) {
      if (_lanes.isEmpty || _lanes.any((l) => l.turns.isEmpty)) return setState(() => _error = 'Chọn hướng đi cho mọi làn');
      value = formatLanes(_lanes);
      // Máy chủ lưu tối đa 50 ký tự.
      if (value.length > 50) return setState(() => _error = 'Quá nhiều hướng / loại xe / tốc độ — bớt làn hoặc hướng đi');
    }
    if (_isVehicle && !_s.hides) value = _vehicle;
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
    final picked = await Navigator.push<LatLng>(context, MaterialPageRoute(builder: (_) => PointPickScreen(start: LatLng(_s.lat, _s.lng))));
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
          // Hiện cả hai loại: biển báo (1) và biển chỉ dẫn làn đường (2).
          for (final MapEntry(key: type, value: name) in signTypeNames.entries) ...[
            const SizedBox(height: 8),
            Text(name, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in signTypesOf(type))
                  Tooltip(
                    message: t.label,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _pickType(t),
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
          ],
          const SizedBox(height: 6),
          Text(_type.label, style: const TextStyle(fontWeight: FontWeight.w600)),
          if (_isVehicle && !_s.hides) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final v in reservedLaneVehicles)
                  ChoiceChip(
                    avatar: SizedBox(width: 24, height: 24, child: signPreview(_s.code, v.code, size: 24)),
                    label: Text(v.label),
                    selected: v.code == _vehicle,
                    onSelected: (_) => setState(() => _vehicle = v.code),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(reservedLaneLabel(_s.code, _vehicle), style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
          ],
          if (_isLanes && !_s.hides) ...[
            const SizedBox(height: 12),
            _LaneEditor(
              lanes: _lanes,
              onChanged: (v) => setState(() {
                _lanes = v;
                _error = null;
              }),
            ),
          ],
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

/// Soạn biển chỉ dẫn làn đường: mỗi làn (trái → phải) chọn các hướng đi (R.411), loại xe dành riêng (R.415) và tốc độ
/// tối đa của làn (nếu có).
class _LaneEditor extends StatelessWidget {
  const _LaneEditor({required this.lanes, required this.onChanged});

  final List<Lane> lanes;
  final ValueChanged<List<Lane>> onChanged;

  static const _turnIcons = {
    'L': Icons.turn_left_rounded,
    'SL': Icons.turn_slight_left_rounded,
    'S': Icons.straight_rounded,
    'SR': Icons.turn_slight_right_rounded,
    'R': Icons.turn_right_rounded,
    'U': Icons.u_turn_left_rounded,
  };

  void _update(int i, Lane lane) => onChanged([...lanes]..[i] = lane);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Xem trước cả biển.
        Center(
          child: SizedBox(
            height: 72,
            child: FittedBox(
              child: TrafficSign.fromRoadSign(
                RoadSign(code: 'lanes', value: lanes.isEmpty ? null : formatLanes(lanes), label: lanesLabel(formatLanes(lanes))),
                size: 72,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        for (final (i, lane) in lanes.indexed)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(12, 6, 4, 8),
            decoration: BoxDecoration(color: cs.surfaceContainerHighest.withValues(alpha: .5), borderRadius: BorderRadius.circular(12)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Làn ${i + 1}', style: const TextStyle(fontWeight: FontWeight.w600)),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Bỏ làn này',
                      icon: const Icon(Icons.remove_circle_outline_rounded, color: Color(0xFFFF3B30)),
                      onPressed: lanes.length <= 1 ? null : () => onChanged([...lanes]..removeAt(i)),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final t in laneTurns)
                      FilterChip(
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                        tooltip: laneTurnLabels[t],
                        label: Icon(_turnIcons[t], size: 22),
                        selected: lane.turns.contains(t),
                        onSelected: (on) => _update(i, (
                          turns: [
                            for (final x in laneTurns)
                              if (x == t ? on : lane.turns.contains(x)) x,
                          ],
                          speed: lane.speed,
                          vehicles: lane.vehicles,
                        )),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                // Loại xe trên làn (R.415) và tốc độ tối đa của làn.
                Wrap(
                  spacing: 16,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    DropdownButton<String>(
                      value: lane.vehicles.length == 1 ? lane.vehicles : '',
                      underline: const SizedBox(),
                      isDense: true,
                      items: [
                        const DropdownMenuItem(value: '', child: Text('Mọi loại xe')),
                        for (final MapEntry(:key, :value) in laneVehicleLabels.entries)
                          DropdownMenuItem(value: key, child: Text('Dành cho $value')),
                      ],
                      onChanged: (v) => _update(i, (turns: lane.turns, speed: lane.speed, vehicles: v ?? '')),
                    ),
                    DropdownButton<int?>(
                      value: laneSpeeds.contains(lane.speed) ? lane.speed : null,
                      underline: const SizedBox(),
                      isDense: true,
                      items: [
                        const DropdownMenuItem(value: null, child: Text('Không ghi tốc độ')),
                        for (final v in laneSpeeds) DropdownMenuItem(value: v, child: Text('Tối đa $v km/h')),
                      ],
                      onChanged: (v) => _update(i, (turns: lane.turns, speed: v, vehicles: lane.vehicles)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        if (lanes.length < maxLanes)
          OutlinedButton.icon(
            onPressed: () => onChanged([
              ...lanes,
              (turns: ['S'], speed: null, vehicles: ''),
            ]),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Thêm làn (bên phải)'),
          ),
      ],
    );
  }
}

/// Chọn một điểm: điểm nằm dưới tâm ngắm giữa bản đồ.
/// Chọn một điểm trên bản đồ: kéo bản đồ cho ghim đỏ vào đúng chỗ rồi bấm xác nhận. Trả về [LatLng] (null nếu thoát).
/// Dùng cho vị trí biển tự thêm và vị trí ghi chú.
class PointPickScreen extends StatefulWidget {
  const PointPickScreen({super.key, required this.start, this.title = 'Chọn vị trí biển', this.confirmLabel = 'Đặt biển ở đây'});

  final LatLng start;
  final String title;
  final String confirmLabel;

  @override
  State<PointPickScreen> createState() => _PointPickScreenState();
}

class _PointPickScreenState extends State<PointPickScreen> {
  late LatLng _center = widget.start;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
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
          label: Text(widget.confirmLabel),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        ),
      ),
    ),
  );
}

/// Bản đồ biển báo: xem biển OSM máy chủ đã lưu + biển của bạn. Chạm biển OSM để sửa / ẩn, chạm biển của bạn để
/// sửa, nhấn giữ bản đồ để thêm biển hoặc ghi chú tại điểm đó. Thanh trên: đường đang đi + biển của đường đó; hàng icon nhóm địa
/// điểm — bấm để xem 5 địa điểm gần nhất trong popup nổi trên bản đồ.
class SignsMapScreen extends StatefulWidget {
  const SignsMapScreen({super.key});

  @override
  State<SignsMapScreen> createState() => _SignsMapScreenState();
}

class _SignsMapScreenState extends State<SignsMapScreen> with SingleTickerProviderStateMixin {
  final _map = MapController();
  final _places = PlacesController();
  final _status = ValueNotifier<SignLayerStatus?>(null);
  late final _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 550));

  /// Bám theo xe: bản đồ tự đi theo vị trí; chạm / kéo bản đồ là thôi bám. Mở ra là bám theo xe.
  bool _follow = true;
  LatLng? _lastFollow;

  /// Nhóm địa điểm đang mở popup gần nhất (null = đóng) và điểm gốc để tính gần nhất.
  PlaceCategory? _popup;
  LatLng? _popupAt;

  /// Popup đã ghim: ở lại khi chọn địa điểm / chạm bản đồ, không tự đóng. Nhớ cho lần sau.
  bool _pinned = false;
  static const _prefPinned = 'map_popup_pinned';

  /// Không ghim: tự đóng sau khoảng này nếu không chạm vào popup.
  static const _autoCloseAfter = Duration(seconds: 10);
  Timer? _autoClose;

  void _armAutoClose() {
    _autoClose?.cancel();
    if (_popup != null && !_pinned) _autoClose = Timer(_autoCloseAfter, _closePopup);
  }

  void _togglePopup(PlaceCategory c) {
    setState(() {
      if (_popup?.code == c.code) {
        _popup = null;
      } else {
        _popup = c;
        // Gần xe; chưa có vị trí thì gần tâm bản đồ.
        _popupAt = _here ?? _map.camera.center;
      }
    });
    _armAutoClose();
  }

  void _closePopup() {
    _autoClose?.cancel();
    if (_popup != null && mounted) setState(() => _popup = null);
  }

  void _setPinned(bool v) {
    setState(() => _pinned = v);
    _armAutoClose();
    SharedPreferences.getInstance().then((p) => p.setBool(_prefPinned, v));
  }

  /// Chọn địa điểm trong popup: chọn trên bản đồ và bay tới đó. Không ghim thì đóng popup.
  void _pick(Place p, PlaceCategory c) {
    _places.select(p, c);
    setState(() {
      if (!_pinned) _popup = null;
      _follow = false;
    });
    _armAutoClose();
    _flyTo(LatLng(p.lat!, p.lng!), math.max(_map.camera.zoom, 16));
  }

  static LatLng? get _here {
    final p = RoadTracker.instance.position ?? LocationService.last;
    return p == null ? null : LatLng(p.latitude, p.longitude);
  }

  LatLng get _start => _here ?? const LatLng(21.0285, 105.8542);

  @override
  void initState() {
    super.initState();
    RoadInfoBar.topRoadBar(1);
    RoadTracker.instance.addListener(_onPosition);
    SharedPreferences.getInstance().then((p) {
      if (mounted && (p.getBool(_prefPinned) ?? false)) setState(() => _pinned = true);
    });
  }

  @override
  void dispose() {
    RoadInfoBar.topRoadBar(-1);
    RoadTracker.instance.removeListener(_onPosition);
    _autoClose?.cancel();
    _anim.dispose();
    _places.dispose();
    _status.dispose();
    super.dispose();
  }

  void _onPosition() {
    final at = _here;
    if (!_follow || at == null || at == _lastFollow) return;
    _lastFollow = at;
    _flyTo(at, _map.camera.zoom, duration: const Duration(milliseconds: 900));
  }

  /// Bước di chuyển đang chạy (gỡ ra trước khi bắt đầu bước mới, kể cả khi bước cũ bị dừng giữa chừng).
  VoidCallback? _tick;

  /// Di chuyển bản đồ mượt (nội suy tâm + mức phóng).
  void _flyTo(LatLng to, double zoom, {Duration duration = const Duration(milliseconds: 550)}) {
    final from = _map.camera.center, z0 = _map.camera.zoom;
    final curve = CurvedAnimation(parent: _anim, curve: Curves.easeInOutCubic);
    _anim.stop();
    if (_tick != null) _anim.removeListener(_tick!);
    _tick = () {
      final t = curve.value;
      _map.move(
        LatLng(from.latitude + (to.latitude - from.latitude) * t, from.longitude + (to.longitude - from.longitude) * t),
        z0 + (zoom - z0) * t,
      );
    };
    _anim
      ..duration = duration
      ..addListener(_tick!)
      ..forward(from: 0);
  }

  Future<void> _locate() async {
    HapticFeedback.selectionClick();
    var at = _here;
    if (at == null) {
      try {
        final p = await LocationService.current();
        at = LatLng(p.latitude, p.longitude);
      } catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Chưa lấy được vị trí.')));
        return;
      }
    }
    if (!mounted) return;
    // Bấm lần nữa khi đã ở vị trí: bật / tắt bám theo xe.
    final centered = const Distance().as(LengthUnit.Meter, _map.camera.center, at) < 30;
    setState(() => _follow = centered ? !_follow : true);
    _lastFollow = at;
    _flyTo(at, math.max(_map.camera.zoom, 16));
  }

  /// Nhấn giữ bản đồ: thêm biển báo hoặc ghi chú tại điểm đó.
  Future<void> _longPress(LatLng at) async {
    HapticFeedback.mediumImpact();
    final v = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.signpost_rounded, color: Color(0xFFFF3B30)),
              title: const Text('Thêm biển báo tại đây'),
              onTap: () => Navigator.pop(ctx, 'sign'),
            ),
            ListTile(
              leading: const Icon(Icons.sticky_note_2_rounded, color: Color(0xFFE6A700)),
              title: const Text('Thêm ghi chú tại đây'),
              subtitle: const Text('Nhắc khi xe đi tới gần (mọi chiều)'),
              onTap: () => Navigator.pop(ctx, 'note'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (v == 'sign') return editCustomSign(context, draft: _draft(at));
    if (v == 'note') return editNote(context, at: at);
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
          // Biển chỉ dẫn làn đường giữ nguyên value (các làn), biển khác lấy số.
          value: s.code == 'lanes' ? s.value : _number(s.value),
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
                leading: SizedBox(
                  width: 40,
                  child: Center(child: FittedBox(child: i.icon)),
                ),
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
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: const Color(0xFFF2F2F7),
        body: Stack(
          children: [
            FlutterMap(
              mapController: _map,
              options: MapOptions(
                initialCenter: _start,
                initialZoom: 16,
                minZoom: 5,
                maxZoom: 19,
                interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
                onPositionChanged: (_, gesture) {
                  if (gesture && _follow) setState(() => _follow = false);
                  if (gesture) _anim.stop();
                },
                onTap: (_, _) {
                  _places.select(null);
                  if (!_pinned) _closePopup();
                },
                onLongPress: (_, at) => _longPress(at),
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'vn.pvdk.navigation',
                  maxNativeZoom: 19,
                  // Nạp sẵn một vòng ô quanh khung nhìn + giữ ô cũ: kéo không thấy ô trắng.
                  panBuffer: 1,
                  keepBuffer: 4,
                  tileDisplay: const TileDisplay.fadeIn(duration: Duration(milliseconds: 160)),
                ),
                SignMapLayer(
                  showDisabled: true,
                  status: _status,
                  onOsmTap: _osmTap,
                  onCustomTap: (s) => editCustomSign(context, existing: s),
                ),
                PlacesMapLayer(controller: _places),
                const _MyLocation(),
              ],
            ),
            // Popup đang mở: chạm ra ngoài để đóng.
            if (_popup != null && !_pinned)
              Positioned.fill(
                child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _closePopup),
              ),
            // Thanh trên: nút quay lại + đường đang đi (biển của đường ở dòng dưới tên đường), dưới là hàng icon nhóm
            // địa điểm rồi popup địa điểm gần nhất — xếp dọc nên thanh đường cao bao nhiêu cũng không bị che.
            Positioned(
              top: pad.top + 8,
              left: 0,
              right: 0,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        GlassIconButton(
                          icon: Icons.arrow_back_rounded,
                          size: 44,
                          tooltip: 'Quay lại',
                          onPressed: () => Navigator.maybePop(context),
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: _RoadPill(status: _status)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  PlaceCategoryIcons(controller: _places, open: _popup?.code, onTap: _togglePopup),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, a) => FadeTransition(
                        opacity: a,
                        child: ScaleTransition(scale: Tween(begin: .96, end: 1.0).animate(a), alignment: Alignment.topCenter, child: child),
                      ),
                      child: _popup == null
                          ? const SizedBox.shrink()
                          : Listener(
                              key: ValueKey(_popup!.code),
                              // Đang xem / chạm popup: tính lại thời gian tự đóng.
                              onPointerDown: (_) => _armAutoClose(),
                              child: PlaceNearestPopup(
                                controller: _places,
                                category: _popup!,
                                origin: _popupAt!,
                                onPick: _pick,
                                onClose: _closePopup,
                                pinned: _pinned,
                                onPin: _setPinned,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
            // Nút vị trí bên phải, thẻ địa điểm, thanh biển đặt nhanh ở đáy.
            Positioned(
              left: 12,
              right: 12,
              bottom: pad.bottom + 12,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  GlassIconButton(
                    icon: _follow ? Icons.navigation_rounded : Icons.my_location_rounded,
                    size: 50,
                    tint: _follow ? const Color(0xFF007AFF) : null,
                    tooltip: _follow ? 'Đang bám theo xe — bấm để thôi' : 'Về vị trí của tôi (bấm lần nữa để bám theo xe)',
                    onPressed: _locate,
                  ),
                  const SizedBox(height: 12),
                  PlaceCard(controller: _places),
                  // Biển đặt nhanh cho đoạn xe đang đi (thay nút +; thêm biển tại điểm khác: nhấn giữ bản đồ).
                  const SizedBox(height: 10),
                  const QuickSignBar(height: 60, glass: true),
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text('© OpenStreetMap', style: TextStyle(fontSize: 10.5, color: Color(0xAA3A3A3C))),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Thanh kính trên bản đồ: tên đường đang đi + các biển của đường đó. Bấm để xem giải thích biển.
class _RoadPill extends StatelessWidget {
  const _RoadPill({required this.status});

  /// Trạng thái lớp biển trên bản đồ (đang tải thì hiện vòng xoay nhỏ).
  final ValueNotifier<SignLayerStatus?> status;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([RoadTracker.instance, status]),
    builder: (context, _) {
      final t = RoadTracker.instance;
      final info = t.info;
      final signs = <Widget>[
        if (info?.maxSpeed != null) TrafficSign.maxSpeed(info!.maxSpeed!, size: 30),
        if (info?.minSpeed != null) TrafficSign.minSpeed(info!.minSpeed!, size: 30),
        if (info?.stopping != null) TrafficSign.stopping(info!.stopping!, size: 30),
        ...?info?.signs.map((x) => TrafficSign.fromRoadSign(x, size: 30)).nonNulls,
      ];
      final street = info == null
          ? (t.position == null ? 'Đang chờ vị trí…' : 'Đang lấy thông tin đường…')
          : (info.street ?? 'Đường chưa có tên');
      final sub = [
        if (info?.ref != null && info!.ref != info.street) info.ref!,
        if (info != null && signs.isEmpty) 'Chưa có dữ liệu biển báo',
      ].join(' · ');
      return GestureDetector(
        onTap: () => RoadInfoBar.explain(context),
        child: Glass(
          borderRadius: BorderRadius.circular(22),
          padding: EdgeInsets.fromLTRB(14, 6, 10, signs.isEmpty ? 6 : 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 32,
                child: Row(
                  children: [
                    // Tốc độ hiện tại: đỏ khi vượt tốc độ tối đa (như thanh thông tin đường).
                    _SpeedNow(speed: t.speedKmh, exceeding: t.exceeding),
                    Container(width: 1, height: 22, margin: const EdgeInsets.symmetric(horizontal: 10), color: const Color(0x223C3C43)),
                    if (status.value?.loading ?? false) ...[
                      const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            layoutBuilder: (cur, prev) => Stack(alignment: Alignment.centerLeft, children: [...prev, ?cur]),
                            child: Text(
                              street,
                              key: ValueKey(street),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, height: 1.15),
                            ),
                          ),
                          if (sub.isNotEmpty)
                            Text(
                              sub,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11.5, color: Color(0xFF6C6C70), height: 1.2),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              // Mọi biển của đường đang đi, dưới tên đường (nhiều thì xuống dòng).
              if (signs.isNotEmpty) ...[
                const SizedBox(height: 4),
                AnimatedSize(
                  duration: const Duration(milliseconds: 180),
                  alignment: Alignment.topLeft,
                  child: Wrap(spacing: 6, runSpacing: 6, children: signs),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

/// Số km/h hiện tại gọn trong thanh đường của bản đồ.
class _SpeedNow extends StatelessWidget {
  const _SpeedNow({required this.speed, required this.exceeding});

  final double? speed;
  final bool exceeding;

  @override
  Widget build(BuildContext context) {
    final color = exceeding ? const Color(0xFFFF3B30) : const Color(0xFF1C1C1E);
    return SizedBox(
      width: 36,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            speed == null ? '–' : speed!.round().toString(),
            style: TextStyle(
              fontSize: 18,
              height: 1.05,
              fontWeight: FontWeight.w800,
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text('km/h', style: TextStyle(fontSize: 9.5, height: 1.1, color: exceeding ? color : const Color(0xFF6C6C70))),
        ],
      ),
    );
  }
}

/// Chấm vị trí hiện tại: quầng mờ + chấm xanh, có mũi tên hướng đi khi xe chạy.
class _MyLocation extends StatelessWidget {
  const _MyLocation();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: RoadTracker.instance,
    builder: (context, _) {
      final p = RoadTracker.instance.position ?? LocationService.last;
      if (p == null) return const SizedBox.shrink();
      final moving = p.speed > 2 && p.heading >= 0;
      return MarkerLayer(
        markers: [
          Marker(
            point: LatLng(p.latitude, p.longitude),
            width: 56,
            height: 56,
            child: IgnorePointer(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF007AFF).withValues(alpha: .14)),
                  ),
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: const Color(0xFF007AFF),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 3),
                      boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 6, offset: Offset(0, 2))],
                    ),
                    child: moving
                        ? Transform.rotate(
                            angle: p.heading * math.pi / 180,
                            child: const Icon(Icons.navigation_rounded, color: Colors.white, size: 13),
                          )
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}
