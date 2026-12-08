import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/format.dart';
import '../screens/card_detail_screen.dart';
import '../screens/loan_detail_screen.dart';
import '../screens/plan_timeline_screen.dart';
import '../screens/transaction_form_screen.dart';
import '../state/app_state.dart';
import 'ai_assistant.dart';
import 'ai_mascot.dart';
import 'common.dart';

/// Hướng dẫn từng bước cho người mới: hành động trợ lý làm được (mở màn hình / form điền sẵn),
/// lời nhắc theo tình trạng (chưa ghi chi tiêu hôm nay, chưa có kế hoạch…) và trình thiết lập ban đầu.

/// Trợ lý yêu cầu chuyển tab (HomeShell lắng nghe rồi đặt lại null).
class AiNav {
  static final tab = ValueNotifier<String?>(null);
}

/// Một lời nhắc trên bong bóng trợ lý.
class AiNudge {
  const AiNudge({
    required this.id,
    required this.message,
    this.label,
    this.action,
    this.question,
    this.onTap,
    this.sticky = false,
    this.onDone,
  });

  /// Khóa để không nhắc lại quá nhiều trong ngày (rỗng = không giới hạn, VD gợi ý từ máy chủ).
  final String id;
  final String message;

  /// Chữ trên nút chính (mặc định theo loại hành động).
  final String? label;

  /// Hành động {type, amount?, category_id?, description?} — xem [runAiAction].
  final Map? action;

  /// Câu hỏi gửi trợ lý khi bấm (mở chat).
  final String? question;

  /// Việc riêng của màn hình chạy trước khi mở chat (VD cuộn timeline tới tháng đó).
  final VoidCallback? onTap;

  /// Không tự ẩn sau vài giây (VD giới thiệu màn hình): chờ người dùng bấm / đóng.
  final bool sticky;

  /// Gọi khi người dùng bấm hoặc đóng (VD đánh dấu đã xem giới thiệu).
  final VoidCallback? onDone;

  bool get hasAction => action != null && action!['type'] != null && action!['type'] != 'none';

  /// Gợi ý từ máy chủ: {message, question, action}.
  factory AiNudge.fromServer(Map m) => AiNudge(
    id: '',
    message: m['message'].toString(),
    question: m['question']?.toString(),
    action: m['action'] != null && m['action'] != 'none' ? {'type': m['action']} : null,
  );
}

/// Màn hình đăng ký lời nhắc riêng (VD timeline nhận xét tháng này / tháng sau từ số liệu đang hiện).
class AiNudges {
  static final _providers = <String, List<AiNudge> Function()>{};

  static void register(String screen, List<AiNudge> Function() provider) => _providers[screen] = provider;

  static void unregister(String screen, List<AiNudge> Function() provider) {
    if (identical(_providers[screen], provider)) _providers.remove(screen);
  }

  static List<AiNudge> of(String screen) => _providers[screen]?.call() ?? const [];
}

/// Nhãn mặc định của nút hành động.
String aiActionLabel(Map action) =>
    action['label']?.toString() ??
    switch (action['type']) {
      'add_expense' => action['amount'] != null ? 'Ghi khoản chi ${moneyShort(action['amount'])}' : 'Thêm khoản chi',
      'add_income' => action['amount'] != null ? 'Ghi khoản thu ${moneyShort(action['amount'])}' : 'Thêm khoản thu',
      'open_plan' => 'Mở Kế hoạch',
      'open_timeline' => 'Mở Timeline',
      'open_wallets' => 'Mở Ví & Nợ',
      'open_transactions' => 'Xem giao dịch',
      'open_dashboard' => 'Về Tổng quan',
      'setup' => 'Thiết lập ngay',
      'quick_add' => 'Ghi nhanh',
      'open_card' || 'open_loan' => 'Xem & trả',
      'dismiss' => 'Đã hiểu',
      _ => 'Mở',
    };

IconData aiActionIcon(Map action) => switch (action['type']) {
  'add_expense' => Icons.north_east_rounded,
  'add_income' => Icons.south_west_rounded,
  'open_plan' => Icons.donut_large_rounded,
  'open_timeline' => Icons.view_timeline_rounded,
  'open_wallets' => Icons.account_balance_wallet_rounded,
  'open_transactions' => Icons.receipt_long_rounded,
  'open_dashboard' => Icons.space_dashboard_rounded,
  'setup' => Icons.rocket_launch_rounded,
  'quick_add' => Icons.edit_note_rounded,
  'open_card' => Icons.credit_card_rounded,
  'open_loan' => Icons.account_balance_rounded,
  'dismiss' => Icons.check_rounded,
  _ => Icons.arrow_forward_rounded,
};

/// Thực hiện hành động của trợ lý: chỉ mở màn hình / form điền sẵn — người dùng tự kiểm tra và bấm Lưu.
Future<void> runAiAction(Map action) async {
  final nav = aiNavigatorKey.currentState;
  final ctx = aiNavigatorKey.currentContext;
  if (nav == null || ctx == null) return;
  final s = ctx.read<AppState>();

  void goTab(String tab) {
    nav.popUntil((r) => r.isFirst);
    // Gán null trước để cùng một tab vẫn báo thay đổi.
    AiNav.tab.value = null;
    AiNav.tab.value = tab;
  }

  switch (action['type']) {
    case 'add_expense' || 'add_income' || 'add_transfer':
      final amount = action['amount'];
      await nav.push(
        MaterialPageRoute(
          builder: (_) => TransactionFormScreen(
            initialKind: switch (action['type']) {
              'add_income' => 'income',
              'add_transfer' => 'transfer',
              _ => 'expense',
            },
            initialAmount: amount == null ? null : toNum(amount),
            initialCategoryId: (action['category_id'] as num?)?.toInt(),
            initialDescription: action['description']?.toString(),
            initialDate: DateTime.tryParse(action['date']?.toString() ?? ''),
            aiPrefill: action['ai'] as Map?,
          ),
        ),
      );
    case 'open_plan':
      goTab(s.canViewFamily ? 'plan' : 'dashboard');
    case 'open_timeline':
      if (!s.canViewFamily) return goTab('dashboard');
      // Thành viên: tab Kế hoạch chính là timeline.
      if (s.isMember) return goTab('plan');
      await nav.push(MaterialPageRoute(builder: (_) => const PlanTimelineScreen()));
    case 'open_wallets':
      goTab('wallets');
    case 'open_transactions':
      goTab('transactions');
    case 'open_dashboard':
      goTab('dashboard');
    case 'setup':
      await showOnboarding(ctx);
    case 'quick_add':
      await showQuickAdd(ctx, kind: action['kind']?.toString());
    case 'open_card' || 'open_loan':
      final id = (action['id'] as num?)?.toInt();
      if (id == null) return goTab('wallets');
      await nav.push(
        MaterialPageRoute(
          builder: (_) => action['type'] == 'open_card' ? CardDetailScreen(id: id) : LoanDetailScreen(id: id),
        ),
      );
  }
}

