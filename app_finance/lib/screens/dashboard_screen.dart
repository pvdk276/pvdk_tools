import 'dart:typed_data';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/icons.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/hero_background.dart';
import '../widgets/responsive.dart';
import '../widgets/year_goal.dart';
import 'transactions_screen.dart';
import 'year_report_screen.dart';
import 'card_detail_screen.dart';
import 'loan_detail_screen.dart';
import 'planning_screens.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final name = context.watch<AppState>().family?['name'] ?? '';
    final filter = context.select<AppState, int?>((s) => s.memberFilter);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        toolbarHeight: 60,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Tổng quan',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            Text(name, overflow: TextOverflow.ellipsis),
          ],
        ),
        actions: const [MemberFilterButton()],
        bottom: const PreferredSize(preferredSize: Size.fromHeight(56), child: MonthSelector()),
      ),
      body: AsyncView(
        key: ValueKey(filter),
        load: () => s.api.get(s.api.f('dashboard'), query: {'year': s.year, 'month': s.monthNo, 'member_id': ?filter}),
        builder: (context, d, reload) {
          // Thành viên: xem được kế hoạch/thực tế nhưng không sửa; ẩn các phần phụ cho gọn.
          // Lọc theo một thành viên: số liệu của riêng người đó, không sửa được số chung của gia đình.
          final member = context.read<AppState>().isMember;
          final scoped = filter != null;
          final readOnly = member || scoped;
          Widget tile(Widget child) => Expanded(child: child);
          Widget pair(Widget a, Widget b) => IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [tile(a), const SizedBox(width: 12), tile(b)],
            ),
          );
          final unpaid = List.from(d['unpaid_expenses'] ?? []);
          final dueSoon = (!member || scoped) && List.from(d['due_soon']?['items'] ?? []).isNotEmpty;
          final overBudget = !member ? List.from(d['over_budget'] ?? []) : const [];
          final hasAttention = unpaid.isNotEmpty || dueSoon || overBudget.isNotEmpty;

          // 1. Con số chính: Còn lại + 4 chỉ số Kế hoạch / Thực tế / Chênh lệch.
          final summary = <Widget>[
            _RemainingHero(
              d['remaining'],
              readOnly: readOnly,
              scoped: scoped,
              // Còn lại thực tế: cả nhà (không phải thành viên); lọc thành viên: chính mình hoặc chủ hộ.
              editActual: s.canEditRemaining(filter),
              memberId: filter,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Column(
                children: [
                  pair(
                    _PlanActualTile(
                      icon: Icons.south_west_rounded,
                      label: 'Thu',
                      color: AppColors.income,
                      data: d['income'],
                      hint: d['income']['scope'],
                    ),
                    _PlanActualTile(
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
                  const SizedBox(height: 12),
                  pair(
                    _PlanActualTile(
                      icon: Icons.diamond_rounded,
                      label: 'Tích lũy',
                      color: AppColors.warning,
                      data: d['accumulation'],
                      hint:
                          '${d['accumulation']['scope']}\n\nTổng tài sản tích lũy hiện có: '
                          '${money(d['accumulation']['assets_total'])}',
                      onTap: readOnly ? null : () => editAccumulation(context, d['accumulation']),
                    ),
                    _PlanActualTile(
                      icon: Icons.account_balance_rounded,
                      label: 'Tài sản tổng',
                      color: const Color(0xFF5856D6),
                      data: d['total_assets'],
                      hint:
                          '${d['total_assets']['scope']}\n\n'
                          'Hiện tại: tiền trong tài khoản ${money(d['net_worth']['cash_accounts'])}, '
                          'tài sản ${money(d['net_worth']['assets'])}, nợ ${money(d['net_worth']['total_debt'])}, '
                          'tài sản ròng ${money(d['net_worth']['net_worth'])}.',
                    ),
                  ),
                ],
              ),
            ),
          ];
          // 2. Việc cần xử lý: chờ thanh toán, sắp đến hạn, vượt kế hoạch.
          final attention = <Widget>[
            if (hasAttention)
              const _BlockTitle('Cần chú ý', Icons.notifications_active_rounded, color: AppColors.warning),
            _Unpaid(unpaid),
            if (!member || scoped) _DueSoon(d['due_soon']),
            if (!member) _OverBudget(overBudget),
          ];
          // 3. Phân tích: theo danh mục, xu hướng 6 tháng, theo thành viên.
          final analysis = <Widget>[
            const _BlockTitle('Phân tích', Icons.insights_rounded),
            // Thực tế theo danh mục của tháng đang xem (theo bộ lọc thành viên).
            if (d['by_category'] != null) _ByCategory(d['by_category'], month: s.monthNo),
            if (!member || scoped) _TrendCard(List.from(d['trend'])),
            if (!member && d['by_member'] != null) _ByMember(d['by_member']),
          ];
          // 4. Gần đây & cả năm.
          final more = <Widget>[
            _Recent(List.from(d['recent_transactions'] ?? [])),
            _BlockTitle('Năm ${s.year}', Icons.flag_rounded),
            // Mục tiêu + ghi chú năm (theo bộ lọc thành viên).
            YearGoalCard(year: s.year, hideWhenEmpty: true, margin: const EdgeInsets.fromLTRB(16, 0, 16, 6)),
            // Thành viên: báo cáo năm mở từ tab Kế hoạch (nút góc phải).
            if (!member)
              SectionCard(
                padding: EdgeInsets.zero,
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  leading: const IconBubble(Icons.insights_rounded, color: Color(0xFF0A84FF), size: 38, filled: true),
                  title: Text('Báo cáo năm ${s.year}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('Kế hoạch · Thực tế · Chênh lệch theo tháng, danh mục, thành viên'),
                  trailing: Icon(Icons.chevron_right_rounded, color: Theme.of(context).colorScheme.outline),
                  onTap: () =>
                      Navigator.push(context, MaterialPageRoute(builder: (_) => YearReportScreen(year: s.year))),
                ),
              ),
          ];
          ListView list(List<Widget> children) => ListView(
            padding: const EdgeInsets.only(top: 4, bottom: 120),
            physics: const AlwaysScrollableScrollPhysics(),
            children: children,
          );
          return SplitView(
            narrow: (_) => list([...summary, ...attention, ...analysis, ...more]),
            start: (_) => list([...summary, ...attention]),
            end: (_) => list([...analysis, ...more]),
          );
        },
      ),
    );
  }
}

