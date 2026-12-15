import 'package:flutter/material.dart';

import '../core/custom_signs.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/notes.dart';
import '../core/road_tracker.dart';
import '../core/settings.dart';
import 'traffic_sign.dart';

export 'traffic_sign.dart';
import '../core/nav_key.dart';
import '../screens/custom_signs_screen.dart' show SignsMapScreen;
import 'quick_sign_bar.dart' show deleteRoadSign;

/// Thanh thông tin đường luôn hiển thị ở đáy màn hình: tên đường, tốc độ hiện tại,
/// biển tốc độ tối đa / tối thiểu và biển dừng đỗ (chỉ khi có dữ liệu).
class RoadInfoBar extends StatelessWidget {
  const RoadInfoBar({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([RoadTracker.instance, AppSettings.instance]),
      builder: (context, _) {
        final t = RoadTracker.instance;
        final info = t.info;
        final speed = t.speedKmh;
        final street = info?.street ?? (t.position == null ? 'Đang chờ vị trí…' : 'Đường chưa có tên');
        final note = switch (info?.source) {
          'unavailable' => 'Không lấy được dữ liệu đường lúc này',
          'offline' => 'Mất mạng — dùng dữ liệu đường đã tải trước',
          null => 'Đang lấy thông tin đường…',
          // Tắt chú thích nguồn dữ liệu trong Cài đặt.
          _ when !AppSettings.instance.showDataNote => '',
          _ when !info!.hasSigns => 'Chưa có dữ liệu biển báo cho đoạn này',
          _ => 'Theo OpenStreetMap — luôn tuân theo biển báo thực tế',
        };
        return Material(
          color: cs.surfaceContainerLowest,
          elevation: 8,
          shadowColor: Colors.black26,
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (t.noteAhead case final n?) NoteAlert(note: n),
                _content(context, cs, t, info, speed, street, note),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _content(BuildContext context, ColorScheme cs, RoadTracker t, RoadInfo? info, double? speed, String street, String note) {
    return InkWell(
      onTap: () => explain(),
      child: LayoutBuilder(
        builder: (context, box) {
          // Chia đôi màn hình: cửa sổ hẹp / thấp → biển nhỏ hơn, bỏ dòng ghi chú.
          final width = box.maxWidth;
          final compact = width < 360 || MediaQuery.sizeOf(context).height < 420;
          final signSize = compact ? 36.0 : TrafficSign.defaultSize;
          final signs = <Widget>[
            if (info?.maxSpeed != null) TrafficSign.maxSpeed(info!.maxSpeed!, size: signSize),
            if (info?.minSpeed != null) TrafficSign.minSpeed(info!.minSpeed!, size: signSize),
            if (info?.stopping != null) TrafficSign.stopping(info!.stopping!, size: signSize),
            ...?info?.signs.map((x) => TrafficSign.fromRoadSign(x, size: signSize)).nonNulls,
          ];
          final title = Text(
            [street, if (info?.ref != null && info!.ref != street) info.ref].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: compact ? 15 : 17, fontWeight: FontWeight.w700),
          );
          final text = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              title,
              if (!compact && note.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  note,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              ],
            ],
          );
          final speedBox = _SpeedNow(speed: speed, exceeding: t.exceeding, compact: compact);
          final mapButton = IconButton(
            tooltip: 'Bản đồ biển báo',
            visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
            icon: Icon(Icons.map_rounded, color: cs.primary),
            onPressed: () => openMap(),
          );
          final hPad = compact ? 10.0 : 16.0;
          final gap = compact ? 6.0 : 8.0;

          // Phần cố định: lề + ô tốc độ + các biển. Tên đường còn < 110dp thì đưa biển xuống dòng dưới.
          final fixed =
              hPad + 12 + (compact ? 42 : 52) + 12 + signs.fold(0.0, (a, w) => a + (w is TrafficSign ? w.width : signSize) + gap) + 44;
          final stacked = signs.isNotEmpty && width - fixed < 110;

          return Padding(
            padding: EdgeInsets.fromLTRB(hPad, compact ? 6 : 10, 2, compact ? 6 : 10),
            child: stacked
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          speedBox,
                          const SizedBox(width: 10),
                          Expanded(child: text),
                          mapButton,
                        ],
                      ),
                      const SizedBox(height: 6),
                      Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: Wrap(spacing: gap, runSpacing: gap, children: signs),
                      ),
                    ],
                  )
                : Row(
                    children: [
                      speedBox,
                      const SizedBox(width: 12),
                      Expanded(child: text),
                      for (final sign in signs) ...[SizedBox(width: gap), sign],
                      const SizedBox(width: 2),
                      mapButton,
                    ],
                  ),
          );
        },
      ),
    );
  }

  static bool _explaining = false;
  static bool _mapOpen = false;

  /// Số màn đang mở có thanh tên đường riêng ở trên (Bản đồ biển báo). Khi kết nối Android Auto thì chỉ giữ thanh
  /// trên đó, ẩn thanh này ở đáy để không hiện hai thanh tên đường.
  static final topRoadBars = ValueNotifier<int>(0);

  /// Màn có thanh tên đường phía trên mở ([delta] = 1, gọi ở initState) / đóng (-1, ở dispose). Đổi sau khung hình
  /// vì thanh này là widget cha của màn đang dựng.
  static void topRoadBar(int delta) => WidgetsBinding.instance.addPostFrameCallback((_) => topRoadBars.value += delta);

  /// Mở Bản đồ biển báo quanh vị trí xe. Bấm nhiều lần chỉ mở một màn.
  static Future<void> openMap([BuildContext? from]) async {
    if (_mapOpen) return;
    final nav = from != null ? Navigator.of(from) : navigatorKey.currentState;
    if (nav == null) return;
    _mapOpen = true;
    try {
      await nav.push(MaterialPageRoute<void>(builder: (_) => const SignsMapScreen()));
    } finally {
      _mapOpen = false;
    }
  }

  /// Bảng thông tin đoạn đường đang đi (biển thật, nguồn dữ liệu) + chú giải các loại biển.
  /// Thanh này nằm ngoài Navigator (lớp nền mờ của bảng không che nó) → chặn mở chồng nhiều bảng khi bấm liên tục.
  static Future<void> explain([BuildContext? from]) async {
    if (_explaining) return;
    final context = from ?? navigatorKey.currentContext;
    if (context == null) return;
    _explaining = true;
    try {
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (ctx) => ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * .8),
          child: SafeArea(
            child: ListenableBuilder(listenable: RoadTracker.instance, builder: (ctx, _) => _sheet(ctx, RoadTracker.instance.info)),
          ),
        ),
      );
    } finally {
      _explaining = false;
    }
  }

  static Widget _sheet(BuildContext context, RoadInfo? info) {
    final cs = Theme.of(context).colorScheme;
    final t = RoadTracker.instance;
    final p = t.position;
    // Biển tự thêm đang áp ở đây: biển nào do bạn đặt thì hiện màu, còn lại là của OpenStreetMap (xám).
    final mine = p == null
        ? const <CustomSign>[]
        : CustomSigns.instance.activeAt(p, p.speed > 2 && p.heading >= 0 ? p.heading : null, t.base?.street ?? info?.street);
    bool isMine(_Entry e) => mine.any((s) => !s.hides && s.code == e.code);
    final applied = _entries(t.applied);
    // Biển OpenStreetMap bị biển của bạn thay (khác giá trị / loại cùng nhóm) hoặc ẩn đi.
    final overridden = [
      for (final b in _entries(t.base))
        if (AppSettings.instance.signVisible(b.code) && !applied.any((a) => a.code == b.code && a.value == b.value))
          (entry: b, replaced: applied.any((a) => _group(a.code) == _group(b.code))),
    ];
    final current = _entries(info);
    final source = switch (info?.source) {
      'osm' => 'OpenStreetMap (trực tuyến)',
      'saved' => 'Dữ liệu đường đã lưu (máy chủ / máy này)',
      'offline' => 'Dữ liệu tải trước trên máy — đang mất mạng',
      'unavailable' => 'Không lấy được dữ liệu đường lúc này',
      'none' => 'Không có đường OpenStreetMap ở gần',
      _ => 'Đang lấy thông tin…',
    };
    Widget row(Widget sign, String text, {String? deleteCode, String? note, bool grey = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          grey ? DisabledSign(child: sign) : sign,
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text, style: grey ? TextStyle(color: cs.onSurfaceVariant) : null),
                if (note != null) Text(note, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
              ],
            ),
          ),
          if (deleteCode != null)
            IconButton(
              tooltip: 'Xóa biển này ở đoạn đường',
              icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFFF3B30)),
              onPressed: () => deleteRoadSign(context, deleteCode, text),
            ),
        ],
      ),
    );
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      children: [
        Text(
          [info?.street ?? 'Đường chưa có tên', if (info?.ref != null && info!.ref != info.street) info.ref].join(' · '),
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 2),
        Text('Nguồn: $source', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
        const SizedBox(height: 12),
        if (current.isEmpty)
          Text(
            info == null
                ? 'Chưa có vị trí.'
                : overridden.isNotEmpty
                ? 'Không còn biển nào áp dụng ở đoạn này.'
                : 'Chưa có dữ liệu biển báo cho đoạn này.',
            style: TextStyle(color: cs.onSurfaceVariant),
          )
        else
          for (final e in current)
            isMine(e)
                ? row(e.sign, e.label, deleteCode: e.code, note: 'Biển của bạn')
                : row(e.sign, e.label, deleteCode: e.code, note: 'OpenStreetMap'),
        for (final o in overridden)
          row(
            o.entry.sign,
            o.entry.label,
            note: o.replaced ? 'OpenStreetMap · đã thay bằng biển của bạn' : 'OpenStreetMap · bạn đã ẩn',
            grey: true,
          ),
        const SizedBox(height: 8),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            title: const Text('Ý nghĩa các loại biển', style: TextStyle(fontWeight: FontWeight.w600)),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Cả hai loại: biển báo (type 1) và biển chỉ dẫn làn đường (type 2).
              for (final MapEntry(key: type, value: name) in signTypeNames.entries) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 2),
                  child: Text(
                    name,
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
                for (final (sign, text) in [
                  if (type == signTypeRegulatory) ...[
                    (TrafficSign.maxSpeed(50), 'Tốc độ tối đa cho phép (P.127)'),
                    (TrafficSign.minSpeed(30), 'Tốc độ tối thiểu (R.306)'),
                    (TrafficSign.stopping('no_stopping'), 'Cấm dừng và đỗ xe (P.130)'),
                    (TrafficSign.stopping('no_parking'), 'Cấm đỗ xe (P.131a)'),
                    (TrafficSign.stopping('allowed'), 'Được đỗ xe bên phải đường (I.408)'),
                  ],
                  for (final (code, value, text) in _otherSigns)
                    if (signType(code).type == type) (TrafficSign.fromRoadSign(RoadSign(code: code, value: value, label: text))!, text),
                ])
                  row(sign, text),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Dữ liệu lấy từ bản đồ cộng đồng OpenStreetMap, nhiều đoạn đường ở Việt Nam chưa có. '
          'Không hiện biển KHÔNG có nghĩa là không có quy định. Luôn tuân theo biển báo thực tế trên đường. '
          'Biển sai / thiếu: sửa trong Cài đặt → Sửa biển báo.',
          style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
        ),
      ],
    );
  }
}

