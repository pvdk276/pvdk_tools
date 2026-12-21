import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/format.dart';
import '../core/notifications.dart';
import '../data/draw.dart';
import '../data/events.dart';
import '../data/games.dart';
import '../data/jackpot.dart';
import '../data/repository.dart';
import '../data/wallet.dart';
import '../logic/analyzer.dart';
import '../logic/menh.dart';
import '../logic/prizes.dart';
import 'account_state.dart';
import 'events_state.dart';

/// Các lựa chọn số kỳ đưa vào phân tích (0 = toàn bộ lịch sử).
const windowOptions = [50, 100, 200, 500, 0];

enum TicketStatus { pending, done, missing }

/// Trạng thái dò của một vé trong ví.
class TicketCheck {
  const TicketCheck(this.status, [this.draw, this.result]);
  final TicketStatus status;
  final Draw? draw;
  final PrizeResult? result;
}

class AppState extends ChangeNotifier {
  AppState() {
    // Gộp thông báo thay đổi của tài khoản và lịch vào AppState (AppScope chỉ nghe một notifier).
    account.addListener(notifyListeners);
    events.addListener(notifyListeners);
    events.onLocalChange = scheduleSync;
    account.onLogin = () => sync();
    account.onLogout = _resetSync;
  }

  final _repo = DrawRepository();
  final account = AccountState();
  final events = EventsState();

  GameId gameId = GameId.mega645;
  int window = 200;
  /// Chấm điểm tham khảo (tab Thống kê).
  Strategy strategy = Strategy.balanced;

  /// Cách chọn số (tab Chọn số).
  PickMode pickMode = PickMode.random;
  int seed = 0;

  final Map<GameId, DrawData> _data = {};
  final Map<GameId, Map<int, Draw>> _byId = {};
  final Set<GameId> _loading = {};
  final Map<GameId, String> _errors = {};

  Game get game => Game.of(gameId);
  DrawData? get data => _data[gameId];
  List<Draw> get draws => data?.draws ?? const [];
  bool get loading => _loading.contains(gameId);
  String? get error => _errors[gameId];

  /// Kết quả mới nhất của một loại hình (null nếu chưa có dữ liệu).
  Draw? latest(GameId id) {
    final d = _data[id]?.draws;
    return d == null || d.isEmpty ? null : d.last;
  }

  // ---------- Phân tích (có lưu đệm theo khóa) ----------

  Analysis? _analysis;
  String? _analysisKey;
  List<Ticket>? _tickets;
  String? _ticketsKey;
  Map<Strategy, Backtest>? _backtests;
  String? _backtestKey;

  String get _dataKey => '${gameId.name}|$window|${draws.length}|${draws.isEmpty ? 0 : draws.last.id}';
  String get _key => '$_dataKey|${strategy.name}';

  Analysis? get analysis {
    if (draws.isEmpty) return null;
    if (_analysisKey != _key) {
      _analysis = Analysis.build(game, draws, window: window, strategy: strategy);
      _analysisKey = _key;
    }
    return _analysis;
  }

  /// Chữ số hợp mệnh của người dùng (null nếu chưa có hồ sơ).
  LuckyDigits? get lucky {
    final p = account.profile;
    return p == null ? null : LuckyDigits(p.lunarYear);
  }

  /// Chế độ chọn số thực sự dùng (Hợp mệnh cần hồ sơ ngày sinh).
  PickMode get effectivePickMode => pickMode == PickMode.menh && lucky == null ? PickMode.random : pickMode;

  List<Ticket> get tickets {
    final a = analysis;
    if (a == null) return const [];
    final mode = effectivePickMode;
    final k = '$_key|$seed|${mode.name}|${lucky?.menh.name}';
    if (_ticketsKey != k) {
      _tickets = generateTickets(a, mode: mode, lucky: lucky, count: 5);
      _ticketsKey = k;
    }
    return _tickets!;
  }

