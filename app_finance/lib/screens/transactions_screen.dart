import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/icons.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/responsive.dart';
import '../widgets/pay_dialog.dart';
import 'budget_screen.dart' show planItemRow;
import 'expense_group_screens.dart';
import 'planning_screens.dart';
import 'transaction_form_screen.dart';

Color kindColor(BuildContext context, String? kind) => switch (kind) {
  'income' => AppColors.income,
  'expense' => AppColors.expense,
  _ => Theme.of(context).colorScheme.primary,
};

class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({super.key});

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  String? _kind;
  String? _status;
  String? _method;
  int? _categoryId;
  String _search = '';
  List _categories = [];

  @override
  void initState() {
    super.initState();
    final s = context.read<AppState>();
    s.api
        .get(s.api.f('categories'))
        .then((r) {
          if (mounted) setState(() => _categories = List.from(r));
        })
        .catchError((_) {});
  }

  /// Danh mục theo tab đang chọn (Chi gồm cả "Chuyển tiền").
  List get _kindCategories =>
      _categories.where((c) => _kind == null || c['type'] == _kind).toList()
        ..sort((a, b) => '${a['type']}${a['name']}'.compareTo('${b['type']}${b['name']}'));

  dynamic get _category => _categories.cast<dynamic>().firstWhere((c) => c['id'] == _categoryId, orElse: () => null);

  int get _filterCount =>
      [_search.isNotEmpty, _categoryId != null, _method != null, _status != null].where((b) => b).length;

  /// Popup tìm kiếm + lọc (loại, phương thức, trạng thái). Bấm "Áp dụng" mới lọc lại danh sách.
  Future<void> _openFilter() async {
    final searchCtrl = TextEditingController(text: _search);
    var category = _categoryId, method = _method, status = _status;
    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          final cs = Theme.of(c).colorScheme;
          Widget title(String t) => Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 8),
            child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700)),
          );
          Widget chip(String label, bool selected, VoidCallback onTap, {IconData? icon}) => ChoiceChip(
            avatar: icon == null ? null : Icon(icon, size: 18),
            label: Text(label),
            selected: selected,
            onSelected: (_) => set(onTap),
          );
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
            child: SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.85),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Tìm kiếm & lọc', style: Theme.of(c).textTheme.titleMedium),
                      const SizedBox(height: 12),
                      TextField(
                        controller: searchCtrl,
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          hintText: 'Tìm theo mô tả, ghi chú, danh mục…',
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: IconButton(
                            tooltip: 'Xóa',
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () => set(searchCtrl.clear),
                          ),
                        ),
                        onSubmitted: (_) => Navigator.pop(c, true),
                      ),
                      title('Loại'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          chip('Tất cả', category == null, () => category = null, icon: Icons.all_inclusive),
                          for (final cat in _kindCategories)
                            ChoiceChip(
                              avatar: Icon(
                                categoryIcon(cat['name'], type: cat['type']),
                                size: 18,
                                color: cat['type'] == 'income' ? AppColors.income : AppColors.expense,
                              ),
                              label: Text(cat['name']),
                              selected: category == cat['id'],
                              onSelected: (_) => set(() => category = cat['id'] as int),
                            ),
                        ],
                      ),
                      title('Phương thức'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          chip('Tất cả', method == null, () => method = null, icon: Icons.all_inclusive),
                          for (final e in paymentMethodLabels.entries)
                            chip(e.value, method == e.key, () => method = e.key, icon: paymentMethodIcons[e.key]),
                        ],
                      ),
                      title('Trạng thái'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          chip('Tất cả', status == null, () => status = null, icon: Icons.all_inclusive),
                          chip(
                            'Đã xác nhận',
                            status == 'confirmed',
                            () => status = 'confirmed',
                            icon: Icons.check_circle_rounded,
                          ),
                          chip('Nháp', status == 'draft', () => status = 'draft', icon: Icons.edit_note_rounded),
                          chip('Đã hủy', status == 'cancelled', () => status = 'cancelled', icon: Icons.block_rounded),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => set(() {
                                searchCtrl.clear();
                                category = null;
                                method = null;
                                status = null;
                              }),
                              child: const Text('Xóa lọc'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              style: FilledButton.styleFrom(backgroundColor: cs.primary),
                              onPressed: () => Navigator.pop(c, true),
                              child: const Text('Áp dụng'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    final text = searchCtrl.text.trim();
    searchCtrl.dispose();
    if (applied != true || !mounted) return;
    setState(() {
      _search = text;
      _categoryId = category;
      _method = method;
      _status = status;
    });
  }

  /// Các bộ lọc đang áp dụng: chip nhỏ, bấm ✕ để bỏ.
  List<Widget> _activeFilters() {
    Widget chip(String label, VoidCallback clear) => Padding(
      padding: const EdgeInsets.only(right: 8, bottom: 6),
      child: InputChip(
        label: Text(label, overflow: TextOverflow.ellipsis),
        onPressed: _openFilter,
        onDeleted: () => setState(clear),
      ),
    );
    const statusLabels = {'confirmed': 'Đã xác nhận', 'draft': 'Nháp', 'cancelled': 'Đã hủy'};
    return [
      if (_search.isNotEmpty) chip('"$_search"', () => _search = ''),
      if (_category != null) chip(_category['name'], () => _categoryId = null),
      if (_method != null) chip(paymentMethodLabels[_method] ?? _method!, () => _method = null),
      if (_status != null) chip(statusLabels[_status] ?? _status!, () => _status = null),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    // Lọc thành viên dùng chung với các màn khác (nút góc phải): giao dịch người đó nhập hoặc thực hiện.
    final member = context.select<AppState, int?>((s) => s.memberFilter);
    // Màn hình lớn: chip loại + kế hoạch nằm ở cột 1, lịch sử giao dịch ở cột 2.
    return LayoutBuilder(builder: (context, c) => _build(context, s, member, split: SplitView.isSplit(c)));
  }

  Widget _build(BuildContext context, AppState s, int? member, {required bool split}) {
    final kindChips = [
      _kindChip(null, Icons.all_inclusive_rounded, 'Tất cả'),
      _kindChip('expense', kindIcons['expense']!, 'Chi'),
      _kindChip('income', kindIcons['income']!, 'Thu'),
      ..._activeFilters(),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Giao dịch'),
        actions: [
          IconButton(
            tooltip: 'Tìm kiếm & lọc',
            icon: Badge(
              isLabelVisible: _filterCount > 0,
              label: Text('$_filterCount'),
              child: const Icon(Icons.search_rounded),
            ),
            onPressed: _openFilter,
          ),
          IconButton(
            tooltip: 'Khoản chi có chi tiết',
            icon: const Icon(Icons.folder_copy_rounded),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ExpenseGroupsScreen())),
          ),
          const MemberFilterButton(),
        ],
        bottom: split
            ? const PreferredSize(preferredSize: Size.fromHeight(56), child: MonthSelector())
            : PreferredSize(
                preferredSize: const Size.fromHeight(104),
                child: Column(
                  children: [
                    const MonthSelector(),
                    SizedBox(
                      height: 44,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        children: kindChips,
                      ),
                    ),
                  ],
                ),
              ),
      ),
      body: AsyncView(
        key: ValueKey('$_kind$_status$_method$member-$_categoryId-$_search'),
        load: () {
          final period = {'year': s.year, 'month': s.monthNo};
          return Future.wait([
            s.api.get(
              s.api.f('transactions'),
              query: {
                ...period,
                'kind': _kind,
                'status': _status,
                'payment_method': _method,
                'category_id': ?_categoryId,
                if (_search.isNotEmpty) 'search': _search,
                // Chuyển tiền nằm trong mục Chi.
                if (_kind == 'expense') 'include_transfer': 1,
                'member_id': ?member,
                'per_page': 500,
              },
            ),
            // Kế hoạch trong tháng luôn hiển thị (kể cả chưa có giao dịch).
            for (final k in ['expense', 'income']) ...[
              s.api.get(s.api.f('recurring-expenses'), query: {...period, 'kind': k}),
              s.api.get(s.api.f('budgets'), query: {...period, 'type': k}),
              s.api.get(s.api.f('plan-items'), query: {...period, 'kind': k}),
            ],
            s.api.get(s.api.f('expense-groups'), query: {...period, 'kind': 'all'}),
          ]);
        },
        builder: (context, data, reload) {
          final list = List.from(data[0]['data']);
          final plan = _MonthPlan(
            kind: _kind,
            member: member,
            recurring: {'expense': data[1], 'income': data[4]},
            budgets: {'expense': List.from(data[2]), 'income': List.from(data[5])},
            items: {'expense': List.from(data[3]['items'] ?? []), 'income': List.from(data[6]['items'] ?? [])},
            groups: List.from(data[7]),
          );
          // Tổng thu, chi, còn lại (thu − chi) nằm trên kế hoạch trong tháng.
          final header = Column(children: [_Totals(list), plan]);
          const empty = EmptyState('Chưa có giao dịch', icon: Icons.receipt_long_rounded);
          return SplitView(
            narrow: (_) => list.isEmpty
                ? ListView(padding: const EdgeInsets.only(bottom: 120), children: [header, empty])
                : _GroupedList(list, header: header),
            start: (_) => ListView(
              padding: const EdgeInsets.only(top: 8, bottom: 120),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Wrap(children: kindChips),
                ),
                header,
              ],
            ),
            end: (_) => list.isEmpty
                ? ListView(padding: const EdgeInsets.only(bottom: 120), children: const [empty])
                : _GroupedList(list),
          );
        },
      ),
    );
  }

  Widget _kindChip(String? kind, IconData icon, String label) {
    final selected = _kind == kind;
    final color = kindColor(context, kind);
    return Padding(
      padding: const EdgeInsets.only(right: 8, bottom: 6),
      child: ChoiceChip(
        avatar: Icon(icon, size: 18, color: selected ? Colors.white : color),
        label: Text(label),
        selected: selected,
        selectedColor: kind == null ? Theme.of(context).colorScheme.primary : color,
        labelStyle: TextStyle(color: selected ? Colors.white : null, fontWeight: FontWeight.w600),
        onSelected: (_) => setState(() {
          _kind = kind;
          // Danh mục không thuộc tab mới → bỏ lọc.
          final c = _categories.cast<dynamic>().firstWhere((c) => c['id'] == _categoryId, orElse: () => null);
          if (c != null && kind != null && c['type'] != kind) _categoryId = null;
        }),
      ),
    );
  }
}

