import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../state/app_state.dart';
import 'ai_guide.dart';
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
  'Trưa nay mình ăn phở 50k',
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

/// Icon trợ lý AI nổi trên mọi màn hình (kéo thả được), mỗi 10 giây hiện một gợi ý theo màn hình hiện tại.
/// Bấm gợi ý → mở chat với câu hỏi đó; bấm icon → chat hỏi tổng quan.
class AiOverlay extends StatefulWidget {
  const AiOverlay({super.key, required this.child});

  final Widget child;

  @override
  State<AiOverlay> createState() => _AiOverlayState();
}

class _AiOverlayState extends State<AiOverlay> {
  static const _size = 56.0;
  static const _margin = 12.0;
  static const _interval = Duration(seconds: 10);
  static const _showFor = Duration(seconds: 8);

  /// Lời nhắc có nút hành động: hiện lâu hơn để kịp đọc và bấm.
  static const _showActionFor = Duration(seconds: 14);
  static const _statusMaxAge = Duration(minutes: 10);

  /// Dịch quá ngưỡng này (px) mới tính là kéo; nhỏ hơn = bấm.
  static const _dragSlop = 4.0;

  Offset? _pos;
  bool _dragging = false;
  Offset? _downAt;
  Offset _startPos = Offset.zero;
  Timer? _timer;
  Timer? _hideTimer;
  AiNudge? _shown;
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

  /// Nhấn giữ nút ✨ → Ghi nhanh.
  Timer? _pressTimer;
  bool _longPressed = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(_interval, (_) => _tick());
    // Lần đầu kiểm tra sớm (thiết lập ban đầu, lời nhắc hôm nay) thay vì chờ hết chu kỳ.
    _firstTick = Timer(const Duration(seconds: 3), _tick);
    AiScreen.changed.addListener(_onScreen);
  }

  @override
  void dispose() {
    AiScreen.changed.removeListener(_onScreen);
    _timer?.cancel();
    _firstTick?.cancel();
    _pressTimer?.cancel();
    _hideTimer?.cancel();
    super.dispose();
  }

  /// Đổi màn hình: ẩn bong bóng của màn cũ, kiểm tra sớm (giới thiệu màn mới). Hoãn vì có thể đang build.
  void _onScreen() {
    _firstTick?.cancel();
    _firstTick = Timer(const Duration(milliseconds: 700), () {
      if (!mounted) return;
      if (_shown != null) _hide();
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
    return s.loggedIn && s.hasFamily && AiRouteObserver.instance.popups.value == 0;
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
    if (!mounted || _chatOpen || _dragging || _fetching || !_visible) return;
    final s = context.read<AppState>();
    final screen = AiScreen.current;
    await _refreshStatus(s);
    if (!mounted || _chatOpen || !_visible || AiScreen.current != screen) return;
    // Gia đình mới, chưa có dữ liệu: tự mở thiết lập ban đầu một lần (chủ hộ / quản trị).
    if (_status?['is_new'] == true && !s.isMember && s.guideValue('setup') == null && screen != 'transaction_form') {
      _openOnboarding();
      return;
    }
    if (_shown != null) return;
    // Lần đầu mở màn hình: giới thiệu ngắn (luôn hiện, kể cả khi tắt "Tự gợi ý").
    final intro = introNudge(s, screen);
    if (intro != null) {
      _show(intro);
      return;
    }
    if (!s.aiSuggest) return;

    // Lời nhắc cục bộ (theo trạng thái, theo màn hình) trước, lần lượt cái ít hiện nhất hôm nay.
    final local = [
      ...AiNudges.of(screen),
      if (_status != null) ...statusNudges(s, _status!, screen),
    ].where((n) => NudgeLimiter.allowed(s, n)).toList();
    if (local.isNotEmpty) {
      final pick = local.reduce((a, b) => NudgeLimiter.count(s, b) < NudgeLimiter.count(s, a) ? b : a);
      NudgeLimiter.shown(s, pick);
      _show(pick);
      return;
    }
    final key = '$screen|${s.year}-${s.monthNo}|${s.memberFilter}';
    var list = _lists[key];
    if (list == null || list.exhausted) {
      // Hết lượt: dưới 5 phút thì xoay lại danh sách cũ, quá 5 phút thì xin gợi ý mới (tránh gọi model liên tục).
      if (list != null && DateTime.now().difference(list.fetchedAt) < const Duration(minutes: 5)) {
        list.restart();
      } else {
        list = await _fetch(s, key, screen, fresh: list != null);
        // Trong lúc chờ model, người dùng đã chuyển màn hình → để lượt sau.
        if (list == null || !mounted || AiScreen.current != screen || _chatOpen) return;
      }
    }
    if (list.items.isEmpty) return;
    _show(AiNudge.fromServer(list.next()));
  }

  Future<_Suggestions?> _fetch(AppState s, String key, String screen, {bool fresh = false}) async {
    if (_cooldownUntil != null && DateTime.now().isBefore(_cooldownUntil!)) return null;
    setState(() => _fetching = true);
    try {
      final res = await s.api.post(s.api.f('ai/suggestions'), {..._scope(s, screen), 'fresh': fresh}, _aiTimeout);
      final items = List<Map>.from((res as Map)['items'] ?? []);
      return _lists[key] = _Suggestions(items);
    } catch (_) {
      // Ollama không chạy / lỗi: tạm dừng 2 phút, không làm phiền người dùng.
      _cooldownUntil = DateTime.now().add(const Duration(minutes: 2));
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
    _hideTimer?.cancel();
    setState(() => _shown = n);
    if (n.sticky) return;
    _hideTimer = Timer(n.hasAction ? _showActionFor : _showFor, () {
      if (mounted) setState(() => _shown = null);
    });
  }

  void _hide() {
    _hideTimer?.cancel();
    setState(() => _shown = null);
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
    _hideTimer?.cancel();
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
    final p = _pos;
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
    final active = context.select<AppState, bool>((s) => s.loggedIn && s.hasFamily);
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
          child!,
          if (popups == 0 && !_chatOpen) ...[
            if (_shown != null)
              Positioned(
                left: onRight ? null : pos.dx,
                right: onRight ? screen.width - pos.dx - _size : null,
                bottom: above ? screen.height - pos.dy + 8 : null,
                top: above ? null : pos.dy + _size + 8,
                child: _SuggestionBubble(
                  nudge: _shown!,
                  alignRight: onRight,
                  onTap: () => _onNudge(_shown!),
                  onAsk: () => _onNudge(_shown!, ask: true),
                  onClose: () {
                    NudgeLimiter.done(context.read<AppState>(), _shown!);
                    _shown!.onDone?.call();
                    _hide();
                  },
                ),
              ),
            AnimatedPositioned(
              duration: _dragging ? Duration.zero : const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              left: pos.dx,
              top: pos.dy,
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
                  _pressTimer?.cancel();
                  setState(() {
                    _dragging = true;
                    _shown = null;
                    _pos = _clamp(_startPos + delta, screen, pad);
                  });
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
                child: AnimatedScale(
                  scale: _dragging ? 1.12 : 1,
                  duration: const Duration(milliseconds: 120),
                  child: _AiButton(size: _size, busy: _fetching),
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
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Material(
            shape: const CircleBorder(),
            elevation: 6,
            shadowColor: cs.primary.withValues(alpha: .5),
            child: Ink(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [cs.primary, cs.tertiary],
                ),
              ),
              child: Icon(Icons.auto_awesome_rounded, color: cs.onPrimary, size: 28),
            ),
          ),
          if (busy)
            SizedBox(
              width: size - 4,
              height: size - 4,
              child: CircularProgressIndicator(strokeWidth: 2, color: cs.onPrimary.withValues(alpha: .8)),
            ),
        ],
      ),
    );
  }
}

