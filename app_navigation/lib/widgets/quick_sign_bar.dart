import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/custom_signs.dart';
import '../core/models.dart';
import '../core/quick_signs.dart';
import '../core/road_tracker.dart';
import '../core/sync.dart';
import '../screens/custom_signs_screen.dart' show signPreview;
import 'glass.dart';

const _stopping = {'no_stopping', 'no_parking', 'allowed'};

/// Thanh biển đặt nhanh (nền tối ở Chế độ lái xe, kính sáng [glass] nổi trên bản đồ): biển hay dùng nhất trước. Bấm một biển → đặt ngay cho đoạn đường
/// đang đi (bán kính 300 m, theo chiều xe chạy); đoạn đó đang có biển khác cùng loại thì hỏi lại trước khi thay.
class QuickSignBar extends StatefulWidget {
  const QuickSignBar({super.key, this.height = 64, this.glass = false});

  final double height;

  /// Kiểu kính sáng (Liquid Glass) để nổi trên bản đồ.
  final bool glass;

  @override
  State<QuickSignBar> createState() => _QuickSignBarState();
}

class _QuickSignBarState extends State<QuickSignBar> {
  static const _panel = Color(0xFF1C1C1E);

  @override
  void initState() {
    super.initState();
    QuickSigns.instance.load();
    CustomSigns.instance.load();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([QuickSigns.instance, CustomSigns.instance]),
    builder: (context, _) {
      final items = QuickSigns.instance.ranked;
      final size = widget.height - 18;
      final list = ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, i) {
          final q = items[i];
          return Tooltip(
            message: _label(q.code, q.value),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => applyQuickSign(context, q),
              child: Container(
                width: size + 12,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: widget.glass ? Colors.white.withValues(alpha: .55) : Colors.white.withValues(alpha: .06),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: SizedBox(
                  width: size,
                  height: size,
                  child: FittedBox(child: signPreview(q.code, q.value, size: size)),
                ),
              ),
            ),
          );
        },
      );
      final radius = BorderRadius.circular(widget.glass ? 24 : 18);
      if (widget.glass) {
        return Glass(
          borderRadius: radius,
          child: SizedBox(
            height: widget.height,
            child: ClipRRect(borderRadius: radius, child: list),
          ),
        );
      }
      return Container(
        height: widget.height,
        decoration: BoxDecoration(color: _panel, borderRadius: radius),
        clipBehavior: Clip.antiAlias,
        child: list,
      );
    },
  );
}

/// Nhãn đọc được của biển: "Tốc độ tối đa 60 km/h".
String _label(String code, String? value) =>
    CustomSign(id: '', code: code, value: value, lat: 0, lng: 0, createdAt: DateTime.now(), updatedAt: DateTime.now()).label;

/// Biển cùng loại đang áp dụng ở đoạn này: (nhãn, giá trị) — null nếu chưa có.
({String label, String? value, String code})? _existing(RoadInfo? info, String code) {
  if (info == null) return null;
  switch (code) {
    case 'max_speed':
      final v = info.maxSpeed;
      return v == null ? null : (label: _label(code, '$v'), value: '$v', code: code);
    case 'min_speed':
      final v = info.minSpeed;
      return v == null ? null : (label: _label(code, '$v'), value: '$v', code: code);
    case _ when _stopping.contains(code):
      final s = info.stopping;
      return s == null ? null : (label: signType(s).label, value: null, code: s);
    default:
      final s = info.signs.where((x) => x.code == code).firstOrNull;
      return s == null ? null : (label: s.label, value: s.value, code: s.code);
  }
}

/// "3,5 t" → "3,5" (ảnh biển tự ghép đơn vị).
String? _number(String? v) => v == null ? null : RegExp(r'[0-9]+([.,][0-9]+)?').firstMatch(v)?.group(0) ?? v;

bool _sameGroup(String a, String b) => a == b || (_stopping.contains(a) && _stopping.contains(b));