/// Giới thiệu ngắn mỗi màn hình (hiện ở lần đầu mở): (tiêu đề, nội dung).
const _intros = {
  'dashboard': (
    'Đây là Tổng quan 🏠',
    'Xem nhanh tháng này đã thu, chi bao nhiêu và còn lại bao nhiêu. '
        'Bấm nút + để ghi một khoản tiền, hoặc nhấn giữ bé robot trợ lý để ghi nhanh bằng một câu.',
  ),
  'transactions': (
    'Đây là Giao dịch 🧾',
    'Danh sách mọi khoản thu, chi bạn đã ghi. Bấm vào một dòng để xem hoặc sửa, dùng ô tìm kiếm để tìm lại.',
  ),
  'plan': (
    'Đây là Kế hoạch 📝',
    'Nơi đặt trước mỗi tháng định thu, chi bao nhiêu. Khoản lặp lại hằng tháng (lương, tiền nhà…) gọi là "cố định". '
        'App so kế hoạch với thực tế để báo khi bạn chi quá tay.',
  ),
  'wallets': (
    'Đây là Ví & Nợ 👛',
    'Ví là nơi bạn để tiền: tiền mặt, tài khoản ngân hàng, ví điện tử. '
        'Nợ gồm thẻ tín dụng và khoản vay — mình sẽ nhắc khi sắp đến hạn trả.',
  ),
  'settings': (
    'Đây là mục Khác ⚙️',
    'Cài đặt danh mục, thành viên gia đình, ngày bắt đầu tháng, giao diện. '
        'Muốn thiết lập lại từ đầu? Chọn "Thiết lập nhanh cùng trợ lý".',
  ),
  'timeline': (
    'Đây là Timeline 📅',
    'Mỗi ô là một tháng: Kế hoạch là dự kiến, Thực tế là đã xảy ra. '
        'Kéo xuống để xem trước tháng nào có thể thiếu tiền.',
  ),
  'transaction_form': (
    'Ghi một khoản tiền ✍️',
    'Chọn Chi hoặc Thu, nhập số tiền, chọn danh mục (ăn uống, đi lại…) rồi bấm Lưu. '
        'Có hóa đơn? Bấm nút quét để mình đọc giúp.',
  ),
};

/// Tên màn hình tiếng Việt (để hỏi trợ lý về một mục trên màn hình).
const aiScreenNames = {
  'dashboard': 'Tổng quan',
  'transactions': 'Giao dịch',
  'plan': 'Kế hoạch',
  'wallets': 'Ví & Nợ',
  'settings': 'Khác',
  'timeline': 'Timeline',
  'transaction_form': 'Thêm giao dịch',
};

/// Mẹo hướng dẫn xoay vòng trên bong bóng trợ lý (không cần AI): mẹo chung + mẹo theo màn hình.
List<AiNudge> aiTips(String screen) => [
  ...switch (screen) {
    'dashboard' => const [
      AiNudge(
        id: '',
        message: '"Còn lại" là số tiền bạn còn sau khi lấy thu trừ chi trong tháng 💡',
        question: 'Giải thích con số "Còn lại" trên màn Tổng quan giúp mình, nó được tính thế nào?',
      ),
      AiNudge(
        id: '',
        message: 'Muốn biết tháng này tiêu nhiều nhất vào đâu? Hỏi mình nhé 📊',
        question: 'Tháng này mình tiêu nhiều nhất vào những khoản nào? Có khoản nào nên bớt không?',
      ),
    ],
    'transactions' => const [
      AiNudge(
        id: '',
        message: 'Có hóa đơn? Bấm nút quét trong form thêm giao dịch, mình đọc giúp 📷',
        action: {'type': 'add_expense'},
        label: 'Thêm khoản chi',
      ),
      AiNudge(id: '', message: 'Dùng ô tìm kiếm để tìm lại một khoản chi cũ 🔎'),
    ],
    'plan' => const [
      AiNudge(
        id: '',
        message: 'Đặt ngân sách cho từng khoản để biết khi nào mình chi quá tay 🎯',
        question: 'Ngân sách là gì? Mình nên đặt ngân sách bao nhiêu cho từng khoản?',
      ),
      AiNudge(
        id: '',
        message: 'Khoản "cố định" (lương, tiền nhà…) tự lặp lại mỗi tháng, không cần nhập lại 🔁',
        question: 'Khoản cố định trong kế hoạch là gì và dùng thế nào?',
      ),
    ],
    'wallets' => const [
      AiNudge(
        id: '',
        message: 'Thêm thẻ tín dụng / khoản vay để mình nhắc trước ngày phải trả ⏰',
        question: 'Dùng thẻ tín dụng thế nào để không bị mất phí, mất lãi?',
      ),
      AiNudge(
        id: '',
        message: 'Tài sản ròng = tất cả tiền và tài sản trừ đi các khoản nợ 💎',
        question: 'Tài sản ròng là gì? Của mình hiện tại có ổn không?',
      ),
    ],
    'timeline' => const [AiNudge(id: '', message: 'Kéo xuống để xem trước các tháng sau có dư hay thiếu tiền 📅')],
    'transaction_form' => const [
      AiNudge(id: '', message: 'Chọn đúng danh mục để báo cáo cuối tháng chính xác hơn 🗂️'),
    ],
    'settings' => const [AiNudge(id: '', message: 'Bật "Khóa ứng dụng bằng mã" để giữ riêng tư số liệu tài chính 🔒')],
    _ => const <AiNudge>[],
  },
  const AiNudge(id: '', message: 'Nhấn giữ 3 giây vào bất kỳ mục nào, mình sẽ giải thích mục đó 🔍'),
  const AiNudge(
    id: '',
    message: 'Nhấn giữ bé robot để ghi nhanh kiểu "trưa ăn phở 50k" ✍️',
    action: {'type': 'quick_add'},
  ),
  const AiNudge(
    id: '',
    message: 'Hỏi mình bất cứ điều gì về tiền bạc nhé 💬',
    question: 'Bạn giúp được mình những gì? Hướng dẫn mình bắt đầu từ đâu.',
  ),
];

