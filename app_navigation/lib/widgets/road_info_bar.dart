import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../core/notes.dart';
import '../core/road_tracker.dart';
import '../core/settings.dart';
import 'traffic_sign.dart';

export 'traffic_sign.dart';
import '../core/nav_key.dart';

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
          final hPad = compact ? 10.0 : 16.0;
          final gap = compact ? 6.0 : 8.0;

          // Phần cố định: lề + ô tốc độ + các biển. Tên đường còn < 110dp thì đưa biển xuống dòng dưới.
          final fixed = hPad + 12 + (compact ? 42 : 52) + 12 + signs.length * (signSize + gap);
          final stacked = signs.isNotEmpty && width - fixed < 110;

          return Padding(
            padding: EdgeInsets.fromLTRB(hPad, compact ? 6 : 10, 12, compact ? 6 : 10),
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
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(spacing: gap, runSpacing: gap, children: signs),
                    ],
                  )
                : Row(
                    children: [
                      speedBox,
                      const SizedBox(width: 12),
                      Expanded(child: text),
                      for (final sign in signs) ...[SizedBox(width: gap), sign],
                    ],
                  ),
          );
        },
      ),
    );
  }

  /// Bảng giải thích biển báo. Thanh này nằm ngoài Navigator nên mặc định dùng context của Navigator gốc.
  static void explain([BuildContext? from]) {
    final context = from ?? navigatorKey.currentContext;
    if (context == null) return;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Thông tin đoạn đường', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              for (final (sign, text) in [
                (TrafficSign.maxSpeed(50), 'Tốc độ tối đa cho phép (P.127)'),
                (TrafficSign.minSpeed(30), 'Tốc độ tối thiểu (R.306)'),
                (TrafficSign.stopping('no_stopping'), 'Cấm dừng và đỗ xe (P.130)'),
                (TrafficSign.stopping('no_parking'), 'Cấm đỗ xe (P.131a)'),
                (TrafficSign.stopping('allowed'), 'Được đỗ xe bên phải đường (I.408)'),
                for (final (code, value, text) in _otherSigns)
                  (TrafficSign.fromRoadSign(RoadSign(code: code, value: value, label: text))!, text),
              ])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      sign,
                      const SizedBox(width: 14),
                      Expanded(child: Text(text)),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              const Text(
                'Dữ liệu lấy từ bản đồ cộng đồng OpenStreetMap, nhiều đoạn đường ở Việt Nam chưa có. '
                'Biển chỉ hiện khi có dữ liệu; không hiện biển KHÔNG có nghĩa là không có quy định. '
                'Luôn tuân theo biển báo thực tế trên đường.',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Các biển khác có thể hiện (mẫu trong bảng giải thích).
const _otherSigns = [
  ('no_overtaking', null, 'Cấm vượt (P.125)'),
  ('no_trucks', null, 'Cấm xe tải, có thể kèm khung giờ (P.106a)'),
  ('no_cars', null, 'Cấm ô tô (P.103a)'),
  ('no_motorcycles', null, 'Cấm mô tô, xe máy (P.104)'),
  ('max_weight', '10 t', 'Hạn chế tải trọng (P.115)'),
  ('max_height', '4,5 m', 'Hạn chế chiều cao (P.117)'),
  ('max_width', '2,5 m', 'Hạn chế chiều rộng (P.118)'),
  ('one_way', null, 'Đường một chiều (I.407a)'),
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
