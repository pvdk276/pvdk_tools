import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/driving_mode.dart';
import '../core/location.dart';
import '../core/models.dart';
import '../core/road_tracker.dart';
import '../core/settings.dart';
import '../widgets/road_info_bar.dart';
import 'assistant_screen.dart';

/// Chế độ lái xe: điện thoại trên giá đỡ, màn hình xe chạy Google Maps.
/// Chữ / biển thật to để liếc nhìn, không cần chạm; giữ màn hình sáng để app không xuống nền.
class DrivingScreen extends StatefulWidget {
  const DrivingScreen({super.key});

  @override
  State<DrivingScreen> createState() => _DrivingScreenState();
}

class _DrivingScreenState extends State<DrivingScreen> {
  static const _bg = Color(0xFF0B0B0D);
  static const _text = Color(0xFFF2F2F7);
  static const _sub = Color(0xFF9A9AA2);
  static const _red = Color(0xFFFF453A);

  String? _permissionError;
  final _tts = FlutterTts();

  /// Ghi chú đã đọc trong lần đi qua này (xóa khi xe ra khỏi vùng nhắc để lần sau đi qua lại đọc).
  final _spoken = <String>{};

  @override
  void initState() {
    super.initState();
    DrivingMode.instance.setActive(true);
    _tts.setLanguage('vi-VN');
    RoadTracker.instance.addListener(_announce);
    WakelockPlus.enable();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _startTracking();
  }

  Future<void> _startTracking() async {
    try {
      await LocationService.ensurePermission();
      await RoadTracker.instance.start();
      if (mounted && _permissionError != null) setState(() => _permissionError = null);
    } catch (e) {
      if (mounted) setState(() => _permissionError = '$e');
    }
  }

  /// Đọc to ghi chú khi vừa tới vùng nhắc.
  void _announce() {
    final n = RoadTracker.instance.noteAhead;
    if (n == null) {
      _spoken.clear();
      return;
    }
    _spoken.retainWhere((id) => id == n.note.id);
    if (_spoken.add(n.note.id) && AppSettings.instance.noteVoice) _tts.speak('Ghi chú phía trước: ${n.note.text}');
  }

