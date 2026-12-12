import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/api.dart';
import '../core/driving_mode.dart';
import '../core/favorites.dart';
import '../core/format.dart';
import '../core/location.dart';
import '../core/models.dart';
import '../core/nearby_cache.dart';
import '../core/notes.dart';
import '../core/road_tracker.dart';
import '../core/settings.dart';
import '../core/system_notifications.dart';
import '../widgets/note_actions.dart';
import '../widgets/open_place.dart';
import '../widgets/quick_sign_bar.dart';
import '../widgets/road_info_bar.dart';
import '../widgets/system_notification_card.dart';
import 'assistant_screen.dart';

/// Chế độ lái xe: điện thoại trên giá đỡ (màn hình xe có thể chạy Google Maps).
///
/// - Nội dung chính: danh sách địa điểm của tab đang chọn (cây xăng, bãi đỗ, dừng nghỉ, yêu thích, ghi chú...),
///   dòng to, bấm là mở app bản đồ dẫn đường. Danh sách tự làm mới khi xe đi thêm ~1 km.
/// - Nút tab cỡ lớn (≥ 64 dp) để bấm nhanh khi dừng đèn đỏ.
/// - Nội dung phụ: tốc độ, tên đường, biển báo — gọn ở trên (màn dọc) hoặc cột trái (màn ngang).
/// - Thanh biển đặt nhanh ở đáy: bấm là đặt biển cho đoạn đang đi.
/// - Thanh trên: thông báo mới nhất của hệ thống thay dòng "Chế độ lái xe" + nút chuông (cần quyền "Truy cập thông báo").
/// Giữ màn hình sáng để app không xuống nền.
class DrivingScreen extends StatefulWidget {
  const DrivingScreen({super.key});

  @override
  State<DrivingScreen> createState() => _DrivingScreenState();
}

class _DrivingScreenState extends State<DrivingScreen> {
  static const _bg = Color(0xFF0B0B0D);
  static const _panel = Color(0xFF1C1C1E);
  static const _text = Color(0xFFF2F2F7);
  static const _sub = Color(0xFF9A9AA2);
  static const _red = Color(0xFFFF453A);
  static const _prefTab = 'driving_tab';

  String? _permissionError;
  final _tts = FlutterTts();

  /// Ghi chú đã đọc trong lần đi qua này (xóa khi xe ra khỏi vùng nhắc để lần sau đi qua lại đọc).
  final _spoken = <String>{};

  PlaceCategory _tab = PlaceCategory.all.first;
  List<Place>? _places;
  bool _loading = false;
  String? _error;

  /// Đang hiện kết quả đã lưu (mất mạng): thời điểm lưu.
  DateTime? _cachedAt;
  Position? _loadedAt;
  DateTime? _loadedTime;

  @override
  void initState() {
    super.initState();
    DrivingMode.instance.setActive(true);
    _tts.setLanguage('vi-VN');
    RoadTracker.instance.addListener(_onTracker);
    WakelockPlus.enable();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    Favorites.instance.load();
    Notes.instance.load();
    SystemNotifications.instance.acquire();
    _startTracking();
    _restoreTab();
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

  /// Mở lại tab dùng lần trước (mặc định Cây xăng).
  Future<void> _restoreTab() async {
    final code = (await SharedPreferences.getInstance()).getString(_prefTab);
    final tab = PlaceCategory.tabs.where((c) => c.code == code).firstOrNull;
    if (!mounted) return;
    if (tab != null) setState(() => _tab = tab);
    _load();
  }

  void _select(PlaceCategory c) {
    if (c.code == _tab.code) {
      _load(); // Bấm lại tab đang chọn: làm mới.
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      _tab = c;
      _places = null;
      _error = null;
      _cachedAt = null;
    });
    SharedPreferences.getInstance().then((p) => p.setString(_prefTab, c.code));
    _load();
  }

