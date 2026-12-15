import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../state/app_state.dart';
import 'ai_guide.dart';
import 'ai_mascot.dart';
import 'common.dart';

/// Navigator của app: trợ lý nằm phía trên Navigator nên cần khóa này để mở popup chat.
final aiNavigatorKey = GlobalKey<NavigatorState>();

/// Trợ lý AI chạy model cục bộ (Ollama) → chờ lâu hơn request thường.
const _aiTimeout = Duration(seconds: 180);

/// Câu hỏi khi bấm vào icon trợ lý.
const _overviewQuestion = 'Tóm tắt tổng quan tình hình tài chính của mình tháng này và cho mình 3 lời khuyên.';

/// Câu hỏi mẫu cho người mới (khi chưa có gợi ý theo màn hình).
const _starterChips = [
  'Hướng dẫn mình dùng app này từng bước',
  'Chi 10k cho đi chợ',
  'Nhận lương 15 triệu',
  'Làm sao để mỗi tháng để dành được tiền?',
  'Kế hoạch chi tiêu là gì?',
];

/// Màn hình hiện tại (gửi kèm để trợ lý gợi ý / trả lời phù hợp).
/// [base] = tab đang mở; màn hình mở chồng lên (VD form giao dịch) đẩy vào ngăn xếp.
class AiScreen {
  static String _base = 'dashboard';
  static final _stack = <String>[];

  /// Báo khi màn hình hiện tại đổi (trợ lý hiện giới thiệu / lời nhắc ngay). Có thể đổi trong lúc build
  /// → người nghe phải hoãn setState (Timer).
  static final changed = ValueNotifier<String>('dashboard');

  static String get base => _base;

  static set base(String v) {
    _base = v;
    changed.value = current;
  }

  static String get current => _stack.isNotEmpty ? _stack.last : _base;

  static void push(String screen) {
    _stack.add(screen);
    changed.value = current;
  }

  static void pop(String screen) {
    _stack.remove(screen);
    changed.value = current;
  }
}

/// Đếm popup (dialog, bottom sheet, menu) đang mở → ẩn trợ lý để không đè lên popup.
class AiRouteObserver extends NavigatorObserver {
  static final instance = AiRouteObserver();
  final popups = ValueNotifier<int>(0);

  @override
  void didPush(Route route, Route? previousRoute) {
    if (route is PopupRoute) popups.value++;
  }

  @override
  void didPop(Route route, Route? previousRoute) => _gone(route);

  @override
  void didRemove(Route route, Route? previousRoute) => _gone(route);

  void _gone(Route route) {
    if (route is PopupRoute && popups.value > 0) popups.value--;
  }
}

Map<String, dynamic> _scope(AppState s, String screen) => {
  'screen': screen,
  'year': s.year,
  'month': s.monthNo,
  'member_id': s.memberFilter,
};

/// Danh sách gợi ý của một màn hình / tháng, xoay vòng lần lượt.
class _Suggestions {
  _Suggestions(this.items) : fetchedAt = DateTime.now();

  final List<Map> items;
  final DateTime fetchedAt;
  int _next = 0;

  bool get exhausted => _next >= items.length;
  void restart() => _next = 0;
  Map next() => items[_next++];
}

/// Icon trợ lý AI nổi trên mọi màn hình (kéo thả được). Bong bóng cạnh icon hiện 3 giây rồi tự đóng,
/// khoảng 10 giây sau hiện câu khác, xoay vòng: lời nhắc → gợi ý của AI → mẹo hướng dẫn.
/// Vào màn hình mới: câu hướng dẫn (giới thiệu / mẹo của màn đó) luôn hiện đầu tiên. Bấm gợi ý → làm hành động / hỏi trợ lý; bấm icon → chat.
/// Nhấn giữ 3 giây vào một mục bất kỳ trên màn hình → trợ lý giải thích mục đó.
class AiOverlay extends StatefulWidget {
  const AiOverlay({super.key, required this.child});

  final Widget child;

  @override
  State<AiOverlay> createState() => _AiOverlayState();
}

class _AiOverlayState extends State<AiOverlay> with SingleTickerProviderStateMixin {
  static const _size = 56.0;
  static const _margin = 12.0;

  /// Bong bóng đóng xong 10 giây mới hiện câu kế tiếp.
  static const _interval = Duration(seconds: 10);

  /// Mỗi câu (kể cả giới thiệu màn hình) hiện 10 giây rồi tự đóng.
  static const _visibleFor = Duration(seconds: 10);

  static const _statusMaxAge = Duration(minutes: 10);

  /// Nhấn giữ để hỏi: đủ 3 giây mới hỏi; hiệu ứng bắt đầu ở 15% (~0,45 giây) để chạm thường không bị nhấp nháy.
  static const _holdFor = Duration(seconds: 3);
  static const _holdShowAt = .15;
  static const _holdSlop = 12.0;

  /// Dịch quá ngưỡng này (px) mới tính là kéo; nhỏ hơn = bấm.
  static const _dragSlop = 4.0;

  Offset? _pos;
  bool _dragging = false;

  /// Vị trí icon trong lúc kéo: cập nhật qua notifier (chỉ dựng lại icon), không setState cả lớp phủ mỗi khung hình.
  final _dragPos = ValueNotifier<Offset?>(null);
  Timer? _autoHide;
  String? _lastMessage;

  /// Vừa vào màn hình mới (hoặc mới mở app): lượt kế tiếp hiện câu hướng dẫn trước.
  bool _helpFirst = true;
  Offset? _downAt;
  Offset _startPos = Offset.zero;
  Timer? _timer;
  AiNudge? _shown;

  /// Lượt xoay vòng nguồn câu (lời nhắc / gợi ý AI / mẹo) và vị trí mẹo theo màn hình.
  int _turn = 0;
  final _tipIndex = <String, int>{};
  DateTime? _pausedUntil;

