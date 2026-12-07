import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/format.dart';
import '../core/icons.dart';
import '../core/theme.dart';
import '../state/app_state.dart';

/// Tải dữ liệu bất đồng bộ, tự tải lại khi dữ liệu (revision) hoặc tháng đang chọn thay đổi.
class AsyncView extends StatefulWidget {
  const AsyncView({super.key, required this.load, required this.builder, this.watchMonth = true});

  final Future<dynamic> Function() load;
  final Widget Function(BuildContext context, dynamic data, Future<void> Function() reload) builder;
  final bool watchMonth;

  @override
  State<AsyncView> createState() => _AsyncViewState();
}

class _AsyncViewState extends State<AsyncView> {
  dynamic _data;
  Object? _error;
  bool _loading = true;
  String? _key;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.watch<AppState>();
    final key = '${s.revision}-${widget.watchMonth ? s.month : ''}-${s.api.familyId}';
    // Đang ẩn (tab khác đang mở): hoãn tải lại tới khi hiện lại — tránh mọi màn hình cùng gọi API sau mỗi thao tác.
    final visible = TickerMode.valuesOf(context).enabled;
    if (key != _key && (visible || _key == null)) {
      _key = key;
      _reload();
    }
  }

  Future<void> _reload() async {
    setState(() => _loading = _data == null);
    try {
      final d = await widget.load();
      if (!mounted) return;
      setState(() {
        _data = d;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null && _data == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconBubble(Icons.cloud_off_rounded, color: Theme.of(context).colorScheme.error, size: 64),
              const SizedBox(height: 16),
              Text(_error.toString(), textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton.tonalIcon(
                onPressed: _reload,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Thử lại'),
              ),
            ],
          ),
        ),
      );
    }
    return RefreshIndicator(onRefresh: _reload, child: widget.builder(context, _data, _reload));
  }
}

/// Icon thành viên: vòng tròn màu theo tên, hiển thị chữ cái đầu của tên.
class MemberAvatar extends StatelessWidget {
  const MemberAvatar(this.name, {super.key, this.size = 20, this.border = false});

  final String? name;
  final double size;

  /// Viền nền để nổi trên icon khác (dùng khi gắn góc).
  final bool border;

  static String initials(String? name) {
    final parts = (name ?? '').trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return parts.last.characters.first.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final isCommon = name == null;
    final c = isCommon ? Theme.of(context).colorScheme.outline : colorFor('member:$name');
    return Tooltip(
      message: name ?? 'Chung',
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: c,
          shape: BoxShape.circle,
          border: border ? Border.all(color: Theme.of(context).colorScheme.surface, width: 1.5) : null,
        ),
        child: isCommon
            ? Icon(Icons.groups_rounded, size: size * .62, color: Colors.white)
            : Text(
                initials(name),
                style: TextStyle(color: Colors.white, fontSize: size * .5, fontWeight: FontWeight.w800, height: 1),
              ),
      ),
    );
  }
}