  Future<void> _load({bool silent = false}) async {
    final tab = _tab;
    if (tab.isLocal) return;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    Position? pos;
    try {
      pos = LocationService.last ?? await LocationService.current();
      var items = await NavApi.instance.nearby(category: tab.code, lat: pos.latitude, lng: pos.longitude, radius: tab.radius);
      // Ngoại thành / cao tốc ít địa điểm: mở rộng bán kính một lần.
      if (items.isEmpty) {
        items = await NavApi.instance.nearby(
          category: tab.code,
          lat: pos.latitude,
          lng: pos.longitude,
          radius: tab.radius >= 20000 ? 50000 : 10000,
        );
      }
      NearbyCache.instance.save(tab.code, pos.latitude, pos.longitude, items);
      if (!mounted || tab.code != _tab.code) return;
      setState(() {
        _places = items;
        _cachedAt = null;
        _loadedAt = pos;
        _loadedTime = DateTime.now();
      });
    } catch (e) {
      if (!mounted || tab.code != _tab.code) return;
      // Mất mạng: dùng kết quả đã lưu.
      if (pos != null && e is ApiException && e.network) {
        final cached = await NearbyCache.instance.load(tab.code, pos.latitude, pos.longitude);
        if (!mounted || tab.code != _tab.code) return;
        if (cached != null && cached.items.isNotEmpty) {
          setState(() {
            _places = cached.items;
            _cachedAt = cached.savedAt;
            _loadedAt = pos;
            _loadedTime = DateTime.now();
          });
          return;
        }
      }
      if (!silent || _places == null) setState(() => _error = '$e');
    } finally {
      if (mounted && tab.code == _tab.code) setState(() => _loading = false);
    }
  }

  void _onTracker() {
    _announce();
    // Xe đi xa nơi đã tìm (1 km; trạm dừng nghỉ 5 km) và đã ≥ 45 giây: làm mới danh sách lặng lẽ.
    final p = RoadTracker.instance.position;
    final at = _loadedAt;
    if (p == null || at == null || _loading || _tab.isLocal) return;
    final far = LocationService.distance(at.latitude, at.longitude, p.latitude, p.longitude) > (_tab.radius >= 20000 ? 5000 : 1000);
    final old = _loadedTime == null || DateTime.now().difference(_loadedTime!) > const Duration(seconds: 45);
    if (far && old) _load(silent: true);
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
    RoadTracker.instance.removeListener(_onTracker);
    SystemNotifications.instance.release();
    _tts.stop();
    WakelockPlus.disable();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    DrivingMode.instance.setActive(false);
    super.dispose();
  }