  late final AnimationController _hold = AnimationController(vsync: this, duration: _holdFor)
    ..addListener(_onHoldTick)
    ..addStatusListener(_onHoldStatus);
  int? _holdPointer;
  Offset? _holdAt;
  bool _holdResolved = false;

  /// Mục đang được nhấn giữ: vùng trên màn hình + chữ trong mục.
  Rect? _holdRect;
  String? _holdText;
  bool _chatOpen = false;
  bool _fetching = false;
  DateTime? _cooldownUntil;
  final _lists = <String, _Suggestions>{};

  /// Trạng thái từ máy chủ (ai/status) để nhắc ghi chi tiêu, lập kế hoạch, thiết lập ban đầu.
  Map? _status;
  DateTime? _statusAt;
  int? _statusRev;
  int? _statusFamily;
  Timer? _firstTick;

  /// Nhấn giữ nút trợ lý → Ghi nhanh.
  Timer? _pressTimer;
  bool _longPressed = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(_interval, (_) => _tick());
    // Lần đầu kiểm tra sớm (thiết lập ban đầu, lời nhắc hôm nay) thay vì chờ hết chu kỳ.
    _firstTick = Timer(const Duration(seconds: 3), _tick);
    AiScreen.changed.addListener(_onScreen);
    // Kiểm tra sớm Ollama có kết nối được không: chưa biết / không kết nối được thì ẩn trợ lý.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AppState>().checkAi();
    });
  }

  @override
  void dispose() {
    AiScreen.changed.removeListener(_onScreen);
    _timer?.cancel();
    _firstTick?.cancel();
    _pressTimer?.cancel();
    _autoHide?.cancel();
    _hold.dispose();
    _dragPos.dispose();
    super.dispose();
  }

  /// Đổi màn hình: lượt kế tiếp hiện hướng dẫn của màn mới. Bong bóng đang hiện thì để hiện hết 10 giây
  /// (không ngắt giữa chừng), hướng dẫn màn mới hiện ở lượt sau; đang không hiện gì thì kiểm tra sớm.
  /// Hoãn vì có thể đang build.
  void _onScreen() {
    _helpFirst = true;
    _firstTick?.cancel();
    _firstTick = Timer(const Duration(milliseconds: 700), () {
      if (!mounted || _shown != null) return;
      _tick();
    });
  }

  void _quickAdd() {
    if (_shown != null) _hide();
    final nav = aiNavigatorKey.currentContext;
    if (nav != null) showQuickAdd(nav);
  }

  bool get _visible {
    final s = context.read<AppState>();
    return s.loggedIn && s.hasFamily && !s.locked && s.aiAvailable && AiRouteObserver.instance.popups.value == 0;
  }

  Future<void> _refreshStatus(AppState s) async {
    final now = DateTime.now();
    final at = _statusAt;
    final stale =
        _status == null ||
        _statusFamily != s.api.familyId ||
        _statusRev != s.revision ||
        at == null ||
        now.difference(at) > _statusMaxAge ||
        at.day != now.day;
    if (!stale) return;
    _statusFamily = s.api.familyId;
    _statusRev = s.revision;
    _statusAt = now;
    try {
      _status = Map.from(await s.api.get(s.api.f('ai/status'), query: {'member_id': ?s.memberFilter}) as Map);
    } catch (_) {
      _status = null;
    }
  }

  Future<void> _tick() async {
    // Kiểm tra lại kết nối Ollama theo chu kỳ (tự hiện lại trợ lý khi máy chủ AI chạy trở lại).
    if (mounted) context.read<AppState>().checkAi();
    if (!mounted || _chatOpen || _dragging || _holdPointer != null || !_visible) return;
    final s = context.read<AppState>();
    if (!s.aiSuggest) {
      if (_shown != null) _hide();
      return;
    }
    final screen = AiScreen.current;
    await _refreshStatus(s);
    if (!mounted || _chatOpen || !_visible || AiScreen.current != screen) return;
    // Gia đình mới, chưa có dữ liệu: tự mở thiết lập ban đầu một lần (chủ hộ / quản trị).
    if (_status?['is_new'] == true && !s.isMember && s.guideValue('setup') == null && screen != 'transaction_form') {
      _openOnboarding();
      return;
    }
    // Vừa bấm ✕: im lặng hẳn tới hết thời gian tạm dừng (giữ _helpFirst để hết tạm dừng thì hiện hướng dẫn
    // của màn hình đang ở trước). Chế độ đến khi bật lại đã thoát ở đầu hàm.
    if (_pausedUntil != null && DateTime.now().isBefore(_pausedUntil!)) return;
    // Vào màn hình mới: hướng dẫn trước; sau đó mới tới các gợi ý khác.
    if (_helpFirst) {
      _helpFirst = false;
      final help = introNudge(s, screen) ?? _tipNext(screen);
      if (help != null) {
        _show(help);
        return;
      }
    }

    // Xoay vòng 3 nguồn, mỗi lượt bắt đầu từ một nguồn khác; nguồn nào trống thì lấy nguồn kế tiếp.
    final local = [
      ...AiNudges.of(screen),
      if (_status != null) ...statusNudges(s, _status!, screen),
    ].where((n) => NudgeLimiter.allowed(s, n)).toList();
    AiNudge? localNext() =>
        local.isEmpty ? null : local.reduce((a, b) => NudgeLimiter.count(s, b) < NudgeLimiter.count(s, a) ? b : a);
    final sources = <AiNudge? Function()>[localNext, () => _serverNext(s, screen), () => _tipNext(screen)];
    final start = _turn++ % sources.length;
    AiNudge? pick;
    for (var i = 0; i < sources.length && pick == null; i++) {
      final next = sources[(start + i) % sources.length]();
      // Không lặp lại đúng câu vừa hiện (bong bóng đã tự đóng nên nhớ câu cuối).
      if (next != null && next.message != _lastMessage) pick = next;
    }
    if (pick == null) return;
    NudgeLimiter.shown(s, pick);
    _show(pick);
  }

  /// Gợi ý kế tiếp của AI cho màn hình (đã tải sẵn). Hết lượt: dưới 5 phút thì xoay lại danh sách cũ,
  /// quá 5 phút thì xin gợi ý mới ở nền (lượt sau mới dùng) — không chặn bong bóng khi model chậm.
  AiNudge? _serverNext(AppState s, String screen) {
    final key = '$screen|${s.year}-${s.monthNo}|${s.memberFilter}';
    final list = _lists[key];
    if (list != null && list.items.isNotEmpty) {
      if (!list.exhausted) return AiNudge.fromServer(list.next());
      if (DateTime.now().difference(list.fetchedAt) < const Duration(minutes: 5)) {
        list.restart();
        return AiNudge.fromServer(list.next());
      }
    }
    if (!_fetching) _fetch(s, key, screen, fresh: list != null);
    return null;
  }

  AiNudge? _tipNext(String screen) {
    final tips = aiTips(screen);
    if (tips.isEmpty) return null;
    final i = _tipIndex[screen] ?? 0;
    _tipIndex[screen] = i + 1;
    return tips[i % tips.length];
  }

  Future<_Suggestions?> _fetch(AppState s, String key, String screen, {bool fresh = false}) async {
    if (_cooldownUntil != null && DateTime.now().isBefore(_cooldownUntil!)) return null;
    setState(() => _fetching = true);
    try {
      final res = await s.api.post(s.api.f('ai/suggestions'), {..._scope(s, screen), 'fresh': fresh}, _aiTimeout);
      final items = List<Map>.from((res as Map)['items'] ?? []);
      return _lists[key] = _Suggestions(items);
    } catch (e) {
      // Ollama không chạy / lỗi: tạm dừng 2 phút, không làm phiền người dùng.
      _cooldownUntil = DateTime.now().add(const Duration(minutes: 2));
      // Không kết nối được Ollama → ẩn trợ lý tới lần kiểm tra sau.
      if (e is ApiException && e.statusCode == 503) s.markAiOffline();
      return null;
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  void _openOnboarding() {
    final nav = aiNavigatorKey.currentContext;
    if (nav != null) showOnboarding(nav);
  }

  void _show(AiNudge n) {
    _lastMessage = n.message;
    setState(() => _shown = n);
    // Hiện 10 giây rồi tự đóng; trong lúc hiện không đổi câu (chu kỳ chạy lại khi bong bóng đóng).
    _autoHide?.cancel();
    _autoHide = Timer(_visibleFor, _autoClose);
    _timer?.cancel();
  }

  /// Hết 10 giây: đóng bong bóng. Đang chạm / kéo icon thì chờ thêm chút.
  void _autoClose() {
    if (!mounted || _shown == null) return;
    if (_dragging || _holdPointer != null) {
      _autoHide = Timer(const Duration(seconds: 1), _autoClose);
      return;
    }
    _hide();
  }

  /// Đóng bong bóng; câu kế tiếp sau 10 giây tính từ lúc đóng (lượt nào không có câu thì 10 giây sau thử lại).
  void _hide() {
    _autoHide?.cancel();
    _timer?.cancel();
    _timer = Timer.periodic(_interval, (_) => _tick());
    setState(() => _shown = null);
  }

  // ───────── Nhấn giữ 3 giây vào một mục → trợ lý giải thích ─────────

  void _holdDown(PointerDownEvent e) {
    // Chạm ngón thứ hai (thu phóng…) → bỏ.
    if (_holdPointer != null) return _holdCancel();
    if (_chatOpen || !_visible) return;
    _holdPointer = e.pointer;
    _holdAt = e.position;
    _holdResolved = false;
    _hold.forward(from: 0);
  }

  void _holdMove(PointerMoveEvent e) {
    final at = _holdAt;
    if (e.pointer == _holdPointer && at != null && (e.position - at).distance > _holdSlop) _holdCancel();
  }

  void _holdEnd(PointerEvent e) {
    if (e.pointer == _holdPointer) _holdCancel();
  }

  void _holdCancel() {
    _holdPointer = null;
    _holdAt = null;
    _hold.stop();
    _hold.value = 0;
    if (_holdRect != null && mounted) {
      setState(() {
        _holdRect = null;
        _holdText = null;
      });
    }
  }

  void _onHoldTick() {
    if (_holdPointer == null) return;
    // Mục trong app tự mở menu khi nhấn giữ (popup) → nhường.
    if (AiRouteObserver.instance.popups.value > 0) return _holdCancel();
    if (_holdResolved || _hold.value < _holdShowAt) return;
    _holdResolved = true;
    final item = _findItem(_holdAt!);
    if (item == null) return _holdCancel();
    HapticFeedback.selectionClick();
    setState(() {
      _holdRect = item.$1;
      _holdText = item.$2;
    });
  }

  void _onHoldStatus(AnimationStatus st) {
    if (st != AnimationStatus.completed || _holdPointer == null) return;
    final text = _holdText;
    _holdCancel();
    if (text == null) return;
    HapticFeedback.heavyImpact();
    final screen = aiScreenNames[AiScreen.current] ?? 'hiện tại';
    _openChat(
      'Giải thích giúp mình mục "$text" trên màn hình $screen: nó nghĩa là gì, con số này nói lên điều gì '
      'và mình có cần làm gì không? Giải thích thật dễ hiểu.',
    );
  }

  /// Mục dưới ngón tay: đi từ phần tử nhỏ nhất ra ngoài, lấy khối đầu tiên có đủ chữ (một dòng / thẻ),
  /// dừng trước khi gom cả màn hình.
  (Rect, String)? _findItem(Offset pos) {
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(result, pos, View.of(context).viewId);
    RenderBox? best;
    var text = '';
    for (final e in result.path) {
      final t = e.target;
      if (t is! RenderBox || !t.attached || !t.hasSize) continue;
      final txt = _textOf(t);
      if (txt.isEmpty) continue;
      if (txt.length > 300) break;
      best = t;
      text = txt;
      if (txt.length >= 40) break;
    }
    if (best == null) return null;
    return (best.localToGlobal(Offset.zero) & best.size, text);
  }

  /// Toàn bộ chữ hiển thị trong một khối (bỏ ký tự của font icon).
  static String _textOf(RenderObject r) {
    final parts = <String>[];
    void visit(RenderObject o) {
      if (o is RenderParagraph) {
        final t = o.text.toPlainText().replaceAll(RegExp(r'[\uE000-\uF8FF]'), '').trim();
        if (t.isNotEmpty) parts.add(t);
      }
      o.visitChildren(visit);
    }

    visit(r);
    return parts.join(' · ').replaceAll(RegExp(r'\s+'), ' ');
  }

  /// Bấm lời nhắc: chạy hành động (mở màn hình / form), hoặc hỏi trợ lý khi [ask] hay không có hành động.
  void _onNudge(AiNudge n, {bool ask = false}) {
    NudgeLimiter.done(context.read<AppState>(), n);
    n.onDone?.call();
    _hide();
    n.onTap?.call();
    if (!ask && n.hasAction) {
      runAiAction(n.action!);
    } else if (n.question != null) {
      _openChat(n.question);
    }
  }

  Future<void> _openChat([String? question]) async {
    final nav = aiNavigatorKey.currentContext;
    if (nav == null || _chatOpen) return;
    setState(() {
      _chatOpen = true;
      _shown = null;
    });
    final screen = AiScreen.current;
    final s = context.read<AppState>();
    final chips = [
      for (final l in _lists.entries)
        if (l.key.startsWith('$screen|${s.year}-${s.monthNo}|')) ...l.value.items.map((e) => e['question'].toString()),
      ..._starterChips,
    ];
    await showModalBottomSheet(
      context: nav,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 720),
      builder: (_) => AiChatSheet(screen: screen, question: question ?? _overviewQuestion, chips: chips),
    );
    if (mounted) setState(() => _chatOpen = false);
  }

  /// Thả tay: dính vào mép trái / phải gần nhất.
  void _snap(Size screen) {
    final p = _dragPos.value ?? _pos;
    _dragPos.value = null;
    setState(() {
      _dragging = false;
      if (p != null) {
        final right = p.dx + _size / 2 > screen.width / 2;
        _pos = Offset(right ? screen.width - _size - _margin : _margin, p.dy);
      }
    });
  }

  Offset _clamp(Offset p, Size screen, EdgeInsets pad) => Offset(
    p.dx.clamp(_margin, screen.width - _size - _margin),
    p.dy.clamp(pad.top + _margin, screen.height - pad.bottom - _size - _margin),
  );

  @override
  Widget build(BuildContext context) {
    // Tắt AI trong Cài đặt hoặc không kết nối được máy chủ AI (Ollama): ẩn icon, bong bóng và nhấn giữ để hỏi.
    final active = context.select<AppState, bool>((s) => s.loggedIn && s.hasFamily && !s.locked && s.aiAvailable);
    final mq = MediaQuery.of(context);
    // Bàn phím đang mở (đang nhập liệu): ẩn để không che ô nhập / nút Lưu.
    if (!active || mq.viewInsets.bottom > 0) return widget.child;
    final screen = mq.size;
    final pad = mq.padding;
    // Mặc định: mép phải, phía trên nút "+" và thanh điều hướng.
    final pos = _clamp(_pos ?? Offset(screen.width - _size - _margin, screen.height - pad.bottom - 220), screen, pad);
    final onRight = pos.dx + _size / 2 > screen.width / 2;
    final above = pos.dy > pad.top + 140;

    return ValueListenableBuilder<int>(
      valueListenable: AiRouteObserver.instance.popups,
      builder: (context, popups, child) => Stack(
        children: [
          // Lắng nghe chạm (không tranh cử chỉ với app) để nhận biết nhấn giữ 3 giây.
          Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: _holdDown,
            onPointerMove: _holdMove,
            onPointerUp: _holdEnd,
            onPointerCancel: _holdEnd,
            // Lớp vẽ riêng: kéo icon trợ lý không bắt vẽ lại cả màn hình app bên dưới.
            child: RepaintBoundary(child: child!),
          ),
          if (_holdRect != null && _holdAt != null)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _hold,
                  builder: (context, _) => _HoldEffect(
                    rect: _holdRect!,
                    at: _holdAt!,
                    progress: ((_hold.value - _holdShowAt) / (1 - _holdShowAt)).clamp(0.0, 1.0),
                  ),
                ),
              ),
            ),
          if (popups == 0 && !_chatOpen) ...[
            if (_shown != null)
              Positioned(
                left: onRight ? null : pos.dx,
                right: onRight ? screen.width - pos.dx - _size : null,
                bottom: above ? screen.height - pos.dy + 8 : null,
                top: above ? null : pos.dy + _size + 8,
                child: _SuggestionBubble(
                  // Đổi câu → dựng lại để chạy hiệu ứng bật lên.
                  key: ValueKey(_shown!.message),
                  nudge: _shown!,
                  alignRight: onRight,
                  onTap: () => _onNudge(_shown!),
                  onAsk: () => _onNudge(_shown!, ask: true),
                  onClose: () {
                    NudgeLimiter.done(context.read<AppState>(), _shown!);
                    // Bấm ✕ (cả giới thiệu màn hình): tắt mọi gợi ý, kể cả hướng dẫn khi chuyển màn hình,
                    // trong thời gian im lặng đặt ở Cài đặt (mặc định 5 phút).
                    final s = context.read<AppState>();
                    final minutes = s.aiPauseMinutes;
                    if (minutes == 0) {
                      unawaited(s.setAiSuggest(false));
                    } else {
                      _pausedUntil = DateTime.now().add(Duration(minutes: minutes));
                    }
                    _shown!.onDone?.call();
                    _hide();
                  },
                ),
              ),
            ValueListenableBuilder<Offset?>(
              valueListenable: _dragPos,
              builder: (context, drag, icon) => AnimatedPositioned(
                duration: drag != null ? Duration.zero : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                left: (drag ?? pos).dx,
                top: (drag ?? pos).dy,
                child: icon!,
              ),
              // Xử lý con trỏ trực tiếp: GestureDetector.onPan cần kéo ~36px mới nhận và tranh với onTap → khó kéo.
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) {
                  _downAt = e.position;
                  _startPos = pos;
                  _longPressed = false;
                  _pressTimer?.cancel();
                  _pressTimer = Timer(const Duration(milliseconds: 500), () {
                    if (!mounted || _dragging || _downAt == null) return;
                    _longPressed = true;
                    _quickAdd();
                  });
                },
                onPointerMove: (e) {
                  final down = _downAt;
                  if (down == null) return;
                  final delta = e.position - down;
                  if (!_dragging && delta.distance < _dragSlop) return;
                  if (!_dragging) {
                    // Bắt đầu kéo: dựng lại lớp phủ một lần (ẩn bong bóng, phóng to icon).
                    _pressTimer?.cancel();
                    setState(() {
                      _dragging = true;
                      _shown = null;
                    });
                  }
                  _dragPos.value = _clamp(_startPos + delta, screen, pad);
                },
                onPointerUp: (_) {
                  _downAt = null;
                  _pressTimer?.cancel();
                  if (_longPressed) {
                    _longPressed = false;
                    return;
                  }
                  if (!_dragging) {
                    _openChat();
                    return;
                  }
                  _snap(screen);
                },
                onPointerCancel: (_) {
                  _downAt = null;
                  _pressTimer?.cancel();
                  if (_dragging) _snap(screen);
                },
                child: RepaintBoundary(
                  child: AnimatedScale(
                    scale: _dragging ? 1.12 : 1,
                    duration: const Duration(milliseconds: 120),
                    child: _AiButton(size: _size, busy: _fetching),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
      child: widget.child,
    );
  }
}

class _AiButton extends StatelessWidget {
  const _AiButton({required this.size, required this.busy});

  final double size;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Tooltip(
      message: 'Trợ lý — bấm để hỏi, nhấn giữ để ghi nhanh',
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: cs.primary.withValues(alpha: .35), blurRadius: 12, offset: const Offset(0, 4))],
        ),
        child: AiMascot(size: size, busy: busy),
      ),
    );
  }
}