/// Tổng thu, chi (đã thanh toán) và còn lại (thu − chi) của danh sách giao dịch đang xem.
class _Totals extends StatelessWidget {
  const _Totals(this.list);

  final List list;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final hidden = s.hideInternalStats;
    // Chi bằng thẻ sau ngày chốt sao kê: hiện ở tháng chi nhưng tính vào tổng tháng sau.
    // Tùy chọn: bỏ "Chênh lệch", "Chuyển tiền" (không phải thu/chi thật) khỏi tổng.
    final confirmed = list.where(
      (t) => t['status'] == 'confirmed' && t['period_shift'] != 'next' && !s.excludedFromStats(t['category']?['name']),
    );
    final income = confirmed.where((t) => t['kind'] == 'income').fold<double>(0, (a, t) => a + toNum(t['amount']));
    // Chi thực tế = khoản chi đã tích "Đã thanh toán"; khoản đã nhập chưa thanh toán tách riêng.
    final expense = confirmed
        .where((t) => t['kind'] == 'expense' && isPaid(t))
        .fold<double>(0, (a, t) => a + toNum(t['amount']));
    final pending = confirmed
        .where((t) => t['kind'] == 'expense' && !isPaid(t))
        .fold<double>(0, (a, t) => a + toNum(t['amount']));
    final left = income - expense;
    return Column(
      children: [
        // Một thẻ chia 3 cột: Thu | Chi | Còn lại.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Card(
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _sum(context, Icons.south_west_rounded, 'Thu', income, AppColors.income)),
                  VerticalDivider(width: 1, indent: 14, endIndent: 14, color: Theme.of(context).dividerTheme.color),
                  Expanded(child: _sum(context, Icons.north_east_rounded, 'Chi', expense, AppColors.expense)),
                  VerticalDivider(width: 1, indent: 14, endIndent: 14, color: Theme.of(context).dividerTheme.color),
                  Expanded(
                    child: _sum(
                      context,
                      Icons.account_balance_wallet_rounded,
                      'Còn lại',
                      left,
                      left < 0 ? AppColors.expense : Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (hidden)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: IconText(
              Icons.filter_alt_off_rounded,
              'Không tính ${AppState.statsExcludable.join(', ')} (đổi trong Khác)',
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        if (pending > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: IconText(
              Icons.pending_actions_rounded,
              'Đã nhập, chưa thanh toán: ${money(pending)} — tích ô vuông để tính vào thực tế',
              color: AppColors.warning,
            ),
          ),
      ],
    );
  }

  Widget _sum(BuildContext context, IconData icon, String label, double v, Color color) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 4),
            Text(label, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            money(v),
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17, letterSpacing: -.3, color: color),
          ),
        ),
      ],
    ),
  );
}