/// Lời giới thiệu màn hình [screen] nếu người dùng chưa xem.
AiNudge? introNudge(AppState s, String screen) {
  final intro = _intros[screen];
  if (intro == null || s.introSeen(screen)) return null;
  return AiNudge(
    id: '',
    message: '${intro.$1}\n${intro.$2}',
    action: const {'type': 'dismiss'},
    question: 'Màn hình "${intro.$1}" dùng để làm gì? Hướng dẫn mình cách dùng từng bước.',
    sticky: true,
    onDone: () => s.markIntroSeen(screen),
  );
}

/// Lời nhắc theo trạng thái từ máy chủ (ai/status) cho màn hình [screen].
List<AiNudge> statusNudges(AppState s, Map st, String screen) {
  final out = <AiNudge>[];
  final hour = DateTime.now().hour;
  final home = screen == 'dashboard' || screen == 'transactions';
  // Đã mời nhưng bấm "Để sau" → vẫn nhắc nhẹ (tối đa 2 lần/ngày) cho tới khi thiết lập xong.
  final needSetup = st['is_new'] == true && !s.isMember && s.guideValue('setup') != 'done';
  if (needSetup && screen != 'transaction_form') {
    out.add(
      const AiNudge(
        id: 'setup',
        message: 'Mình giúp bạn thiết lập app trong 1 phút nhé? 🚀',
        label: 'Bắt đầu',
        action: {'type': 'setup'},
      ),
    );
  }
  if (st['has_plan'] == false && !s.isMember && !needSetup && (home || screen == 'plan')) {
    out.add(
      AiNudge(
        id: 'plan',
        message: 'Tháng này bạn chưa có kế hoạch chi tiêu. Lập kế hoạch để biết mỗi tháng dư bao nhiêu nhé? 📝',
        label: 'Lập kế hoạch',
        // Đang ở màn Kế hoạch: hỏi vài câu để tự tạo kế hoạch.
        action: {'type': screen == 'plan' || st['recurring_count'] == 0 ? 'setup' : 'open_plan'},
      ),
    );
  }
  // Thẻ / vay sắp đến hạn hoặc quá hạn.
  if (screen == 'wallets' || screen == 'dashboard') {
    final today = DateTime.now();
    for (final d in List<Map>.from(st['due'] ?? const []).take(3)) {
      final card = d['type'] == 'credit_card';
      final due = DateTime.tryParse(d['due_date']?.toString() ?? '');
      if (due == null) continue;
      final days = DateTime(
        due.year,
        due.month,
        due.day,
      ).difference(DateTime(today.year, today.month, today.day)).inDays;
      final overdue = d['overdue'] == true || days < 0;
      final when = overdue ? 'đã quá hạn' : (days == 0 ? 'đến hạn hôm nay' : 'còn $days ngày đến hạn');
      out.add(
        AiNudge(
          id: 'due_${d['type']}_${d['parent_id']}_${d['due_date']}',
          message:
              '${overdue ? '⚠️' : '⏰'} ${card ? 'Thẻ' : 'Khoản vay'} ${d['name'] ?? ''} $when, cần trả ${moneyShort(d['amount'])}',
          action: {'type': card ? 'open_card' : 'open_loan', 'id': d['parent_id']},
          question: overdue
              ? '${card ? 'Thẻ' : 'Khoản vay'} ${d['name'] ?? ''} của mình đã quá hạn. Mình nên làm gì ngay?'
              : null,
        ),
      );
    }
  }
  if (st['today_expense'] == 0 && hour >= 10 && home) {
    out.add(
      const AiNudge(
        id: 'expense_today',
        message: 'Hôm nay bạn đã chi tiêu gì chưa? Gõ một câu như "trưa ăn phở 50k" là xong 🧾',
        label: 'Ghi nhanh',
        action: {'type': 'quick_add'},
      ),
    );
  }
  if (st['today_income'] == 0 && hour >= 12 && home) {
    out.add(
      const AiNudge(
        id: 'income_today',
        message: 'Hôm nay bạn có nhận được khoản tiền nào không? 💰',
        label: 'Ghi nhanh',
        action: {'type': 'quick_add', 'kind': 'income'},
      ),
    );
  }
  return out;
}

/// Mỗi lời nhắc hiện tối đa [maxShows] lần/ngày; người dùng bấm hoặc đóng → thôi trong ngày.
class NudgeLimiter {
  static const maxShows = 2;

  static String get _today => dateIso(DateTime.now());

  /// Số lần lời nhắc [n] đã hiện hôm nay.
  static int count(AppState s, AiNudge n) => n.id.isEmpty ? 0 : _count(s, n.id);

  static int _count(AppState s, String id) {
    final v = s.guideValue('nudge_$id');
    if (v == null || !v.startsWith('$_today|')) return 0;
    return int.tryParse(v.split('|').last) ?? 0;
  }

  static bool allowed(AppState s, AiNudge n) => n.id.isEmpty || _count(s, n.id) < maxShows;

  static void shown(AppState s, AiNudge n) {
    if (n.id.isNotEmpty) s.setGuideValue('nudge_${n.id}', '$_today|${_count(s, n.id) + 1}');
  }

  static void done(AppState s, AiNudge n) {
    if (n.id.isNotEmpty) s.setGuideValue('nudge_${n.id}', '$_today|$maxShows');
  }
}

// ───────────────────────────── Thiết lập ban đầu ─────────────────────────────

/// Mở trình thiết lập ban đầu (hỏi vài câu cơ bản rồi tự tạo ví, thu nhập, chi cố định, kế hoạch tháng).
Future<void> showOnboarding(BuildContext context) async {
  final s = context.read<AppState>();
  // Đánh dấu đã mời để không tự bật lại, kể cả khi người dùng đóng giữa chừng (vẫn mở lại được từ trợ lý / Cài đặt).
  if (s.guideValue('setup') == null) await s.setGuideValue('setup', 'offered');
  if (!context.mounted) return;
  final next = await showModalBottomSheet<Map>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    isDismissible: false,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => const OnboardingSheet(),
  );
  if (next != null) await runAiAction(next);
}