/// Nút lọc thành viên (góc phải thanh tiêu đề), dùng chung cho Tổng quan, Kế hoạch, Ví & Nợ.
/// Gia đình chỉ có một người → ẩn.
class MemberFilterButton extends StatelessWidget {
  const MemberFilterButton({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final members = s.members;
    // Thành viên chỉ được xem của mình → không có bộ lọc.
    if (members.length < 2 || !s.canViewFamily) return const SizedBox.shrink();
    final current = s.memberFilter;
    final cs = Theme.of(context).colorScheme;
    // Mình đứng đầu danh sách.
    final sorted = [...members]..sort((a, b) => (a['id'] == s.myId ? 0 : 1).compareTo(b['id'] == s.myId ? 0 : 1));
    final selected = current == null
        ? null
        : members.cast<dynamic>().firstWhere((m) => m['id'] == current, orElse: () => null);
    return PopupMenuButton<int>(
      tooltip: 'Lọc theo thành viên',
      initialValue: current ?? 0,
      onSelected: (v) => s.setMemberFilter(v == 0 ? null : v),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 0,
          child: ListTile(
            leading: const MemberAvatar(null, size: 28),
            title: const Text('Cả nhà'),
            trailing: current == null ? Icon(Icons.check_rounded, color: cs.primary) : null,
          ),
        ),
        for (final m in sorted)
          PopupMenuItem(
            value: m['id'] as int,
            child: ListTile(
              leading: MemberAvatar(m['name'], size: 28),
              title: Text(m['id'] == s.myId ? 'Tôi (${m['name']})' : m['name'] ?? ''),
              trailing: current == m['id'] ? Icon(Icons.check_rounded, color: cs.primary) : null,
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Container(
          padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
          decoration: BoxDecoration(
            color: current != null ? cs.primary.withValues(alpha: .12) : cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              MemberAvatar(selected?['name'], size: 24),
              const SizedBox(width: 6),
              Text(
                current == null ? 'Cả nhà' : (s.memberName(current) ?? ''),
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: current != null ? cs.primary : null),
              ),
              const Icon(Icons.arrow_drop_down_rounded, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

/// Chọn thành viên phụ trách kế hoạch (null = chung). Gia đình chỉ có một người → ẩn.
class AssigneeField extends StatelessWidget {
  const AssigneeField({super.key, required this.value, required this.onChanged, this.label});

  final int? value;
  final ValueChanged<int?> onChanged;

  /// Nhãn khác "Giao cho" (vd "Người chuyển").
  final String? label;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final members = s.members;
    if (members.length < 2) return const SizedBox.shrink();
    return DropdownButtonFormField<int?>(
      initialValue: members.any((m) => m['id'] == value) ? value : null,
      isExpanded: true,
      decoration: InputDecoration(labelText: label ?? 'Giao cho', prefixIcon: const Icon(Icons.person_pin_rounded)),
      items: [
        const DropdownMenuItem<int?>(
          value: null,
          child: Row(children: [MemberAvatar(null, size: 22), SizedBox(width: 8), Text('Chung (cả nhà)')]),
        ),
        for (final m in members)
          DropdownMenuItem<int?>(
            value: m['id'] as int,
            child: Row(
              children: [
                MemberAvatar(m['name'], size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    m['id'] == s.myId ? 'Tôi (${m['name']})' : m['name'] ?? '',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

/// Avatar thành viên phụ trách (theo id); không giao / không tìm thấy → không hiển thị.
class AssigneeAvatar extends StatelessWidget {
  const AssigneeAvatar(this.id, {super.key, this.size = 18, this.border = false});

  final int? id;
  final double size;
  final bool border;

  @override
  Widget build(BuildContext context) {
    if (id == null) return const SizedBox.shrink();
    final s = context.read<AppState>();
    final m = s.members.cast<dynamic>().firstWhere((m) => m['id'] == id, orElse: () => null);
    if (m == null) return const SizedBox.shrink();
    return MemberAvatar(m['name'], size: size, border: border);
  }
}

/// Gắn avatar thành viên phụ trách ở góc dưới phải của icon.
class WithAssignee extends StatelessWidget {
  const WithAssignee(this.id, {super.key, required this.child});

  final int? id;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (id == null || !context.read<AppState>().members.any((m) => m['id'] == id)) return child;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(right: -4, bottom: -4, child: AssigneeAvatar(id, border: true)),
      ],
    );
  }
}

/// Tên kèm avatar thành viên phụ trách phía sau (thay cho chữ "Giao: …").
class NameWithAssignee extends StatelessWidget {
  const NameWithAssignee(this.text, {super.key, required this.assigneeId, this.style});

  final String text;
  final int? assigneeId;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Flexible(
          child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
        ),
        if (assigneeId != null) ...[const SizedBox(width: 6), AssigneeAvatar(assigneeId, size: 18)],
      ],
    );
  }
}

/// Popup dùng chung cho toàn app: rộng (tối đa 560, popup xác nhận 400), tiêu đề có icon bên trái.
class AppDialog extends StatelessWidget {
  const AppDialog({super.key, this.icon, this.title, this.content, this.actions, this.wide = true});

  final Widget? icon;
  final Widget? title;
  final Widget? content;
  final List<Widget>? actions;

  /// false: popup xác nhận / thông báo ngắn.
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final width = math.min(MediaQuery.sizeOf(context).width - 32, wide ? 560.0 : 400.0);
    final i = icon;
    final lead = switch (i) {
      Icon(icon: final d?) => IconBubble(d, color: i.color, size: 40),
      IconBubble() => IconBubble(i.icon, color: i.color, size: 40, filled: i.filled),
      _ => i,
    };
    final hasHeader = title != null || lead != null;
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      contentPadding: EdgeInsets.fromLTRB(20, hasHeader ? 16 : 20, 20, 8),
      actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      title: hasHeader
          ? Row(
              children: [
                if (lead != null) ...[lead, const SizedBox(width: 12)],
                Expanded(
                  child: DefaultTextStyle.merge(
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, height: 1.25),
                    child: title ?? const SizedBox.shrink(),
                  ),
                ),
              ],
            )
          : null,
      content: content == null ? null : SizedBox(width: width - 40, child: content),
      actions: actions,
    );
  }
}

/// Icon trong nền bo tròn nhạt cùng màu.
class IconBubble extends StatelessWidget {
  const IconBubble(this.icon, {super.key, this.color, this.size = 40, this.filled = false});

  final IconData icon;
  final Color? color;
  final double size;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: filled ? c : c.withValues(alpha: .13),
        borderRadius: BorderRadius.circular(size * .34),
      ),
      child: Icon(icon, size: size * .52, color: filled ? Colors.white : c),
    );
  }
}

/// Chọn tháng tài chính dạng viên: ‹ 📅 01/2027 ›
class MonthSelector extends StatelessWidget {
  const MonthSelector({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final cs = Theme.of(context).colorScheme;
    final (start, end) = s.periodRange;
    final isCurrent = s.month == s.currentPeriod;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Container(
        // Tháng hiện tại: viền và chữ xanh lá để dễ nhận ra.
        decoration: BoxDecoration(
          color: isCurrent ? AppColors.income.withValues(alpha: .12) : Theme.of(context).cardTheme.color,
          borderRadius: BorderRadius.circular(30),
          border: isCurrent ? Border.all(color: AppColors.income.withValues(alpha: .6)) : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.chevron_left_rounded),
              onPressed: () => s.setMonth(DateTime(s.year, s.monthNo - 1)),
            ),
            InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => s.setMonth(s.currentPeriod), // quay về tháng hiện tại
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.calendar_month_rounded,
                          size: 16,
                          color: isCurrent ? AppColors.income : cs.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${s.monthNo.toString().padLeft(2, '0')}/${s.year}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                            color: isCurrent ? AppColors.income : null,
                          ),
                        ),
                      ],
                    ),
                    if (s.monthStartDay != 1)
                      Text(
                        '${dateVn(start).substring(0, 5)} – ${dateVn(end).substring(0, 5)}',
                        style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
            ),
            MonthNoteButton(s.month),
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.chevron_right_rounded),
              onPressed: () => s.setMonth(DateTime(s.year, s.monthNo + 1)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Màu đánh dấu tháng có ghi chú.
const noteColor = Color(0xFFD97706);

/// Nút ghi chú của tháng: tô màu khi tháng có ghi chú; bấm để xem / sửa.
class MonthNoteButton extends StatelessWidget {
  const MonthNoteButton(this.month, {super.key, this.size = 18});

  final DateTime month;
  final double size;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final note = s.noteOf(month);
    final has = note != null;
    // Thành viên chỉ xem: tháng không có ghi chú thì ẩn nút.
    if (!has && s.isMember) return const SizedBox(width: 4);
    return IconButton(
      visualDensity: VisualDensity.compact,
      tooltip: has ? note : 'Thêm ghi chú tháng',
      icon: Icon(
        has ? Icons.sticky_note_2_rounded : Icons.sticky_note_2_outlined,
        size: size,
        color: has ? noteColor : Theme.of(context).colorScheme.outline,
      ),
      onPressed: () => showMonthNote(context, month),
    );
  }
}

