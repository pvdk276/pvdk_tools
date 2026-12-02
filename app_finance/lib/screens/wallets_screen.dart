import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import 'account_detail_screen.dart';
import 'asset_screens.dart';
import 'card_detail_screen.dart';
import 'card_form_screen.dart';
import 'loan_detail_screen.dart';
import 'loan_form_screen.dart';

class WalletsScreen extends StatelessWidget {
  const WalletsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Ví & Nợ'),
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Tài khoản'),
              Tab(text: 'Thẻ tín dụng'),
              Tab(text: 'Khoản vay'),
              Tab(text: 'Tài sản'),
            ],
          ),
        ),
        body: TabBarView(children: [_AccountsTab(s), _CardsTab(s), _LoansTab(s), const AssetsTab()]),
      ),
    );
  }
}

class _AccountsTab extends StatelessWidget {
  const _AccountsTab(this.s);

  final AppState s;

  @override
  Widget build(BuildContext context) {
    return AsyncView(
      watchMonth: false,
      load: () => s.api.get(s.api.f('accounts'), query: {'include_inactive': 1}),
      builder: (context, data, reload) {
        final list = List.from(data);
        final total = list
            .where((a) => a['status'] == 'active')
            .fold<double>(0, (t, a) => t + toNum(a['current_balance']));
        return ListView(
          children: [
            SectionCard(child: KV('Tổng số dư', money(total), bold: true)),
            for (final a in list)
              ListTile(
                leading: Icon(
                  a['type'] == 'cash'
                      ? Icons.payments
                      : a['type'] == 'bank'
                      ? Icons.account_balance
                      : Icons.phone_iphone,
                ),
                title: Text(a['name']),
                subtitle: Text('${accountTypeLabels[a['type']]}${a['status'] != 'active' ? ' · Ngừng sử dụng' : ''}'),
                trailing: Text(money(a['current_balance']), style: const TextStyle(fontWeight: FontWeight.w600)),
                onTap: () =>
                    Navigator.push(context, MaterialPageRoute(builder: (_) => AccountDetailScreen(id: a['id']))),
              ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Thêm tài khoản tiền'),
                onPressed: () => showAccountForm(context),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _CardsTab extends StatelessWidget {
  const _CardsTab(this.s);

  final AppState s;

  @override
  Widget build(BuildContext context) {
    return AsyncView(
      watchMonth: false,
      load: () => s.api.get(s.api.f('credit-cards'), query: {'include_inactive': 1}),
      builder: (context, data, reload) {
        final list = List.from(data);
        return ListView(
          children: [
            for (final c in list)
              Card(
                margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                child: InkWell(
                  onTap: () =>
                      Navigator.push(context, MaterialPageRoute(builder: (_) => CardDetailScreen(id: c['id']))),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.credit_card),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${c['card_name']} · ${c['bank_name']}',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            if (c['last_four_digits'] != null) Text('•••• ${c['last_four_digits']}'),
                          ],
                        ),
                        const SizedBox(height: 8),
                        LinearProgressIndicator(
                          value: toNum(c['credit_limit']) > 0
                              ? (toNum(c['current_debt']) / toNum(c['credit_limit'])).clamp(0, 1).toDouble()
                              : 0,
                          minHeight: 6,
                          borderRadius: BorderRadius.circular(3),
                        ),
                        const SizedBox(height: 6),
                        KV('Dư nợ hiện tại', money(c['current_debt']), bold: true),
                        KV('Hạn mức còn lại', money(c['available_limit'])),
                        if (c['latest_statement'] != null && toNum(c['latest_statement']['remaining_amount']) > 0)
                          KV(
                            'Sao kê cần trả (hạn ${dateVn(c['latest_statement']['due_date'])})',
                            money(c['latest_statement']['remaining_amount']),
                            color: Theme.of(context).colorScheme.error,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            if (list.isEmpty) const EmptyState('Chưa có thẻ tín dụng.', icon: Icons.credit_card_off),
            Padding(
              padding: const EdgeInsets.all(12),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Thêm thẻ tín dụng'),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CardFormScreen())),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _LoansTab extends StatelessWidget {
  const _LoansTab(this.s);

  final AppState s;

  @override
  Widget build(BuildContext context) {
    return AsyncView(
      watchMonth: false,
      load: () => s.api.get(s.api.f('loans')),
      builder: (context, data, reload) {
        final list = List.from(data);
        return ListView(
          children: [
            for (final l in list)
              Card(
                margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                child: InkWell(
                  onTap: () =>
                      Navigator.push(context, MaterialPageRoute(builder: (_) => LoanDetailScreen(id: l['id']))),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.house),
                            const SizedBox(width: 8),
                            Expanded(child: Text(l['name'], style: Theme.of(context).textTheme.titleMedium)),
                            Chip(
                              label: Text(loanStatusLabels[l['status']] ?? l['status']),
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ),
                        KV('Ngân hàng', l['lender']),
                        KV('Dư nợ gốc', money(l['outstanding_principal']), bold: true),
                        KV('Lãi suất', '${toNum(l['annual_interest_rate'])}%/năm'),
                        if (l['next_due'] != null)
                          KV('Kỳ tới (${dateVn(l['next_due']['due_date'])})', money(l['next_due']['remaining_due'])),
                        if (l['projected_end_date'] != null) KV('Kết thúc dự kiến', dateVn(l['projected_end_date'])),
                      ],
                    ),
                  ),
                ),
              ),
            if (list.isEmpty) const EmptyState('Chưa có khoản vay.', icon: Icons.house_outlined),
            Padding(
              padding: const EdgeInsets.all(12),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Thêm khoản vay'),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LoanFormScreen())),
              ),
            ),
          ],
        );
      },
    );
  }
}