  @override
  void dispose() {
    RoadTracker.instance.removeListener(_announce);
    _tts.stop();
    WakelockPlus.disable();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    DrivingMode.instance.setActive(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([RoadTracker.instance, DrivingMode.instance, AppSettings.instance]),
          builder: (context, _) => LayoutBuilder(builder: (context, box) => _body(box)),
        ),
      ),
    );
  }

  Widget _body(BoxConstraints box) {
    final t = RoadTracker.instance;
    final info = t.info;
    final landscape = box.maxWidth > box.maxHeight;
    final short = math.min(box.maxWidth, box.maxHeight);

    final speedBlock = _Speed(speed: t.speedKmh, exceeding: t.exceeding, size: short * (landscape ? .34 : .3));
    final signs = _signs(info, short * (landscape ? .24 : .22));
    final street = Text(
      info?.street ?? (t.position == null ? 'Đang chờ vị trí…' : 'Đường chưa có tên'),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: landscape ? TextAlign.start : TextAlign.center,
      style: TextStyle(color: _text, fontSize: (short * .085).clamp(24, 44), fontWeight: FontWeight.w800, height: 1.15),
    );
    final ref = info?.ref != null && info!.ref != info.street
        ? Text(info.ref!, style: TextStyle(color: _sub, fontSize: (short * .05).clamp(16, 26), fontWeight: FontWeight.w600))
        : null;
    final note = Text(
      _note(info),
      textAlign: landscape ? TextAlign.start : TextAlign.center,
      style: const TextStyle(color: _sub, fontSize: 14),
    );

    final content = landscape
        ? Row(
            children: [
              Expanded(flex: 4, child: Center(child: speedBlock)),
              const SizedBox(width: 24),
              Expanded(
                flex: 6,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [street, ?ref, const SizedBox(height: 20), signs, const SizedBox(height: 16), note],
                ),
              ),
            ],
          )
        : Column(
            children: [
              Expanded(flex: 5, child: Center(child: speedBlock)),
              street,
              ?ref,
              const SizedBox(height: 28),
              signs,
              const Spacer(flex: 2),
              note,
              const SizedBox(height: 8),
            ],
          );

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 12, 12),
      child: Column(
        children: [
          _topBar(),
          if (_permissionError != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(_permissionError!, style: const TextStyle(color: _red, fontSize: 16)),
            ),
          if (t.noteAhead case final n?)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: ClipRRect(borderRadius: BorderRadius.circular(16), child: NoteAlert(note: n, large: true)),
            ),
          Expanded(child: content),
          // Ghi chú nhanh bằng giọng nói: một nút to, nói xong tự lưu và quay lại.
          Align(
            alignment: landscape ? Alignment.centerRight : Alignment.center,
            child: FilledButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const AssistantScreen(listenOnOpen: true, noteMode: true)),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF2C2C2E),
                foregroundColor: _text,
                minimumSize: const Size(200, 56),
                textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
              icon: const Icon(Icons.mic_rounded, size: 28),
              label: const Text('Ghi chú'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _topBar() {
    final car = DrivingMode.instance.carConnected;
    return Row(
      children: [
        Icon(car ? Icons.directions_car_filled_rounded : Icons.directions_car_outlined, color: car ? const Color(0xFF30D158) : _sub),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            car ? 'Chế độ lái xe · Đã kết nối Android Auto' : 'Chế độ lái xe',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: _sub, fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
        IconButton(
          tooltip: 'Giải thích biển báo',
          onPressed: () => RoadInfoBar.explain(context),
          icon: const Icon(Icons.info_outline_rounded, color: _sub),
        ),
        // Nút thoát to, dễ bấm khi xe đã dừng.
        FilledButton.tonalIcon(
          onPressed: () => Navigator.of(context).maybePop(),
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF2C2C2E),
            foregroundColor: _text,
            minimumSize: const Size(0, 48),
          ),
          icon: const Icon(Icons.close_rounded),
          label: const Text('Thoát', style: TextStyle(fontSize: 16)),
        ),
      ],
    );
  }

  Widget _signs(RoadInfo? info, double size) {
    final items = <(Widget, String)>[
      if (info?.maxSpeed != null) (TrafficSign.maxSpeed(info!.maxSpeed!, size: size), 'Tối đa'),
      if (info?.minSpeed != null) (TrafficSign.minSpeed(info!.minSpeed!, size: size), 'Tối thiểu'),
      if (info?.stopping != null)
        (
          TrafficSign.stopping(info!.stopping!, size: size),
          switch (info.stopping) {
            'no_stopping' => 'Cấm dừng, đỗ',
            'no_parking' => 'Cấm đỗ',
            _ => 'Được đỗ',
          },
        ),
      for (final x in info?.signs ?? const <RoadSign>[])
        if (TrafficSign.fromRoadSign(x, size: size) case final sign?) (sign, _short(x)),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: size * .3,
      runSpacing: 12,
      alignment: WrapAlignment.center,
      children: [
        for (final (sign, label) in items)
          SizedBox(
            width: math.max(size * 1.4, 96),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                sign,
                const SizedBox(height: 6),
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: _sub, fontSize: 15, fontWeight: FontWeight.w600, height: 1.2),
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// Nhãn ngắn dưới biển (màn hình lái xe cần gọn): "Cấm xe tải 06:00–21:00", "Camera 350 m".
  String _short(RoadSign x) => switch (x.code) {
    'speed_camera' => 'Camera ${x.value ?? ''}'.trim(),
    'no_trucks' || 'no_cars' || 'no_motorcycles' || 'no_motor_vehicles' => x.label,
    'max_weight' => 'Tải trọng ${x.value ?? ''}',
    'max_height' => 'Cao ${x.value ?? ''}',
    'max_width' => 'Rộng ${x.value ?? ''}',
    'no_overtaking' => 'Cấm vượt',
    'one_way' => 'Một chiều',
    'toll' => 'Thu phí',
    _ => x.label,
  };

  String _note(RoadInfo? info) => switch (info?.source) {
    'unavailable' => 'Không lấy được dữ liệu đường lúc này',
    'offline' => 'Mất mạng — dùng dữ liệu đường đã tải trước',
    null => 'Đang lấy thông tin đường…',
    // Tắt chú thích nguồn dữ liệu trong Cài đặt.
    _ when !AppSettings.instance.showDataNote => '',
    _ when !info!.hasSigns =>
      'Chưa có dữ liệu biển báo cho đoạn này — tuân theo biển báo thực tế',
    _ => 'Theo OpenStreetMap — luôn tuân theo biển báo thực tế',
  };
}

/// Tốc độ hiện tại cỡ lớn; vượt tốc độ tối đa thì chuyển đỏ và có viền nhấp nháy.
class _Speed extends StatelessWidget {
  const _Speed({required this.speed, required this.exceeding, required this.size});

  final double? speed;
  final bool exceeding;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = exceeding ? _DrivingScreenState._red : _DrivingScreenState._text;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: EdgeInsets.symmetric(horizontal: size * .18, vertical: size * .06),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * .2),
        color: exceeding ? _DrivingScreenState._red.withValues(alpha: .14) : Colors.transparent,
        border: Border.all(color: exceeding ? _DrivingScreenState._red : Colors.transparent, width: 3),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            child: Text(
              speed == null ? '–' : speed!.round().toString(),
              style: TextStyle(
                color: color,
                fontSize: size,
                height: 1,
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          Text('km/h', style: TextStyle(color: exceeding ? color : _DrivingScreenState._sub, fontSize: size * .16, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