class _Fixed {
  _Fixed(this.name, this.category, this.icon, this.hint);

  final String name;
  final String category;
  final IconData icon;
  final String hint;
  bool on = false;
  final amount = TextEditingController();
}

class OnboardingSheet extends StatefulWidget {
  const OnboardingSheet({super.key});

  @override
  State<OnboardingSheet> createState() => _OnboardingSheetState();
}

class _OnboardingSheetState extends State<OnboardingSheet> {
  static const _days = [1, 5, 10, 15, 20, 25];

  final _form = GlobalKey<FormState>();
  final _customDay = TextEditingController();
  final _income = TextEditingController();
  final _cash = TextEditingController();
  final _bank = TextEditingController();
  final _food = TextEditingController();
  final _fixed = [
    _Fixed('Tiền nhà', 'Nhà cửa', Icons.home_rounded, 'Tiền thuê nhà / phí chung cư'),
    _Fixed('Tiền điện', 'Điện', Icons.bolt_rounded, ''),
    _Fixed('Tiền nước', 'Nước', Icons.water_drop_rounded, ''),
    _Fixed('Internet, điện thoại', 'Internet', Icons.wifi_rounded, ''),
    _Fixed('Học phí', 'Học phí', Icons.school_rounded, 'Học phí của con / bản thân'),
    _Fixed('Bảo hiểm', 'Bảo hiểm', Icons.health_and_safety_rounded, ''),
  ];

  int? _day;
  bool _customDayOn = false;

  /// Không có ngày nhận lương cố định → tháng tính theo lịch (từ ngày 1).
  bool _noDay = false;
  int _step = 0;
  bool _busy = false;
  bool _loaded = false;

  /// Hỏi số tiền đang có chỉ khi ví chưa có số dư (tránh ghi đè khi chạy lại).
  bool _askMoney = true;
  List _accounts = [];
  List _categories = [];
  final _errors = <String>[];
  final _created = <String>[];

  List<String> get _steps => [
    'intro',
    if (!context.read<AppState>().isMember) 'payday',
    'income',
    if (_askMoney) 'money',
    'fixed',
    'food',
    'review',
    'done',
  ];

  String get _current => _steps[_step];

  @override
  void initState() {
    super.initState();
    _day = context.read<AppState>().monthStartDay;
    _load();
  }