/// Xem / sửa ghi chú của một tháng tài chính (thành viên chỉ xem).
Future<void> showMonthNote(BuildContext context, DateTime month) async {
  final s = context.read<AppState>();
  final current = s.noteOf(month) ?? '';
  final title = 'Ghi chú tháng ${month.month}/${month.year}';
  if (s.isMember) {
    await showDialog<void>(
      context: context,
      builder: (c) => AppDialog(
        icon: const Icon(Icons.sticky_note_2_rounded, color: noteColor),
        title: Text(title),
        content: Text(current),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Đóng'))],
      ),
    );
    return;
  }
  final ctrl = TextEditingController(text: current);
  final result = await showDialog<String>(
    context: context,
    builder: (c) => AppDialog(
      icon: const Icon(Icons.sticky_note_2_rounded, color: noteColor),
      title: Text(title),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        minLines: 3,
        maxLines: 8,
        decoration: const InputDecoration(hintText: 'Nội dung ghi chú cho tháng này'),
      ),
      actions: [
        if (current.isNotEmpty)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.expense),
            onPressed: () => Navigator.pop(c, ''),
            child: const Text('Xóa'),
          ),
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
        FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: const Text('Lưu')),
      ],
    ),
  );
  if (result == null || result.trim() == current.trim() || !context.mounted) return;
  try {
    await s.saveNote(month, result);
    if (context.mounted) showOk(context, result.trim().isEmpty ? 'Đã xóa ghi chú' : 'Đã lưu ghi chú');
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

class MoneyField extends StatelessWidget {
  const MoneyField({
    super.key,
    required this.controller,
    required this.label,
    this.required = true,
    this.helper,
    this.allowZero = false,
    this.icon,
    this.decimal = false,
    this.validate,
    this.quick = const [],
  });

  /// Nút điền nhanh dưới ô (vd số tiền hiện có): bấm để đưa số đó vào ô.
  final List<QuickAmount> quick;

  /// Kiểm tra thêm (sau kiểm tra bắt buộc / > 0): trả thông báo lỗi hoặc null.
  final String? Function(double? value)? validate;

  final TextEditingController controller;
  final String label;
  final bool required;
  final bool allowZero;

  /// Số bất kỳ (có phần lẻ), không gắn đơn vị ₫ — dùng cho đơn giá tài sản.
  final bool decimal;
  final String? helper;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final field = _field();
    if (quick.isEmpty) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        field,
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final q in quick)
                QuickAmountButton(
                  q,
                  onTap: () => controller.text = decimal ? numberInput(q.value) : moneyInput(q.value),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _field() {
    return TextFormField(
      controller: controller,
      keyboardType: decimal ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.number,
      inputFormatters: decimal ? [DecimalFormatter()] : [FilteringTextInputFormatter.digitsOnly, ThousandsFormatter()],
      decoration: InputDecoration(
        labelText: label,
        suffixText: decimal ? null : '₫',
        helperText: helper,
        helperMaxLines: 3,
        prefixIcon: icon != null ? Icon(icon) : null,
      ),
      validator: (v) {
        final n = parseMoney(v ?? '');
        if (n == null) return required ? 'Bắt buộc' : null;
        if (n == 0 && !allowZero && required) return 'Phải lớn hơn 0';
        return validate?.call(n);
      },
    );
  }
}

/// Một số tiền điền nhanh: nhãn ngắn (vd "Số dư ví") + giá trị.
class QuickAmount {
  const QuickAmount(this.label, this.value, {this.icon = Icons.account_balance_wallet_rounded});

  final String label;
  final double value;
  final IconData icon;
}

/// Nút viên thuốc hiện "nhãn · số tiền"; bấm để điền số đó vào ô số tiền.
class QuickAmountButton extends StatelessWidget {
  const QuickAmountButton(this.amount, {super.key, required this.onTap, this.color});

  final QuickAmount amount;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Tooltip(
      message: '${amount.label}: ${money(amount.value)} — bấm để điền vào ô',
      child: Material(
        color: c.withValues(alpha: .1),
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(amount.icon, size: 16, color: c),
                const SizedBox(width: 5),
                Text(
                  '${amount.label} ${moneyShort(amount.value)}',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class DateField extends StatelessWidget {
  const DateField({super.key, required this.label, required this.value, required this.onChanged});

  final String label;
  final DateTime value;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final d = await showDatePicker(
          context: context,
          initialDate: value,
          firstDate: DateTime(2000),
          lastDate: DateTime(2100),
        );
        if (d != null) onChanged(d);
      },
      child: InputDecorator(
        decoration: InputDecoration(labelText: label, prefixIcon: const Icon(Icons.event_rounded)),
        child: Text(dateVn(value)),
      ),
    );
  }
}

/// Thẻ nội dung bo góc, tiêu đề có icon.
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, this.title, required this.child, this.trailing, this.padding, this.icon, this.color});

  final String? title;
  final IconData? icon;
  final Widget child;
  final Widget? trailing;
  final EdgeInsetsGeometry? padding;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Card(
        color: color,
        child: Padding(
          padding: padding ?? const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      if (icon != null) ...[
                        Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
                        const SizedBox(width: 8),
                      ],
                      Expanded(child: Text(title!, style: Theme.of(context).textTheme.titleMedium)),
                      ?trailing,
                    ],
                  ),
                ),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