class _GroupedList extends StatelessWidget {
  const _GroupedList(this.list, {this.header});

  final List list;
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    // Nhóm theo ngày; các chi tiết của cùng một "khoản chi có chi tiết" gộp thành 1 dòng
    // (đặt ở ngày gần nhất của khoản đó).
    final groups = <String, List>{};
    final parents = <int, Map<String, dynamic>>{};
    for (final t in list) {
      final g = t['group'];
      if (g != null) {
        final agg = parents[g['id']];
        if (agg == null) {
          final a = <String, dynamic>{
            '_group': true,
            'id': g['id'],
            'name': g['name'],
            'items': [t],
          };
          parents[g['id']] = a;
          groups.putIfAbsent(t['transaction_date'], () => []).add(a);
        } else {
          (agg['items'] as List).add(t);
        }
        continue;
      }
      groups.putIfAbsent(t['transaction_date'], () => []).add(t);
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 120),
      children: [
        ?header,
        for (final e in groups.entries) ...[
          GroupHeader(
            _dayLabel(e.key),
            trailing: Text(
              _daySum(e.value),
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Card(
              child: Column(
                children: [
                  for (var i = 0; i < e.value.length; i++) ...[
                    if (i > 0) const Divider(indent: 68),
                    e.value[i]['_group'] == true ? _GroupRow(e.value[i]) : TransactionTile(e.value[i]),
                  ],
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  String _daySum(List items) {
    var net = 0.0;
    for (final t in items.expand((t) => t['_group'] == true ? t['items'] as List : [t])) {
      if (t['status'] != 'confirmed' || t['period_shift'] == 'next') continue;
      if (t['kind'] == 'income') net += toNum(t['amount']);
      if (t['kind'] == 'expense' && isPaid(t)) net -= toNum(t['amount']);
    }
    return net == 0 ? '' : '${net > 0 ? '+' : ''}${moneyShort(net)}';
  }

  static String _dayLabel(String iso) {
    final d = DateTime.parse(iso);
    final today = DateUtils.dateOnly(DateTime.now());
    final diff = today.difference(d).inDays;
    if (diff == 0) return 'Hôm nay';
    if (diff == 1) return 'Hôm qua';
    final s = DateFormat('EEEE, dd/MM', 'vi_VN').format(d);
    return s[0].toUpperCase() + s.substring(1);
  }
}

/// Cỡ chữ thống nhất cho danh sách giao dịch: tên, số tiền.
const txTitleStyle = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);
const txAmountStyle = TextStyle(fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: -.2);

/// Ô bên phải mọi dòng giao dịch (ô tích đã thanh toán / dấu đã chuyển / trống): rộng cố định để số tiền thẳng cột.
class TxMarkSlot extends StatelessWidget {
  const TxMarkSlot({super.key, this.tx});

  final dynamic tx;

  @override
  Widget build(BuildContext context) {
    final t = tx;
    return SizedBox(
      width: 40,
      child: t == null
          ? null
          : canMarkPaid(t)
          ? Center(child: PaidCheckbox(t))
          : isTransferDone(t)
          ? Center(child: TransferDoneMark(t))
          : null,
    );
  }
}

/// Kế hoạch trong tháng: tên mục cùng cỡ chữ, cột phải rộng cố định.
const _planTitle = TextStyle(fontSize: 14, fontWeight: FontWeight.w600);

Widget _planSlot(Widget child) => SizedBox(width: 32, child: Center(child: child));

/// Các mục đã có kế hoạch trong tháng: khoản thu/chi cố định và danh mục có dự kiến phát sinh thêm.
/// Bấm một mục để nhập giao dịch thuộc mục đó (khoản cố định → làm khoản cha, tính vào thực tế).
class _MonthPlan extends StatelessWidget {
  const _MonthPlan({
    required this.kind,
    required this.recurring,
    required this.budgets,
    required this.items,
    required this.groups,
    this.member,
  });

  final String? kind;

  /// Đang lọc thành viên: chỉ kế hoạch giao cho người đó (ẩn khoản chi có chi tiết và phát sinh theo danh mục).
  final int? member;
  final Map<String, dynamic> recurring;
  final Map<String, List> budgets;

  /// Kế hoạch chi/thu ngoài cố định: từng khoản phát sinh thêm + khoản chi có chi tiết của tháng.
  final Map<String, List> items;
  final List groups;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final kinds = kind == null ? ['income', 'expense'] : [kind!];
    final rows = <Widget>[];
    var planned = 0.0, actual = 0.0;
    for (final k in kinds) {
      bool mine(dynamic i) => member == null || i['assignee_id'] == member;
      final items = List.from(recurring[k]?['items'] ?? []).where((i) => i['is_skipped'] != true && mine(i));
      final lines = member != null ? const [] : budgets[k]!.where((l) => toNum(l['extra_planned']) > 0);
      for (final i in items) {
        planned += toNum(i['amount']);
        actual += toNum(i['actual']);
        rows.add(_ParentRow(i, kind: k));
      }
      if (member == null) {
        for (final g in groups.where((g) => (g['kind'] ?? 'expense') == k)) {
          planned += toNum(g['planned_amount']);
          actual += toNum(g['actual_amount']);
          rows.add(_groupRow(context, g));
        }
      }
      for (final i in this.items[k]!.where(mine)) {
        planned += toNum(i['amount']);
        actual += toNum(i['actual_amount']);
        rows.add(planItemRow(context, i, k));
      }
      for (final l in lines) {
        planned += toNum(l['extra_planned']);
        actual += toNum(l['extra_actual']);
        rows.add(
          _row(
            context,
            k,
            icon: categoryIcon(l['category_name'], type: k),
            color: colorFor(l['category_name']),
            title: l['category_name'],
            sub: 'Phát sinh thêm',
            actual: toNum(l['extra_actual']),
            planned: toNum(l['extra_planned']),
            done: false,
            open: () => TransactionFormScreen(initialKind: k, initialCategoryId: l['category_id']),
          ),
        );
      }
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Card(
        child: ExpansionTile(
          initiallyExpanded: true,
          shape: const Border(),
          leading: Icon(Icons.event_note_rounded, color: cs.primary),
          title: const Text('Kế hoạch trong tháng', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(
            rows.isEmpty ? 'Chưa có mục kế hoạch' : 'Thực tế ${money(actual)} / KH ${money(planned)}',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
          childrenPadding: const EdgeInsets.only(bottom: 6),
          children: rows.isEmpty
              ? [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: Text(
                      'Thêm khoản cố định hoặc kế hoạch chi/thu ở màn Kế hoạch.',
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    ),
                  ),
                ]
              : rows,
        ),
      ),
    );
  }

  /// Khoản chi có chi tiết của tháng: ô tích đã thanh toán, bấm để xem chi tiết.
  Widget _groupRow(BuildContext context, dynamic g) => InkWell(
    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ExpenseGroupDetailScreen(id: g['id']))),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 10, 6),
      child: Row(
        children: [
          GroupPaidCheck(g, compact: true),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(g['name'], maxLines: 1, overflow: TextOverflow.ellipsis, style: _planTitle),
                planMeta(context, [
                  ('Có chi tiết', null),
                  ('${g['items_count']} chi tiết', null),
                  if (toNum(g['pending_amount']) > 0)
                    ('Chưa thanh toán ${moneyShort(g['pending_amount'])}', AppColors.warning),
                ]),
              ],
            ),
          ),
          PlanActualAmounts(
            planned: g['planned_amount'] ?? 0,
            actual: toNum(g['actual_amount']) > 0 ? g['actual_amount'] : null,
            done: g['paid'] == true,
            expense: true,
          ),
          _planSlot(Icon(Icons.chevron_right_rounded, size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ],
      ),
    ),
  );

  Widget _row(
    BuildContext context,
    String k, {
    required IconData icon,
    required Color color,
    required String title,
    required String sub,
    required double actual,
    required double planned,
    required bool done,
    required Widget Function() open,
  }) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => open())),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 6, 10, 6),
        child: Row(
          children: [
            // Chừa chỗ ô tích (36) để icon / tên thẳng hàng với các dòng cố định.
            const SizedBox(width: 40),
            IconBubble(icon, color: done ? cs.outline : color, size: 30),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _planTitle),
                  planMeta(context, [(sub, null)]),
                ],
              ),
            ),
            PlanActualAmounts(
              planned: planned,
              actual: actual > 0 ? actual : null,
              done: done,
              expense: k == 'expense',
            ),
            _planSlot(
              Icon(
                done ? Icons.check_circle_rounded : Icons.add_circle_outline_rounded,
                size: 20,
                color: done ? AppColors.income : cs.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Khoản thu/chi cố định (mục cha): ô tích tròn giống màn Kế hoạch; bấm vào để xổ các mục con.
/// Thực tế của mục cha = tổng các mục con, không sửa trực tiếp.
class _ParentRow extends StatefulWidget {
  const _ParentRow(this.r, {required this.kind});

  final dynamic r;
  final String kind;

  @override
  State<_ParentRow> createState() => _ParentRowState();
}

class _ParentRowState extends State<_ParentRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final r = widget.r;
    final k = widget.kind;
    final cs = Theme.of(context).colorScheme;
    final done = r['paid'] == true;
    final children = List.from(r['entries'] ?? []).where((t) => t['status'] != 'cancelled').toList();
    final overdue = !done && DateTime.parse(r['due_date']).isBefore(DateUtils.dateOnly(DateTime.now()));
    final catName = r['category']?['name'];
    return Column(
      children: [
        InkWell(
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 10, 6),
            child: Row(
              children: [
                PlanCheck(done: done, overdue: overdue, onTap: () => toggleRecurring(context, r, k)),
                const SizedBox(width: 4),
                IconBubble(categoryIcon(catName, type: k), color: done ? cs.outline : colorFor(catName), size: 30),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(r['name'], maxLines: 1, overflow: TextOverflow.ellipsis, style: _planTitle),
                      planMeta(context, [
                        ('Cố định', null),
                        (children.isEmpty ? 'Chưa có mục con' : '${children.length} mục con', null),
                        if ((r['pending_count'] ?? 0) > 0)
                          ('${r['pending_count']} chờ ${k == 'income' ? 'nhận' : 'thanh toán'}', AppColors.warning),
                      ]),
                    ],
                  ),
                ),
                PlanActualAmounts(
                  planned: r['amount'],
                  actual: children.isEmpty ? null : r['actual'],
                  done: done,
                  expense: k == 'expense',
                ),
                _planSlot(
                  Icon(
                    _open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                    size: 20,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_open)
          Container(
            margin: const EdgeInsets.fromLTRB(44, 0, 10, 6),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: cs.outlineVariant, width: 2)),
            ),
            child: Column(
              children: [
                for (final t in children) _child(context, t),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(k == 'income' ? 'Thêm khoản thu con' : 'Thêm khoản chi con'),
                    onPressed: () {
                      // Mục con thuộc tháng tài chính đang xem: ngày mặc định là hôm nay nếu nằm trong tháng đó,
                      // không thì lấy ngày dự kiến của khoản cha.
                      final (start, end) = context.read<AppState>().periodRange;
                      final today = DateUtils.dateOnly(DateTime.now());
                      final date = today.isBefore(start) || today.isAfter(end) ? DateTime.parse(r['due_date']) : today;
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => TransactionFormScreen(initialParent: r, initialDate: date),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _child(BuildContext context, dynamic t) {
    final cs = Theme.of(context).colorScheme;
    final paid = isPaid(t);
    return InkWell(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TransactionDetailScreen(id: t['id']))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 2, 0, 2),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (t['description'] ?? '').toString().isNotEmpty ? t['description'] : widget.r['name'],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                  ),
                  Text(
                    '${dateVn(t['transaction_date']).substring(0, 5)} · ${paidLabel(t)}',
                    style: TextStyle(fontSize: 11, color: paid ? AppColors.income : cs.onSurfaceVariant),
                  ),
                  // Mục con của tháng này nhưng chi ở tháng trước (thẻ, sau ngày chốt sao kê).
                  if (t['next_period'] == true)
                    Text(
                      'Chi thẻ sau ngày chốt sao kê tháng trước → tính vào tháng này',
                      style: TextStyle(fontSize: 11, color: cs.primary),
                    ),
                ],
              ),
            ),
            Text(money(t['amount'], symbol: false), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            TxMarkSlot(tx: t),
          ],
        ),
      ),
    );
  }
}