  /// Một bộ số (theo cách chọn đang dùng) cho loại hình bất kỳ (tải dữ liệu nếu chưa có).
  Future<Ticket?> quickPick(GameId id) async {
    if (_data[id] == null) await _refreshGame(id);
    final d = _data[id]?.draws;
    if (d == null || d.isEmpty) return null;
    final a = Analysis.build(Game.of(id), d, window: window, strategy: strategy, withPairs: false);
    final t = generateTickets(a, mode: effectivePickMode, lucky: lucky, count: 1);
    return t.isEmpty ? null : t.first;
  }

  /// Kiểm chứng ngược cho từng chiến lược chấm điểm.
  Map<Strategy, Backtest>? get backtests {
    if (draws.length < 60) return null;
    if (_backtestKey != _dataKey) {
      _backtests = {
        for (final s in Strategy.values) s: runBacktest(game, draws, window: window, strategy: s),
      };
      _backtestKey = _dataKey;
    }
    return _backtests;
  }

  // ---------- Ví vé ----------

  /// Mọi vé kể cả đã xóa (tombstone, để đồng bộ việc xóa sang máy khác).
  List<SavedTicket> _wallet = [];

  /// Vé đang hiển thị.
  List<SavedTicket> get wallet => _wallet.where((t) => !t.deleted).toList();

  TicketCheck check(SavedTicket t) {
    final d = _data[t.game]?.draws;
    if (d == null || d.isEmpty || d.last.id < t.drawId) return const TicketCheck(TicketStatus.pending);
    final map = _byId[t.game] ??= {for (final x in d) x.id: x};
    final draw = map[t.drawId];
    if (draw == null) return const TicketCheck(TicketStatus.missing);
    return TicketCheck(TicketStatus.done, draw, checkTicket(Game.of(t.game), t.numbers, t.special, draw));
  }

  /// Số vé đã có kết quả mà người dùng chưa xem.
  int get unseenCount => wallet.where((t) => !t.seen && check(t).status == TicketStatus.done).length;

  Future<void> addTicket(GameId game, int drawId, List<int> numbers, int? special) async {
    final t = SavedTicket(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      game: game,
      drawId: drawId,
      numbers: [...numbers]..sort(),
      special: special,
      createdAt: DateTime.now(),
    );
    _wallet.insert(0, t);
    await _saveWallet(local: true);
    await _remindResult(t);
  }

  /// Giờ quay (ước tính) của kỳ [drawId]; null nếu kỳ đã quay hoặc chưa có dữ liệu.
  DateTime? drawTimeOf(GameId game, int drawId) {
    final last = latest(game);
    return last == null ? null : Game.of(game).slotOf(drawId, last.id, last.date);
  }

  /// Nhắc dò vé sau giờ quay (chỉ với kỳ chưa quay).
  Future<void> _remindResult(SavedTicket t, {bool ask = true}) async {
    final at = drawTimeOf(t.game, t.drawId);
    if (at == null) return;
    if (ask) await Notifications.instance.requestPermission();
    await Notifications.instance.remindResult(
      ticketId: t.id,
      title: '${Game.of(t.game).name} kỳ ${fmtDrawId(t.drawId)}',
      drawAt: at,
    );
  }

  Future<void> removeTicket(SavedTicket t) async {
    final i = _wallet.indexWhere((x) => x.id == t.id);
    if (i < 0) return;
    _wallet[i] = t.copyWith(deleted: true);
    await _saveWallet(local: true);
    await Notifications.instance.cancelId(Notifications.resultId(t.id));
  }

  /// Hoàn tác xóa.
  Future<void> restoreTicket(SavedTicket t) async {
    final i = _wallet.indexWhere((x) => x.id == t.id);
    final restored = t.copyWith(deleted: false);
    if (i >= 0) {
      _wallet[i] = restored;
    } else {
      _wallet.insert(0, restored);
    }
    await _saveWallet(local: true);
    await _remindResult(restored);
  }

  Future<void> markAllSeen() async {
    var changed = false;
    for (var i = 0; i < _wallet.length; i++) {
      final t = _wallet[i];
      if (!t.deleted && !t.seen && check(t).status == TicketStatus.done) {
        _wallet[i] = t.copyWith(seen: true);
        changed = true;
      }
    }
    if (changed) await _saveWallet(local: true);
  }