class _SuggestionBubble extends StatelessWidget {
  const _SuggestionBubble({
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
          borderRadius: BorderRadius.circular(16),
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
    final cs = Theme.of(context).colorScheme;
    final mq = MediaQuery.of(context);
    final asked = _messages.where((m) => m.role == 'user').map((m) => m.content).toSet();
    final chips = widget.chips.where((c) => !asked.contains(c)).take(4).toList();
    final aiSuggest = context.select<AppState, bool>((s) => s.aiSuggest);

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
                  Icon(Icons.auto_awesome_rounded, color: cs.primary),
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

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message, required this.onAction});

  final ({String role, String content, List<Map> actions}) message;
  final void Function(Map action) onAction;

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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        bubble,
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final a in message.actions)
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

/// Chụp / chọn ảnh hóa đơn rồi nhờ AI đọc. Trả về {total, date, merchant, description, category_id, items}
/// hoặc null nếu người dùng hủy / lỗi (đã báo lỗi).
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
              onTap: () => Navigator.pop(c, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded),
              title: const Text('Chọn ảnh có sẵn'),
              subtitle: const Text('Ảnh hóa đơn, biên lai, ảnh chụp màn hình chuyển khoản'),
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
      if (context.mounted) showError(context, 'Không nhận ra hóa đơn trong ảnh. Hãy chụp rõ, đủ sáng phần tổng tiền.');
      return null;
    }
    return data;
  } catch (e) {
    nav.pop();
    if (context.mounted) showError(context, e);
    return null;
  }
}