/// Một biển trong bảng: mã, giá trị (để so trùng), hình, nhãn.
typedef _Entry = ({String code, String? value, Widget sign, String label});

List<_Entry> _entries(RoadInfo? i) => [
  if (i?.maxSpeed case final v?) (code: 'max_speed', value: '$v', sign: TrafficSign.maxSpeed(v), label: 'Tốc độ tối đa $v km/h'),
  if (i?.minSpeed case final v?) (code: 'min_speed', value: '$v', sign: TrafficSign.minSpeed(v), label: 'Tốc độ tối thiểu $v km/h'),
  if (i?.stopping case final v?)
    (
      code: v,
      value: null,
      sign: TrafficSign.stopping(v),
      label: switch (v) {
        'no_stopping' => 'Cấm dừng và đỗ xe',
        'no_parking' => 'Cấm đỗ xe',
        _ => 'Được đỗ xe bên phải đường',
      },
    ),
  for (final s in i?.signs ?? const <RoadSign>[])
    if (TrafficSign.fromRoadSign(s) case final w?) (code: s.code, value: s.value, sign: w, label: s.label),
];

/// Cấm dừng đỗ / cấm đỗ / được đỗ cùng một nhóm (thay nhau).
String _group(String code) => const {'no_stopping', 'no_parking', 'allowed'}.contains(code) ? 'stopping' : code;