  Future<void> _saveWallet({bool local = false}) async {
    _wallet.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setString('wallet', jsonEncode([for (final t in _wallet) t.toJson()]));
    if (local) scheduleSync();
  }

  void _loadWallet(SharedPreferences p) {
    try {
      final raw = p.getString('wallet');
      if (raw == null) return;
      _wallet = [
        for (final j in jsonDecode(raw) as List)
          if (j is Map<String, dynamic>) ?SavedTicket.fromJson(j),
      ];
    } catch (_) {
      _wallet = [];
    }
  }

  // ---------- Đồng bộ Ví vé + sự kiện lên tài khoản ----------

  Timer? _syncTimer;
  bool syncing = false;
  DateTime? lastSyncAt;
  String? syncError;

  /// Hẹn đồng bộ sau vài giây (gộp nhiều thay đổi liên tiếp thành một lần gửi).
  void scheduleSync() {
    if (!account.loggedIn) return;
    _syncTimer?.cancel();
    _syncTimer = Timer(const Duration(seconds: 3), sync);
  }

  /// Gửi các mục đã đổi kể từ lần gửi trước, nhận mục đổi trên máy chủ kể từ mốc `since`, gộp theo bản mới hơn.
  Future<void> sync() async {
    if (!account.loggedIn || syncing) return;
    syncing = true;
    syncError = null;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    final since = p.getString('sync_since');
    final pushedAt = DateTime.tryParse(p.getString('sync_pushed_at') ?? '');
    final startedAt = DateTime.now().toUtc();
    try {
      final res = await account.api.post('vietlott/sync', {
        'since': ?since,
        'tickets': [for (final t in _wallet) if (pushedAt == null || t.updatedAt.isAfter(pushedAt)) t.toSync()],
        'events': [for (final e in events.changedSince(pushedAt)) e.toSync()],
      }) as Map;
      await _mergeTickets([
        for (final x in (res['tickets'] as List? ?? const []))
          if (x is Map) ?SavedTicket.fromSync(x.cast<String, dynamic>()),
      ]);
      await events.merge([
        for (final x in (res['events'] as List? ?? const []))
          if (x is Map) ?CalendarEvent.fromSync(x.cast<String, dynamic>()),
      ]);
      await p.setString('sync_since', '${res['server_time']}');
      await p.setString('sync_pushed_at', startedAt.toIso8601String());
      lastSyncAt = DateTime.now();
      // Bỏ tombstone đã đồng bộ từ lâu.
      final cutoff = startedAt.subtract(const Duration(days: 30));
      final n = _wallet.length;
      _wallet.removeWhere((t) => t.deleted && t.updatedAt.isBefore(cutoff));
      if (_wallet.length != n) await _saveWallet();
      await events.pruneTombstones(startedAt);
    } catch (e) {
      syncError = 'Chưa đồng bộ được: $e';
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  Future<void> _mergeTickets(List<SavedTicket> remote) async {
    if (remote.isEmpty) return;
    for (final r in remote) {
      final i = _wallet.indexWhere((x) => x.id == r.id);
      if (i >= 0 && !r.updatedAt.isAfter(_wallet[i].updatedAt)) continue;
      if (i >= 0) {
        _wallet[i] = r;
      } else {
        _wallet.add(r);
      }
      if (r.deleted) {
        await Notifications.instance.cancelId(Notifications.resultId(r.id));
      } else {
        await _remindResult(r, ask: false);
      }
    }
    await _saveWallet();
  }

  /// Đăng xuất: lần đăng nhập sau đồng bộ lại từ đầu (dữ liệu trên máy vẫn giữ).
  Future<void> _resetSync() async {
    _syncTimer?.cancel();
    final p = await SharedPreferences.getInstance();
    await p.remove('sync_since');
    await p.remove('sync_pushed_at');
    lastSyncAt = null;
  }

  // ---------- Jackpot ----------

  final Map<GameId, JackpotSeries> jackpots = {};
  DateTime? _jackpotsAt;

  JackpotSeries? jackpotOf(GameId id) => jackpots[id];

  /// Ngưỡng báo Jackpot do người dùng đặt (đồng); null = dùng ngưỡng hòa vốn.
  final Map<GameId, int> jackpotAlerts = {};

  Future<void> setJackpotAlert(GameId id, int? value) async {
    value == null ? jackpotAlerts.remove(id) : jackpotAlerts[id] = value;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setString('jackpot_alerts', jsonEncode({for (final e in jackpotAlerts.entries) e.key.name: e.value}));
  }

  Future<void> loadJackpots({bool force = false}) async {
    if (!force && _jackpotsAt != null && DateTime.now().difference(_jackpotsAt!) < const Duration(minutes: 30)) return;
    try {
      final res = await account.api.get('vietlott/jackpots') as Map;
      _applyJackpots(res['games']);
      _jackpotsAt = DateTime.now();
      final p = await SharedPreferences.getInstance();
      await p.setString('jackpots', jsonEncode(res['games']));
      notifyListeners();
    } catch (_) {
      // Không có mạng / máy chủ: giữ dữ liệu đệm.
    }
  }

  void _applyJackpots(dynamic games) {
    if (games is! Map) return;
    for (final g in GameId.values) {
      final j = games[g.name];
      if (j is Map) jackpots[g] = JackpotSeries.fromJson(j.cast<String, dynamic>());
    }
  }

  // ---------- Tải dữ liệu ----------

  Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    gameId = GameId.values.asNameMap()[p.getString('game')] ?? gameId;
    window = p.getInt('window') ?? window;
    if (!windowOptions.contains(window)) window = 200;
    strategy = Strategy.values.asNameMap()[p.getString('strategy')] ?? strategy;
    pickMode = PickMode.values.asNameMap()[p.getString('pick_mode')] ?? pickMode;
    _loadWallet(p);
    try {
      _applyJackpots(jsonDecode(p.getString('jackpots') ?? 'null'));
      final alerts = jsonDecode(p.getString('jackpot_alerts') ?? '{}') as Map;
      alerts.forEach((k, v) {
        final id = GameId.values.asNameMap()[k];
        if (id != null && v is num) jackpotAlerts[id] = v.toInt();
      });
    } catch (_) {}
    await Notifications.instance.init();
    await account.init();
    await events.init();
    // Hiện ngay dữ liệu đệm (nếu có) rồi mới tải mới.
    for (final g in Game.all) {
      final c = await _repo.cached(g);
      if (c != null) _setData(g.id, c);
    }
    notifyListeners();
    await refresh();
    unawaited(sync());
  }

  void _setData(GameId id, DrawData d) {
    _data[id] = d;
    _byId.remove(id);
  }

  /// Tải loại hình đang xem và mọi loại hình có vé đang chờ kết quả.
  Future<void> refresh({bool force = false}) async {
    final ids = {
      gameId,
      for (final t in wallet)
        if (check(t).status == TicketStatus.pending) t.game,
    };
    await Future.wait([...ids.map((id) => _refreshGame(id, force: force)), loadJackpots(force: force)]);
    if (force) unawaited(sync());
  }

  Future<void> _refreshGame(GameId id, {bool force = false}) async {
    if (_loading.contains(id)) return;
    _loading.add(id);
    _errors.remove(id);
    notifyListeners();
    try {
      _setData(id, await _repo.load(Game.of(id), force: force));
    } catch (e) {
      _errors[id] = 'Không tải được dữ liệu: $e';
    } finally {
      _loading.remove(id);
      notifyListeners();
    }
  }

  Future<void> setGame(GameId id) async {
    if (id == gameId) return;
    gameId = id;
    seed = 0;
    notifyListeners();
    (await SharedPreferences.getInstance()).setString('game', id.name);
    await refresh();
  }

  Future<void> setWindow(int w) async {
    window = w;
    notifyListeners();
    (await SharedPreferences.getInstance()).setInt('window', w);
  }

  Future<void> setPickMode(PickMode m) async {
    pickMode = m;
    notifyListeners();
    (await SharedPreferences.getInstance()).setString('pick_mode', m.name);
  }

  Future<void> setStrategy(Strategy s) async {
    strategy = s;
    notifyListeners();
    (await SharedPreferences.getInstance()).setString('strategy', s.name);
  }

  void reroll() {
    seed++;
    notifyListeners();
  }
}