/// Hiệu ứng nhấn giữ: viền sáng quanh mục, bé robot cạnh ngón tay với vòng tiến trình đầy dần trong 3 giây.
class _HoldEffect extends StatelessWidget {
  const _HoldEffect({required this.rect, required this.at, required this.progress});

  final Rect rect;
  final Offset at;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final size = MediaQuery.sizeOf(context);
    const r = 34.0;
    // Bé robot phía trên ngón tay (không bị che); sát mép trên thì đưa xuống dưới.
    final above = at.dy - 90 > MediaQuery.paddingOf(context).top + r;
    final center = Offset(at.dx.clamp(r + 8, size.width - r - 8), above ? at.dy - 90 : at.dy + 90);
    final appear = Curves.easeOutBack.transform((progress * 4).clamp(0.0, 1.0));
    return Stack(
      children: [
        Positioned.fill(
          child: CustomPaint(
            painter: _HoldPainter(rect: rect, center: center, radius: r, progress: progress, color: cs.primary),
          ),
        ),
        Positioned(
          left: center.dx - 22,
          top: center.dy - 22,
          child: Transform.scale(scale: appear, child: const AiMascot(size: 44, busy: true)),
        ),
        Positioned(
          left: (center.dx - 90).clamp(8.0, size.width - 188),
          top: center.dy + (above ? -r - 30 : r + 8),
          width: 180,
          child: Opacity(
            opacity: appear.clamp(0.0, 1.0),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: cs.inverseSurface, borderRadius: BorderRadius.circular(12)),
                child: Text(
                  progress < 1 ? 'Giữ thêm chút để mình giải thích…' : 'Để mình xem nào!',
                  style: TextStyle(color: cs.onInverseSurface, fontSize: 12),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _HoldPainter extends CustomPainter {
  _HoldPainter({
    required this.rect,
    required this.center,
    required this.radius,
    required this.progress,
    required this.color,
  });

  final Rect rect;
  final Offset center;
  final double radius;
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final a = (progress * 3).clamp(0.0, 1.0);
    // Viền sáng + nền nhạt quanh mục đang nhấn giữ.
    final box = RRect.fromRectAndRadius(rect.inflate(3), const Radius.circular(12));
    canvas.drawRRect(box, Paint()..color = color.withValues(alpha: .08 * a));
    canvas.drawRRect(
      box,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = color.withValues(alpha: .9 * a)
        ..maskFilter = const MaskFilter.blur(BlurStyle.solid, 3),
    );
    // Vòng tiến trình quanh bé robot.
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, ring..color = color.withValues(alpha: .18 * a));
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -1.5708,
      6.2832 * progress,
      false,
      ring..color = color.withValues(alpha: a),
    );
  }

  @override
  bool shouldRepaint(_HoldPainter old) =>
      old.progress != progress || old.rect != rect || old.center != center || old.color != color;
}

class _SuggestionBubble extends StatelessWidget {
  const _SuggestionBubble({
    super.key,
    required this.nudge,
    required this.alignRight,
    required this.onTap,
    required this.onAsk,
    required this.onClose,
  });

  final AiNudge nudge;
  final bool alignRight;
  final VoidCallback onTap;
  final VoidCallback onAsk;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutBack,
      builder: (context, t, child) => Transform.scale(
        scale: t,
        alignment: alignRight ? Alignment.bottomRight : Alignment.bottomLeft,
        child: Opacity(opacity: t.clamp(0, 1), child: child),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: (MediaQuery.sizeOf(context).width - 40).clamp(160, 300)),
        child: Material(
          elevation: 4,
          color: cs.surfaceContainerHigh,
          // Viền màu chủ đạo: phân biệt bong bóng trợ lý với thẻ / hộp thoại khác.
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: cs.primary, width: 1.5),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Flexible(
                        child: Text(nudge.message, style: TextStyle(color: cs.onSurface, fontSize: 13.5, height: 1.3)),
                      ),
                      InkResponse(
                        onTap: onClose,
                        radius: 16,
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(Icons.close_rounded, size: 16, color: cs.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                  if (nudge.hasAction)
                    Padding(
                      padding: const EdgeInsets.only(top: 6, right: 8),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: onTap,
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                            ),
                            icon: Icon(aiActionIcon(nudge.action!), size: 18),
                            label: Text(nudge.label ?? aiActionLabel(nudge.action!)),
                          ),
                          if (nudge.question != null)
                            TextButton(
                              onPressed: onAsk,
                              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                              child: const Text('Hỏi trợ lý'),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Popup chat với trợ lý: tự gửi [question] khi mở.
class AiChatSheet extends StatefulWidget {
  const AiChatSheet({super.key, required this.screen, required this.question, this.chips = const []});

  final String screen;
  final String question;
  final List<String> chips;

  @override
  State<AiChatSheet> createState() => _AiChatSheetState();
}

class _AiChatSheetState extends State<AiChatSheet> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  /// role: user | assistant | error (lỗi không gửi lại trong lịch sử); actions = nút dưới câu trả lời.
  final _messages = <({String role, String content, List<Map> actions})>[];
  bool _busy = false;

  /// Trạng thái các thẻ xác nhận ghi dữ liệu (khóa = chính nút hành động).
  final _records = <Map, _RecordState>{};

  void _say(String role, String content) => _messages.add((role: role, content: content, actions: const []));

  /// "Đúng, ghi luôn": ghi dữ liệu, báo lại trong hội thoại (để trợ lý biết đã ghi), cho phép hoàn tác.
  Future<void> _confirmRecord(Map a) async {
    final s = context.read<AppState>();
    setState(() => _records[a] = _RecordState('busy'));
    try {
      final r = await executeRecord(s, a);
      s.changed();
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _records[a] = _RecordState('done', undo: r.undo);
        _say('user', 'Đúng rồi, ghi luôn');
        _say(
          'assistant',
          '✅ Đã ghi: ${recordTitle(a)}'
              '${r.warnings.isEmpty ? '' : '\n\n⚠️ ${r.warnings.join('\n')}'}',
        );
      });
    } catch (e) {
      if (mounted) setState(() => _records[a] = _RecordState('error', error: e is ApiException ? e.detail : '$e'));
    }
    _toBottom();
  }

  /// "Không": hỏi lại để người dùng nói chỗ sai (trợ lý sẽ đề xuất lại với thông tin mới).
  void _rejectRecord(Map a) {
    setState(() {
      _records[a] = _RecordState('skipped');
      _say('user', 'Không đúng');
      _say('assistant', 'Bạn muốn sửa chỗ nào? Ví dụ: "từ tài khoản ngân hàng", "25k", "danh mục đi lại", "hôm qua"…');
    });
    _toBottom();
  }

  Future<void> _undoRecord(Map a) async {
    final undo = _records[a]?.undo;
    if (undo == null) return;
    final s = context.read<AppState>();
    setState(() => _records[a] = _RecordState('busy'));
    try {
      await undo();
      s.changed();
      if (!mounted) return;
      setState(() {
        _records[a] = _RecordState('undone');
        _say('user', 'Hoàn tác');
        _say('assistant', '↩️ Đã hoàn tác: ${recordTitle(a)}');
      });
    } catch (e) {
      if (mounted) {
        setState(() => _records[a] = _RecordState('done', undo: undo, error: e is ApiException ? e.detail : '$e'));
      }
    }
    _toBottom();
  }

  @override
  void initState() {
    super.initState();
    _send(widget.question);
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send(String text) async {
    text = text.trim();
    if (text.isEmpty || _busy) return;
    final s = context.read<AppState>();
    setState(() {
      _messages.add((role: 'user', content: text, actions: const []));
      _busy = true;
    });
    _input.clear();
    _toBottom();
    try {
      final res = await s.api.post(s.api.f('ai/chat'), {
        ..._scope(s, widget.screen),
        'messages': [
          for (final m in _messages)
            if (m.role != 'error') {'role': m.role, 'content': m.content},
        ],
      }, _aiTimeout);
      final reply = ((res as Map)['reply'] ?? '').toString().trim();
      final actions = [
        for (final a in (res['actions'] as List?) ?? const [])
          if (a is Map) a,
      ];
      if (mounted) {
        setState(() => _messages.add((role: 'assistant', content: reply.isEmpty ? '…' : reply, actions: actions)));
      }
    } catch (e) {
      if (e is ApiException && e.statusCode == 503) s.markAiOffline();
      final msg = e is ApiException ? e.detail : e.toString();
      if (mounted) setState(() => _messages.add((role: 'error', content: msg, actions: const [])));
    } finally {
      if (mounted) setState(() => _busy = false);
      _toBottom();
    }
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final asked = _messages.where((m) => m.role == 'user').map((m) => m.content).toSet();
    final aiSuggest = context.select<AppState, bool>((s) => s.aiSuggest);
    final chips = aiSuggest ? widget.chips.where((c) => !asked.contains(c)).take(4).toList() : const <String>[];

    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: SizedBox(
        height: mq.size.height * .8,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
              child: Row(
                children: [
                  AiMascot(size: 32, busy: _busy),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Trợ lý tài chính', style: Theme.of(context).textTheme.titleMedium)),
                  IconButton(
                    tooltip: 'Ghi nhanh một khoản thu / chi',
                    icon: const Icon(Icons.edit_note_rounded),
                    onPressed: () {
                      Navigator.pop(context);
                      runAiAction(const {'type': 'quick_add'});
                    },
                  ),
                  Text('Tự gợi ý', style: Theme.of(context).textTheme.labelSmall),
                  Switch(value: aiSuggest, onChanged: (v) => context.read<AppState>().setAiSuggest(v)),
                  IconButton(
                    tooltip: 'Cuộc trò chuyện mới',
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: _busy
                        ? null
                        : () {
                            setState(_messages.clear);
                            _send(_overviewQuestion);
                          },
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                itemCount: _messages.length + (_busy ? 1 : 0),
                itemBuilder: (context, i) => i == _messages.length
                    ? const _Typing()
                    : _MessageBubble(
                        message: _messages[i],
                        // Đóng chat rồi mở màn hình / form điền sẵn để người dùng kiểm tra và tự lưu.
                        onAction: (a) {
                          Navigator.pop(context);
                          runAiAction(a);
                        },
                        records: _records,
                        onConfirm: _confirmRecord,
                        onReject: _rejectRecord,
                        onUndo: _undoRecord,
                      ),
              ),
            ),
            if (chips.isNotEmpty && !_busy)
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final c in chips)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          label: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 260),
                            child: Text(c, overflow: TextOverflow.ellipsis),
                          ),
                          onPressed: () => _send(c),
                        ),
                      ),
                  ],
                ),
              ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _input,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.send,
                        textCapitalization: TextCapitalization.sentences,
                        onSubmitted: _send,
                        decoration: const InputDecoration(hintText: 'Hỏi về tài chính của bạn…', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton.filled(
                      onPressed: _busy ? null : () => _send(_input.text),
                      icon: const Icon(Icons.send_rounded),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Trạng thái thẻ xác nhận: idle | busy | done | skipped | undone | error.
class _RecordState {
  _RecordState(this.status, {this.undo, this.error});

  final String status;
  final Future<void> Function()? undo;
  final String? error;
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.onAction,
    required this.records,
    required this.onConfirm,
    required this.onReject,
    required this.onUndo,
  });

  final ({String role, String content, List<Map> actions}) message;
  final void Function(Map action) onAction;
  final Map<Map, _RecordState> records;
  final void Function(Map action) onConfirm;
  final void Function(Map action) onReject;
  final void Function(Map action) onUndo;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final user = message.role == 'user';
    final error = message.role == 'error';
    final fg = user ? cs.onPrimary : (error ? cs.onErrorContainer : cs.onSurface);
    final style = TextStyle(color: fg, fontSize: 14.5, height: 1.4);
    final bubble = Align(
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: EdgeInsets.only(bottom: message.actions.isEmpty ? 8 : 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .82),
        decoration: BoxDecoration(
          color: user ? cs.primary : (error ? cs.errorContainer : cs.surfaceContainerHigh),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(user ? 16 : 4),
            bottomRight: Radius.circular(user ? 4 : 16),
          ),
        ),
        child: user ? Text(message.content, style: style) : SelectableText.rich(_markdown(message.content, style)),
      ),
    );
    if (message.actions.isEmpty) return bubble;
    final buttons = message.actions.where((a) => !isRecordAction(a)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        bubble,
        for (final a in message.actions.where(isRecordAction))
          _RecordCard(
            action: a,
            state: records[a],
            onConfirm: () => onConfirm(a),
            onReject: () => onReject(a),
            onUndo: () => onUndo(a),
            onEdit: () => onAction(recordEditAction(a)),
          ),
        if (buttons.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final a in buttons)
                  FilledButton.tonalIcon(
                    onPressed: () => onAction(a),
                    icon: Icon(aiActionIcon(a), size: 18),
                    label: Text(aiActionLabel(a)),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Thẻ xác nhận ghi dữ liệu dưới câu hỏi của trợ lý: tóm tắt khoản sẽ ghi + Đúng / Sửa / Không.
class _RecordCard extends StatelessWidget {
  const _RecordCard({
    required this.action,
    required this.state,
    required this.onConfirm,
    required this.onReject,
    required this.onUndo,
    required this.onEdit,
  });

  final Map action;
  final _RecordState? state;
  final VoidCallback onConfirm;
  final VoidCallback onReject;
  final VoidCallback onUndo;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final status = state?.status ?? 'idle';
    // Chi = đỏ, thu = xanh lá, còn lại (chuyển tiền, ngân sách, cố định chi) theo màu giao diện.
    final color = switch ((action['type'], action['kind'])) {
      (_, 'income') => const Color(0xFF16A34A),
      ('create_transaction', 'expense') => cs.error,
      _ => cs.primary,
    };
    final faded = status == 'skipped' || status == 'undone';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .86),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: (status == 'done' ? const Color(0xFF16A34A) : color).withValues(alpha: .5)),
      ),
      child: Opacity(
        opacity: faded ? .55 : 1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(recordIcon(action), color: color, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(recordTitle(action), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (final (icon, text) in recordDetails(action))
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(
                  children: [
                    Icon(icon, size: 16, color: cs.onSurfaceVariant),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(text, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13.5)),
                    ),
                  ],
                ),
              ),
            if (state?.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(state!.error!, style: TextStyle(color: cs.error, fontSize: 13)),
              ),
            const SizedBox(height: 6),
            switch (status) {
              'busy' => const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: LinearProgressIndicator()),
              'done' => Row(
                children: [
                  const Icon(Icons.check_circle_rounded, color: Color(0xFF16A34A), size: 20),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text('Đã ghi', style: TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  if (state?.undo != null) TextButton(onPressed: onUndo, child: const Text('Hoàn tác')),
                ],
              ),
              'skipped' => const Text('Đã bỏ qua'),
              'undone' => const Text('Đã hoàn tác'),
              _ => Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: onConfirm,
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Đúng, ghi luôn'),
                  ),
                  OutlinedButton(onPressed: onEdit, child: const Text('Sửa')),
                  TextButton(onPressed: onReject, child: const Text('Không')),
                ],
              ),
            },
          ],
        ),
      ),
    );
  }
}

