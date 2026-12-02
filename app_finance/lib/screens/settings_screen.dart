import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    void open(Widget w) => Navigator.push(context, MaterialPageRoute(builder: (_) => w));
    return Scaffold(
      appBar: AppBar(title: const Text('Khác')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.home),
            title: Text(s.family?['name'] ?? ''),
            subtitle: const Text('Gia đình hiện tại'),
            trailing: TextButton(onPressed: s.clearFamily, child: const Text('Đổi')),
          ),
          ListTile(
            leading: const Icon(Icons.event_repeat),
            title: const Text('Ngày bắt đầu tháng tài chính'),
            subtitle: Text(
              s.monthStartDay == 1
                  ? 'Ngày 1 (theo tháng dương lịch)'
                  : s.monthStartDay <= 29
                  ? 'Ngày ${s.monthStartDay} · VD tháng 1 = ${s.monthStartDay}/01 → ${s.monthStartDay - 1}/02'
                  : 'Ngày ${s.monthStartDay} (tháng ngắn hơn bắt đầu từ ngày cuối tháng)',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _editStartDay(context, s),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.bar_chart),
            title: const Text('Báo cáo tháng/năm'),
            onTap: () => open(const ReportScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.category),
            title: const Text('Danh mục thu/chi'),
            onTap: () => open(const CategoriesScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.group),
            title: const Text('Thành viên gia đình'),
            onTap: () => open(const MembersScreen()),
          ),
          const Divider(),
          ListTile(leading: const Icon(Icons.dns), title: const Text('Máy chủ API'), subtitle: Text(s.api.baseUrl)),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Đăng xuất'),
            onTap: () async {
              if (await confirm(context, 'Đăng xuất?', 'Bạn sẽ cần đăng nhập lại.')) s.logout();
            },
          ),
        ],
      ),
    );
  }
}

Future<void> _editStartDay(BuildContext context, AppState s) async {
  if (!['owner', 'admin'].contains(s.family?['role'])) {
    showError(context, 'Chỉ chủ hộ/quản trị được thay đổi thiết lập này.');
    return;
  }
  var day = s.monthStartDay;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: const Text('Ngày bắt đầu tháng'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<int>(
              initialValue: day,
              decoration: const InputDecoration(labelText: 'Bắt đầu từ ngày'),
              menuMaxHeight: 320,
              items: [for (var d = 1; d <= 31; d++) DropdownMenuItem(value: d, child: Text('Ngày $d'))],
              onChanged: (v) => set(() => day = v!),
            ),
            const SizedBox(height: 8),
            Text(
              day == 1
                  ? 'Tháng 1 = 01/01 → 31/01 (theo tháng dương lịch).'
                  : day <= 29
                  ? 'Tháng 1 = $day/01 → ${day - 1}/02. Tháng được đặt tên theo tháng bắt đầu.'
                  : 'Tháng 1 bắt đầu $day/01, kết thúc trước ngày bắt đầu tháng 2. Tháng được đặt tên theo tháng bắt đầu.',
            ),
            const InfoNote(
              'Áp dụng cho thu chi, ngân sách, còn lại, dòng tiền và báo cáo của cả gia đình, kể cả dữ liệu cũ. '
              'Ngày chốt sao kê thẻ và lịch trả nợ vay không bị ảnh hưởng. '
              'Tháng có ít ngày hơn sẽ bắt đầu từ ngày cuối tháng.',
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Lưu')),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  try {
    await s.updateFamily({'month_start_day': day});
    if (context.mounted) showOk(context, 'Đã cập nhật ngày bắt đầu tháng');
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

class CategoriesScreen extends StatelessWidget {
  const CategoriesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Danh mục'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Chi'),
              Tab(text: 'Thu'),
            ],
          ),
        ),
        body: AsyncView(
          watchMonth: false,
          load: () => s.api.get(s.api.f('categories'), query: {'include_hidden': 1}),
          builder: (context, data, reload) {
            final all = List.from(data);
            Widget tab(String type) => ListView(
              children: [
                for (final c in all.where((c) => c['type'] == type))
                  ListTile(
                    title: Text(
                      c['name'],
                      style: TextStyle(color: c['is_hidden'] == true ? Theme.of(context).colorScheme.outline : null),
                    ),
                    subtitle: c['is_hidden'] == true ? const Text('Đã ẩn') : null,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(icon: const Icon(Icons.edit, size: 20), onPressed: () => _rename(context, c)),
                        IconButton(
                          tooltip: c['is_hidden'] == true ? 'Hiện' : 'Ẩn',
                          icon: Icon(c['is_hidden'] == true ? Icons.visibility : Icons.visibility_off, size: 20),
                          onPressed: () => runAction(
                            context,
                            () => s.api.put(s.api.f('categories/${c['id']}'), {'is_hidden': !(c['is_hidden'] == true)}),
                          ),
                        ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('Thêm danh mục'),
                    onPressed: () => _add(context, type),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: InfoNote('Danh mục đã có giao dịch không thể xóa, chỉ có thể ẩn.'),
                ),
              ],
            );
            return TabBarView(children: [tab('expense'), tab('income')]);
          },
        ),
      ),
    );
  }

  Future<String?> _ask(BuildContext context, String title, [String initial = '']) {
    final ctrl = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Tên'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: const Text('Lưu')),
        ],
      ),
    );
  }

  Future<void> _add(BuildContext context, String type) async {
    final s = context.read<AppState>();
    final name = await _ask(context, 'Danh mục mới');
    if (name == null || name.isEmpty || !context.mounted) return;
    await runAction(context, () => s.api.post(s.api.f('categories'), {'type': type, 'name': name}));
  }

  Future<void> _rename(BuildContext context, dynamic c) async {
    final s = context.read<AppState>();
    final name = await _ask(context, 'Đổi tên danh mục', c['name']);
    if (name == null || name.isEmpty || !context.mounted) return;
    await runAction(context, () => s.api.put(s.api.f('categories/${c['id']}'), {'name': name}));
  }
}