  void _voiceNote() =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AssistantScreen(listenOnOpen: true, noteMode: true)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([
            RoadTracker.instance,
            DrivingMode.instance,
            AppSettings.instance,
            Favorites.instance,
            Notes.instance,
          ]),
          builder: (context, _) =>
              LayoutBuilder(builder: (context, box) => box.maxWidth > box.maxHeight ? _landscape(box) : _portrait(box)),
        ),
      ),
    );
  }

  // ───────────── Bố cục ─────────────

  /// Màn dọc: thanh trên · thông tin đường gọn · lưới nút tab 4×2 · danh sách địa điểm (phần lớn màn hình).
  Widget _portrait(BoxConstraints box) {
    final tabH = (box.maxHeight * .08).clamp(56.0, 72.0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: Column(
        children: [
          _topBar(),
          if (_permissionError != null) _permission(),
          const SizedBox(height: 6),
          _roadCompact(),
          if (RoadTracker.instance.noteAhead case final n?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: NoteAlert(note: n, large: true),
              ),
            ),
          const SizedBox(height: 10),
          _tabGrid(columns: 4, height: tabH),
          const SizedBox(height: 10),
          Expanded(child: _list()),
          // Biển đặt nhanh cho đoạn đang đi (hay dùng nhất trước).
          const SizedBox(height: 10),
          QuickSignBar(height: tabH),
        ],
      ),
    );
  }

  /// Màn ngang: cột trái thông tin đường (phụ), bên phải hàng nút tab + danh sách địa điểm (chính).
  Widget _landscape(BoxConstraints box) {
    final left = (box.maxWidth * .34).clamp(240.0, 380.0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: left, child: _roadPanel(box)),
          const SizedBox(width: 12),
          Expanded(
            child: LayoutBuilder(
              builder: (context, right) {
                // Một hàng 8 nút nếu mỗi nút rộng ≥ 48 dp (vùng chạm tối thiểu), không thì 2 hàng × 4.
                final oneRow = (right.maxWidth - 7 * 8) / 8 >= 48;
                return Column(
                  children: [
                    _tabGrid(
                      columns: oneRow ? 8 : 4,
                      height: oneRow ? (box.maxHeight * .17).clamp(56.0, 72.0) : (box.maxHeight * .15).clamp(52.0, 64.0),
                    ),
                    const SizedBox(height: 10),
                    Expanded(child: _list()),
                    const SizedBox(height: 8),
                    QuickSignBar(height: (box.maxHeight * .15).clamp(52.0, 64.0)),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _permission() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Text(_permissionError!, style: const TextStyle(color: _red, fontSize: 15)),
  );

  Widget _topBar({bool compact = false}) {
    final car = DrivingMode.instance.carConnected;
    return Row(
      children: [
        Icon(
          car ? Icons.directions_car_filled_rounded : Icons.directions_car_outlined,
          color: car ? const Color(0xFF30D158) : _sub,
          size: 20,
        ),
        const SizedBox(width: 6),
        // Thông báo mới nhất của hệ thống thay cho dòng "Chế độ lái xe" (bấm để mở).
        Expanded(
          child: SystemNotificationTitle(
            fallback: Text(
              compact ? 'Lái xe' : (car ? 'Chế độ lái xe · Android Auto' : 'Chế độ lái xe'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: _sub, fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        const SizedBox(width: 8),
        const SystemNotificationBell(),
        const SizedBox(width: 8),
        // Nút thoát to, dễ bấm khi xe đã dừng.
        FilledButton.tonalIcon(
          onPressed: () => Navigator.of(context).maybePop(),
          style: FilledButton.styleFrom(
            backgroundColor: _panel,
            foregroundColor: _text,
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 14),
          ),
          icon: const Icon(Icons.close_rounded),
          label: const Text('Thoát', style: TextStyle(fontSize: 16)),
        ),
      ],
    );
  }

  // ───────────── Thông tin đường (phụ) ─────────────

  String _street() {
    final t = RoadTracker.instance;
    return t.info?.street ?? (t.position == null ? 'Đang chờ vị trí…' : 'Đường chưa có tên');
  }

  /// Màn dọc: một khối gọn — tốc độ | tên đường + ghi chú nguồn, dưới là hàng biển. Bấm để xem giải thích biển.
  Widget _roadCompact() {
    final t = RoadTracker.instance;
    final info = t.info;
    final note = _note(info);
    final signs = _signs(info, 44);
    return Material(
      color: _panel,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => RoadInfoBar.explain(context),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _Speed(speed: t.speedKmh, exceeding: t.exceeding, size: 46),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _street(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: _text, fontSize: 22, fontWeight: FontWeight.w800),
                        ),
                        if ([if (info?.ref != null && info!.ref != info.street) info.ref!, if (note.isNotEmpty) note].join(' · ')
                            case final sub when sub.isNotEmpty)
                          Text(
                            sub,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: _sub, fontSize: 13),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Bản đồ biển báo',
                    icon: const Icon(Icons.map_rounded, color: Color(0xFF0A84FF), size: 30),
                    onPressed: () => RoadInfoBar.openMap(context),
                  ),
                ],
              ),
              if (signs.isNotEmpty) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 44,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: signs.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, i) => signs[i],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Màn ngang: cột trái — thanh trên, tốc độ, tên đường, biển (cuộn nếu nhiều), nhắc ghi chú.
  Widget _roadPanel(BoxConstraints box) {
    final t = RoadTracker.instance;
    final info = t.info;
    final note = _note(info);
    final signSize = (box.maxHeight * .14).clamp(40.0, 60.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _topBar(compact: true),
        if (_permissionError != null) _permission(),
        const SizedBox(height: 6),
        Expanded(
          child: Material(
            color: _panel,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => RoadInfoBar.explain(context),
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  Row(
                    children: [
                      _Speed(speed: t.speedKmh, exceeding: t.exceeding, size: (box.maxHeight * .17).clamp(44.0, 72.0)),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Bản đồ biển báo',
                        icon: const Icon(Icons.map_rounded, color: Color(0xFF0A84FF), size: 30),
                        onPressed: () => RoadInfoBar.openMap(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _street(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: _text, fontSize: 22, fontWeight: FontWeight.w800, height: 1.15),
                  ),
                  if (info?.ref != null && info!.ref != info.street)
                    Text(
                      info.ref!,
                      style: const TextStyle(color: _sub, fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 8, children: _signs(info, signSize)),
                  if (note.isNotEmpty) ...[const SizedBox(height: 8), Text(note, style: const TextStyle(color: _sub, fontSize: 12))],
                  if (t.noteAhead case final n?) ...[
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: NoteAlert(note: n),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _signs(RoadInfo? info, double size) => [
    if (info?.maxSpeed != null) TrafficSign.maxSpeed(info!.maxSpeed!, size: size),
    if (info?.minSpeed != null) TrafficSign.minSpeed(info!.minSpeed!, size: size),
    if (info?.stopping != null) TrafficSign.stopping(info!.stopping!, size: size),
    for (final x in info?.signs ?? const <RoadSign>[]) ?TrafficSign.fromRoadSign(x, size: size),
  ];

  String _note(RoadInfo? info) => switch (info?.source) {
    'unavailable' => 'Không lấy được dữ liệu đường',
    'offline' => 'Mất mạng — dữ liệu tải trước',
    null => 'Đang lấy thông tin đường…',
    // Tắt chú thích nguồn dữ liệu trong Cài đặt.
    _ when !AppSettings.instance.showDataNote => '',
    _ when !info!.hasSigns => 'Chưa có dữ liệu biển báo',
    _ => 'Theo OpenStreetMap',
  };

  // ───────────── Nút tab ─────────────

  /// 7 tab + nút ghi chú bằng giọng nói; [columns] = 4 (2 hàng, màn dọc) hoặc 8 (1 hàng, màn ngang).
  Widget _tabGrid({required int columns, required double height}) {
    final buttons = <Widget>[
      for (final c in PlaceCategory.tabs)
        _TabButton(icon: c.icon, label: c.short, color: c.color, selected: c.code == _tab.code, onTap: () => _select(c)),
      _TabButton(
        icon: Icons.mic_rounded,
        label: 'Nói ghi chú',
        color: const Color(0xFF0A84FF),
        selected: false,
        filled: true,
        onTap: _voiceNote,
      ),
    ];
    final rows = <Widget>[];
    for (var i = 0; i < buttons.length; i += columns) {
      if (i > 0) rows.add(const SizedBox(height: 8));
      rows.add(
        SizedBox(
          height: height,
          child: Row(
            children: [
              for (var j = i; j < i + columns; j++) ...[
                if (j > i) const SizedBox(width: 8),
                Expanded(child: j < buttons.length ? buttons[j] : const SizedBox()),
              ],
            ],
          ),
        ),
      );
    }
    return Column(children: rows);
  }

  // ───────────── Danh sách (chính) ─────────────

  Widget _list() {
    if (_tab.isFavorites) {
      return _rows(_sorted(Favorites.instance.items), empty: 'Chưa có địa điểm yêu thích.\nLưu bằng nút ☆ ở màn hình chính.');
    }
    if (_tab.isNotes) {
      final notes = Notes.instance.items;
      return _rows(
        _sorted([for (final n in notes) Place(id: n.id, name: n.text, address: n.street ?? '', lat: n.lat, lng: n.lng)]),
        empty: 'Chưa có ghi chú.\nBấm "Nói ghi chú" rồi nói, vd "đoạn này hay có ổ gà".\nNhấn giữ một ghi chú để xóa.',
      );
    }
    if (_places == null && _loading) {
      return const Center(child: CircularProgressIndicator(color: _text));
    }
    if (_error != null && _places == null) {
      return _message(Icons.cloud_off_rounded, _error!, retry: true);
    }
    return Column(
      children: [
        if (_loading) const LinearProgressIndicator(minHeight: 2, color: Color(0xFF0A84FF), backgroundColor: Colors.transparent),
        if (_cachedAt != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                const Icon(Icons.cloud_off_rounded, size: 18, color: Color(0xFFFF9F0A)),
                const SizedBox(width: 6),
                Text(
                  'Mất mạng — kết quả lưu lúc ${_cachedAt!.hour.toString().padLeft(2, '0')}:${_cachedAt!.minute.toString().padLeft(2, '0')}',
                  style: const TextStyle(color: _sub, fontSize: 14),
                ),
              ],
            ),
          ),
        Expanded(child: _rows(_sorted(_places ?? const []), empty: 'Không có ${_tab.label.toLowerCase()} nào gần đây.', retry: true)),
      ],
    );
  }

  void _deleteNote(String id) {
    final n = Notes.instance.items.where((x) => x.id == id).firstOrNull;
    if (n != null) confirmDeleteNote(context, n);
  }

  /// Khoảng cách tính lại theo vị trí hiện tại (xe đang chạy), gần nhất lên đầu.
  List<Place> _sorted(List<Place> items) {
    final p = RoadTracker.instance.position ?? LocationService.last;
    if (p == null) return items;
    return [
      for (final x in items)
        if (x.hasLocation)
          Place(
            id: x.id,
            name: x.name,
            address: x.address,
            lat: x.lat,
            lng: x.lng,
            distanceM: LocationService.distance(p.latitude, p.longitude, x.lat!, x.lng!).round(),
          ),
    ]..sort((a, b) => a.distanceM!.compareTo(b.distanceM!));
  }

  Widget _rows(List<Place> items, {required String empty, bool retry = false}) {
    if (items.isEmpty) return _message(_tab.icon, empty, retry: retry);
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: ColoredBox(
        color: _panel,
        child: ListView.separated(
          padding: EdgeInsets.zero,
          itemCount: math.min(items.length, 20),
          separatorBuilder: (_, _) => const Divider(height: 1, thickness: .5, indent: 72, color: Color(0xFF38383A)),
          itemBuilder: (_, i) => _PlaceRow(
            place: items[i],
            category: _tab,
            onTap: () => openPlace(context, items[i]),
            // Ghi chú: nhấn giữ để xóa (có hỏi lại).
            onLongPress: _tab.isNotes ? () => _deleteNote(items[i].id) : null,
          ),
        ),
      ),
    );
  }

  Widget _message(IconData icon, String text, {bool retry = false}) => Center(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: _sub, size: 40),
          const SizedBox(height: 10),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: _sub, fontSize: 17, height: 1.3),
          ),
          if (retry) ...[
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: _load,
              style: FilledButton.styleFrom(backgroundColor: _panel, foregroundColor: _text, minimumSize: const Size(140, 48)),
              child: const Text('Thử lại', style: TextStyle(fontSize: 16)),
            ),
          ],
        ],
      ),
    ),
  );
}

/// Nút tab cỡ lớn chỉ có biểu tượng; tab đang chọn có nền màu + viền.
class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
    this.filled = false,
  });

  final IconData icon;
  final String label;
  final Color color;
  final bool selected;
  final bool filled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = filled ? color : (selected ? color.withValues(alpha: .28) : _DrivingScreenState._panel);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: selected ? color : Colors.transparent, width: 2),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          // Chỉ icon (không chữ) cho gọn khi lái; tên đọc được qua trợ năng (Semantics) và khi nhấn giữ (Tooltip).
          child: Tooltip(
            message: label,
            child: LayoutBuilder(
              builder: (context, box) => Center(
                child: Icon(
                  icon,
                  size: (math.min(box.maxWidth, box.maxHeight) * .5).clamp(26.0, 40.0),
                  color: filled || selected ? Colors.white : color,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Một địa điểm: dòng cao ≥ 72 dp, tên to, khoảng cách to bên phải; bấm để dẫn đường.
class _PlaceRow extends StatelessWidget {
  const _PlaceRow({required this.place, required this.category, required this.onTap, this.onLongPress});

  final Place place;
  final PlaceCategory category;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 72),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(color: category.color.withValues(alpha: .2), borderRadius: BorderRadius.circular(13)),
                child: Icon(category.icon, color: category.color, size: 26),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      place.name,
                      // Tên dài (vd "Petrolimex CH số 12 - Đại lộ Thăng Long") xuống 2 dòng thay vì bị cắt.
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: _DrivingScreenState._text, fontSize: 19, fontWeight: FontWeight.w700, height: 1.2),
                    ),
                    if (place.address.isNotEmpty)
                      Text(
                        place.address,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _DrivingScreenState._sub, fontSize: 14),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (place.distanceM != null)
                Text(
                  formatDistance(place.distanceM),
                  style: const TextStyle(
                    color: _DrivingScreenState._text,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              const SizedBox(width: 8),
              const Icon(Icons.navigation_rounded, color: Color(0xFF0A84FF), size: 26),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tốc độ hiện tại; vượt tốc độ tối đa thì chuyển đỏ và có viền.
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
      padding: EdgeInsets.symmetric(horizontal: size * .2, vertical: size * .08),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * .3),
        color: exceeding ? _DrivingScreenState._red.withValues(alpha: .16) : Colors.transparent,
        border: Border.all(color: exceeding ? _DrivingScreenState._red : Colors.transparent, width: 2.5),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            speed == null ? '–' : speed!.round().toString(),
            style: TextStyle(
              color: color,
              fontSize: size,
              height: 1,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(
            'km/h',
            style: TextStyle(
              color: exceeding ? color : _DrivingScreenState._sub,
              fontSize: math.max(11, size * .24),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