/// Các biển khác có thể hiện (mẫu trong bảng giải thích).
const _otherSigns = [
  ('no_overtaking', null, 'Cấm vượt (P.125)'),
  ('no_left_turn', null, 'Cấm rẽ trái, có thể kèm khung giờ (P.123a)'),
  ('no_right_turn', null, 'Cấm rẽ phải, có thể kèm khung giờ (P.123b)'),
  ('no_u_turn', null, 'Cấm quay đầu xe, có thể kèm khung giờ (P.124a)'),
  ('no_trucks', null, 'Cấm xe tải, có thể kèm khung giờ (P.106a)'),
  ('no_cars', null, 'Cấm ô tô (P.103a)'),
  ('no_motorcycles', null, 'Cấm mô tô, xe máy (P.104)'),
  ('max_weight', '10 t', 'Hạn chế tải trọng (P.115)'),
  ('max_height', '4,5 m', 'Hạn chế chiều cao (P.117)'),
  ('max_width', '2,5 m', 'Hạn chế chiều rộng (P.118)'),
  ('one_way', null, 'Đường một chiều (I.407a)'),
  ('lanes', null, 'Hướng đi trên từng làn (R.411), loại xe và tốc độ từng làn (R.415)'),
  (
    'reserved_lane',
    'bus',
    'Làn đường dành riêng cho từng loại xe: ô tô khách, ô tô con, ô tô tải, xe máy, xe buýt, ô tô, xe đạp (R.412a–h)',
  ),
  ('reserved_lane_end', 'bus', 'Hết làn đường dành riêng (R.412i–p)'),
  ('toll', null, 'Đường thu phí'),
  ('speed_camera', null, 'Camera tốc độ phía trước (trong 600 m)'),
];