/// Dòng nhãn – giá trị, có thể kèm icon.
class KV extends StatelessWidget {
  const KV(this.label, this.value, {super.key, this.color, this.bold = false, this.icon});

  final String label;
  final String value;
  final Color? color;
  final bool bold;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          if (icon != null) ...[Icon(icon, size: 18, color: muted), const SizedBox(width: 10)],
          Expanded(
            child: Text(label, style: TextStyle(color: muted, fontSize: 13.5)),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              fontSize: bold ? 15 : 14,
            ),
          ),
        ],
      ),
    );
  }
}

/// Ghi chú nghiệp vụ thu gọn: 1 dòng có icon, chạm để xem đầy đủ.
class InfoNote extends StatefulWidget {
  const InfoNote(this.text, {super.key, this.warning = false});

  final String text;
  final bool warning;

  @override
  State<InfoNote> createState() => _InfoNoteState();
}

class _InfoNoteState extends State<InfoNote> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fg = widget.warning ? const Color(0xFFB45309) : cs.primary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Material(
        color: fg.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  widget.warning ? Icons.warning_amber_rounded : Icons.lightbulb_outline_rounded,
                  size: 18,
                  color: fg,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: AnimatedSize(
                    duration: const Duration(milliseconds: 180),
                    alignment: Alignment.topLeft,
                    child: Text(
                      widget.text,
                      maxLines: _open ? null : 1,
                      overflow: _open ? null : TextOverflow.ellipsis,
                      style: TextStyle(color: cs.onSurface, fontSize: 13),
                    ),
                  ),
                ),
                Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18, color: fg),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Nút ⓘ nhỏ: chạm để xem giải thích (thay cho đoạn văn dài trên màn hình).
