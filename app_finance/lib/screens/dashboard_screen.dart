import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/icons.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import 'transactions_screen.dart';
import 'year_report_screen.dart';
import 'card_detail_screen.dart';
import 'loan_detail_screen.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final name = context.watch<AppState>().family?['name'] ?? '';
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          children: [
            const IconBubble(Icons.home_rounded, size: 36, filled: true),
            const SizedBox(width: 10),
            Expanded(child: Text(name, overflow: TextOverflow.ellipsis)),
          ],
        ),
        bottom: const PreferredSize(preferredSize: Size.fromHeight(56), child: MonthSelector()),
      ),
      body: AsyncView(
        load: () => s.api.get(s.api.f('dashboard'), query: {'year': s.year, 'month': s.monthNo}),
        builder: (context, d, reload) => ListView(
          padding: const EdgeInsets.only(top: 4, bottom: 96),
          children: [
            _RemainingHero(d['remaining']),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Column(
                children: [
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: _PlanActualTile(
                            icon: Icons.south_west_rounded,
                            label: 'Thu',
                            color: AppColors.income,
                            data: d['income'],
                            hint: d['income']['scope'],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _PlanActualTile(
                            icon: Icons.north_east_rounded,
                            label: 'Chi',
                            color: AppColors.expense,
                            data: d['expense'],
                            overIsBad: true,
                            hint:
                                '${d['expense']['scope']}\n\nĐã nhập, chưa thanh toán: ${money(d['expense']['pending'])}'
                                '\nTiêu dùng: ${money(d['expense']['consumption'])}'
                                '\nChi phí tài chính (lãi, phí): ${money(d['expense']['financial'])}',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: _TotalAssetsTile(d['net_worth'])),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _PlanActualTile(
                            icon: Icons.diamond_rounded,
                            label: 'Tích lũy',
                            color: const Color(0xFFF59E0B),
                            data: d['accumulation'],
                            hint:
                                '${d['accumulation']['scope']}\n\nTổng tài sản tích lũy hiện có: '
                                '${money(d['accumulation']['assets_total'])}',
                            onTap: () => _editAccumulation(context, d['accumulation']),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SectionCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                leading: const IconBubble(Icons.insights_rounded, color: Color(0xFF0EA5E9), size: 40),
                title: Text('Báo cáo năm ${s.year}', style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Kế hoạch · Thực tế · Chênh lệch theo tháng, danh mục, thành viên'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => YearReportScreen(year: s.year))),
              ),
            ),
            _Unpaid(List.from(d['unpaid_expenses'] ?? [])),
            if (d['by_member'] != null) _ByMember(d['by_member']),
            _DueSoon(d['due_soon']),
            _OverBudget(List.from(d['over_budget'])),
            _TrendCard(List.from(d['trend'])),
          ],
        ),
      ),
    );
  }

  Future<void> _editAccumulation(BuildContext context, dynamic a) async {
    final s = context.read<AppState>();
    final planned = TextEditingController(text: moneyInput(a['planned_input']));
    final actual = TextEditingController(text: moneyInput(a['actual_input']));
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const IconBubble(Icons.diamond_rounded, color: Color(0xFFF59E0B), size: 48),
        title: Text('Tích lũy ${s.monthNo.toString().padLeft(2, '0')}/${s.year}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            KV(
              'Tài sản tích lũy đến cuối tháng',
              money(a['assets_total']),
              icon: Icons.account_balance_rounded,
              bold: true,
            ),
            const SizedBox(height: 4),
            MoneyField(
              controller: planned,
              label: 'Kế hoạch (mục tiêu)',
              required: false,
              icon: Icons.flag_rounded,
              helper: a['planned_carried'] == true
                  ? 'Đang lấy theo tháng trước: ${money(a['planned'])}'
                  : 'Để trống = lấy theo tháng trước',
            ),
            MoneyField(
              controller: actual,
              label: 'Thực tế (nhập tay)',
              required: false,
              icon: Icons.check_circle_outline_rounded,
              helper: 'Để trống = tổng tài sản tích lũy',
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Lưu')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await runAction(
      context,
      () => s.api.put(s.api.f('accumulation'), {
        'year': s.year,
        'month': s.monthNo,
        'planned_amount': parseMoney(planned.text),
        'actual_amount': parseMoney(actual.text),
      }),
    );
  }
}