class _SpeedNow extends StatelessWidget {
  const _SpeedNow({required this.speed, required this.exceeding, this.compact = false});

  final double? speed;
  final bool exceeding;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = exceeding ? const Color(0xFFFF3B30) : cs.onSurface;
    return SizedBox(
      width: compact ? 42 : 52,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            speed == null ? '–' : speed!.round().toString(),
            style: TextStyle(
              fontSize: compact ? 20 : 24,
              height: 1.1,
              fontWeight: FontWeight.w800,
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text('km/h', style: TextStyle(fontSize: 11, color: exceeding ? color : cs.onSurfaceVariant)),
        ],
      ),
    );
  }
}

/// Dải vàng nhắc ghi chú của người dùng ở phía trước: "📝 Hay có ổ gà · 120 m".
class NoteAlert extends StatelessWidget {
  const NoteAlert({super.key, required this.note, this.large = false});

  final NoteAhead note;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final fs = large ? 26.0 : 15.0;
    return Container(
      width: double.infinity,
      color: const Color(0xFFFFCC00),
      padding: EdgeInsets.symmetric(horizontal: large ? 20 : 16, vertical: large ? 14 : 8),
      child: Row(
        children: [
          Icon(Icons.sticky_note_2_rounded, color: Colors.black, size: fs * 1.3),
          SizedBox(width: large ? 12 : 8),
          Expanded(
            child: Text(
              note.note.text,
              maxLines: large ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Colors.black, fontSize: fs, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            formatDistance(note.distance),
            style: TextStyle(color: Colors.black, fontSize: fs * .9, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