  @override
  void dispose() {
    for (final c in [_customDay, _income, _cash, _bank, _food, ..._fixed.map((f) => f.amount)]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final s = context.read<AppState>();
    try {
      final r = await Future.wait([s.api.get(s.api.f('accounts')), s.api.get(s.api.f('categories'))]);
      _accounts = List.from(r[0] as List);
      _categories = List.from(r[1] as List);
      _askMoney = _accounts.every((a) => toNum(a['current_balance'] ?? a['opening_balance']) == 0);
    } catch (_) {}
    if (mounted) setState(() => _loaded = true);
  }

  int? _categoryId(String type, String name) {
    for (final c in _categories) {
      if (c['type'] == type && c['name'] == name) return c['id'] as int;
    }
    return null;
  }

  double _money(TextEditingController c) => parseMoney(c.text) ?? 0;

  int get _payday {
    if (_customDayOn) return (int.tryParse(_customDay.text) ?? 1).clamp(1, 28);
    return _day ?? 1;
  }

  void _next() {
    if (!(_form.currentState?.validate() ?? true)) return;
    FocusScope.of(context).unfocus();
    if (_current == 'review') {
      _apply();
      return;
    }
    setState(() => _step++);
  }

  void _back() {
    if (_step == 0) return;
    setState(() => _step--);
  }

  /// Ghi tất cả câu trả lời: ngày bắt đầu tháng, ví, thu cố định, chi cố định, ngân sách ăn uống.
  Future<void> _apply() async {
    final s = context.read<AppState>();
    final api = s.api;
    setState(() {
      _busy = true;
      _errors.clear();
      _created.clear();
    });
    Future<void> step(String done, Future<void> Function() run) async {
      try {
        await run();
        _created.add(done);
      } catch (e) {
        _errors.add('$done: ${e is ApiException ? e.detail : e}');
      }
    }

    if (!s.isMember && _payday != s.monthStartDay) {
      await step('Tháng tính từ ngày $_payday', () => s.updateFamily({'month_start_day': _payday}));
    }
    final period = s.currentPeriod;

    // Ví: tiền mặt (dùng ví "Tiền mặt" có sẵn) + tài khoản ngân hàng.
    Map? cashAcc = _accounts.cast<Map?>().firstWhere((a) => a!['type'] == 'cash', orElse: () => null);
    Map? bankAcc = _accounts.cast<Map?>().firstWhere((a) => a!['type'] == 'bank', orElse: () => null);
    if (_askMoney && _money(_cash) > 0) {
      await step('Tiền mặt ${money(_money(_cash))}', () async {
        cashAcc = Map.from(
          cashAcc == null
              ? await api.post(api.f('accounts'), {
                  'name': 'Tiền mặt',
                  'type': 'cash',
                  'opening_balance': _money(_cash),
                })
              : await api.put(api.f('accounts/${cashAcc!['id']}'), {'opening_balance': _money(_cash)}),
        );
      });
    }
    if (_askMoney && _money(_bank) > 0) {
      await step('Tài khoản ngân hàng ${money(_money(_bank))}', () async {
        bankAcc = Map.from(
          await api.post(api.f('accounts'), {
            'name': 'Tài khoản ngân hàng',
            'type': 'bank',
            'opening_balance': _money(_bank),
          }),
        );
      });
    }
    // Thu / chi cố định đi qua ngân hàng nếu có, không thì tiền mặt.
    final acc = bankAcc ?? cashAcc;
    final method = acc?['type'] == 'bank' ? 'bank' : 'cash';
    Map<String, dynamic> recurring(String kind, String name, int? categoryId, double amount) => {
      'kind': kind,
      'name': name,
      'category_id': categoryId,
      'amount': amount,
      'payment_method': method,
      'financial_account_id': acc?['id'],
      'day_of_month': _payday,
      'start_year': period.year,
      'start_month': period.month,
    };

    if (_money(_income) > 0) {
      await step(
        'Thu nhập hàng tháng ${money(_money(_income))}',
        () => api.post(
          api.f('recurring-expenses'),
          recurring('income', 'Lương', _categoryId('income', 'Lương chính'), _money(_income)),
        ),
      );
    }
    for (final f in _fixed.where((f) => f.on && _money(f.amount) > 0)) {
      await step(
        '${f.name} ${money(_money(f.amount))}/tháng',
        () => api.post(
          api.f('recurring-expenses'),
          recurring(
            'expense',
            f.name,
            _categoryId('expense', f.category) ?? _categoryId('expense', 'Khác'),
            _money(f.amount),
          ),
        ),
      );
    }
    final foodCat = _categoryId('expense', 'Ăn uống');
    if (_money(_food) > 0 && foodCat != null) {
      await step(
        'Ăn uống, đi chợ ${money(_money(_food))} tháng này',
        () => api.put(api.f('budgets'), {
          'year': period.year,
          'month': period.month,
          'items': [
            {'category_id': foodCat, 'planned_amount': _money(_food)},
          ],
        }),
      );
    }

    await s.setGuideValue('setup', 'done');
    s.changed();
    if (mounted) {
      setState(() {
        _busy = false;
        _step = _steps.indexOf('done');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final steps = _steps;
    final done = _current == 'done';
    final progress = _step / (steps.length - 1);

    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: SizedBox(
        height: mq.size.height * .85,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
              child: Row(
                children: [
                  const AiMascot(size: 32),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Thiết lập ban đầu', style: Theme.of(context).textTheme.titleMedium)),
                  if (!done && !_busy) TextButton(onPressed: () => Navigator.pop(context), child: const Text('Để sau')),
                ],
              ),
            ),
            LinearProgressIndicator(value: progress, minHeight: 3),
            Expanded(
              child: !_loaded
                  ? const Center(child: CircularProgressIndicator())
                  : Form(
                      key: _form,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        child: ListView(
                          key: ValueKey(_current),
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                          children: _content(context),
                        ),
                      ),
                    ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: done ? _doneButtons() : _navButtons(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _navButtons() => Row(
    children: [
      if (_step > 0 && !_busy)
        TextButton.icon(onPressed: _back, icon: const Icon(Icons.arrow_back_rounded), label: const Text('Quay lại')),
      const Spacer(),
      FilledButton.icon(
        onPressed: _busy ? null : _next,
        icon: _busy
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : Icon(_current == 'review' ? Icons.check_rounded : Icons.arrow_forward_rounded),
        label: Text(switch (_current) {
          'intro' => 'Bắt đầu',
          'review' => _busy ? 'Đang lưu…' : 'Hoàn tất',
          _ => 'Tiếp',
        }),
      ),
    ],
  );

  Widget _doneButtons() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      FilledButton.icon(
        onPressed: () => Navigator.pop(context, {'type': 'add_expense'}),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Ghi khoản chi đầu tiên'),
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => Navigator.pop(context, {'type': 'open_plan'}),
              child: const Text('Xem kế hoạch'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Đóng')),
          ),
        ],
      ),
    ],
  );

  List<Widget> _content(BuildContext context) {
    final s = context.read<AppState>();
    return switch (_current) {
      'intro' => [
        _Ask(
          'Chào bạn! 👋 Mình là trợ lý tài chính.',
          'Mình sẽ hỏi bạn vài câu đơn giản (khoảng 1 phút) để thiết lập app. '
              'Không cần biết gì về tài chính — cứ trả lời gần đúng là được, sau này sửa lại lúc nào cũng được.\n\n'
              'Sau khi xong, mỗi ngày bạn chỉ cần ghi lại tiền chi tiêu, app sẽ cho bạn biết tháng này còn dư bao nhiêu.',
        ),
      ],
      'payday' => [
        const _Ask(
          'Bạn thường nhận lương vào ngày nào trong tháng?',
          'App sẽ tính "một tháng" từ ngày nhận lương đến trước kỳ lương sau, để bạn thấy tiền lương được tiêu thế nào.',
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final d in _days)
              ChoiceChip(
                label: Text('Ngày $d'),
                selected: !_customDayOn && !_noDay && _day == d,
                onSelected: (_) => setState(() {
                  _customDayOn = false;
                  _noDay = false;
                  _day = d;
                }),
              ),
            ChoiceChip(
              label: const Text('Ngày khác'),
              selected: _customDayOn,
              onSelected: (_) => setState(() {
                _customDayOn = true;
                _noDay = false;
              }),
            ),
            ChoiceChip(
              label: const Text('Không cố định'),
              selected: _noDay,
              onSelected: (_) => setState(() {
                _customDayOn = false;
                _noDay = true;
                _day = 1;
              }),
            ),
          ],
        ),
        if (_customDayOn)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: TextFormField(
              controller: _customDay,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Ngày nhận lương (1–28)'),
              validator: (v) {
                final n = int.tryParse(v ?? '');
                return n == null || n < 1 || n > 28 ? 'Nhập ngày từ 1 đến 28' : null;
              },
            ),
          ),
      ],
      'income' => [
        const _Ask(
          'Mỗi tháng cả nhà nhận được khoảng bao nhiêu tiền?',
          'Gồm lương và các khoản thu đều đặn. Ước chừng là được. Bỏ trống nếu chưa muốn nhập.',
        ),
        MoneyField(
          controller: _income,
          label: 'Thu nhập mỗi tháng',
          required: false,
          icon: Icons.payments_rounded,
          quick: const [
            QuickAmount('', 8e6, icon: Icons.bolt_rounded),
            QuickAmount('', 12e6, icon: Icons.bolt_rounded),
            QuickAmount('', 20e6, icon: Icons.bolt_rounded),
            QuickAmount('', 30e6, icon: Icons.bolt_rounded),
          ],
        ),
      ],
      'money' => [
        const _Ask(
          'Hiện tại bạn đang có bao nhiêu tiền?',
          'Để app biết số tiền ban đầu. Tiền mặt là tiền trong ví, tiền ngân hàng là số dư tài khoản. Bỏ trống nếu không có.',
        ),
        MoneyField(controller: _cash, label: 'Tiền mặt', required: false, icon: Icons.wallet_rounded),
        const SizedBox(height: 12),
        MoneyField(
          controller: _bank,
          label: 'Tiền trong ngân hàng',
          required: false,
          icon: Icons.account_balance_rounded,
        ),
      ],
      'fixed' => [
        const _Ask(
          'Mỗi tháng bạn phải trả những khoản cố định nào?',
          'Chọn các khoản phải trả đều đặn và nhập số tiền khoảng chừng. App sẽ nhắc bạn mỗi tháng.',
        ),
        for (final f in _fixed) _fixedRow(f),
      ],
      'food' => [
        const _Ask(
          'Mỗi tháng bạn định chi cho ăn uống, đi chợ khoảng bao nhiêu?',
          'Đây là "ngân sách" — số tiền bạn tự đặt ra. Khi chi gần hết, app sẽ báo để bạn điều chỉnh.',
        ),
        MoneyField(
          controller: _food,
          label: 'Ăn uống, đi chợ / tháng',
          required: false,
          icon: Icons.restaurant_rounded,
          quick: const [
            QuickAmount('', 3e6, icon: Icons.bolt_rounded),
            QuickAmount('', 5e6, icon: Icons.bolt_rounded),
            QuickAmount('', 8e6, icon: Icons.bolt_rounded),
          ],
        ),
      ],
      'review' => _review(s),
      _ => _doneContent(),
    };
  }

  Widget _fixedRow(_Fixed f) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
        child: Column(
          children: [
            CheckboxListTile(
              contentPadding: const EdgeInsets.only(left: 8),
              controlAffinity: ListTileControlAffinity.leading,
              value: f.on,
              onChanged: (v) => setState(() => f.on = v ?? false),
              title: Text(f.name),
              subtitle: f.hint.isEmpty ? null : Text(f.hint),
              secondary: Icon(f.icon),
            ),
            if (f.on)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 0, 8),
                child: MoneyField(controller: f.amount, label: 'Số tiền mỗi tháng', required: true),
              ),
          ],
        ),
      ),
    ),
  );

  List<Widget> _review(AppState s) {
    final rows = <(IconData, String)>[
      if (!s.isMember) (Icons.event_rounded, 'Tháng tính từ ngày $_payday hằng tháng'),
      if (_money(_income) > 0) (Icons.south_west_rounded, 'Thu nhập: ${money(_money(_income))}/tháng'),
      if (_askMoney && _money(_cash) > 0) (Icons.wallet_rounded, 'Tiền mặt đang có: ${money(_money(_cash))}'),
      if (_askMoney && _money(_bank) > 0) (Icons.account_balance_rounded, 'Tiền ngân hàng: ${money(_money(_bank))}'),
      for (final f in _fixed.where((f) => f.on && _money(f.amount) > 0))
        (f.icon, '${f.name}: ${money(_money(f.amount))}/tháng'),
      if (_money(_food) > 0) (Icons.restaurant_rounded, 'Ăn uống, đi chợ: ${money(_money(_food))}/tháng'),
    ];
    final fixedTotal = _fixed.where((f) => f.on).fold<double>(0, (a, f) => a + _money(f.amount));
    final left = _money(_income) - fixedTotal - _money(_food);
    return [
      const _Ask('Kiểm tra lại nhé!', 'Bấm "Hoàn tất" để mình tạo kế hoạch cho bạn. Sửa lại được bất cứ lúc nào.'),
      if (rows.isEmpty) const Text('Bạn chưa nhập gì — vẫn có thể hoàn tất và nhập dần sau.'),
      for (final r in rows) ListTile(dense: true, leading: Icon(r.$1), title: Text(r.$2)),
      if (_money(_income) > 0) ...[
        const Divider(),
        _Ask(
          left >= 0
              ? 'Dự kiến mỗi tháng bạn còn dư ${money(left)} 👍'
              : 'Dự kiến mỗi tháng bạn thiếu ${money(-left)} ⚠️',
          left >= 0
              ? 'Đây là số tiền còn lại sau các khoản cố định và ăn uống — dùng cho chi tiêu khác hoặc để dành.'
              : 'Các khoản chi đang nhiều hơn thu nhập. Hãy xem lại hoặc hỏi trợ lý cách cân đối nhé.',
        ),
      ],
    ];
  }

  List<Widget> _doneContent() => [
    const _Ask(
      'Xong rồi! 🎉',
      'Từ giờ, mỗi ngày bạn chỉ cần ghi lại các khoản chi — mình sẽ nhắc bạn và cho biết tháng này còn dư bao nhiêu.\n\n'
          'Bấm bé robot ở góc màn hình bất cứ lúc nào để hỏi mình, ví dụ: "trưa nay ăn phở 50k".',
    ),
    for (final c in _created)
      ListTile(
        dense: true,
        leading: const Icon(Icons.check_circle_rounded, color: Colors.green),
        title: Text(c),
      ),
    for (final e in _errors)
      ListTile(
        dense: true,
        leading: Icon(Icons.error_outline_rounded, color: Theme.of(context).colorScheme.error),
        title: Text(e),
      ),
  ];
}

