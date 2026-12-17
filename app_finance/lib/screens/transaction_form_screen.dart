import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/habits.dart';
import '../core/icons.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import '../widgets/ai_assistant.dart';
import '../widgets/common.dart';
import '../widgets/responsive.dart';
import '../widgets/details_editor.dart';
import '../widgets/receipt_image.dart';
import '../widgets/style_mark.dart';
import 'expense_group_screens.dart';
import 'receipt_confirm_screen.dart';
import 'wallets_screen.dart';

/// Form thêm/sửa giao dịch Thu / Chi / Chuyển khoản nội bộ.
class TransactionFormScreen extends StatefulWidget {
  const TransactionFormScreen({
    super.key,
    this.existing,
    this.initialKind = 'expense',
    this.initialGroupId,
    this.initialGroupItem,
    this.initialParent,
    this.initialDate,
    this.initialCategoryId,
    this.initialAmount,
    this.initialDescription,
    this.aiPrefill,
  });

  final dynamic existing;
  final String initialKind;

  /// Mở từ một khoản cố định trong kế hoạch tháng: giao dịch mới thuộc khoản cố định này (khoản cha).
  final Map? initialParent;

  /// Ngày mặc định khi thêm mới (VD thêm mục con của khoản cha ở tháng tài chính đang xem).
  final DateTime? initialDate;

  /// Mở từ một danh mục có kế hoạch trong tháng.
  final int? initialCategoryId;

  /// Điền sẵn từ trợ lý AI (VD "trưa nay ăn phở 50k"): người dùng kiểm tra rồi tự bấm Lưu.
  final double? initialAmount;
  final String? initialDescription;

  /// Điền sẵn bởi AI (ghi nhanh / chat): {source: parse|chat, text, payment_method?, account_id?, card_id?}.
  /// Khi lưu, lựa chọn cuối cùng được gửi kèm để máy chủ học thói quen (ai_habits).
  final Map? aiPrefill;

  /// Mở từ màn "Khoản chi có chi tiết": chi tiết mới tự thuộc khoản chi này.
  final int? initialGroupId;

  /// Hạng mục (key) của khoản chi có chi tiết: ghi chi cho hạng mục này.
  final String? initialGroupItem;

  @override
  State<TransactionFormScreen> createState() => _TransactionFormScreenState();
}