/// Markdown tối giản cho câu trả lời: tiêu đề #, gạch đầu dòng, **đậm**, *nghiêng*.
TextSpan _markdown(String text, TextStyle base) {
  final bold = base.copyWith(fontWeight: FontWeight.w700);
  final spans = <InlineSpan>[];
  final lines = text.replaceAll('\r', '').split('\n');
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i];
    var style = base;
    final heading = RegExp(r'^\s*#{1,6}\s+').firstMatch(line);
    if (heading != null) {
      line = line.substring(heading.end);
      style = bold;
    }
    final bullet = RegExp(r'^(\s*)[-*•]\s+').firstMatch(line);
    if (bullet != null) line = '${'  ' * (bullet.group(1)!.length ~/ 2)}•  ${line.substring(bullet.end)}';
    final inline = RegExp(r'\*\*(.+?)\*\*|\*(\S.*?)\*');
    var at = 0;
    for (final m in inline.allMatches(line)) {
      if (m.start > at) spans.add(TextSpan(text: line.substring(at, m.start), style: style));
      spans.add(
        m.group(1) != null
            ? TextSpan(text: m.group(1), style: bold)
            : TextSpan(
                text: m.group(2),
                style: style.copyWith(fontStyle: FontStyle.italic),
              ),
      );
      at = m.end;
    }
    if (at < line.length) spans.add(TextSpan(text: line.substring(at), style: style));
    if (i < lines.length - 1) spans.add(TextSpan(text: '\n', style: base));
  }
  return TextSpan(children: spans, style: base);
}