/// Nhập trực tiếp Còn lại (thực tế + kế hoạch) của tháng ngay trên Dashboard.
Future<void> editRemaining(BuildContext context) async {
  final s = context.read<AppState>();
  final List items;
  try {
    items = List.from(await s.api.get(s.api.f('remaining'), query: {'year': s.year, 'month': s.monthNo}));
  } catch (e) {
    if (context.mounted) showError(context, e);
    return;
  }
  if (!context.mounted) return;
  if (items.isEmpty) {
    showError(context, 'Chưa có mục Còn lại — thêm ở Kế hoạch › Còn lại');
    return;
  }
  final actual = [for (final i in items) TextEditingController(text: moneyInput(i['actual_amount']))];
  final planned = [for (final i in items) TextEditingController(text: moneyInput(i['planned_amount']))];
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (c) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(c).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Còn lại ${s.monthNo.toString().padLeft(2, '0')}/${s.year}',
                style: Theme.of(c).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              const InfoNote(
                'Do bạn tự nhập, lũy kế từ tháng trước — tháng chưa nhập sẽ lấy Còn lại cuối tháng trước.',
              ),
              for (var i = 0; i < items.length; i++) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    IconBubble(Icons.savings_rounded, color: colorFor(items[i]['name']), size: 28),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(items[i]['name'], style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                    if (items[i]['actual_carried'] == true)
                      const IconText(Icons.redo_rounded, 'Chuyển từ tháng trước', size: 11),
                  ],
                ),
                if (toNum(items[i]['paid_deducted']) > 0)
                  IconText(
                    Icons.check_circle_rounded,
                    'Đã trừ ${money(items[i]['paid_deducted'])} khoản đã thanh toán',
                    size: 11,
                    color: AppColors.income,
                  ),
                Row(
                  children: [
                    Expanded(
                      child: MoneyField(
                        controller: actual[i],
                        label: 'Thực tế',
                        required: false,
                        icon: Icons.check_circle_outline_rounded,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: MoneyField(
                        controller: planned[i],
                        label: 'Kế hoạch',
                        required: false,
                        icon: Icons.flag_rounded,
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                icon: const Icon(Icons.check_rounded),
                label: const Text('Lưu'),
                onPressed: () => Navigator.pop(c, true),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  await runAction(
    context,
    () => s.api.put(s.api.f('remaining'), {
      'year': s.year,
      'month': s.monthNo,
      'items': [
        for (var i = 0; i < items.length; i++)
          {
            'remaining_item_id': items[i]['remaining_item_id'],
            ...changedMoney({
              'planned_amount': (items[i]['planned_amount'], planned[i].text),
              'actual_amount': (items[i]['actual_amount'], actual[i].text),
            }),
          },
      ],
    }),
    success: 'Đã cập nhật Còn lại',
  );
}

/// Thẻ chính: Còn lại (thực tế), kế hoạch và chênh lệch; chạm để nhập trực tiếp.
class _RemainingHero extends StatelessWidget {
  const _RemainingHero(this.r);

  final dynamic r;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    const white70 = Color(0xB3FFFFFF);
    final diff = toNum(r['difference']);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      child: Material(
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [cs.primary, Color.lerp(cs.primary, const Color(0xFF1E3A8A), .55)!],
            ),
          ),
          child: InkWell(
            onTap: () => editRemaining(context),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.savings_rounded, color: white70, size: 18),
                      SizedBox(width: 8),
                      Text(
                        'Còn lại · thực tế',
                        style: TextStyle(color: white70, fontWeight: FontWeight.w600),
                      ),
                      Spacer(),
                      Icon(Icons.edit_rounded, color: white70, size: 18),
                    ],
                  ),
                  const SizedBox(height: 8),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      money(r['actual']),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -.8,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(child: _pill(Icons.flag_rounded, 'Kế hoạch', money(r['planned'], symbol: false))),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _pill(
                          Icons.compare_arrows_rounded,
                          'Chênh lệch',
                          '${diff > 0 ? '+' : ''}${money(diff, symbol: false)}',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pill(IconData icon, String label, String value) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .15), borderRadius: BorderRadius.circular(14)),
    child: Row(
      children: [
        Icon(icon, color: Colors.white, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(color: Color(0xB3FFFFFF), fontSize: 11)),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Một mục tổng quan: Kế hoạch, Thực tế, Chênh lệch — mỗi chỉ số một dòng, ghi rõ con số.
class _PlanActualTile extends StatelessWidget {
  const _PlanActualTile({
    required this.icon,
    required this.label,
    required this.color,
    required this.data,
    this.overIsBad = false,
    this.hint,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final dynamic data;

  /// Chi: thực tế vượt kế hoạch là xấu (đỏ). Các mục khác: vượt là tốt.
  final bool overIsBad;
  final String? hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final p = toNum(data['planned']);
    final a = toNum(data['actual']);
    final diff = toNum(data['difference'] ?? (a - p));
    final diffColor = diff == 0
        ? cs.onSurfaceVariant
        : ((diff > 0) != overIsBad ? AppColors.income : AppColors.expense);
    Widget line(String k, String v, {Color? c, bool bold = false}) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Text(k, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          const SizedBox(width: 6),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                v,
                style: TextStyle(
                  fontSize: bold ? 15 : 13,
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                  color: c,
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconBubble(icon, color: color, size: 32),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                  ),
                  if (onTap != null) Icon(Icons.edit_rounded, size: 16, color: cs.outline),
                  if (hint != null) HintButton(label, hint!),
                ],
              ),
              const SizedBox(height: 4),
              line('Kế hoạch', money(p, symbol: false)),
              line('Thực tế', money(a, symbol: false), c: color, bold: true),
              const Divider(height: 14),
              line('Chênh lệch', '${diff > 0 ? '+' : ''}${money(diff, symbol: false)}', c: diffColor),
              if (p > 0) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: (a / p).clamp(0, 1).toDouble(),
                  color: overIsBad && a > p ? AppColors.expense : color,
                ),
              ],
              // Thu/Chi: cố định (hàng tháng) ở trên, phát sinh thêm ở dưới — dạng Thực tế / Kế hoạch.
              if (data['fixed'] != null) ...[
                const SizedBox(height: 10),
                _split(context, Icons.repeat_rounded, 'Cố định', data['fixed']),
                _split(context, Icons.add_circle_outline_rounded, 'Phát sinh', data['extra']),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _split(BuildContext context, IconData icon, String label, dynamic v) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Icon(icon, size: 13, color: cs.onSurfaceVariant),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
          const SizedBox(width: 6),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: moneyShort(v['actual']),
                      style: TextStyle(fontWeight: FontWeight.w700, color: color),
                    ),
                    TextSpan(
                      text: ' / ${moneyShort(v['planned'])}',
                      style: TextStyle(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Khoản chi đã nhập nhưng chưa thanh toán: tích để tính vào thực tế (mục 18.1).
class _Unpaid extends StatelessWidget {
  const _Unpaid(this.items);

  final List items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final total = items.fold<double>(0, (a, t) => a + toNum(t['amount']));
    return SectionCard(
      title: 'Chờ thanh toán',
      icon: Icons.pending_actions_rounded,
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
      trailing: Padding(
        padding: const EdgeInsets.only(right: 12),
        child: Text(
          money(total),
          style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.warning),
        ),
      ),
      child: Column(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const Divider(indent: 68),
            TransactionTile(items[i], showDate: true),
          ],
        ],
      ),
    );
  }
}

/// Tài sản tổng (giá trị hiện tại): tiền trong tài khoản + tài sản; kèm nợ và tài sản ròng.
class _TotalAssetsTile extends StatelessWidget {
  const _TotalAssetsTile(this.data);

  final dynamic data;

  static const _color = Color(0xFF6366F1);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final net = toNum(data['net_worth']);
    Widget line(String k, dynamic v, {Color? c, bool bold = false}) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Text(k, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          const SizedBox(width: 6),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                money(v, symbol: false),
                style: TextStyle(
                  fontSize: bold ? 15 : 13,
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                  color: c,
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                IconBubble(Icons.account_balance_rounded, color: _color, size: 32),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Tài sản tổng',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                ),
                HintButton(
                  'Tài sản tổng',
                  'Giá trị hiện tại (không phụ thuộc tháng đang xem).\n\n'
                      'Tiền = số dư các tài khoản đang dùng.\n'
                      'Tài sản = giá trị hiện tại của tài sản đang nắm giữ (có tính vào tài sản ròng).\n'
                      'Nợ = dư nợ thẻ tín dụng + gốc khoản vay còn lại.',
                ),
              ],
            ),
            const SizedBox(height: 4),
            line('Tiền', data['cash_accounts']),
            line('Tài sản', data['assets']),
            line('Tổng', data['total_assets'], c: _color, bold: true),
            const Divider(height: 14),
            line('Nợ', data['total_debt'], c: AppColors.expense),
            line('Ròng', net, c: net >= 0 ? AppColors.income : AppColors.expense),
          ],
        ),
      ),
    );
  }
}