class HintButton extends StatelessWidget {
  const HintButton(this.title, this.text, {super.key, this.color});

  final String title;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return InkResponse(
      radius: 18,
      onTap: () => showModalBottomSheet(
        context: context,
        builder: (c) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.info_rounded, color: Theme.of(c).colorScheme.primary),
                    const SizedBox(width: 10),
                    Text(title, style: Theme.of(c).textTheme.titleMedium),
                  ],
                ),
                const SizedBox(height: 12),
                Text(text),
              ],
            ),
          ),
        ),
      ),
      child: Icon(Icons.info_outline_rounded, size: 18, color: color ?? Theme.of(context).colorScheme.outline),
    );
  }
}

/// Ô thống kê: icon + nhãn ngắn + giá trị lớn (+ tiến độ / chân trang).
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
    this.progress,
    this.footer,
    this.hint,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;
  final double? progress;
  final Widget? footer;
  final String? hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconBubble(icon, color: color, size: 34),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: cs.onSurfaceVariant, fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                  ),
                  if (hint != null) HintButton(label, hint!),
                ],
              ),
              const SizedBox(height: 12),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -.3),
                ),
              ),
              if (progress != null) ...[
                const SizedBox(height: 10),
                LinearProgressIndicator(
                  value: progress!.clamp(0, 1).toDouble(),
                  color: progress! > 1 ? AppColors.expense : color,
                ),
              ],
              if (footer != null) ...[const SizedBox(height: 8), footer!],
            ],
          ),
        ),
      ),
    );
  }
}