/// Câu hỏi của trợ lý dạng bong bóng chat.
class _Ask extends StatelessWidget {
  const _Ask(this.title, this.body);

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AiMascot(size: 36, animate: false),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHigh,
                borderRadius: const BorderRadius.only(
                  topRight: Radius.circular(16),
                  bottomLeft: Radius.circular(16),
                  bottomRight: Radius.circular(16),
                  topLeft: Radius.circular(4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, height: 1.3)),
                  const SizedBox(height: 6),
                  Text(body, style: TextStyle(color: cs.onSurfaceVariant, height: 1.4)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────────── Ghi nhanh bằng một câu ─────────────────────────────

/// Đọc nhanh tại máy (không cần AI): số tiền, thu/chi, ngày, nội dung. Dùng khi AI chậm / lỗi.
Map<String, dynamic> parseQuickLocal(String text) {
  final lower = text.toLowerCase();
  double? amount;
  var rest = text;

  // 1tr2 = 1.200.000, 1tr25 = 1.250.000; 1,5 triệu; 50k / 50 nghìn; số trần (dưới 1000 hiểu là nghìn).
  final patterns = <(RegExp, double Function(Match))>[
    (
      RegExp(r'(\d+)\s*(?:triệu|trieu|tr|củ|cu)\s*(\d{1,3})(?!\d)', caseSensitive: false, unicode: true),
      (m) => int.parse(m[1]!) * 1e6 + int.parse(m[2]!.padRight(3, '0')) * 1e3,
    ),
    (
      RegExp(r'(\d+(?:[.,]\d+)?)\s*(?:triệu|trieu|tr|củ|cu|m)(?!\p{L})', caseSensitive: false, unicode: true),
      (m) => double.parse(m[1]!.replaceAll(',', '.')) * 1e6,
    ),
    (
      RegExp(r'(\d+(?:[.,]\d+)?)\s*(?:nghìn|nghin|ngàn|ngan|k|n)(?!\p{L})', caseSensitive: false, unicode: true),
      (m) => double.parse(m[1]!.replaceAll(',', '.')) * 1e3,
    ),
    (
      RegExp(r'\d{1,3}(?:[.,]\d{3})+|\d+'),
      (m) {
        final v = double.parse(m[0]!.replaceAll(RegExp(r'[.,]'), ''));
        return v < 1000 ? v * 1000 : v;
      },
    ),
  ];
  for (final (re, value) in patterns) {
    final m = re.firstMatch(text);
    if (m != null) {
      amount = value(m);
      rest = text.replaceRange(m.start, m.end, ' ');
      break;
    }
  }

  const incomeWords = ['lương', 'nhận', 'thưởng', 'được cho', 'được tặng', 'thu tiền', 'bán ', 'hoàn tiền', 'tiền lãi'];
  final income = incomeWords.any(lower.contains);
  final yesterday = lower.contains('hôm qua');
  final date = DateTime.now().subtract(Duration(days: yesterday ? 1 : 0));

  var desc = rest
      .replaceAll(
        RegExp(
          r'(?<!\p{L})(hôm nay|hôm qua|sáng nay|trưa nay|chiều nay|tối nay|sáng|trưa|chiều|tối|nay|vnđ|vnd|đ)(?!\p{L})',
          caseSensitive: false,
          unicode: true,
        ),
        ' ',
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (desc.isNotEmpty) desc = desc[0].toUpperCase() + desc.substring(1);
  return {
    'kind': income ? 'income' : 'expense',
    'amount': amount,
    'description': desc.isEmpty ? null : desc,
    'date': yesterday ? dateIso(date) : null,
  };
}

/// Mở ô "Ghi nhanh": người dùng gõ một câu → AI hiểu → mở form thu/chi điền sẵn để kiểm tra và Lưu.
Future<void> showQuickAdd(BuildContext context, {String? kind}) async {
  final action = await showModalBottomSheet<Map>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => QuickAddSheet(kind: kind),
  );
  if (action != null) await runAiAction(action);
}

class QuickAddSheet extends StatefulWidget {
  const QuickAddSheet({super.key, this.kind});

  /// 'income' khi mở từ lời nhắc thu nhập (chỉ để đổi ví dụ).
  final String? kind;

  @override
  State<QuickAddSheet> createState() => _QuickAddSheetState();
}

class _QuickAddSheetState extends State<QuickAddSheet> {
  static const _aiTimeout = Duration(seconds: 60);
  final _text = TextEditingController();
  bool _busy = false;

  List<String> get _examples => widget.kind == 'income'
      ? const ['Nhận lương 15 triệu', 'Được thưởng 2tr', 'Bán đồ cũ 300k']
      : const ['Trưa ăn phở 50k', 'Đổ xăng 80k', 'Đi chợ 250k', 'Hôm qua cà phê 35k'];

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Map _toAction(Map r) => {
    'type': r['kind'] == 'income' ? 'add_income' : 'add_expense',
    'amount': r['amount'],
    'category_id': r['category_id'],
    'description': r['description'],
    'date': r['date'],
  };

  Future<void> _submit() async {
    final text = _text.text.trim();
    if (text.isEmpty || _busy) return;
    final local = parseQuickLocal(text);
    setState(() => _busy = true);
    final s = context.read<AppState>();
    Map result = local;
    try {
      final r = Map.from(await s.api.post(s.api.f('ai/parse'), {'text': text}, _aiTimeout) as Map);
      // AI không thấy số tiền mà máy đọc được → dùng số của máy.
      result = {...r, 'amount': r['amount'] ?? local['amount'], 'date': r['date'] ?? local['date']};
    } catch (_) {
      // AI không khả dụng: dùng kết quả đọc tại máy (chưa có danh mục, người dùng tự chọn).
    }
    if (mounted) {
      Navigator.pop(context, {
        ..._toAction(result),
        // Thói quen: máy chủ gợi ý cách trả / tài khoản / thẻ; lựa chọn cuối khi lưu được học lại.
        'ai': {
          'source': 'parse',
          'text': result['description'] ?? text,
          'payment_method': result['payment_method'],
          'account_id': result['account_id'],
          'card_id': result['card_id'],
        },
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.edit_note_rounded, color: cs.primary),
              const SizedBox(width: 8),
              Text('Ghi nhanh', style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Gõ như đang nhắn tin: bạn chi / nhận gì, bao nhiêu tiền. Mình sẽ điền sẵn để bạn kiểm tra rồi bấm Lưu.',
            style: TextStyle(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _text,
            autofocus: true,
            enabled: !_busy,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(hintText: 'VD: ${_examples.first}'),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final e in _examples)
                ActionChip(
                  label: Text(e),
                  onPressed: _busy
                      ? null
                      : () {
                          _text.text = e;
                          _submit();
                        },
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (_busy) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 8),
            Row(
              children: [
                const Expanded(child: Text('Mình đang đọc câu của bạn…')),
                // AI chậm: không chờ nữa, dùng kết quả đọc tại máy.
                TextButton(
                  onPressed: () => Navigator.pop(context, _toAction(parseQuickLocal(_text.text))),
                  child: const Text('Không chờ'),
                ),
              ],
            ),
          ] else
            FilledButton.icon(
              onPressed: _submit,
              icon: const Icon(Icons.arrow_forward_rounded),
              label: const Text('Tiếp'),
            ),
        ],
      ),
    );
  }
}

// ───────────────────────────── Ghi dữ liệu từ chat (sau khi người dùng xác nhận) ─────────────────────────────

/// Nút ghi dữ liệu do trợ lý đề xuất: hiện thẻ xác nhận, chỉ ghi khi người dùng bấm "Đúng, ghi luôn".
bool isRecordAction(Map a) => const {'create_transaction', 'set_budget', 'create_recurring'}.contains(a['type']);

/// Dòng tiêu đề của thẻ xác nhận, VD "Chi 10.000 ₫ · Đi chợ".
String recordTitle(Map a) {
  final amount = money(a['amount']);
  return switch (a['type']) {
    'create_transaction' => switch (a['kind']) {
      'income' => 'Thu $amount · ${a['description'] ?? ''}',
      'transfer' => 'Chuyển $amount',
      _ => 'Chi $amount · ${a['description'] ?? ''}',
    },
    'set_budget' => 'Ngân sách ${a['category_name']}: $amount',
    'create_recurring' => '${a['kind'] == 'income' ? 'Thu' : 'Chi'} cố định $amount/tháng · ${a['description'] ?? ''}',
    _ => amount,
  };
}

IconData recordIcon(Map a) => switch (a['type']) {
  'set_budget' => Icons.track_changes_rounded,
  'create_recurring' => Icons.repeat_rounded,
  _ => switch (a['kind']) {
    'income' => Icons.south_west_rounded,
    'transfer' => Icons.swap_horiz_rounded,
    _ => Icons.north_east_rounded,
  },
};

/// Các dòng chi tiết trên thẻ xác nhận: (icon, nội dung).
List<(IconData, String)> recordDetails(Map a) {
  final today = dateIso(DateTime.now());
  return [
    if (a['category_name'] != null && a['type'] != 'set_budget')
      (Icons.category_rounded, 'Danh mục: ${a['category_name']}'),
    if (a['card_id'] != null) (Icons.credit_card_rounded, 'Thẻ: ${a['card_name']}'),
    if (a['kind'] == 'transfer')
      (Icons.swap_horiz_rounded, 'Từ ${a['account_name']} → ${a['to_account_name']}')
    else if (a['account_name'] != null)
      (Icons.account_balance_wallet_rounded, '${a['kind'] == 'income' ? 'Vào' : 'Từ'} tài khoản: ${a['account_name']}'),
    if (a['type'] == 'create_transaction')
      (Icons.event_rounded, a['date'] == null || a['date'] == today ? 'Hôm nay' : 'Ngày ${dateVn(a['date'])}'),
    if (a['type'] == 'create_recurring') (Icons.event_repeat_rounded, 'Ngày ${a['day_of_month']} hằng tháng'),
    if (a['type'] == 'set_budget') (Icons.calendar_month_rounded, 'Áp dụng cho tháng tài chính này'),
  ];
}

/// "Sửa": mở form / màn hình điền sẵn để người dùng tự chỉnh rồi lưu.
Map recordEditAction(Map a) => switch (a['type']) {
  'create_transaction' => {
    'type': switch (a['kind']) {
      'income' => 'add_income',
      'transfer' => 'add_transfer',
      _ => 'add_expense',
    },
    'amount': a['amount'],
    'category_id': a['category_id'],
    'description': a['description'],
    'date': a['date'],
    'ai': {
      'source': 'chat',
      'text': a['description'],
      'payment_method': a['card_id'] != null ? 'credit_card' : null,
      'account_id': a['account_id'],
      'card_id': a['card_id'],
    },
  },
  _ => {'type': 'open_plan'},
};

/// Ghi dữ liệu đã được người dùng xác nhận. Trả cảnh báo trùng (nếu có) và hàm hoàn tác (nếu hoàn tác được).
Future<({List<String> warnings, Future<void> Function()? undo})> executeRecord(AppState s, Map a) async {
  final api = s.api;
  final amount = toNum(a['amount']);
  switch (a['type']) {
    case 'create_transaction':
      final kind = (a['kind'] ?? 'expense').toString();
      final card = a['card_id'] != null;
      final method = card
          ? 'credit_card'
          : switch (a['account_type']) {
              'bank' => 'bank',
              'ewallet' => 'ewallet',
              _ => 'cash',
            };
      // Giống form thêm giao dịch: khoản chi mới mặc định "Đã thanh toán" (trừ chi bằng thẻ).
      final res = await api.post(api.f('transactions'), {
        'kind': kind,
        'transaction_date': a['date'] ?? dateIso(DateTime.now()),
        'amount': amount,
        'description': a['description'],
        'category_id': kind == 'transfer' ? null : a['category_id'],
        if (kind == 'expense') 'expense_nature': 'consumption',
        if (kind == 'expense') 'payment_method': method,
        'financial_account_id': card ? null : a['account_id'],
        if (card) 'credit_card_id': a['card_id'],
        if (kind == 'transfer') 'to_account_id': a['to_account_id'],
        if (kind == 'transfer') 'receiver_id': s.myId,
        'status': 'confirmed',
        if (kind == 'expense' && !card) 'paid': true,
        'performed_by': ?s.myId,
        // Người dùng đồng ý đúng như AI đề xuất → củng cố thói quen.
        if (kind != 'transfer')
          'ai_context': {
            'source': 'chat',
            'text': ?a['description'],
            'suggested': {
              'category_id': ?a['category_id'],
              if (kind == 'expense') 'payment_method': method,
              'financial_account_id': ?(card ? null : a['account_id']),
              'credit_card_id': ?a['card_id'],
            },
          },
      });
      final id = (res as Map)['data']?['id'];
      return (
        warnings: List<String>.from(res['warnings'] ?? const []),
        undo: id == null ? null : () async => api.post(api.f('transactions/$id/cancel')),
      );
    case 'set_budget':
      final p = s.currentPeriod;
      await api.put(api.f('budgets'), {
        'year': p.year,
        'month': p.month,
        'items': [
          {'category_id': a['category_id'], 'planned_amount': amount},
        ],
      });
      return (warnings: const <String>[], undo: null);
    case 'create_recurring':
      final p = s.currentPeriod;
      final res = await api.post(api.f('recurring-expenses'), {
        'kind': a['kind'] == 'income' ? 'income' : 'expense',
        'name': a['description'] ?? a['category_name'],
        'category_id': a['category_id'],
        'amount': amount,
        'payment_method': switch (a['account_type']) {
          'bank' => 'bank',
          'ewallet' => 'ewallet',
          _ => 'cash',
        },
        'financial_account_id': a['account_id'],
        'day_of_month': a['day_of_month'],
        'start_year': p.year,
        'start_month': p.month,
      });
      final id = (res as Map)['id'];
      return (
        warnings: List<String>.from(res['warnings'] ?? const []),
        undo: id == null ? null : () async => api.delete(api.f('recurring-expenses/$id')),
      );
  }
  throw ApiException('Không hiểu yêu cầu ghi dữ liệu');
}
