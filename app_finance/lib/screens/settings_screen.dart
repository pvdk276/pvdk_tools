import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import '../widgets/ai_guide.dart';
import '../widgets/app_lock.dart';
import '../widgets/common.dart';
import '../widgets/responsive.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final cs = Theme.of(context).colorScheme;
    void open(Widget w) => Navigator.push(context, MaterialPageRoute(builder: (_) => w));
    final roles = {'owner': 'Chủ hộ', 'admin': 'Quản trị', 'member': 'Thành viên'};
    return Scaffold(
      appBar: AppBar(title: const Text('Khác')),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 120),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      IconBubble(Icons.home_rounded, size: 56, filled: true, color: cs.primary),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.family?['name'] ?? '',
                              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -.4),
                            ),
                            const SizedBox(height: 2),
                            IconText(
                              Icons.verified_user_rounded,
                              roles[s.family?['role']] ?? '',
                              color: cs.onSurfaceVariant,
                              size: 13,
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: s.clearFamily,
                        icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                        label: const Text('Đổi'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            _group(context, title: 'Gia đình', [
              // Thành viên: chỉ xem thành viên và ngày bắt đầu tháng.
              if (!s.isMember) ...[
                _tile(
                  Icons.rocket_launch_rounded,
                  const Color(0xFFEC4899),
                  'Thiết lập nhanh cùng trợ lý',
                  'Trả lời vài câu để tạo kế hoạch tháng',
                  () => showOnboarding(context),
                ),
                _tile(
                  Icons.bar_chart_rounded,
                  const Color(0xFF3B82F6),
                  'Báo cáo',
                  null,
                  () => open(const ReportScreen()),
                ),
                _tile(
                  Icons.category_rounded,
                  const Color(0xFFF59E0B),
                  'Danh mục',
                  null,
                  () => open(const CategoriesScreen()),
                ),
              ],
              _tile(
                Icons.group_rounded,
                const Color(0xFF10B981),
                'Thành viên',
                null,
                () => open(const MembersScreen()),
              ),
              _tile(
                Icons.event_repeat_rounded,
                const Color(0xFF8B5CF6),
                'Ngày bắt đầu tháng tài chính',
                'Ngày ${s.monthStartDay}',
                s.isMember ? null : () => _editStartDay(context, s),
              ),
            ]),
            _group(context, title: 'Ứng dụng', [
              _tile(
                s.passcodeOn ? Icons.lock_rounded : Icons.lock_open_rounded,
                const Color(0xFF0EA5E9),
                'Khóa ứng dụng bằng mã',
                s.passcodeOn ? 'Đang bật · ${AppState.lockAfterOptions[s.lockAfter] ?? ''}' : 'Đang tắt',
                () => open(const AppLockSettingsScreen()),
              ),
              _tile(
                Icons.palette_rounded,
                cs.primary,
                'Giao diện',
                '${themeSeeds.firstWhere((t) => t.$2.toARGB32() == (s.themeColor ?? AppColors.seed.toARGB32()), orElse: () => themeSeeds.first).$1} · '
                    '${const {'light': 'Sáng', 'dark': 'Tối'}[s.themeMode] ?? 'Theo máy'}',
                () => showThemePicker(context),
              ),
              SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                secondary: const IconBubble(
                  Icons.auto_awesome_rounded,
                  color: Color(0xFFAF52DE),
                  size: 32,
                  filled: true,
                ),
                title: const Text('Trợ lý AI'),
                subtitle: Text(
                  !s.aiEnabled
                      ? 'Đang tắt · ẩn trợ lý, gợi ý và quét hóa đơn'
                      : switch (s.aiOnline) {
                          true => 'Đã kết nối máy chủ AI',
                          false => 'Không kết nối được máy chủ AI · trợ lý tạm ẩn',
                          null => 'Đang kiểm tra kết nối…',
                        },
                  style: const TextStyle(fontSize: 12.5),
                ),
                value: s.aiEnabled,
                onChanged: s.setAiEnabled,
              ),
              SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                secondary: const IconBubble(
                  Icons.filter_alt_off_rounded,
                  color: Color(0xFF8E8E93),
                  size: 32,
                  filled: true,
                ),
                title: const Text('Bỏ Chênh lệch, Chuyển tiền khỏi thống kê'),
                subtitle: const Text(
                  'Thẻ "Theo danh mục" và tổng Thu/Chi ở màn Giao dịch',
                  style: TextStyle(fontSize: 12.5),
                ),
                value: s.hideInternalStats,
                onChanged: s.setHideInternalStats,
              ),
            ]),
            _group(context, title: 'Tài khoản', [
              _tile(Icons.dns_rounded, cs.outline, 'Máy chủ', s.api.baseUrl, null),
              _tile(Icons.logout_rounded, AppColors.expense, 'Đăng xuất', null, () async {
                if (await confirm(context, 'Đăng xuất?', 'Bạn sẽ cần đăng nhập lại.')) s.logout();
              }),
            ]),
            // Thao tác nguy hiểm để cuối cùng, tách riêng.
            if (s.family?['role'] == 'owner')
              _group(context, [
                _tile(
                  Icons.delete_forever_rounded,
                  AppColors.expense,
                  'Xóa gia đình',
                  null,
                  () => _deleteFamily(context, s),
                ),
              ]),
          ],
        ),
      ),
    );
  }

  /// Nhóm kiểu Cài đặt iOS: tiêu đề nhỏ phía trên, các dòng nằm chung một thẻ, ngăn cách bằng đường mảnh.
  Widget _group(BuildContext context, List<Widget> tiles, {String? title}) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
            child: Text(
              title.toUpperCase(),
              style: TextStyle(
                fontSize: 12.5,
                letterSpacing: .2,
                fontWeight: FontWeight.w500,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        Card(
          child: Column(
            children: [
              for (var i = 0; i < tiles.length; i++) ...[if (i > 0) const Divider(indent: 60), tiles[i]],
            ],
          ),
        ),
      ],
    ),
  );

  Widget _tile(IconData icon, Color color, String title, String? value, VoidCallback? onTap) => Builder(
    builder: (context) {
      final cs = Theme.of(context).colorScheme;
      return ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14),
        minVerticalPadding: 12,
        leading: IconBubble(icon, color: color, size: 32, filled: true),
        title: Text(title),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (value != null)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: Text(
                  value,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, color: cs.onSurfaceVariant),
                ),
              ),
            if (onTap != null) Icon(Icons.chevron_right_rounded, color: cs.outline.withValues(alpha: .7)),
          ],
        ),
        onTap: onTap,
      );
    },
  );
}