/// Một dòng đại diện cho khoản chi có chi tiết trong danh sách giao dịch.
class _GroupRow extends StatelessWidget {
  const _GroupRow(this.g);

  final Map<String, dynamic> g;

  @override
  Widget build(BuildContext context) {
    final items = (g['items'] as List).where((t) => t['status'] != 'cancelled').toList();
    final total = items
        .where((t) => t['status'] == 'confirmed' && isPaid(t))
        .fold<double>(0, (a, t) => a + toNum(t['amount']));
    final unpaid = items.where((t) => t['status'] == 'confirmed' && !isPaid(t)).length;
    final cats = <String>{
      for (final t in items)
        if (t['category'] != null) t['category']['name'],
    };
    final members = <String>{
      for (final t in items)
        if (t['performer'] != null) t['performer']['name'],
    };
    return ListTile(
      contentPadding: const EdgeInsets.fromLTRB(14, 2, 8, 2),
      leading: const IconBubble(Icons.folder_open_rounded, color: groupColor, size: 42),
      title: Text(g['name'], maxLines: 1, overflow: TextOverflow.ellipsis, style: txTitleStyle),
      subtitle: Row(
        children: [
          IconText(Icons.list_alt_rounded, '${items.length}', size: 12),
          if (unpaid > 0) ...[
            const SizedBox(width: 6),
            IconText(Icons.pending_actions_rounded, '$unpaid', size: 12, color: AppColors.warning),
          ],
          const SizedBox(width: 6),
          for (final c in cats.take(5))
            Padding(
              padding: const EdgeInsets.only(right: 3),
              child: Icon(categoryIcon(c), size: 15, color: colorFor(c)),
            ),
          if (members.isNotEmpty) const SizedBox(width: 4),
          for (final m in members.take(4))
            Padding(padding: const EdgeInsets.only(right: 2), child: MemberAvatar(m, size: 16)),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('−${money(total, symbol: false)}', style: txAmountStyle.copyWith(color: AppColors.expense)),
          const TxMarkSlot(),
        ],
      ),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ExpenseGroupDetailScreen(id: g['id']))),
    );
  }
}