/// Đặt biển [q] cho đoạn đường xe đang đi. Trùng hệt biển đang có: báo, không đặt. Khác biển cùng loại: hỏi lại.
Future<void> applyQuickSign(BuildContext context, QuickSign q) async {
  HapticFeedback.selectionClick();
  final messenger = ScaffoldMessenger.of(context);
  void say(String text, {SnackBarAction? action}) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(persist: false, content: Text(text), action: action, duration: const Duration(seconds: 4)));
  }

  final t = RoadTracker.instance;
  final p = t.position;
  if (p == null) return say('Chưa lấy được vị trí xe.');
  final info = t.applied;
  final newLabel = _label(q.code, q.value);
  final newSign = CustomSign(
    id: newUid(),
    code: q.code,
    value: q.value,
    lat: p.latitude,
    lng: p.longitude,
    // Hướng xe chỉ đáng tin khi đang chạy; đứng yên thì áp cả hai chiều.
    heading: p.speed > 2 && p.heading >= 0 ? p.heading : null,
    street: info?.street,
    createdAt: DateTime.now(),
    updatedAt: syncNow(),
  );

  final old = _existing(info, q.code);
  if (old != null) {
    final oldValue = old.value?.replaceAll(RegExp(r'\s'), '');
    final newValue = (newSign.displayValue ?? q.value)?.replaceAll(RegExp(r'\s'), '');
    // Biển không cần giá trị (cấm vượt, camera…) đã có cùng loại: coi như trùng.
    if (old.code == q.code && (q.value == null || oldValue == newValue)) return say('Đoạn này đã có biển $newLabel.');
    if (!context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF2C2C2E),
        title: const Text('Thay biển báo?', style: TextStyle(color: Colors.white)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              info?.street == null ? 'Đoạn đường này đang có:' : '${info!.street} đang có:',
              style: const TextStyle(color: Color(0xFF9A9AA2)),
            ),
            const SizedBox(height: 8),
            _ConflictRow(sign: signPreview(old.code, _number(old.value), size: 40), label: old.label),
            const SizedBox(height: 12),
            const Text('Đổi thành:', style: TextStyle(color: Color(0xFF9A9AA2))),
            const SizedBox(height: 8),
            _ConflictRow(sign: signPreview(q.code, q.value, size: 40), label: newLabel),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy', style: TextStyle(fontSize: 17)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(minimumSize: const Size(96, 48)),
            child: const Text('Thay', style: TextStyle(fontSize: 17)),
          ),
        ],
      ),
    );
    if (ok != true) return;
  }

  // Biển tự thêm cùng loại đang áp ở điểm này: gỡ đi để biển mới không bị biển cũ đè (biển cũ thắng khi trùng chỗ).
  final cs = CustomSigns.instance;
  final replaced = [
    for (final s in cs.activeAt(p, newSign.heading, info?.street))
      if (s.scope == 'point' && !s.hides && _sameGroup(s.code, q.code)) s,
  ];
  for (final s in replaced) {
    await cs.remove(s);
  }
  await cs.upsert(newSign);
  QuickSigns.instance.used(q);
  HapticFeedback.mediumImpact();
  say(
    'Đã đặt biển $newLabel cho đoạn này.',
    action: SnackBarAction(
      label: 'Hoàn tác',
      onPressed: () async {
        await cs.remove(newSign);
        for (final s in replaced) {
          await cs.upsert(s);
        }
      },
    ),
  );
}

class _ConflictRow extends StatelessWidget {
  const _ConflictRow({required this.sign, required this.label});

  final Widget sign;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(width: 40, height: 40, child: FittedBox(child: sign)),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          label,
          style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600),
        ),
      ),
    ],
  );
}

/// Đoạn [info] có đúng biển [code] không (cấm dừng / cấm đỗ / được đỗ so chính xác mã).
bool _has(RoadInfo? info, String code) {
  if (info == null) return false;
  return switch (code) {
    'max_speed' => info.maxSpeed != null,
    'min_speed' => info.minSpeed != null,
    _ when _stopping.contains(code) => info.stopping == code,
    _ => info.signs.any((s) => s.code == code),
  };
}

/// Xóa biển [code] khỏi đoạn đường xe đang đi (hỏi lại trước). Biển tự thêm áp ở điểm này: gỡ đi; biển vẫn còn (từ
/// OpenStreetMap hoặc biển "cả tuyến"): thêm biển ẩn tại đây (300 m, theo chiều xe chạy). Có nút Hoàn tác.
Future<void> deleteRoadSign(BuildContext context, String code, String label) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final t = RoadTracker.instance;
  final p = t.position;
  if (p == null) {
    messenger?.showSnackBar(const SnackBar(content: Text('Chưa lấy được vị trí xe.')));
    return;
  }
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Xóa biển báo?'),
      content: Text('Bỏ biển "$label" ở đoạn đường này (khoảng 300 m quanh xe). Sửa lại được trong Cài đặt → Sửa biển báo.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF3B30)),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Xóa'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  HapticFeedback.mediumImpact();
  final heading = p.speed > 2 && p.heading >= 0 ? p.heading : null;
  final street = t.applied?.street ?? t.base?.street;
  final cs = CustomSigns.instance;
  await cs.load();
  // 1. Gỡ biển tự thêm (tại điểm) đang tạo ra biển này.
  final removed = [
    for (final s in cs.activeAt(p, heading, street))
      if (s.scope == 'point' && !s.hides && s.code == code) s,
  ];
  for (final s in removed) {
    await cs.remove(s);
  }
  // 2. Vẫn còn (OSM / biển cả tuyến): ẩn tại đây.
  CustomSign? hide;
  if (_has(cs.apply(t.base, p, heading), code)) {
    hide = CustomSign(
      id: newUid(),
      code: code,
      action: 'hide',
      lat: p.latitude,
      lng: p.longitude,
      heading: heading,
      street: street,
      createdAt: DateTime.now(),
      updatedAt: syncNow(),
    );
    await cs.upsert(hide);
  }
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        persist: false,
        content: Text('Đã xóa biển $label ở đoạn này.'),
        action: SnackBarAction(
          label: 'Hoàn tác',
          onPressed: () async {
            if (hide != null) await cs.remove(hide);
            for (final s in removed) {
              await cs.upsert(s);
            }
          },
        ),
      ),
    );
}