/// Xóa gia đình (chủ hộ): nhập lại đúng tên gia đình để xác nhận.
Future<void> _deleteFamily(BuildContext context, AppState s) async {
  final name = (s.family?['name'] ?? '').toString();
  final ctrl = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AppDialog(
        icon: const Icon(Icons.warning_amber_rounded, color: AppColors.expense),
        title: const Text('Xóa gia đình?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Toàn bộ dữ liệu của "$name" (giao dịch, kế hoạch, ví, thẻ, khoản vay, tài sản) '
              'sẽ không còn truy cập được với mọi thành viên. Không thể hoàn tác.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              onChanged: (_) => set(() {}),
              decoration: InputDecoration(labelText: 'Nhập "$name" để xác nhận'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.expense),
            onPressed: ctrl.text.trim() == name.trim() ? () => Navigator.pop(c, true) : null,
            child: const Text('Xóa'),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  try {
    await s.deleteFamily(ctrl.text.trim());
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

/// Xem trước khi đổi ngày bắt đầu: tháng hiện tại giữ nguyên, tháng sau nối sang ngày mới.
String _startDayChangeNote(AppState s, int day) {
  String d(DateTime v) => '${v.day.toString().padLeft(2, '0')}/${v.month.toString().padLeft(2, '0')}';
  final cur = s.currentPeriod;
  final next = DateTime(cur.year, cur.month + 1);
  final after = DateTime(cur.year, cur.month + 2);
  final nextStart = s.periodStart(next.year, next.month);
  final days = DateTime(after.year, after.month + 1, 0).day;
  final afterStart = DateTime(after.year, after.month, day.clamp(1, days));
  return 'Tháng cũ và tháng ${cur.month} giữ nguyên. '
      'Tháng ${next.month}: ${d(nextStart)} – ${d(afterStart.subtract(const Duration(days: 1)))}, '
      'từ tháng ${after.month} bắt đầu ngày $day.';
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
      builder: (c, set) => AppDialog(
        title: const Text('Ngày bắt đầu tháng tài chính'),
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
                  ? 'Tháng 1 = 01/01 – 31/01 (theo tháng dương lịch).'
                  : day <= 29
                  ? 'Tháng tài chính 1 = $day/01 – ${day - 1}/02. Tháng được đặt tên theo tháng bắt đầu.'
                  : 'Tháng tài chính 1 bắt đầu $day/01, kết thúc trước ngày bắt đầu tháng 2. Tháng được đặt tên theo tháng bắt đầu.',
            ),
            if (day != s.monthStartDay) InfoNote(_startDayChangeNote(s, day)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Lưu')),
        ],
      ),
    ),
  );
  if (ok != true || day == s.monthStartDay || !context.mounted) return;
  try {
    await s.updateFamily({'month_start_day': day});
    if (context.mounted) showOk(context, 'Đã cập nhật ngày bắt đầu tháng tài chính');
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
        body: ContentWidth(
          child: AsyncView(
            watchMonth: false,
            load: () => s.api.get(s.api.f('categories'), query: {'include_hidden': 1}),
            builder: (context, data, reload) {
              final all = List.from(data);
              Widget tab(String type) => _CategoryTab(
                key: ValueKey('$type:${all.length}'),
                type: type,
                items: all.where((c) => c['type'] == type).toList(),
                onAdd: () => _add(context, type),
                onRename: (c) => _rename(context, c),
              );
              return TabBarView(children: [tab('expense'), tab('income')]);
            },
          ),
        ),
      ),
    );
  }

  Future<String?> _ask(BuildContext context, String title, [String initial = '']) {
    final ctrl = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (c) => AppDialog(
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

/// Mục "Khác" luôn nằm cuối danh sách (khớp với thứ tự máy chủ trả về).
const _otherNames = ['khác', 'thu khác', 'chi khác'];

bool _isOther(dynamic c) => _otherNames.contains((c['name'] ?? '').toString().trim().toLowerCase());

/// Danh mục một loại: kéo ⠿ để sắp xếp; mục "Khác" ghim cố định ở cuối.
class _CategoryTab extends StatefulWidget {
  const _CategoryTab({super.key, required this.type, required this.items, required this.onAdd, required this.onRename});

  final String type;
  final List items;
  final VoidCallback onAdd;
  final void Function(dynamic c) onRename;

  @override
  State<_CategoryTab> createState() => _CategoryTabState();
}

class _CategoryTabState extends State<_CategoryTab> {
  late List _items = widget.items.where((c) => !_isOther(c)).toList();
  late List _others = widget.items.where(_isOther).toList();

  @override
  void didUpdateWidget(_CategoryTab old) {
    super.didUpdateWidget(old);
    _items = widget.items.where((c) => !_isOther(c)).toList();
    _others = widget.items.where(_isOther).toList();
  }

  Future<void> _reorder(int from, int to) async {
    setState(() => _items.insert(to, _items.removeAt(from)));
    final s = context.read<AppState>();
    await runAction(
      context,
      () => s.api.post(s.api.f('categories/reorder'), {
        'type': widget.type,
        'ids': [
          for (final c in [..._items, ..._others]) c['id'],
        ],
      }),
    );
  }

  Widget _tile(BuildContext context, dynamic c, {int? index}) {
    final s = context.read<AppState>();
    final hidden = c['is_hidden'] == true;
    return ListTile(
      key: ValueKey(c['id']),
      leading: index != null
          ? ReorderableDragStartListener(index: index, child: const Icon(Icons.drag_indicator_rounded))
          : Tooltip(
              message: 'Mục "Khác" luôn nằm cuối',
              child: Icon(Icons.push_pin_outlined, color: Theme.of(context).colorScheme.outline),
            ),
      title: Text(c['name'], style: TextStyle(color: hidden ? Theme.of(context).colorScheme.outline : null)),
      subtitle: hidden ? const Text('Đã ẩn') : null,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(icon: const Icon(Icons.edit, size: 20), onPressed: () => widget.onRename(c)),
          IconButton(
            tooltip: hidden ? 'Hiện' : 'Ẩn',
            icon: Icon(hidden ? Icons.visibility : Icons.visibility_off, size: 20),
            onPressed: () =>
                runAction(context, () => s.api.put(s.api.f('categories/${c['id']}'), {'is_hidden': !hidden})),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      itemCount: _items.length,
      onReorderItem: _reorder,
      itemBuilder: (context, i) => _tile(context, _items[i], index: i),
      footer: Column(
        children: [
          for (final c in _others) _tile(context, c),
          Padding(
            padding: const EdgeInsets.all(12),
            child: OutlinedButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Thêm danh mục'),
              onPressed: widget.onAdd,
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: InfoNote(
              'Giữ biểu tượng ⠿ và kéo để sắp xếp. Mục "Khác" luôn nằm cuối. '
              'Danh mục đã có giao dịch không thể xóa, chỉ có thể ẩn.',
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class MembersScreen extends StatelessWidget {
  const MembersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('Thành viên')),
      body: ContentWidth(
        child: AsyncView(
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
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Chủ hộ: cho thành viên xem toàn bộ gia đình hay chỉ của mình.
                              if (f['role'] == 'owner' && m['pivot']['role'] == 'member')
                                Tooltip(
                                  message: 'Xem toàn bộ gia đình',
                                  child: Switch(
                                    value: m['pivot']['can_view_family'] != false && m['pivot']['can_view_family'] != 0,
                                    onChanged: (v) => runAction(
                                      context,
                                      () => s.api.put(s.api.f('members/${m['id']}'), {'can_view_family': v}),
                                      success: v
                                          ? '${m['name']} xem được toàn bộ gia đình'
                                          : '${m['name']} chỉ xem dữ liệu của mình',
                                    ),
                                  ),
                                ),
                              IconButton(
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
                              ),
                            ],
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
                          builder: (c) => AppDialog(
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
      body: ContentWidth(
        child: AsyncView(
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
      ),
    );
  }
}

/// Chọn màu theme và chế độ sáng/tối (lưu trên máy, áp dụng ngay).
Future<void> showThemePicker(BuildContext context) => showDialog<void>(
  context: context,
  builder: (c) {
    final s = c.watch<AppState>();
    final current = s.themeColor ?? AppColors.seed.toARGB32();
    return AppDialog(
      icon: const Icon(Icons.palette_rounded),
      title: const Text('Giao diện'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Màu chủ đạo', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final (name, color) in themeSeeds)
                Tooltip(
                  message: name,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => s.setTheme(color: color.toARGB32()),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: color.toARGB32() == current ? Theme.of(c).colorScheme.onSurface : Colors.transparent,
                          width: 3,
                        ),
                      ),
                      child: color.toARGB32() == current ? const Icon(Icons.check_rounded, color: Colors.white) : null,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          const Text('Chế độ', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'system', icon: Icon(Icons.brightness_auto_rounded), label: Text('Theo máy')),
                ButtonSegment(value: 'light', icon: Icon(Icons.light_mode_rounded), label: Text('Sáng')),
                ButtonSegment(value: 'dark', icon: Icon(Icons.dark_mode_rounded), label: Text('Tối')),
              ],
              selected: {s.themeMode},
              showSelectedIcon: false,
              onSelectionChanged: (v) => s.setTheme(mode: v.first),
            ),
          ),
        ],
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Xong'))],
    );
  },
);
