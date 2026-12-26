import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/keep_awake.dart';
import '../core/native.dart';
import '../core/urls.dart';
import '../widgets/common.dart';

/// Tên miền gốc để so hai địa chỉ có cùng trang không (a.phim.com và phim.com là một).
String siteOf(String url) {
  final h = (Uri.tryParse(url)?.host ?? '').toLowerCase();
  if (h.contains(':') || RegExp(r'^[\d.]+$').hasMatch(h)) return h;
  final p = h.split('.');
  if (p.length < 3) return h;
  final second = const {'com', 'net', 'org', 'edu', 'gov', 'co', 'ac', 'info'}.contains(p[p.length - 2]);
  return p.sublist(p.length - (second && p.last.length == 2 ? 3 : 2)).join('.');
}

/// Video đang xem, do trang (hoặc khung nhúng trong trang) báo về.
class TvVideo {
  TvVideo._(Map<String, dynamic> j)
    : playing = j['play'] == true,
      position = _num(j['pos']),
      duration = _num(j['dur']),
      rate = _num(j['rate'], 1),
      loud = j['loud'] == true,
      area = _num(j['area']),
      cinema = j['cin'] == true,
      captions = [for (final c in (j['cc'] as List? ?? const []).take(30)) clip('$c', 40)],
      caption = (j['ccOn'] as num?)?.toInt() ?? -1;

  static double _num(Object? v, [double or = 0]) => v is num && v.isFinite ? v.toDouble() : or;

  final bool playing;

  /// Giây. [duration] = 0: phát trực tiếp, không tua được.
  final double position;
  final double duration;
  final double rate;
  final bool loud;
  final double area;
  final bool cinema;
  final List<String> captions;
  final int caption;
  final at = DateTime.now();

  /// Vị trí ước tính lúc này.
  double get now {
    if (!playing) return position;
    final p = position + DateTime.now().difference(at).inMilliseconds / 1000 * rate;
    return duration > 0 && p > duration ? duration : p;
  }

  Map<String, Object?> toJson() => {
    'play': playing,
    'pos': double.parse(now.toStringAsFixed(1)),
    'dur': double.parse(duration.toStringAsFixed(1)),
    'rate': rate,
    'cc': captions,
    'ccOn': caption,
    'cin': cinema,
  };
}

/// Xem phim trên TV: gom trạng thái từ các khung của trang, gửi lệnh tới đúng khung, chặn trang quảng cáo.
class TvMedia extends ChangeNotifier {
  TvMedia({required this.onPhone, required this.currentUrl});

  /// Có thay đổi đáng báo cho điện thoại (không gọi cho từng nhịp thời gian, tránh tốn lượt gửi Pusher).
  final VoidCallback onPhone;
  final String Function() currentUrl;

  static const _login =
      r'(^|\.)(accounts\.google\.com|facebook\.com|appleid\.apple\.com|login\.microsoftonline\.com|login\.live\.com|zalo\.me|github\.com|twitter\.com|x\.com)$';

  bool autoFullscreen = true;
  int adLevel = 2;

  /// WebView vẽ thẳng lên màn hình: toàn màn hình bằng CSS để không tạo thêm lớp hiển thị khác.
  bool direct = false;

  final _frames = <String, TvVideo>{};
  bool _player = false;
  String _link = '';
  DateTime _linkAt = DateTime(2000);
  TvVideo? _told;

  /// Trang vừa chặn, để điện thoại có thể cho mở.
  String blocked = '';
  int blockedCount = 0;
  DateTime _blockedAt = DateTime(2000);

  /// Hiện thanh thời gian trên TV trong chốc lát.
  final osd = ValueNotifier(false);
  Timer? _osdTimer;

  MapEntry<String, TvVideo>? get _best {
    MapEntry<String, TvVideo>? best;
    double score(TvVideo v) => v.area + (v.playing ? 1e9 : 0) + (v.playing && v.loud ? 1e9 : 0);
    for (final e in _frames.entries) {
      if (best == null || score(e.value) > score(best.value)) best = e;
    }
    return best;
  }