/// Theo thành viên: thu, chi, chờ thanh toán, số giao dịch, tỷ trọng chi và danh mục lớn nhất.
class _ByMember extends StatelessWidget {
  const _ByMember(this.data);

  final dynamic data;

  @override
  Widget build(BuildContext context) {
    final items = List.from(data['items']);
    if (items.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final total = data['total'];
    return SectionCard(
      title: 'Theo thành viên',
      icon: Icons.groups_rounded,
      trailing: data['scope'] != null ? HintButton('Theo thành viên', data['scope']) : null,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        children: [
          for (var i = 0; i < items.length; i++) ...[if (i > 0) const Divider(height: 22), _member(context, items[i])],
          const Divider(height: 22),
          Row(
            children: [
              IconBubble(Icons.functions_rounded, size: 30, color: cs.primary),
              const SizedBox(width: 10),
              const Expanded(
                child: Text('Tổng', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
              if (total['count'] != null)
                Text('${total['count']} giao dịch', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: 8),
          _stats(context, total),
        ],
      ),
    );
  }

  Widget _member(BuildContext context, dynamic m) {
    final cs = Theme.of(context).colorScheme;
    final net = toNum(m['net']);
    final share = toNum(m['expense_share']);
    final topExpense = List.from(m['top_expense'] ?? []);
    final topIncome = List.from(m['top_income'] ?? []);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            MemberAvatar(m['id'] == null ? null : m['name'], size: 30),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    m['name'],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (toNum(m['count']) > 0)
                    Text('${m['count']} giao dịch', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('Thu − Chi', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                Text(
                  '${net > 0 ? '+' : ''}${money(net, symbol: false)}',
                  style: TextStyle(fontWeight: FontWeight.w800, color: net >= 0 ? AppColors.income : AppColors.expense),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        _stats(context, m),
        if (m['expense_share'] != null) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: (share / 100).clamp(0, 1).toDouble(),
                    minHeight: 6,
                    color: AppColors.expense,
                    backgroundColor: cs.surfaceContainerHighest,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${share.toStringAsFixed(share % 1 == 0 ? 0 : 1).replaceAll('.', ',')}% tổng chi',
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ],
        if (topExpense.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [for (final c in topExpense) _chip(context, c, AppColors.expense)]),
        ],
        if (topIncome.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [for (final c in topIncome) _chip(context, c, AppColors.income)]),
        ],
      ],
    );
  }

  Widget _stats(BuildContext context, dynamic v) {
    final pending = toNum(v['pending']);
    Widget cell(String label, dynamic amount, Color color) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(10)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 11, color: color)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                money(amount, symbol: false),
                style: TextStyle(fontWeight: FontWeight.w800, color: color),
              ),
            ),
          ],
        ),
      ),
    );
    return Row(
      children: [
        cell('Thu', v['income'], AppColors.income),
        const SizedBox(width: 6),
        cell('Chi', v['expense'], AppColors.expense),
        if (pending > 0) ...[const SizedBox(width: 6), cell('Chờ thanh toán', pending, AppColors.warning)],
      ],
    );
  }

  Widget _chip(BuildContext context, dynamic c, Color color) {
    final name = c['name'] ?? '';
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 3, 8, 3),
      decoration: BoxDecoration(
        border: Border.all(color: color.withValues(alpha: 0.3)),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(categoryIcon(name), size: 14, color: colorFor(name)),
          const SizedBox(width: 4),
          Text('$name ${moneyShort(c['amount'])}', style: const TextStyle(fontSize: 11)),
        ],
      ),
    );
  }
}