class TransactionTile extends StatelessWidget {
  const TransactionTile(this.tx, {super.key, this.showDate = false});

  final dynamic tx;
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final kind = tx['kind'] as String;
    final cancelled = tx['status'] == 'cancelled';
    final draft = tx['status'] == 'draft';
    final unpaid = canMarkPaid(tx) && !isPaid(tx);
    final nextMonth = tx['period_shift'] == 'next';
    final catName = tx['category']?['name'];
    final color = cancelled ? cs.outline : kindColor(context, kind);
    final icon = kind == 'transfer' ? Icons.swap_horiz_rounded : categoryIcon(catName, type: kind);
    final bubbleColor = cancelled ? cs.outline : (kind == 'transfer' ? cs.primary : colorFor(catName));
    final sign = kind == 'income' ? '+' : (kind == 'expense' ? '−' : '');
    final title = (tx['description']?.toString().isNotEmpty == true)
        ? tx['description']
        : (catName ?? (kind == 'transfer' ? 'Chuyển khoản' : ''));
    final method = tx['payment_method'] as String?;
    final source = kind == 'transfer'
        ? '${tx['account']?['name']} › ${tx['to_account']?['name']}'
        : method == 'credit_card'
        ? (tx['credit_card']?['card_name'] ?? '')
        : (tx['account']?['name'] ?? '');