  TvVideo? get video => _best?.value;
  bool get cinema => _frames.values.any((v) => v.cinema);

  void onMessage(String raw) {
    final Map<String, dynamic> m;
    try {
      m = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    final frame = '${m['f']}';
    final url = m['url'] is String ? m['url'] as String : '';
    switch (m['t']) {
      case 'media':
        if (_frames.length > 20) _frames.clear();
        _frames[frame] = TvVideo._(m);
        _changed();
      case 'none':
        if (_frames.remove(frame) != null) _changed();
      case 'player':
        _player = true;
      case 'link':
        _link = url;
        _linkAt = DateTime.now();
      case 'blocked':
        _report(url);
    }
  }

  void _changed() {
    final v = video;
    KeepAwake.set('video', on: v?.playing ?? false);
    notifyListeners();
    final t = _told;
    final same =
        (v == null) == (t == null) &&
        (v == null ||
            v.playing == t!.playing &&
                v.rate == t.rate &&
                v.duration == t.duration &&
                v.cinema == t.cinema &&
                v.caption == t.caption &&
                listEquals(v.captions, t.captions) &&
                (v.now - t.now).abs() < 2);
    if (same) return;
    _told = v;
    onPhone();
  }

  /// Bắt đầu tải trang khác trong khung chính.
  void reset() {
    _player = false;
    _frames.clear();
    _changed();
  }

  void configure({bool? autoFullscreen, int? adLevel, bool? direct}) {
    this.autoFullscreen = autoFullscreen ?? this.autoFullscreen;
    this.adLevel = (adLevel ?? this.adLevel).clamp(0, 3);
    this.direct = direct ?? this.direct;
    unawaited(
      Native.configurePages(
        this.adLevel,
        jsonEncode({'c': 'cfg', 'auto': this.autoFullscreen, 'block': this.adLevel, 'full': !this.direct}),
      ),
    );
  }

  void _send(String? frame, Map<String, Object?> m) => unawaited(Native.mediaSend(frame, jsonEncode(m)));

  /// Lệnh cho video đang xem. false: trang không báo video nào.
  bool command(String c, [Object? v]) {
    final b = _best;
    if (b == null) return false;
    _send(b.key, {'c': c, 'v': v});
    if (c != 'enter' && c != 'cc') showOsd();
    return true;
  }

  void leaveCinema() => _send(null, const {'c': 'leave'});
  void pauseAll() => _send(null, const {'c': 'pause'});

  void showOsd() {
    osd.value = true;
    _osdTimer?.cancel();
    _osdTimer = Timer(const Duration(seconds: 3), () => osd.value = false);
  }

  /// Có cho khung chính chuyển sang [url] không. Chỉ chặn ở trang có trình phát, khi trang tự nhảy sang tên miền khác
  /// mà người dùng không bấm một liên kết nhìn thấy được.
  Future<bool> allow(String url) async {
    if (adLevel == 0 || !_player || siteOf(url) == siteOf(currentUrl())) return true;
    if (RegExp(_login, caseSensitive: false).hasMatch(Uri.tryParse(url)?.host ?? '')) return true;
    // Mức mạnh: chặn cả liên kết bấm thật ra ngoài trang phim; điện thoại có nút "Vẫn mở".
    // Tin báo "người dùng bấm liên kết" đi đường khác nên có thể đến sau.
    for (var i = 0; adLevel < 3 && i < 5; i++) {
      if (_link.isNotEmpty && DateTime.now().difference(_linkAt) < const Duration(seconds: 5)) return true;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    _report(url);
    toast('Đã chặn trang quảng cáo');
    return false;
  }

  void _report(String url) {
    // Trang quảng cáo thường gọi dồn dập: chỉ báo lại sau một lúc.
    final now = DateTime.now();
    if (!isWeb(url) || now.difference(_blockedAt) < const Duration(seconds: 8)) return;
    _blockedAt = now;
    blocked = clip(url, 1000);
    blockedCount++;
    onPhone();
  }
}