class MembersScreen extends StatelessWidget {
  const MembersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('Thành viên')),
      body: AsyncView(
        watchMonth: false,
        load: () => s.api.get(s.api.f('')),
        builder: (context, f, reload) {
          final isAdmin = ['owner', 'admin'].contains(f['role']);
          const roles = {'owner': 'Chủ hộ', 'admin': 'Quản trị', 'member': 'Thành viên'};
          return ListView(
            children: [
              for (final m in List.from(f['members']))
                ListTile(
                  leading: CircleAvatar(
                    child: Text((m['name'] as String).isNotEmpty ? m['name'][0].toUpperCase() : '?'),
                  ),
                  title: Text(m['name']),
                  subtitle: Text('${m['email']} · ${roles[m['pivot']['role']]}'),
                  trailing: isAdmin && m['pivot']['role'] != 'owner'
                      ? IconButton(
                          icon: const Icon(Icons.person_remove),
                          onPressed: () async {
                            final ok = await confirm(
                              context,
                              'Xóa thành viên?',
                              '${m['name']} sẽ không còn truy cập dữ liệu gia đình.',
                            );
                            if (!ok) return;
                            if (!context.mounted) return;
                            await runAction(context, () => s.api.delete(s.api.f('members/${m['id']}')));
                          },
                        )
                      : null,
                ),
              if (isAdmin)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.person_add),
                    label: const Text('Thêm thành viên'),
                    onPressed: () async {
                      final ctrl = TextEditingController();
                      final email = await showDialog<String>(
                        context: context,
                        builder: (c) => AlertDialog(
                          title: const Text('Thêm thành viên'),
                          content: TextField(
                            controller: ctrl,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(labelText: 'Email người dùng đã đăng ký'),
                          ),
                          actions: [
                            FilledButton(
                              onPressed: () => Navigator.pop(c, ctrl.text.trim()),
                              child: const Text('Thêm'),
                            ),
                          ],
                        ),
                      );
                      if (email == null || email.isEmpty || !context.mounted) return;
                      await runAction(
                        context,
                        () => s.api.post(s.api.f('members'), {'email': email}),
                        success: 'Đã thêm thành viên',
                      );
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key});

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  bool _yearly = false;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Báo cáo'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(96),
          child: Column(
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Tháng')),
                  ButtonSegment(value: true, label: Text('Năm')),
                ],
                selected: {_yearly},
                onSelectionChanged: (v) => setState(() => _yearly = v.first),
              ),
              const MonthSelector(),
            ],
          ),
        ),
      ),
      body: AsyncView(
        key: ValueKey(_yearly),
        load: () => s.api.get(s.api.f('reports/period'), query: {'year': s.year, if (!_yearly) 'month': s.monthNo}),
        builder: (context, r, reload) => ListView(
          children: [
            SectionCard(
              title: _yearly ? 'Năm ${s.year}' : 'Tháng ${s.monthNo}/${s.year}',
              child: Column(
                children: [
                  KV('Thu nhập', money(r['income']), color: const Color(0xFF2E7D32)),
                  KV('Chi phí tiêu dùng', money(r['consumption_expense'])),
                  KV('Chi phí tài chính (lãi, phí)', money(r['financial_expense'])),
                  const Divider(),
                  KV('Trả nợ gốc', money(r['loan_principal_paid'])),
                  KV('Thanh toán thẻ tín dụng', money(r['card_payments'])),
                  Text(
                    'Trả nợ gốc và thanh toán thẻ là dòng tiền trả nợ, không phải chi phí.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const Divider(),
                  KV('Dòng tiền vào', money(r['cash_flow']['inflow'])),
                  KV('Dòng tiền ra', money(r['cash_flow']['outflow'])),
                  KV(
                    'Dòng tiền thuần',
                    money(r['cash_flow']['net']),
                    bold: true,
                    color: moneyColor(context, toNum(r['cash_flow']['net'])),
                  ),
                ],
              ),
            ),
            SectionCard(
              title: 'Chi theo danh mục',
              child: Column(
                children: [
                  if (List.from(r['expense_by_category']).isEmpty) const EmptyState('Không có dữ liệu.'),
                  for (final c in List.from(r['expense_by_category'])) KV(c['name'], money(c['total'])),
                ],
              ),
            ),
            if (r['monthly'] != null)
              SectionCard(
                title: 'Theo tháng',
                child: Column(
                  children: [
                    for (final m in List.from(r['monthly']))
                      KV('Tháng ${m['month']}', 'Thu ${moneyShort(m['income'])} · Chi ${moneyShort(m['expense'])}'),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