class _DueSoon extends StatelessWidget {
  const _DueSoon(this.data);

  final dynamic data;

  @override
  Widget build(BuildContext context) {
    final items = List.from(data['items']);
    if (items.isEmpty) return const SizedBox.shrink();
    final today = DateUtils.dateOnly(DateTime.now());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GroupHeader(
          'Sắp đến hạn',
          trailing: Text(
            money(data['total']),
            style: const TextStyle(color: AppColors.expense, fontWeight: FontWeight.w800),
          ),
        ),
        SizedBox(
          height: 128,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, i) {
              final it = items[i];
              final overdue = it['overdue'] == true;
              final days = DateTime.parse(it['due_date']).difference(today).inDays;
              final color = overdue ? AppColors.expense : AppColors.warning;
              return SizedBox(
                width: 168,
                child: Card(
                  child: InkWell(
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => it['type'] == 'loan'
                            ? LoanDetailScreen(id: it['parent_id'])
                            : CardDetailScreen(id: it['parent_id']),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              IconBubble(
                                it['type'] == 'loan' ? loanIcon(it['name']) : Icons.credit_card_rounded,
                                color: color,
                                size: 30,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  it['name'] ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                                ),
                              ),
                            ],
                          ),
                          const Spacer(),
                          Text(money(it['amount']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                          const SizedBox(height: 4),
                          IconText(
                            overdue ? Icons.error_rounded : Icons.schedule_rounded,
                            overdue
                                ? 'Quá hạn · ${dateVn(it['due_date']).substring(0, 5)}'
                                : '$days ngày · ${dateVn(it['due_date']).substring(0, 5)}',
                            color: color,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _OverBudget extends StatelessWidget {
  const _OverBudget(this.items);

  final List items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return SectionCard(
      title: 'Vượt kế hoạch',
      icon: Icons.warning_amber_rounded,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        children: [
          for (final i in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  IconBubble(categoryIcon(i['category_name']), color: colorFor(i['category_name']), size: 34),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(i['category_name'], style: const TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        LinearProgressIndicator(value: 1, color: AppColors.expense),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '+${moneyShort(i['difference'])}',
                    style: const TextStyle(color: AppColors.expense, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _TrendCard extends StatelessWidget {
  const _TrendCard(this.trend);

  final List trend;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final maxY = trend.fold<double>(0, (m, t) {
      final v = [toNum(t['income']), toNum(t['expense'])].reduce((a, b) => a > b ? a : b);
      return v > m ? v : m;
    });
    return SectionCard(
      title: '6 tháng',
      icon: Icons.bar_chart_rounded,
      trailing: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [_Dot(AppColors.income, 'Thu'), SizedBox(width: 12), _Dot(AppColors.expense, 'Chi')],
      ),
      child: SizedBox(
        height: 190,
        child: BarChart(
          BarChartData(
            maxY: maxY == 0 ? 1 : maxY * 1.15,
            gridData: FlGridData(
              drawVerticalLine: false,
              getDrawingHorizontalLine: (_) => FlLine(color: cs.outlineVariant.withValues(alpha: .4), strokeWidth: 1),
            ),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 42,
                  getTitlesWidget: (v, meta) =>
                      Text(moneyShort(v), style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant)),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  getTitlesWidget: (v, meta) => Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'T${trend[v.toInt()]['month']}',
                      style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
            ),
            barTouchData: BarTouchData(
              touchTooltipData: BarTouchTooltipData(
                getTooltipColor: (_) => cs.inverseSurface,
                getTooltipItem: (g, gi, rod, ri) => BarTooltipItem(
                  money(rod.toY),
                  TextStyle(color: cs.onInverseSurface, fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            barGroups: [
              for (var i = 0; i < trend.length; i++)
                BarChartGroupData(
                  x: i,
                  barsSpace: 4,
                  barRods: [
                    BarChartRodData(
                      toY: toNum(trend[i]['income']),
                      color: AppColors.income,
                      width: 10,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    BarChartRodData(
                      toY: toNum(trend[i]['expense']),
                      color: AppColors.expense,
                      width: 10,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color, this.label);

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 4),
      Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
    ],
  );
}