/// Mẩu nhỏ icon + chữ (vd: ↗ 1,2 tr).
class IconText extends StatelessWidget {
  const IconText(this.icon, this.text, {super.key, this.color, this.size = 12});

  final IconData icon;
  final String text;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: size + 3, color: c),
        const SizedBox(width: 3),
        Flexible(
          child: Text(
            text,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: size, color: c, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

/// Tiêu đề nhóm nhỏ (vd: ngày trong danh sách giao dịch).
class GroupHeader extends StatelessWidget {
  const GroupHeader(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Nút thêm ở cuối danh sách.
class AddButton extends StatelessWidget {
  const AddButton(this.label, {super.key, required this.onPressed, this.icon = Icons.add_rounded});

  final String label;
  final VoidCallback onPressed;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: OutlinedButton.icon(onPressed: onPressed, icon: Icon(icon), label: Text(label)),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState(this.text, {super.key, this.icon = Icons.inbox_rounded});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(40),
      child: Column(
        children: [
          IconBubble(icon, color: cs.outline, size: 64),
          const SizedBox(height: 12),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

void showError(BuildContext context, Object e) {
  final msg = e is ApiException ? e.detail : e.toString();
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.error_outline_rounded, color: Colors.white),
            const SizedBox(width: 10),
            Expanded(child: Text(msg)),
          ],
        ),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
}

void showOk(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.check_circle_rounded, color: Colors.white),
            const SizedBox(width: 10),
            Expanded(child: Text(msg)),
          ],
        ),
      ),
    );
}

Future<bool> confirm(BuildContext context, String title, String message, {String ok = 'Đồng ý'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AppDialog(
      wide: false,
      icon: const Icon(Icons.help_outline_rounded),
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(ok)),
      ],
    ),
  );
  return r ?? false;
}

/// Chạy một thao tác ghi; hiện lỗi nếu thất bại, báo AppState thay đổi nếu thành công.
Future<T?> runAction<T>(BuildContext context, Future<T> Function() action, {String? success}) async {
  try {
    final r = await action();
    if (context.mounted) {
      context.read<AppState>().changed();
      final warnings = r is Map && r['warnings'] is List ? List<String>.from(r['warnings']) : const <String>[];
      if (warnings.isNotEmpty) {
        // Cảnh báo từ máy chủ (VD có thể ghi trùng khoản chi ↔ gửi tích lũy): đã lưu, chỉ nhắc kiểm tra.
        await showDialog<void>(
          context: context,
          builder: (c) => AppDialog(
            wide: false,
            icon: const Icon(Icons.warning_amber_rounded, color: AppColors.warning),
            title: const Text('Kiểm tra trùng'),
            content: Text(warnings.join('\n\n')),
            actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Đã hiểu'))],
          ),
        );
      } else if (success != null) {
        showOk(context, success);
      }
    }
    return r;
  } catch (e) {
    if (context.mounted) showError(context, e);
    return null;
  }
}

Color moneyColor(BuildContext context, double v) => v < 0 ? AppColors.expense : AppColors.income;