class _Typing extends StatelessWidget {
  const _Typing();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(16)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: cs.primary)),
            const SizedBox(width: 10),
            Text('Đang suy nghĩ…', style: TextStyle(color: cs.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

/// Chụp / chọn ảnh hóa đơn hoặc ảnh chụp màn hình chuyển khoản rồi nhờ AI đọc.
/// Trả về {doc_type, total, date, merchant, reference_no, bank, transfer_note, description, category_id, items,
/// image_bytes (ảnh đã gửi)} hoặc null nếu người dùng hủy / lỗi (đã báo lỗi).
Future<Map<String, dynamic>?> scanReceipt(BuildContext context, {String kind = 'expense'}) async {
  final picker = ImagePicker();
  var source = ImageSource.gallery;
  if (picker.supportsImageSource(ImageSource.camera)) {
    final chosen = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_rounded),
              title: const Text('Chụp hóa đơn'),
              subtitle: const Text('Hóa đơn, biên lai giấy'),
              onTap: () => Navigator.pop(c, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded),
              title: const Text('Chọn ảnh có sẵn'),
              subtitle: const Text('Ảnh hóa đơn, ảnh chụp màn hình chuyển khoản / ví điện tử'),
              onTap: () => Navigator.pop(c, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (chosen == null) return null;
    source = chosen;
  }

  final XFile? file;
  try {
    file = await picker.pickImage(source: source, maxWidth: 1600, maxHeight: 1600, imageQuality: 85);
  } catch (e) {
    if (context.mounted) showError(context, 'Không mở được ảnh: $e');
    return null;
  }
  if (file == null || !context.mounted) return null;

  final bytes = await file.readAsBytes();
  if (!context.mounted) return null;
  final api = context.read<AppState>().api;
  final nav = Navigator.of(context);
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(
      canPop: false,
      child: AppDialog(
        wide: false,
        icon: Icon(Icons.document_scanner_rounded),
        title: Text('Đang đọc hóa đơn…'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LinearProgressIndicator(),
            SizedBox(height: 12),
            Text('Trợ lý AI đang nhận dạng, có thể mất đến 1 phút.'),
          ],
        ),
      ),
    ),
  );
  try {
    final res = await api.post(api.f('ai/receipt'), {'image': base64Encode(bytes), 'kind': kind}, _aiTimeout);
    nav.pop();
    final data = Map<String, dynamic>.from(res as Map);
    if (data['total'] == null && data['is_receipt'] != true) {
      if (context.mounted) {
        showError(context, 'Không nhận ra hóa đơn / chuyển khoản trong ảnh. Hãy chụp rõ, đủ sáng phần số tiền.');
      }
      return null;
    }
    return {...data, 'image_bytes': bytes};
  } catch (e) {
    nav.pop();
    if (context.mounted) showError(context, e);
    return null;
  }
}