class _TransactionFormScreenState extends State<TransactionFormScreen> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _amountFocus = FocusNode();
  final _desc = TextEditingController();
  final _ref = TextEditingController();
  final _note = TextEditingController();

  /// Chi tiết ghi chú tự do (tên, số tiền có thể âm): chỉ để ghi chú, không ảnh hưởng số tiền giao dịch.
  final List<(TextEditingController, TextEditingController)> _details = [];

  late String _kind;

  /// Ảnh hóa đơn vừa quét: tải lên kèm giao dịch khi bấm Lưu (máy chủ giữ 30 ngày).
  Uint8List? _receiptImage;

  /// Giao dịch đang sửa có ảnh hóa đơn trên máy chủ.
  bool _hasReceipt = false;

  /// Giao dịch do AI điền sẵn: {source, text} + lựa chọn lúc AI điền xong (suggested) để máy chủ biết người dùng sửa gì.
  Map<String, dynamic>? _aiContext;
  String _nature = 'consumption';
  String _method = 'cash';
  DateTime _date = DateTime.now();
  int? _categoryId;
  int? _accountId;
  int? _toAccountId;

  /// Chuyển tiền vào thẻ tín dụng (trả thẻ).
  int? _toCardId;
  int? _cardId;
  bool _recurring = false;

  /// Khoản chi mới: mặc định "Đã thanh toán" (trừ số dư tài khoản và Còn lại thực tế ngay khi lưu).
  bool _paid = true;

  /// Còn lại thực tế của tháng tài chính mà giao dịch được tính vào (null = chưa tải / không xem được).
  double? _remainingActual;
  int? _groupId;
  String? _groupItem;
  List _groups = [];

  /// Khoản cố định (cha) của tháng: số tiền giao dịch tính vào thực tế của khoản đó.
  int? _parentId;
  List _parents = [];

  /// Khoản kế hoạch chi/thu phát sinh thêm của tháng mà giao dịch thuộc về.
  int? _planItemId;
  List _planItems = [];

  /// Thành viên thực hiện giao dịch.
  int? _performerId;

  /// Chuyển tiền: thành viên nhận (null = chính người chuyển).
  int? _receiverId;

  /// Giao dịch là một bên của cặp chuyển tiền (chi ↔ thu): sửa/hủy áp dụng cả hai.
  bool get _isPair => widget.existing?['transfer_pair_id'] != null;
  List _members = [];
  bool _busy = false;

  /// Phân loại: mặc định chỉ hiện 3 hàng, bấm "Xem thêm" để mở hết.
  bool _catsExpanded = false;

  List _categories = [];
  List _accounts = [];
  List _cards = [];
  bool _loaded = false;

  bool get _isEdit => widget.existing != null;

  /// Đã thực chi/thu thì khóa số tiền/tài khoản. Khoản chi chưa tích "Đã thanh toán" vẫn sửa được;
  /// chi bằng thẻ (tự đã thanh toán, chưa trừ tiền) cũng sửa được.
  bool get _locked =>
      _isEdit &&
      !_isPair &&
      widget.existing['status'] == 'confirmed' &&
      (widget.existing['kind'] != 'expense' ||
          (widget.existing['paid_at'] != null && widget.existing['payment_method'] != 'credit_card'));

  Color get _color => switch (_kind) {
    'income' => AppColors.income,
    'expense' => AppColors.expense,
    _ => Theme.of(context).colorScheme.primary,
  };

  @override
  void dispose() {
    AiScreen.pop('transaction_form');
    _amountFocus.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    AiScreen.push('transaction_form');
    // Rời ô số tiền: phép tính → thay bằng kết quả.
    _amountFocus.addListener(() {
      if (!_amountFocus.hasFocus) _calcAmount();
    });
    _kind = widget.initialKind;
    final e = widget.existing;
    if (e != null) {
      _kind = e['kind'];
      _nature = e['expense_nature'] ?? 'consumption';
      _method = e['payment_method'] ?? 'cash';
      _date = DateTime.parse(e['transaction_date']);
      _categoryId = e['category_id'];
      _accountId = e['financial_account_id'];
      _toAccountId = e['to_account_id'];
      _cardId = e['credit_card_id'];
      _amount.text = moneyInput(e['amount']);
      _desc.text = e['description'] ?? '';
      _ref.text = e['reference_no'] ?? '';
      _note.text = e['note'] ?? '';
      _hasReceipt = e['has_receipt'] == true;
      _groupId = e['expense_group_id'];
      _groupItem = e['expense_group_item'];
      _performerId = e['performed_by'];
      _parentId = e['recurring_expense_id'];
      _planItemId = e['plan_item_id'];
      for (final d in List.from(e['details'] ?? [])) {
        _addDetail(d['name']?.toString() ?? '', d['amount']);
      }
      if (_isPair) {
        // Cặp chuyển tiền: bên chi = người chuyển + tài khoản nguồn; bên thu = người nhận + tài khoản/thẻ nhận.
        final pair = e['pair'] ?? {};
        final out = e['kind'] == 'expense' ? e : pair;
        final inn = e['kind'] == 'expense' ? pair : e;
        _kind = 'transfer';
        _categoryId = null;
        _accountId = out['financial_account_id'];
        _performerId = out['performed_by'];
        _toAccountId = inn['financial_account_id'];
        _toCardId = inn['credit_card_id'];
        _receiverId = inn['performed_by'];
        // Mô tả tự sinh → để trống để tự sinh lại theo người / nơi nhận mới.
        if (RegExp(r'^(Chuyển cho|Chuyển sang|Nhận từ) ').hasMatch(_desc.text)) _desc.clear();
      }
    }
    if (e == null && widget.initialDate != null) _date = widget.initialDate!;
    final p = widget.initialParent;
    if (e == null && p != null) {
      _kind = p['kind'] ?? 'expense';
      _parentId = p['id'];
      _categoryId = p['category_id'];
      _desc.text = p['name'] ?? '';
      final left = toNum(p['amount']) - toNum(p['actual']);
      if (left > 0) _amount.text = moneyInput(left);
      if (p['payment_method'] != null && _kind == 'expense') _method = p['payment_method'];
    }
    if (e == null && widget.initialCategoryId != null) _categoryId = widget.initialCategoryId;
    if (e == null && widget.initialAmount != null) _amount.text = moneyInput(widget.initialAmount);
    if (e == null && (widget.initialDescription ?? '').isNotEmpty) _desc.text = widget.initialDescription!;
    _load();
  }

  Future<void> _load() async {
    final s0 = context.read<AppState>();
    final api = s0.api;
    try {
      final r = await Future.wait([
        api.get(api.f('categories')),
        api.get(api.f('accounts')),
        api.get(api.f('credit-cards')),
        api.get(api.f('expense-groups'), query: {'status': 'open', 'kind': 'all'}),
        api.get(api.f('')),
      ]);
      setState(() {
        _categories = r[0] as List;
        _accounts = r[1] as List;
        _cards = r[2] as List;
        _groups = r[3] as List;
        final fam = r[4] as Map;
        _members = List.from(fam['members'] ?? []);
        _performerId ??= fam['me'] as int?;
        if (_groupId == null && widget.initialGroupId != null) {
          _groupId = widget.initialGroupId;
          _groupItem = widget.initialGroupItem;
        }
        // Khoản chi đã đóng nhưng giao dịch đang thuộc về nó vẫn phải hiển thị được.
        if (_groupId != null && !_groups.any((g) => g['id'] == _groupId)) {
          _groups = [
            ..._groups,
            {'id': _groupId, 'name': widget.existing?['group']?['name'] ?? 'Khoản chi #$_groupId'},
          ];
        }
        _loaded = true;
        if (!_isEdit) {
          final p = widget.initialParent;
          _accountId = p?['financial_account_id'] ?? (_accounts.isNotEmpty ? _accounts.first['id'] : null);
          _cardId = p?['credit_card_id'] ?? (_cards.isNotEmpty ? _cards.first['id'] : null);
          _fixMethod();
          final ai = widget.aiPrefill;
          if (ai != null) _applyAi(ai, source: ai['source']?.toString() ?? 'parse', text: ai['text']?.toString());
        }
      });
      await _loadParents();
      await _loadHabitDefaults();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  /// Tháng tài chính mà giao dịch được tính vào: chi bằng thẻ sau ngày chốt sao kê → tháng sau
  /// (khớp TransactionService::reportDate ở backend).
  DateTime get _reportPeriod {
    final s = context.read<AppState>();
    final base = s.periodOf(_date);
    if (_kind != 'expense' || _method != 'credit_card') return base;
    final card = _cards.firstWhere((c) => c['id'] == _cardId, orElse: () => null);
    if (card == null) return base;
    // Ngày chốt của kỳ thẻ chứa ngày chi; giao dịch thuộc tháng tài chính chứa ngày chốt đó.
    DateTime closeIn(int y, int m) {
      final days = DateTime(y, m + 1, 0).day;
      return DateTime(y, m, (card['statement_day'] as int).clamp(1, days));
    }

    final d = DateTime(_date.year, _date.month, _date.day);
    var close = closeIn(d.year, d.month);
    if (d.isAfter(close)) close = closeIn(d.year, d.month + 1);
    final p = s.periodOf(close);
    return p.isAfter(base) ? p : base;
  }

  bool get _nextPeriod => _reportPeriod != context.read<AppState>().periodOf(_date);

  DateTime? _parentsPeriod;

  /// Lấy khoản cố định (mục cha) của tháng mà giao dịch được tính vào.
  Future<void> _loadParents() async {
    final period = _reportPeriod;
    if (period == _parentsPeriod) return;
    _parentsPeriod = period;
    final api = context.read<AppState>().api;
    _loadRemaining(period);
    try {
      final q = {'year': period.year, 'month': period.month};
      final r = await Future.wait([
        api.get(api.f('recurring-expenses'), query: {...q, 'kind': 'expense'}),
        api.get(api.f('recurring-expenses'), query: {...q, 'kind': 'income'}),
        api.get(api.f('plan-items'), query: {...q, 'kind': 'expense'}),
        api.get(api.f('plan-items'), query: {...q, 'kind': 'income'}),
      ]);
      if (!mounted || period != _parentsPeriod) return;
      setState(() {
        _planItems = [...List.from((r[2] as Map)['items'] ?? []), ...List.from((r[3] as Map)['items'] ?? [])];
        // Khoản kế hoạch đã chọn không thuộc tháng tính giao dịch → bỏ chọn.
        if (_planItemId != null && !_planItems.any((i) => i['id'] == _planItemId)) _planItemId = null;
        _parents = [
          ...List.from((r[0] as Map)['items'] ?? []),
          ...List.from((r[1] as Map)['items'] ?? []),
        ].where((i) => i['is_skipped'] != true).toList();
        // Khoản cha đã chọn không áp dụng cho tháng tài chính này → bỏ chọn (tránh gắn vào khoản cha không tồn tại).
        if (_parentId != null && !_parents.any((i) => i['id'] == _parentId)) {
          final name =
              widget.existing?['recurring_expense']?['name'] ?? widget.initialParent?['name'] ?? 'Khoản cố định';
          _parentId = null;
          showError(
            context,
            '"$name" không áp dụng cho tháng tài chính ${period.month.toString().padLeft(2, '0')}/${period.year} '
            '— đổi ngày hoặc chọn khoản cha khác.',
          );
        }
      });
    } catch (e) {
      _parentsPeriod = null;
      if (mounted) showError(context, e);
    }
  }

  /// Còn lại thực tế của tháng tài chính [period] (cho nút điền nhanh ở ô số tiền),
  /// lọc theo thành viên thực hiện giao dịch (gia đình nhiều thành viên).
  Future<void> _loadRemaining(DateTime period) async {
    final api = context.read<AppState>().api;
    final member = _members.length > 1 ? _performerId : null;
    try {
      final r = await api.get(
        api.f('remaining/plan'),
        query: {'year': period.year, 'month': period.month, 'member_id': ?member},
      );
      if (!mounted || period != _parentsPeriod || member != (_members.length > 1 ? _performerId : null)) return;
      final actual = (r as Map)['actual'];
      setState(() => _remainingActual = actual is Map && actual['actual'] != null ? toNum(actual['actual']) : null);
    } catch (_) {
      // Không xem được Còn lại (vd quyền hạn chế): chỉ ẩn nút, không báo lỗi.
      if (mounted) setState(() => _remainingActual = null);
    }
  }

  /// Hiện ô "Đã thanh toán": khoản chi mới, không phải chi bằng thẻ (thẻ tự đã thanh toán).
  bool get _showPaid => !_isEdit && _kind == 'expense' && _method != 'credit_card';

  /// Số dư tài khoản nguồn đang chọn (chi / chuyển: tài khoản trả; thu: tài khoản nhận).
  dynamic get _sourceAccount {
    if (_kind == 'expense' && (_method == 'credit_card' || _method == 'other')) return null;
    return _accounts.cast<dynamic>().firstWhere((a) => a['id'] == _accountId, orElse: () => null);
  }

  /// Nút điền nhanh cạnh phép tính: số dư tài khoản đang chọn, Còn lại thực tế của tháng.
  List<QuickAmount> get _quickAmounts {
    final acc = _sourceAccount;
    final bal = acc == null ? 0.0 : toNum(acc['current_balance']).toDouble();
    final rem = _remainingActual ?? 0;
    return [
      if (bal > 0) QuickAmount('Số dư', bal),
      if (rem > 0) QuickAmount('Còn lại', rem, icon: Icons.savings_rounded),
    ];
  }

  /// Đổi người thực hiện: tải lại Còn lại thực tế của người đó.
  void _setPerformer(int? id) {
    if (id == _performerId) return;
    setState(() {
      _performerId = id;
      _remainingActual = null;
    });
    if (_loaded && _parentsPeriod != null) _loadRemaining(_parentsPeriod!);
  }

  /// Gọi sau khi đổi ngày / cách trả / thẻ / loại: tải lại mục cha nếu tháng tính thay đổi.
  void _periodChanged() {
    if (_loaded) _loadParents();
  }

  void _addDetail([String name = '', dynamic amount]) {
    final a = amount == null ? '' : '${toNum(amount) < 0 ? '-' : ''}${moneyInput(toNum(amount).abs())}';
    _details.add((TextEditingController(text: name), TextEditingController(text: a)));
  }

  double get _detailsTotal => _details.fold<double>(0, (t, d) => t + (parseMoney(d.$2.text) ?? 0));

  /// Dòng chi tiết có nội dung (bỏ dòng trống) để gửi lên máy chủ.
  List<Map<String, dynamic>> get _detailsBody => [
    for (final (name, amount) in _details)
      if (name.text.trim().isNotEmpty || parseMoney(amount.text) != null)
        {'name': name.text.trim().isEmpty ? null : name.text.trim(), 'amount': parseMoney(amount.text) ?? 0},
  ];

  /// "Chuyển tiền" là loại cố định trong mục Chi (không hiện như danh mục thường).
  static const transferCategory = 'Chuyển tiền';

  List get _catsForKind => _categories
      .where((c) => c['type'] == (_kind == 'transfer' ? 'expense' : _kind) && c['name'] != transferCategory)
      .toList();

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_kind != 'transfer' && _categoryId == null) {
      showError(context, 'Chọn danh mục');
      return;
    }
    if (_kind == 'transfer' && _toAccountId == null && _toCardId == null) {
      showError(context, 'Chọn tài khoản hoặc thẻ nhận');
      return;
    }
    if (_kind == 'transfer' &&
        _toCardId == null &&
        _accountId == _toAccountId &&
        (_receiverId ?? _performerId) == _performerId) {
      showError(context, 'Tài khoản chuyển và nhận phải khác nhau');
      return;
    }
    final s = context.read<AppState>();
    final card = _kind == 'expense' && _method == 'credit_card';
    final body = <String, dynamic>{
      'kind': _kind,
      'transaction_date': dateIso(_date),
      'amount': parseMoney(_amount.text)?.roundToDouble(),
      'description': _desc.text.trim().isEmpty ? null : _desc.text.trim(),
      'reference_no': _ref.text.trim().isEmpty ? null : _ref.text.trim(),
      'note': _note.text.trim().isEmpty ? null : _note.text.trim(),
      'details': _detailsBody.isEmpty ? null : _detailsBody,
      'category_id': _kind == 'transfer' ? null : _categoryId,
      if (_kind == 'expense') 'expense_nature': _nature,
      if (_kind == 'expense') 'payment_method': _method,
      'financial_account_id': card || (_kind == 'expense' && _method == 'other') ? null : _accountId,
      if (_kind == 'transfer') 'to_account_id': _toCardId != null ? null : _toAccountId,
      if (_kind == 'transfer') 'to_credit_card_id': _toCardId,
      if (_kind == 'transfer') 'receiver_id': _receiverId ?? _performerId,
      if (card) 'credit_card_id': _cardId,
      if (!_isEdit) 'status': 'confirmed',
      if (_showPaid) 'paid': _paid,
      if (_kind != 'transfer') 'expense_group_id': _groupId,
      if (_kind != 'transfer') 'expense_group_item': _groupId == null ? null : _groupItem,
      if (_performerId != null) 'performed_by': _performerId,
      if (!_isEdit && (_kind == 'expense' || _kind == 'income') && _recurring) 'make_recurring': true,
      if (_kind != 'transfer' && !_recurring) 'recurring_expense_id': _parentId,
      if (_kind != 'transfer') 'plan_item_id': _recurring ? null : _planItemId,
      if (!_isEdit && _kind != 'transfer' && _aiContext != null) 'ai_context': _aiContext,
    };
    setState(() => _busy = true);
    try {
      if (_isEdit) {
        await s.api.put(s.api.f('transactions/${widget.existing['id']}'), body);
      } else {
        final res = await s.api.post(s.api.f('transactions'), body);
        final id = res['data']?['id'];
        if (_receiptImage != null && id != null) await _uploadReceipt(id as int);
        final warnings = List<String>.from(res['warnings'] ?? []);
        if (warnings.isNotEmpty && mounted) {
          await showDialog(
            context: context,
            builder: (c) => AppDialog(
              wide: false,
              icon: const Icon(Icons.content_copy_rounded, color: AppColors.warning),
              title: const Text('Có thể trùng'),
              content: Text('${warnings.join('\n')}\n\nĐã lưu. Nếu trùng, hãy hủy giao dịch.'),
              actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
            ),
          );
        }
      }
      s.changed();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Lựa chọn được học thành thói quen (cùng cách tính với body khi lưu).
  Map<String, dynamic> get _habitChoices {
    final card = _kind == 'expense' && _method == 'credit_card';
    return {
      'category_id': _kind == 'transfer' ? null : _categoryId,
      if (_kind == 'expense') 'payment_method': _method,
      'financial_account_id': card || (_kind == 'expense' && _method == 'other') ? null : _accountId,
      'credit_card_id': card ? _cardId : null,
    }..removeWhere((k, v) => v == null);
  }

  /// Áp gợi ý cách trả / tài khoản / thẻ theo thói quen (máy chủ đã lọc id còn tồn tại), rồi ghi nhận
  /// trạng thái lúc AI điền xong làm "gợi ý" — người dùng sửa gì sau đó thì lần sau AI theo lựa chọn mới.
  void _applyAi(Map r, {required String source, String? text}) {
    _applySource(r);
    _aiContext = {
      'source': source,
      if ((text ?? '').trim().isNotEmpty)
        'text': text!.trim().length > 255 ? text.trim().substring(0, 255) : text.trim(),
      'suggested': _habitChoices,
    };
  }

  /// Nguồn tiền (cách trả / tài khoản / thẻ) lúc áp thói quen: người dùng chưa đổi thì còn được áp tiếp theo nội dung.
  String? _habitSource;
  String get _sourceTuple => '$_kind|$_method|$_accountId|$_cardId';

  /// Áp cách trả / tài khoản / thẻ từ gợi ý (id đã được máy chủ lọc còn tồn tại).
  void _applySource(Map r) {
    final method = r['payment_method']?.toString();
    final acc = _accounts.cast<dynamic>().firstWhere((a) => a['id'] == r['account_id'], orElse: () => null);
    if (acc != null) _accountId = acc['id'];
    if (_cards.any((c) => c['id'] == r['card_id'])) _cardId = r['card_id'];
    if (_kind == 'expense') {
      if (method != null) {
        _method = method;
      } else if (acc != null && ['cash', 'bank', 'ewallet'].contains(acc['type'])) {
        _method = acc['type'];
      }
      _fixMethod();
    }
  }

  /// Nhập tay (thêm mới): chọn sẵn cách trả / tài khoản / thẻ quen dùng của người dùng.
  Future<void> _loadHabitDefaults() async {
    if (_isEdit || _kind == 'transfer' || widget.initialParent != null || widget.aiPrefill != null) return;
    final before = _sourceTuple;
    final h = await fetchHabits(context.read<AppState>().api, _kind);
    // Người dùng đã tự đổi nguồn tiền trong lúc chờ → giữ lựa chọn của họ.
    if (!mounted || before != _sourceTuple || h.isEmpty) return;
    setState(() {
      _applySource(h);
      _habitSource = _sourceTuple;
    });
  }

  /// Rời ô nội dung: theo từ khóa (vd "tiền điện") chọn sẵn danh mục nếu chưa chọn, và cách trả / tài khoản
  /// nếu người dùng chưa tự đổi.
  Future<void> _habitsForText() async {
    final text = _desc.text.trim();
    if (_isEdit || _kind == 'transfer' || text.isEmpty) return;
    final kind = _kind;
    final h = await fetchHabits(context.read<AppState>().api, kind, text: text);
    if (!mounted || kind != _kind || h.isEmpty) return;
    setState(() {
      final cat = h['category_id'];
      if (_categoryId == null && cat != null && _catsForKind.any((c) => c['id'] == cat)) {
        _categoryId = cat as int;
        _catsExpanded = true;
      }
      if (_habitSource == null || _habitSource == _sourceTuple) {
        _applySource(h);
        _habitSource = _sourceTuple;
      }
    });
    _periodChanged();
  }

  /// Tải ảnh hóa đơn lên giao dịch vừa lưu. Lỗi không chặn việc lưu giao dịch (chỉ báo).
  Future<void> _uploadReceipt(int id) async {
    final api = context.read<AppState>().api;
    try {
      await api.post(api.f('transactions/$id/receipt'), {
        'image': base64Encode(_receiptImage!),
      }, const Duration(seconds: 60));
    } catch (e) {
      if (mounted) showError(context, 'Đã lưu giao dịch nhưng chưa lưu được ảnh hóa đơn: $e');
    }
  }

  /// Ảnh vừa quét (chờ lưu) hoặc ảnh đã lưu của giao dịch đang sửa.
  Widget? _receiptTile() {
    final pending = _receiptImage;
    if (pending != null) {
      return ReceiptAttachmentTile(
        pending: pending,
        onView: () => showImageViewer(context, pending),
        onRemove: () => setState(() => _receiptImage = null),
      );
    }
    if (!_isEdit || !_hasReceipt) return null;
    final id = widget.existing['id'] as int;
    return ReceiptAttachmentTile(
      saved: true,
      onView: () async {
        final ok = await openTransactionReceipt(context, id);
        if (!ok && mounted) setState(() => _hasReceipt = false);
      },
      onRemove: () async {
        if (!await confirm(
          context,
          'Xóa ảnh hóa đơn?',
          'Ảnh sẽ bị xóa khỏi máy chủ, giao dịch giữ nguyên.',
          ok: 'Xóa',
        )) {
          return;
        }
        if (!mounted) return;
        final s = context.read<AppState>();
        try {
          await s.api.delete(s.api.f('transactions/$id/receipt'));
          s.changed();
          if (!mounted) return;
          setState(() => _hasReceipt = false);
          showOk(context, 'Đã xóa ảnh hóa đơn');
        } catch (e) {
          if (mounted) showError(context, e);
        }
      },
    );
  }

  /// Nhận dạng ảnh hóa đơn / ảnh chụp màn hình chuyển khoản bằng AI → màn xác nhận (xem lại chi tiết, tổng)
  /// → điền số tiền, ngày, nội dung, danh mục, mã GD, ghi chú, các dòng chi tiết vào form.
  Future<void> _scanReceipt() async {
    final kind = _kind == 'income' ? 'income' : 'expense';
    final r = await scanReceipt(context, kind: kind);
    if (r == null || !mounted) return;
    final ok = await Navigator.of(context).push<ReceiptConfirmResult>(
      MaterialPageRoute(
        builder: (_) => ReceiptConfirmScreen(data: r, categories: _catsForKind, kind: kind),
      ),
    );
    if (ok == null || !mounted) return;
    if (ok.rescan) return _scanReceipt();
    setState(() {
      _receiptImage = r['image_bytes'] as Uint8List?;
      if (ok.internalTransfer) {
        _kind = 'transfer';
        _categoryId = null;
        _parentId = null;
        _catsExpanded = false;
      }
      if (ok.total != null) _amount.text = moneyInput(ok.total);
      if (ok.date != null) _date = ok.date!;
      if (ok.description != null) _desc.text = ok.description!;
      if (ok.referenceNo != null) _ref.text = ok.referenceNo!;
      if (ok.note != null) _note.text = ok.note!;
      if (ok.categoryId != null && _catsForKind.any((c) => c['id'] == ok.categoryId)) {
        _categoryId = ok.categoryId;
        _catsExpanded = true;
      }
      if (ok.items.isNotEmpty) {
        _details.clear();
        for (final i in ok.items) {
          _addDetail(i['name']?.toString() ?? '', i['amount']);
        }
      }
      if (!ok.internalTransfer) {
        _applyAi(
          r,
          source: r['doc_type'] == 'transfer' ? 'receipt_transfer' : 'receipt',
          text: (r['merchant'] ?? r['description'])?.toString(),
        );
        // Danh mục: so với gợi ý gốc của AI (người dùng có thể đã đổi ở màn xác nhận).
        final suggested = _aiContext!['suggested'] as Map<String, dynamic>;
        r['category_id'] == null ? suggested.remove('category_id') : suggested['category_id'] = r['category_id'];
      }
    });
    _periodChanged();
    showOk(
      context,
      ok.internalTransfer
          ? 'Đã chuyển sang Chuyển khoản nội bộ — chọn tài khoản chuyển / nhận rồi bấm Lưu.'
          : 'Đã điền thông tin từ ${r['doc_type'] == 'transfer' ? 'ảnh chuyển khoản' : 'hóa đơn'} — bấm Lưu để ghi.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Sửa giao dịch' : 'Giao dịch mới'),
        actions: [
          if (!_isEdit && _kind != 'transfer' && context.select<AppState, bool>((s) => s.aiAvailable))
            IconButton(
              tooltip: 'Quét hóa đơn (AI)',
              icon: const Icon(Icons.document_scanner_outlined),
              onPressed: _busy || !_loaded ? null : _scanReceipt,
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: _color, minimumSize: const Size.fromHeight(54)),
            onPressed: _busy || !_loaded ? null : _save,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.check_rounded),
            label: const Text('Lưu'),
          ),
        ),
      ),
      body: ContentWidth(
        child: !_loaded
            ? const Center(child: CircularProgressIndicator())
            : Form(
                key: _form,
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    if (!_isEdit)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                        child: SegmentedButton<String>(
                          style: SegmentedButton.styleFrom(
                            selectedBackgroundColor: _color,
                            selectedForegroundColor: Colors.white,
                            visualDensity: VisualDensity.compact,
                          ),
                          segments: [
                            for (final k in ['expense', 'income'])
                              ButtonSegment(
                                value: k,
                                icon: Icon(kindIcons[k]),
                                label: Text(const {'expense': 'Chi', 'income': 'Thu'}[k]!),
                              ),
                          ],
                          selected: {_kind == 'transfer' ? 'expense' : _kind},
                          showSelectedIcon: false,
                          onSelectionChanged: (v) {
                            setState(() {
                              _kind = v.first;
                              _categoryId = null;
                              _parentId = null;
                              _groupId = null; // khoản có chi tiết theo loại thu/chi
                              _groupItem = null;
                              _catsExpanded = false;
                            });
                            _periodChanged();
                            _loadHabitDefaults();
                          },
                        ),
                      ),
                    if (_locked)
                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: InfoNote(
                          'Đã thanh toán/xác nhận: chỉ sửa danh mục, nội dung, liên kết. Muốn đổi số tiền/tài khoản, hãy bỏ thanh toán hoặc hủy và tạo mới.',
                          warning: true,
                        ),
                      ),
                    _amountField(),
                    // Nguồn tiền (ví/thẻ), ngày, nội dung — mỗi mục một hàng, nằm trên phân loại.
                    _section([
                      IgnorePointer(
                        ignoring: _locked,
                        child: Opacity(
                          opacity: _locked ? .45 : 1,
                          child: Column(
                            children: [
                              ..._sourceFields(),
                              DateField(
                                label: 'Ngày',
                                value: _date,
                                onChanged: (d) {
                                  setState(() => _date = d);
                                  _periodChanged();
                                },
                              ),
                              if (_showPaid) _paidSwitch(),
                            ],
                          ),
                        ),
                      ),
                      Focus(
                        onFocusChange: (f) => f ? null : _habitsForText(),
                        child: TextFormField(
                          controller: _desc,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(
                            labelText: 'Nội dung',
                            prefixIcon: Icon(Icons.notes_rounded),
                          ),
                        ),
                      ),
                    ]),
                    if (_kind != 'transfer' || !_isEdit) _categoryGrid(),
                    if (_kind != 'transfer') _linkSection(),
                    ?_receiptTile(),
                    _moreSection(),
                  ],
                ),
              ),
      ),
    );
  }

  /// Liên kết: khoản cố định (cha) / tạo cố định hàng tháng + thành viên thực hiện.
  Widget _linkSection() {
    final cs = Theme.of(context).colorScheme;
    final parents = _parents.where((i) => i['kind'] == _kind).toList();
    final canRecurring = !_isEdit && _parentId == null && _groupId == null && _planItemId == null;
    final planItems = _planItems.where((i) => i['kind'] == _kind).toList();
    final rows = <Widget>[
      // Chi: một ô chọn chung cho khoản chi cố định và khoản chi có chi tiết.
      if (!_recurring && (_kind == 'expense' || parents.isNotEmpty || planItems.isNotEmpty))
        _linkDropdown(parents, planItems),
        if (_kind != 'transfer') _groupItemDropdown(),
      if (canRecurring)
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          secondary: Icon(Icons.repeat_rounded, color: _recurring ? cs.primary : cs.outline),
          title: Text(
            _kind == 'income' ? 'Thu cố định hàng tháng' : 'Chi cố định hàng tháng',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: const Text('Tự đưa vào kế hoạch các tháng sau'),
          value: _recurring,
          onChanged: (v) => setState(() => _recurring = v),
        ),
      if (_members.length > 1)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Icon(Icons.person_pin_rounded, size: 20, color: cs.onSurfaceVariant),
                ),
                for (final m in _members)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      avatar: MemberAvatar(m['name'], size: 20),
                      label: Text(m['name']),
                      visualDensity: VisualDensity.compact,
                      selected: _performerId == m['id'],
                      showCheckmark: false,
                      onSelected: (_) => _setPerformer(m['id'] as int),
                    ),
                  ),
              ],
            ),
          ),
        ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return _section(rows);
  }

  /// Hàng chip chọn thành viên (người chuyển / người nhận). [noneLabel]: thêm lựa chọn "không ai" (null).
  Widget _memberChips({
    required String label,
    required IconData icon,
    required int? selected,
    required ValueChanged<int?> onSelected,
    String? noneLabel,
  }) {
    final cs = Theme.of(context).colorScheme;
    final me = context.read<AppState>().myId;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SizedBox(
        height: 40,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Tooltip(
                message: label,
                child: Icon(icon, size: 20, color: cs.onSurfaceVariant),
              ),
            ),
            if (noneLabel != null)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  avatar: Icon(Icons.swap_horiz_rounded, size: 18, color: cs.primary),
                  label: Text(noneLabel),
                  visualDensity: VisualDensity.compact,
                  selected: selected == null,
                  showCheckmark: false,
                  onSelected: (_) => onSelected(null),
                ),
              ),
            for (final m in _members)
              if (noneLabel == null || m['id'] != (_performerId ?? me))
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    avatar: MemberAvatar(m['name'], size: 20),
                    label: Text(m['name']),
                    visualDensity: VisualDensity.compact,
                    selected: selected == m['id'],
                    showCheckmark: false,
                    onSelected: (_) => onSelected(m['id'] as int),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  /// Chi tiết ghi chú: các dòng tên + số tiền (được nhập số âm), tự tính tổng. Không ảnh hưởng số tiền giao dịch.
  List<Widget> _detailRows() {
    final cs = Theme.of(context).colorScheme;
    final total = _detailsTotal;
    return [
      Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 4),
        child: Row(
          children: [
            Icon(Icons.list_alt_rounded, size: 20, color: cs.onSurfaceVariant),
            const SizedBox(width: 10),
            const Text('Chi tiết', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(width: 6),
            Expanded(
              child: Text('không ảnh hưởng số tiền', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            ),
          ],
        ),
      ),
      for (var i = 0; i < _details.length; i++)
        Row(
          children: [
            Expanded(
              flex: 3,
              child: TextField(
                controller: _details[i].$1,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Tên', isDense: true),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: TextField(
                controller: _details[i].$2,
                textAlign: TextAlign.end,
                keyboardType: const TextInputType.numberWithOptions(signed: true),
                inputFormatters: [SignedMoneyFormatter()],
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Số tiền', isDense: true, suffixText: '₫'),
              ),
            ),
            IconButton(
              tooltip: 'Xóa dòng',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.close_rounded, size: 18, color: cs.outline),
              onPressed: () => setState(() => _details.removeAt(i)),
            ),
          ],
        ),
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          children: [
            TextButton.icon(
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Thêm dòng'),
              onPressed: () => setState(_addDetail),
            ),
            const Spacer(),
            if (_details.isNotEmpty)
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: 'Tổng  ',
                      style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
                    ),
                    TextSpan(
                      text: money(total),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                        color: total < 0 ? AppColors.expense : null,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ];
  }

  /// Thêm (⋯, thu gọn mặc định): mã GD, ghi chú, chi tiết.
  Widget _moreSection() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Card(
        child: ExpansionTile(
          leading: const Icon(Icons.more_horiz_rounded),
          title: const Text('Thêm'),
          subtitle: _details.isEmpty
              ? null
              : Text(
                  'Chi tiết: ${_details.length} dòng · Tổng ${money(_detailsTotal)}',
                  style: const TextStyle(fontSize: 12),
                ),
          dense: true,
          shape: const Border(),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          initiallyExpanded: _ref.text.isNotEmpty || _note.text.isNotEmpty,
          children: [
            TextFormField(
              controller: _ref,
              decoration: const InputDecoration(labelText: 'Mã GD / số hóa đơn', prefixIcon: Icon(Icons.tag_rounded)),
            ),
            TextFormField(
              controller: _note,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Ghi chú', prefixIcon: Icon(Icons.sticky_note_2_outlined)),
            ),
            ..._detailRows(),
          ],
        ),
      ),
    );
  }

  /// Chọn khoản cố định làm cha: theo danh mục / cách trả của khoản cố định.
  void _pickParent(List items, int? v) {
    _parentId = v;
    if (v != null) _recurring = false;
    final p = items.firstWhere((i) => i['id'] == v, orElse: () => null);
    if (p == null) return;
    if (p['category_id'] != null && !_locked) _categoryId = p['category_id'];
    if (_desc.text.trim().isEmpty) _desc.text = p['name'] ?? '';
    // Theo cách trả của khoản cố định: thẻ tín dụng → ghi nợ vào đúng thẻ đó.
    if (!_locked && _kind == 'expense' && p['payment_method'] != null) {
      _method = p['payment_method'];
      if (p['credit_card_id'] != null) _cardId = p['credit_card_id'];
      if (p['financial_account_id'] != null) _accountId = p['financial_account_id'];
    }
    _periodChanged();
  }

  /// Hạng mục của khoản chi có chi tiết đang chọn (chỉ hiện khi khoản chi có hạng mục).
  Widget _groupItemDropdown() {
    final g = _groups.cast<dynamic>().firstWhere((g) => g['id'] == _groupId, orElse: () => null);
    final items = List.from(g?['details'] ?? const []);
    if (_groupId == null || items.isEmpty) return const SizedBox.shrink();
    final value = items.any((i) => i['key'] == _groupItem) ? _groupItem : null;
    return DropdownButtonFormField<String?>(
      key: ValueKey('group-item-$_groupId-${items.length}'),
      initialValue: value,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Hạng mục',
        prefixIcon: Icon(Icons.list_alt_rounded, color: groupColor),
      ),
      items: [
        const DropdownMenuItem<String?>(value: null, child: Text('— Chưa phân hạng mục —')),
        for (final i in items)
          DropdownMenuItem<String?>(
            value: i['key'],
            child: Text(
              [i['name'] ?? '', if (i['planned'] != null) 'KH ${moneyShort(i['planned'])}'].join(' · '),
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (v) => setState(() {
        _groupItem = v;
        // Mô tả trống → lấy tên hạng mục.
        final i = items.firstWhere((x) => x['key'] == v, orElse: () => null);
        if (i != null && _desc.text.trim().isEmpty) _desc.text = i['name'] ?? '';
      }),
    );
  }

  /// "Thuộc khoản chi": khoản chi cố định (r:id) hoặc khoản chi có chi tiết (g:id) của tháng — chọn một.
  Widget _linkDropdown(List parents, List planItems) {
    final cs = Theme.of(context).colorScheme;
    final period = _reportPeriod;
    final expense = _kind == 'expense';
    // Khoản chi có chi tiết: của tháng tính giao dịch hoặc không gắn tháng (và khoản đang chọn).
    // Khoản chi / thu có chi tiết cùng loại với giao dịch.
    final groups = _kind == 'transfer'
        ? const []
        : _groups
              .where(
                (g) =>
                    (g['kind'] ?? 'expense') == _kind &&
                    (g['id'] == _groupId ||
                        g['year'] == null ||
                        (g['year'] == period.year && g['month'] == period.month)),
              )
              .toList();
    final value = _parentId != null && parents.any((i) => i['id'] == _parentId)
        ? 'r:$_parentId'
        : _planItemId != null && planItems.any((i) => i['id'] == _planItemId)
        ? 'p:$_planItemId'
        : (_groupId != null && groups.any((g) => g['id'] == _groupId) ? 'g:$_groupId' : null);
    String mm(DateTime d) => '${d.month.toString().padLeft(2, '0')}/${d.year}';
    return DropdownButtonFormField<String>(
      key: ValueKey('link-$_kind-$_parentsPeriod-${groups.length}-${planItems.length}'),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'Thuộc khoản ${expense ? 'chi' : 'thu'} tháng ${mm(period)}',
        helperText: _parentId == null
            ? null
            : expense && _method == 'credit_card'
            ? 'Chi bằng thẻ: tự động đã thanh toán. ${_nextPeriod ? 'Sau ngày chốt sao kê → tính vào' : 'Tính vào'} '
                  'khoản cha tháng ${mm(period)}'
            : expense && _showPaid && _paid
            ? 'Đã thanh toán: tính vào thực tế khoản cha tháng ${mm(period)}'
            : 'Chỉ ghi nhận số thực tế; tích "${expense ? 'Đã thanh toán' : 'Đã nhận'}" để xác nhận',
        prefixIcon: Icon(Icons.account_tree_rounded, color: cs.primary),
      ),
      items: [
        const DropdownMenuItem<String>(value: null, child: Text('— Không (phát sinh thêm) —')),
        for (final i in parents)
          DropdownMenuItem<String>(
            value: 'r:${i['id']}',
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: i['payment_method'] == 'credit_card'
                      ? const Icon(Icons.credit_card_rounded, size: 16, color: Color(0xFFF59E0B))
                      : Icon(Icons.repeat_rounded, size: 16, color: cs.primary),
                ),
                Expanded(
                  child: Text(
                    [
                      i['name'],
                      if (i['amount'] != null) money(i['amount']),
                      if (i['payment_method'] == 'credit_card' && i['credit_card'] != null)
                        i['credit_card']['card_name'],
                    ].join(' · '),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        // Kế hoạch phát sinh thêm của tháng (theo từng khoản).
        for (final i in planItems)
          DropdownMenuItem<String>(
            value: 'p:${i['id']}',
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Icon(Icons.flag_rounded, size: 16, color: cs.tertiary),
                ),
                Expanded(child: Text([i['name'], money(i['amount'])].join(' · '), overflow: TextOverflow.ellipsis)),
              ],
            ),
          ),
        for (final g in groups)
          DropdownMenuItem<String>(
            value: 'g:${g['id']}',
            child: Row(
              children: [
                const Padding(
                  padding: EdgeInsets.only(right: 6),
                  child: Icon(Icons.folder_open_rounded, size: 16, color: groupColor),
                ),
                Expanded(
                  child: Text(
                    [g['name'], if (toNum(g['planned_amount']) > 0) money(g['planned_amount'])].join(' · '),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        if (_kind != 'transfer')
          DropdownMenuItem<String>(
            value: 'new',
            child: Row(
              children: [
                const Icon(Icons.create_new_folder_rounded, size: 18, color: groupColor),
                const SizedBox(width: 8),
                Text('Tạo khoản ${expense ? 'chi' : 'thu'} có chi tiết…'),
              ],
            ),
          ),
      ],
      onChanged: (v) async {
        if (v == 'new') {
          final g = await showGroupForm(context, kind: _kind);
          if (!mounted) return;
          setState(() {
            if (g != null) {
              _groups = [..._groups, g];
              _groupId = g['id'];
              _groupItem = null;
              _parentId = null;
              _planItemId = null;
              _recurring = false;
            }
          });
          return;
        }
        setState(() {
          final id = v == null ? null : int.parse(v.substring(2));
          if (v != null && v.startsWith('g:')) {
            if (_groupId != id) _groupItem = null;
            _groupId = id;
            _parentId = null;
            _planItemId = null;
            _recurring = false;
          } else if (v != null && v.startsWith('p:')) {
            // Khoản kế hoạch: lấy loại của khoản (nếu có) và nội dung làm mô tả.
            _planItemId = id;
            _parentId = null;
            _groupId = null;
            _recurring = false;
            final i = planItems.firstWhere((x) => x['id'] == id, orElse: () => null);
            if (i != null && i['category_id'] != null && !_locked) _categoryId = i['category_id'];
            if (i != null && _desc.text.trim().isEmpty) _desc.text = i['name'] ?? '';
          } else {
            _groupId = null;
            _planItemId = null;
            _pickParent(parents, id);
          }
        });
      },
    );
  }

  /// "Đã thanh toán" (mặc định bật): lưu xong là trừ số dư tài khoản và Còn lại thực tế.
  Widget _paidSwitch() {
    final cs = Theme.of(context).colorScheme;
    final account = _method != 'other';
    return SwitchListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      secondary: Icon(
        _paid ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
        color: _paid ? AppColors.income : cs.outline,
      ),
      title: const Text('Đã thanh toán', style: TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(
        _paid
            ? (account ? 'Trừ số dư tài khoản và Còn lại thực tế khi lưu' : 'Trừ Còn lại thực tế khi lưu')
            : 'Chỉ ghi nhận, tích "Đã thanh toán" sau',
      ),
      value: _paid,
      onChanged: (v) => setState(() => _paid = v),
    );
  }

  Widget _section(List<Widget> children) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
        child: Column(children: children),
      ),
    ),
  );

  /// Ô số tiền có phép tính (+ − × ÷): thay bằng kết quả (làm tròn đồng).
  void _calcAmount() {
    if (!hasCalcOperator(_amount.text)) return;
    final v = evalMoney(_amount.text);
    if (v != null && v > 0) _amount.text = moneyInput(v);
  }

  void _insertOp(String op) {
    final next = CalcMoneyFormatter().formatEditUpdate(_amount.value, TextEditingValue(text: _amount.text + op));
    _amount.value = next;
    _amountFocus.requestFocus();
  }

  Widget _amountField() {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: IgnorePointer(
        ignoring: _locked,
        child: Column(
          children: [
            TextFormField(
              controller: _amount,
              focusNode: _amountFocus,
              textAlign: TextAlign.center,
              keyboardType: TextInputType.number,
              inputFormatters: [CalcMoneyFormatter()],
              style: TextStyle(fontSize: 48, fontWeight: FontWeight.w800, color: _color, letterSpacing: -1),
              decoration: InputDecoration(
                hintText: '0',
                hintStyle: TextStyle(color: _color.withValues(alpha: .35)),
                suffixText: '₫',
                suffixStyle: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: _color),
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
              onFieldSubmitted: (_) => _calcAmount(),
              validator: (v) => (parseMoney(v ?? '') ?? 0) <= 0 ? 'Nhập số tiền' : null,
            ),
            // Phép tính nhanh (bàn phím số không có + − × ÷) + kết quả tạm.
            ValueListenableBuilder(
              valueListenable: _amount,
              builder: (context, value, _) {
                final calc = hasCalcOperator(value.text);
                final result = calc ? evalMoney(value.text) : null;
                final quick = calc ? const <QuickAmount>[] : _quickAmounts;
                return Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 6,
                  children: [
                    for (final op in const ['+', '−', '×', '÷'])
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: _OpButton(op, color: _color, onTap: () => _insertOp(op)),
                      ),
                    // Điền nhanh số dư tài khoản / Còn lại thực tế (ẩn khi đang nhập phép tính).
                    for (final q in quick)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: QuickAmountButton(
                          q,
                          color: _color,
                          onTap: () {
                            _amount.text = moneyInput(q.value);
                            _amountFocus.unfocus();
                          },
                        ),
                      ),
                    if (calc) ...[
                      const SizedBox(width: 6),
                      _OpButton('=', color: _color, filled: true, onTap: _calcAmount),
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 200),
                        child: Text(
                          result == null ? '…' : money(result),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.w700, color: cs.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Phân loại dạng lưới nhỏ (5 cột, iPad 8 cột). Thu gọn: tối đa 3 hàng, mục đang chọn luôn hiện; bấm "Xem thêm" để mở hết.
  Widget _categoryGrid() {
    final cols = Breakpoints.isWide(context) ? 8 : 5;
    const rows = 3;
    final cats = _catsForKind;
    final cs = Theme.of(context).colorScheme;
    final canCollapse = cats.length > cols * rows;
    var shown = cats;
    if (canCollapse && !_catsExpanded) {
      shown = cats.take(cols * rows - 1).toList();
      final sel = cats.firstWhere((c) => c['id'] == _categoryId, orElse: () => null);
      // Mục đang chọn nằm ngoài 3 hàng đầu → vẫn hiện ở ô cuối.
      if (sel != null && !shown.contains(sel)) shown = [...shown.take(cols * rows - 2), sel];
    }
    final selected = _kind == 'transfer'
        ? {'name': transferCategory}
        : cats.firstWhere((c) => c['id'] == _categoryId, orElse: () => null);
    // Chi (thêm mới): ô cố định "Chuyển tiền" đứng đầu.
    final transferTile = !_isEdit && _kind != 'income';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 8, 6, 4),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    Icon(Icons.category_rounded, size: 18, color: cs.onSurfaceVariant),
                    const SizedBox(width: 6),
                    const Text('Phân loại', style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(width: 8),
                    if (selected != null)
                      Expanded(
                        child: Text(
                          selected['name'],
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: colorFor(selected['name']), fontWeight: FontWeight.w600),
                        ),
                      )
                    else
                      const Spacer(),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              LayoutBuilder(
                builder: (context, c) {
                  final w = (c.maxWidth / cols).floorToDouble();
                  return AnimatedSize(
                    duration: const Duration(milliseconds: 180),
                    alignment: Alignment.topCenter,
                    child: Wrap(
                      children: [
                        if (transferTile)
                          SizedBox(
                            width: w,
                            child: _CategoryChoice(
                              name: transferCategory,
                              type: 'expense',
                              selected: _kind == 'transfer',
                              onTap: () {
                                setState(() {
                                  _kind = 'transfer';
                                  _categoryId = null;
                                  _parentId = null;
                                });
                                _periodChanged();
                              },
                            ),
                          ),
                        for (final cat in shown)
                          SizedBox(
                            width: w,
                            child: _CategoryChoice(
                              name: cat['name'],
                              type: _kind == 'transfer' ? 'expense' : _kind,
                              selected: _kind != 'transfer' && _categoryId == cat['id'],
                              onTap: () => setState(() {
                                if (_kind == 'transfer') _kind = 'expense';
                                _categoryId = cat['id'];
                                if (_kind == 'expense' && cat['name'].toString().contains('Phí & lãi')) {
                                  _nature = 'financial';
                                }
                              }),
                            ),
                          ),
                        if (canCollapse && !_catsExpanded)
                          SizedBox(
                            width: w,
                            child: _MoreChoice(
                              label: '+${cats.length - shown.length}',
                              onTap: () => setState(() => _catsExpanded = true),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
              if (canCollapse && _catsExpanded)
                TextButton.icon(
                  onPressed: () => setState(() => _catsExpanded = false),
                  icon: const Icon(Icons.expand_less_rounded),
                  label: const Text('Thu gọn'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Nơi nhận chuyển tiền: tài khoản tiền hoặc thẻ tín dụng (trả thẻ).
  Widget _destinationDropdown() {
    final value = _toCardId != null ? 'c$_toCardId' : (_toAccountId != null ? 'a$_toAccountId' : null);
    final items = [
      for (final a in _accounts)
        DropdownMenuItem(
          value: 'a${a['id']}',
          child: Row(
            children: [
              markBubbleFor(a, accountTypeIcons[a['type']] ?? Icons.wallet, fallbackKey: a['name'], size: 24),
              const SizedBox(width: 8),
              Expanded(child: Text(a['name'], overflow: TextOverflow.ellipsis)),
              Text(moneyShort(a['current_balance']), style: const TextStyle(fontSize: 12)),
            ],
          ),
        ),
      for (final c in _cards)
        DropdownMenuItem(
          value: 'c${c['id']}',
          child: Row(
            children: [
              const Icon(Icons.credit_card_rounded, size: 22),
              const SizedBox(width: 8),
              Expanded(child: Text('Trả thẻ ${c['card_name']}', overflow: TextOverflow.ellipsis)),
            ],
          ),
        ),
    ];
    return DropdownButtonFormField<String>(
      initialValue: items.any((i) => i.value == value) ? value : null,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Đến', prefixIcon: Icon(Icons.login_rounded)),
      items: items,
      onChanged: (v) => setState(() {
        final id = v == null ? null : int.parse(v.substring(1));
        _toAccountId = v != null && v.startsWith('a') ? id : null;
        _toCardId = v != null && v.startsWith('c') ? id : null;
      }),
      validator: (v) => v == null ? 'Chọn tài khoản hoặc thẻ nhận' : null,
    );
  }

  Widget _accountDropdown(
    String label,
    int? value,
    ValueChanged<int?> onChanged, {
    IconData icon = Icons.account_balance_wallet_rounded,
  }) {
    return DropdownButtonFormField<int>(
      key: ValueKey('acc-$label-$value'),
      initialValue: _accounts.any((a) => a['id'] == value) ? value : null,
      isExpanded: true,
      decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon)),
      items: [
        for (final a in _accounts)
          DropdownMenuItem(
            value: a['id'] as int,
            child: Row(
              children: [
                markBubbleFor(a, accountTypeIcons[a['type']] ?? Icons.wallet, fallbackKey: a['name'], size: 24),
                const SizedBox(width: 8),
                Expanded(child: Text(a['name'], overflow: TextOverflow.ellipsis)),
                Text(moneyShort(a['current_balance']), style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
      ],
      onChanged: onChanged,
      validator: (v) => v == null ? 'Chọn tài khoản' : null,
    );
  }

  /// Nguồn chi có thể chọn: chỉ loại đang có ví/thẻ (tiền mặt, ngân hàng, ví điện tử theo loại tài khoản;
  /// thẻ khi có thẻ tín dụng); "Khác" luôn có. Giữ nguồn đang chọn (VD giao dịch cũ) dù không còn.
  List<String> get _methods => [
    for (final m in const ['cash', 'bank', 'ewallet', 'credit_card', 'other'])
      if (!_loaded ||
          m == _method ||
          m == 'other' ||
          (m == 'credit_card' ? _cards.isNotEmpty : _accounts.any((a) => a['type'] == m)))
        m,
  ];

  /// Nguồn chi mặc định không có ví tương ứng → chuyển sang loại của tài khoản mặc định (hoặc thẻ / khác).
  void _fixMethod() {
    final hasAccount = _accounts.any((a) => a['type'] == _method);
    if (_method == 'other' || (_method == 'credit_card' ? _cards.isNotEmpty : hasAccount)) return;
    final acc = _accounts.cast<dynamic>().firstWhere((a) => a['id'] == _accountId, orElse: () => null);
    final type = acc?['type'] ?? (_accounts.isNotEmpty ? _accounts.first['type'] : null);
    _method = ['cash', 'bank', 'ewallet'].contains(type) ? type : (_cards.isNotEmpty ? 'credit_card' : 'other');
  }

  /// Nguồn tiền: phương thức (chip gọn) + tài khoản/thẻ.
  List<Widget> _sourceFields() {
    if (_kind == 'income') {
      return [
        _accountDropdown('Vào tài khoản', _accountId, (v) => setState(() => _accountId = v), icon: Icons.login_rounded),
      ];
    }
    if (_kind == 'transfer') {
      final legacy = _isEdit && !_isPair; // chuyển khoản kiểu cũ: chỉ đổi tài khoản
      final other = (_receiverId ?? _performerId) != _performerId;
      return [
        _accountDropdown('Từ', _accountId, (v) => setState(() => _accountId = v), icon: Icons.logout_rounded),
        if (_members.length > 1)
          _memberChips(
            label: 'Người chuyển',
            icon: Icons.person_pin_rounded,
            selected: _performerId,
            onSelected: (id) {
              if (_receiverId == id) _receiverId = null;
              _setPerformer(id);
            },
          ),
        if (!legacy && _members.length > 1)
          _memberChips(
            label: 'Người nhận',
            icon: Icons.call_received_rounded,
            selected: _receiverId ?? _performerId,
            onSelected: (id) => setState(() => _receiverId = id),
          ),
        if (legacy)
          _accountDropdown('Đến', _toAccountId, (v) => setState(() => _toAccountId = v), icon: Icons.login_rounded)
        else
          _destinationDropdown(),
        if (!legacy)
          InfoNote(
            other
                ? 'Ghi nhận 2 mục: chi "Chuyển tiền" của người chuyển và thu "Chuyển tiền" của người nhận. Sửa/xóa một mục sẽ cập nhật cả hai.'
                : 'Ghi nhận 2 mục chi và thu "Chuyển tiền" của cùng một người (Thu − Chi không đổi). Sửa/xóa một mục sẽ cập nhật cả hai.',
          ),
      ];
    }
    final cs = Theme.of(context).colorScheme;
    return [
      const SizedBox(height: 8),
      SizedBox(
        height: 40,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final m in _methods)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  avatar: Icon(paymentMethodIcons[m], size: 18, color: _method == m ? cs.onPrimary : cs.primary),
                  label: Text(paymentMethodLabels[m]!),
                  visualDensity: VisualDensity.compact,
                  selected: _method == m,
                  selectedColor: cs.primary,
                  showCheckmark: false,
                  labelStyle: TextStyle(color: _method == m ? cs.onPrimary : null, fontWeight: FontWeight.w600),
                  onSelected: (_) {
                    setState(() => _method = m);
                    _periodChanged();
                  },
                ),
              ),
          ],
        ),
      ),
      if (_method == 'credit_card')
        _cards.isEmpty
            ? const InfoNote('Chưa có thẻ tín dụng — thêm ở Ví & Nợ.', warning: true)
            : DropdownButtonFormField<int>(
                key: ValueKey('card-$_cardId'),
                initialValue: _cards.any((c) => c['id'] == _cardId) ? _cardId : null,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Thẻ', prefixIcon: Icon(Icons.credit_card_rounded)),
                items: [
                  for (final c in _cards)
                    DropdownMenuItem(
                      value: c['id'] as int,
                      child: Row(
                        children: [
                          MarkBubble(
                            Icons.credit_card_rounded,
                            color: hexColor(c['color']) ?? CreditCardVisual.baseColor(c),
                            pattern: c['pattern'],
                            size: 24,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${c['card_name']}${c['last_four_digits'] != null ? ' •${c['last_four_digits']}' : ''}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                onChanged: (v) {
                  setState(() => _cardId = v);
                  _periodChanged();
                },
                validator: (v) => v == null ? 'Chọn thẻ' : null,
              ),
      if (_method == 'credit_card' && _kind == 'expense' && _loaded && _nextPeriod)
        InfoNote(
          'Chi sau ngày chốt sao kê → tính vào tháng '
          '${_reportPeriod.month.toString().padLeft(2, '0')}/${_reportPeriod.year}, '
          'không tính vào tổng chi tháng này.',
          warning: true,
        )
      else if (_method != 'other' && _method != 'credit_card')
        _accountDropdown(
          'Tài khoản',
          _accountId,
          (v) => setState(() => _accountId = v),
          icon: paymentMethodIcons[_method]!,
        ),
    ];
  }
}

class _CategoryChoice extends StatelessWidget {
  const _CategoryChoice({required this.name, required this.type, required this.selected, required this.onTap});

  final String name;
  final String type;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = colorFor(name);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: selected ? color : Colors.transparent, width: 2),
              ),
              padding: const EdgeInsets.all(2),
              child: IconBubble(
                categoryIcon(name, type: type),
                color: color,
                size: 34,
                filled: selected,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 10.5, fontWeight: selected ? FontWeight.w700 : FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }
}

/// Ô "+N" ở cuối lưới phân loại khi thu gọn: bấm để xem tất cả.
class _MoreChoice extends StatelessWidget {
  const _MoreChoice({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
        child: Column(
          children: [
            Container(
              width: 42, // khớp ô phân loại (icon 34 + viền)
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
              child: Text(
                label,
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: cs.primary),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Xem thêm',
              style: TextStyle(fontSize: 10.5, color: cs.primary, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

/// Nút phép tính nhỏ dưới ô số tiền.
class _OpButton extends StatelessWidget {
  const _OpButton(this.label, {required this.color, required this.onTap, this.filled = false});

  final String label;
  final Color color;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: filled ? color : color.withValues(alpha: .1),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 34,
          height: 34,
          child: Center(
            child: Text(
              label,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: filled ? Colors.white : color),
            ),
          ),
        ),
      ),
    );
  }
}