    return ListTile(
      contentPadding: const EdgeInsets.fromLTRB(14, 2, 8, 2),
      leading: Stack(
        clipBehavior: Clip.none,
        children: [
          IconBubble(icon, color: bubbleColor, size: 42),
          if (tx['performer'] != null)
            Positioned(left: -4, bottom: -4, child: MemberAvatar(tx['performer']['name'], size: 18, border: true)),
          if (draft || tx['expense_nature'] == 'financial')
            Positioned(
              right: -4,
              bottom: -4,
              child: CircleAvatar(
                radius: 9,
                backgroundColor: cs.surface,
                child: Icon(
                  draft ? Icons.edit_note_rounded : Icons.percent_rounded,
                  size: 13,
                  color: draft ? AppColors.warning : cs.primary,
                ),
              ),
            ),
        ],
      ),
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: txTitleStyle.copyWith(
          decoration: cancelled ? TextDecoration.lineThrough : null,
          color: cancelled ? cs.outline : null,
        ),
      ),
      subtitle: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                kind == 'transfer' ? Icons.swap_horiz_rounded : paymentMethodIcons[method] ?? Icons.wallet,
                size: 14,
                color: cs.outline,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  [
                    if (showDate) dateVn(tx['transaction_date']).substring(0, 5),
                    if (tx['description'] != null && catName != null) catName,
                    if (tx['recurring_expense'] != null) '↳ ${tx['recurring_expense']['name']}',
                    source,
                  ].where((e) => e.toString().isNotEmpty).join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              ),
            ],
          ),
          if (periodNote(tx) != null)
            Text(
              periodNote(tx)!,
              style: TextStyle(
                fontSize: 11,
                color: tx['period_shift'] == 'prev' ? cs.primary : AppColors.warning,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '$sign${money(tx['amount'], symbol: false)}',
                style: txAmountStyle.copyWith(
                  color: unpaid || nextMonth ? cs.onSurfaceVariant : color,
                  decoration: cancelled ? TextDecoration.lineThrough : null,
                ),
              ),
              if (unpaid) Text(paidLabel(tx), style: const TextStyle(fontSize: 11, color: AppColors.warning)),
            ],
          ),
          TxMarkSlot(tx: tx),
        ],
      ),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TransactionDetailScreen(id: tx['id']))),
    );
  }
}