/// Thẻ chính: Còn lại (thực tế), kế hoạch và chênh lệch; chạm để nhập trực tiếp.
class _RemainingHero extends StatelessWidget {
  const _RemainingHero(this.r, {this.readOnly = false, this.scoped = false, this.editActual = false, this.memberId});

  final dynamic r;
  final bool readOnly;

  /// Hiện nút sửa Còn lại thực tế ([memberId] != null: của riêng thành viên đó — chính mình hoặc chủ hộ sửa).
  final bool editActual;
  final int? memberId;

  /// Mở nhập Còn lại thực tế: lấy số chi tiết mới nhất (cả nhà hoặc thành viên) rồi mở hộp nhập.
  Future<void> _editActual(BuildContext context) async {
    final s = context.read<AppState>();
    try {
      if (memberId == null && r['actual_detail'] != null) {
        await editRemainingActual(context, r['actual_detail']);
        return;
      }
      final plan = await s.api.get(
        s.api.f('remaining/plan'),
        query: {'year': s.year, 'month': s.monthNo, 'member_id': ?memberId},
      );
      if (context.mounted) await editRemainingActual(context, plan['actual'], memberId: memberId);
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  /// Đang lọc theo một thành viên: Còn lại cộng dồn của người đó (cùng công thức với cả nhà).
  final bool scoped;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    const white70 = Color(0xE6FFFFFF);
    final diff = toNum(r['difference']);
    // Lọc theo thành viên mà người đó không có kế hoạch nào → chỉ hiện số thực tế.
    final hasPlan = r['planned'] != null;
    final style = context.select<AppState, String>((s) => s.heroStyle);
    final image = context.select<AppState, Uint8List?>((s) => s.heroImage);
    final overlay = context.select<AppState, double>((s) => s.heroOverlay);
    final align = context.select<AppState, Alignment>((s) => Alignment(s.heroAlignX, s.heroAlignY));
    final zoom = context.select<AppState, double>((s) => s.heroZoom);
    final photo = style == 'image' && image != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          boxShadow: [BoxShadow(color: cs.primary.withValues(alpha: .28), blurRadius: 24, offset: const Offset(0, 10))],
        ),
        child: Material(
          borderRadius: BorderRadius.circular(28),
          clipBehavior: Clip.antiAlias,
          color: Colors.transparent,
          // Nền (chuyển màu / hoa văn / ảnh + lớp phủ) chọn ở Cài đặt › Giao diện.
          child: Stack(
            children: [
              Positioned.fill(
                child: HeroBackground(
                  style: style,
                  color: cs.primary,
                  image: image,
                  overlay: overlay,
                  alignment: align,
                  zoom: zoom,
                ),
              ),
              Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: editActual ? () => _editActual(context) : null,
                  child: Stack(
                    children: [
                      // Đốm sáng mềm phía sau: tạo chiều sâu cho lớp kính của các viên số liệu (ảnh nền thì bỏ).
                      if (!photo) Positioned(right: -40, top: -50, child: _glow(170, .22)),
                      if (!photo) Positioned(left: -30, bottom: -70, child: _glow(150, .12)),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.savings_rounded, color: white70, size: 18),
                                SizedBox(width: 8),
                                Text(
                                  'Còn lại thực tế',
                                  style: TextStyle(color: white70, fontWeight: FontWeight.w600, fontSize: 15),
                                ),
                                if (editActual) ...[
                                  const Spacer(),
                                  IconButton(
                                    tooltip: 'Nhập Còn lại thực tế',
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                    style: IconButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: .18)),
                                    icon: const Icon(Icons.edit_rounded, color: Colors.white, size: 18),
                                    onPressed: () => _editActual(context),
                                  ),
                                ],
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
                                  fontSize: 38,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -1.2,
                                  height: 1.15,
                                ),
                              ),
                            ),
                            if (hasPlan) const SizedBox(height: 14),
                            if (hasPlan)
                              Row(
                                children: [
                                  Expanded(
                                    // Bấm để sửa kế hoạch Còn lại cuối tháng (phản ánh vào kế hoạch các tháng sau).
                                    child: GestureDetector(
                                      onTap: readOnly
                                          ? null
                                          : () async {
                                              final s = context.read<AppState>();
                                              try {
                                                final plan = await s.api.get(
                                                  s.api.f('remaining/plan'),
                                                  query: {'year': s.year, 'month': s.monthNo},
                                                );
                                                if (context.mounted) await editRemainingPlan(context, plan);
                                              } catch (e) {
                                                if (context.mounted) showError(context, e);
                                              }
                                            },
                                      child: _pill(
                                        Icons.flag_rounded,
                                        'Kế hoạch',
                                        editable: !readOnly,
                                        money(r['planned'], symbol: false),
                                      ),
                                    ),
                                  ),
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
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _glow(double size, double alpha) => IgnorePointer(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            Colors.white.withValues(alpha: alpha),
            Colors.white.withValues(alpha: 0),
          ],
        ),
      ),
    ),
  );

  /// Viên kính nhỏ trên thẻ chính (nền trong suốt + viền sáng).
  Widget _pill(IconData icon, String label, String value, {bool editable = false}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.white.withValues(alpha: .24), Colors.white.withValues(alpha: .12)],
      ),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: Colors.white.withValues(alpha: .28), width: .8),
    ),
    child: Row(
      children: [
        Icon(editable ? Icons.edit_rounded : icon, color: Colors.white, size: 17),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 11)),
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
    // planned = null: không có kế hoạch (lọc theo thành viên) → chỉ hiện thực tế.
    final hasPlan = data['planned'] != null;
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
                  fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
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
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconBubble(icon, color: color, size: 28, filled: true),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                    ),
                  ),
                  if (onTap != null) Icon(Icons.edit_rounded, size: 15, color: cs.outline),
                  if (hint != null) ...[const SizedBox(width: 4), HintButton(label, hint!)],
                ],
              ),
              const SizedBox(height: 10),
              // Thực tế: con số chính, lớn nhất.
              Text('Thực tế', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  money(a, symbol: false),
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, letterSpacing: -.5, color: color),
                ),
              ),
              if (hasPlan && p > 0) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: (a / p).clamp(0, 1).toDouble(),
                  minHeight: 5,
                  color: overIsBad && a > p ? AppColors.expense : color,
                ),
              ],
              if (hasPlan) ...[
                const SizedBox(height: 4),
                line('Kế hoạch', money(p, symbol: false)),
                line('Chênh lệch', '${diff > 0 ? '+' : ''}${money(diff, symbol: false)}', c: diffColor),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Tiêu đề khối lớn trên Tổng quan (Cần chú ý, Phân tích, Năm …).
class _BlockTitle extends StatelessWidget {
  const _BlockTitle(this.text, this.icon, {this.color});

  final String text;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 26, 20, 2),
      child: Row(
        children: [
          Icon(icon, size: 22, color: c),
          const SizedBox(width: 8),
          Text(text, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -.5)),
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
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      trailing: Text(
        money(total),
        style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.warning),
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

/// 10 giao dịch nhập gần nhất (theo thời điểm tạo).
class _Recent extends StatelessWidget {
  const _Recent(this.items);

  final List items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return SectionCard(
      title: 'Giao dịch gần đây',
      icon: Icons.history_rounded,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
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
        SectionHeader(
          'Sắp đến hạn',
          icon: Icons.event_rounded,
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
          trailing: Text(
            money(data['total']),
            style: const TextStyle(color: AppColors.expense, fontWeight: FontWeight.w700),
          ),
        ),
        SizedBox(
          height: 132,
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

/// Thực tế theo danh mục trong tháng: Chi / Thu, tỷ trọng từng danh mục (tổng khớp thẻ Thu / Chi).
class _ByCategory extends StatefulWidget {
  const _ByCategory(this.data, {required this.month});

  final dynamic data;
  final int month;

  @override
  State<_ByCategory> createState() => _ByCategoryState();
}

class _ByCategoryState extends State<_ByCategory> {
  String _kind = 'expense';
  bool _all = false;

  static const _top = 8;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final s = context.watch<AppState>();
    final raw = widget.data[_kind] ?? {'items': [], 'total': 0};
    var d = raw;
    var items = List.from(raw['items'] ?? []);
    // Tùy chọn: bỏ "Chênh lệch", "Chuyển tiền" → tính lại tổng và tỷ lệ.
    if (s.hideInternalStats) {
      items = items.where((i) => !s.excludedFromStats(i['name'])).toList();
      final total = items.fold<double>(0, (a, i) => a + toNum(i['amount']));
      items = [
        for (final i in items) {...i, 'share': total > 0 ? (toNum(i['amount']) / total * 1000).round() / 10 : 0},
      ];
      d = {...raw, 'total': total, 'items': items};
    }
    final shown = _all ? items : items.take(_top).toList();
    final color = _kind == 'income' ? AppColors.income : AppColors.expense;
    return SectionCard(
      title: 'Theo danh mục · tháng ${widget.month}',
      icon: Icons.donut_large_rounded,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SegmentedButton<String>(
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'expense', label: Text('Chi')),
                  ButtonSegment(value: 'income', label: Text('Thu')),
                ],
                selected: {_kind},
                onSelectionChanged: (v) => setState(() {
                  _kind = v.first;
                  _all = false;
                }),
              ),
              const Spacer(),
              Text(
                money(d['total']),
                style: TextStyle(fontWeight: FontWeight.w800, color: color),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                _kind == 'income' ? 'Chưa có khoản thu trong tháng.' : 'Chưa có khoản chi trong tháng.',
                textAlign: TextAlign.center,
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
            ),
          for (final i in shown)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  IconBubble(
                    i['category_id'] == null ? Icons.percent_rounded : categoryIcon(i['name'], type: _kind),
                    color: colorFor(i['name']),
                    size: 34,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                i['name'] ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                            ),
                            Text(
                              money(i['amount'], symbol: false),
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: (toNum(i['share']) / 100).clamp(0, 1).toDouble(),
                                  minHeight: 6,
                                  color: colorFor(i['name']),
                                  backgroundColor: cs.surfaceContainerHighest,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 44,
                              child: Text(
                                '${toNum(i['share']).toStringAsFixed(1)}%',
                                textAlign: TextAlign.right,
                                style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          if (items.length > _top)
            TextButton(
              onPressed: () => setState(() => _all = !_all),
              child: Text(_all ? 'Thu gọn' : 'Xem thêm ${items.length - _top} danh mục'),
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