class TransactionDetailScreen extends StatelessWidget {
  const TransactionDetailScreen({super.key, required this.id});

  final int id;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(),
      body: ContentWidth(
        child: AsyncView(
          watchMonth: false,
          load: () => s.api.get(s.api.f('transactions/$id')),
          builder: (context, tx, reload) {
            final kind = tx['kind'] as String;
            final color = kindColor(context, kind);
            final cat = tx['category']?['name'];
            final status = tx['status'] as String;
            const statusIcons = {
              'draft': Icons.edit_note_rounded,
              'confirmed': Icons.check_circle_rounded,
              'cancelled': Icons.block_rounded,
            };
            return ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                // Hero: icon + số tiền
                Column(
                  children: [
                    IconBubble(
                      kind == 'transfer' ? Icons.swap_horiz_rounded : categoryIcon(cat, type: kind),
                      color: kind == 'transfer' ? color : colorFor(cat),
                      size: 72,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '${kind == 'income'
                          ? '+'
                          : kind == 'expense'
                          ? '−'
                          : ''}${money(tx['amount'])}',
                      style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: color, letterSpacing: -.5),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tx['description'] ?? cat ?? 'Chuyển khoản nội bộ',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        Chip(
                          avatar: Icon(statusIcons[status], size: 16),
                          label: Text(
                            status == 'confirmed' && kind == 'expense' ? 'Đã lưu' : txStatusLabels[status] ?? status,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                        if (canMarkPaid(tx) || isTransferDone(tx))
                          Chip(
                            avatar: Icon(
                              isPaid(tx) ? Icons.check_circle_rounded : Icons.pending_actions_rounded,
                              size: 16,
                              color: isPaid(tx) ? AppColors.income : AppColors.warning,
                            ),
                            label: Text(paidLabel(tx)),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                  ],
                ),
                SectionCard(
                  child: Column(
                    children: [
                      KV('Ngày', dateVn(tx['transaction_date']), icon: Icons.event_rounded),
                      if (tx['performer'] != null)
                        KV('Thành viên', tx['performer']['name'], icon: Icons.person_pin_rounded),
                      if (tx['group'] != null)
                        KV('Thuộc khoản chi', tx['group']['name'], icon: Icons.folder_open_rounded),
                      if (tx['recurring_expense'] != null)
                        KV('Khoản cố định', tx['recurring_expense']['name'], icon: Icons.repeat_rounded),
                      if (cat != null) KV('Danh mục', cat, icon: categoryIcon(cat, type: kind)),
                      if (kind == 'expense')
                        KV(
                          'Tính chất',
                          tx['expense_nature'] == 'financial' ? 'Chi phí tài chính' : 'Tiêu dùng',
                          icon: tx['expense_nature'] == 'financial'
                              ? Icons.percent_rounded
                              : Icons.shopping_cart_rounded,
                        ),
                      if (tx['payment_method'] != null && kind == 'expense')
                        KV(
                          'Phương thức',
                          paymentMethodLabels[tx['payment_method']] ?? '',
                          icon: paymentMethodIcons[tx['payment_method']],
                        ),
                      if (tx['account'] != null)
                        KV(
                          kind == 'transfer' ? 'Từ' : 'Tài khoản',
                          tx['account']['name'],
                          icon: accountTypeIcons[tx['account']['type']] ?? Icons.account_balance_wallet_rounded,
                        ),
                      if (tx['to_account'] != null) KV('Đến', tx['to_account']['name'], icon: Icons.login_rounded),
                      if (tx['credit_card'] != null)
                        KV('Thẻ', tx['credit_card']['card_name'], icon: Icons.credit_card_rounded),
                      if (tx['reference_no'] != null) KV('Mã GD', tx['reference_no'], icon: Icons.tag_rounded),
                      if (tx['creator'] != null) KV('Người tạo', tx['creator']['name'], icon: Icons.person_rounded),
                      if (tx['note'] != null) KV('Ghi chú', tx['note'], icon: Icons.notes_rounded),
                      if (tx['cancel_reason'] != null) KV('Lý do hủy', tx['cancel_reason'], icon: Icons.block_rounded),
                    ],
                  ),
                ),
                if (canMarkPaid(tx))
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                    child: Card(
                      child: CheckboxListTile(
                        value: isPaid(tx),
                        onChanged: isCardExpense(tx) || !s.canEditTx(tx)
                            ? null
                            : (_) => togglePaid(context, tx, done: reload),
                        title: Text(
                          kind == 'income' ? 'Đã nhận' : 'Đã thanh toán',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          kind == 'income'
                              ? (isPaid(tx)
                                    ? 'Đã cộng vào tài khoản.'
                                    : 'Đã ghi nhận số thực tế, chưa cộng vào tài khoản. Tích để xác nhận đã nhận.')
                              : isPaid(tx)
                              ? 'Đã tính vào thực tế đã chi${tx['paid_remaining_item_id'] != null ? ', đã trừ Còn lại' : ''}'
                                    '${tx['paid_deduct_account'] == true ? ', đã trừ tài khoản/ghi nợ thẻ' : ''}'
                              : 'Đã lưu, chưa tính vào thực tế. Tích để thanh toán.',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                  ),
                if (tx['payment_method'] == 'credit_card' && kind == 'expense' && tx['status'] == 'confirmed')
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: InfoNote(
                      'Chi bằng thẻ: dư nợ thẻ tăng ngay. Còn lại và tiền tài khoản chỉ bị trừ khi '
                      'thanh toán sao kê thẻ (Kế hoạch → Thẻ).',
                    ),
                  ),
                if (tx['transfer_pair_id'] != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: InfoNote(
                      'Chuyển tiền: liên kết với khoản ${kind == 'expense' ? 'thu' : 'chi'} '
                      '${tx['pair']?['performer']?['name'] != null ? 'của ${tx['pair']['performer']['name']} ' : ''}'
                      '${tx['pair']?['account']?['name'] != null
                          ? '(${tx['pair']['account']['name']})'
                          : tx['pair']?['credit_card']?['card_name'] != null
                          ? '(thẻ ${tx['pair']['credit_card']['card_name']})'
                          : ''}. '
                      'Sửa hoặc hủy sẽ áp dụng cho cả hai.',
                    ),
                  ),
                if (tx['asset_sale_id'] != null || tx['asset_trade_id'] != null)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: InfoNote(
                      'Khoản thu từ bán/rút tích lũy: số tiền và tài khoản đi theo lần bán/rút. '
                      'Muốn hủy, hãy hoàn tác lần bán/rút ở mục tài sản tích lũy.',
                    ),
                  ),
                if (periodNote(tx) != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: InfoNote(periodNote(tx)!, warning: true),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Row(
                    children: [
                      // Thành viên chỉ sửa/hủy giao dịch do mình tạo.
                      if (status == 'draft' && s.canEditTx(tx)) ...[
                        Expanded(
                          child: FilledButton.icon(
                            icon: const Icon(Icons.check_rounded),
                            label: const Text('Xác nhận'),
                            onPressed: () async {
                              await runAction(
                                context,
                                () => s.api.post(s.api.f('transactions/$id/confirm')),
                                success: 'Đã xác nhận',
                              );
                              reload();
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      if (status != 'cancelled' && s.canEditTx(tx)) ...[
                        IconButton.filledTonal(
                          tooltip: 'Sửa',
                          icon: const Icon(Icons.edit_rounded),
                          onPressed: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => TransactionFormScreen(existing: tx)),
                            );
                            reload();
                          },
                        ),
                        if (tx['asset_sale_id'] == null && tx['asset_trade_id'] == null) ...[
                          const SizedBox(width: 8),
                          IconButton.filledTonal(
                            tooltip: 'Hủy giao dịch',
                            style: IconButton.styleFrom(foregroundColor: AppColors.expense),
                            icon: const Icon(Icons.block_rounded),
                            onPressed: () async {
                              final ok = await confirm(
                                context,
                                'Hủy giao dịch?',
                                'Đảo lại số dư/dư nợ. Lịch sử vẫn được giữ.',
                                ok: 'Hủy giao dịch',
                              );
                              if (!ok || !context.mounted) return;
                              await runAction(
                                context,
                                () => s.api.post(s.api.f('transactions/$id/cancel')),
                                success: 'Đã hủy',
                              );
                              reload();
                            },
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
