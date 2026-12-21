import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/lunar.dart';
import '../core/notifications.dart';
import '../data/events.dart';
import 'common.dart';

/// Thêm / sửa sự kiện trên lịch. [existing] null = thêm mới (có thể điền sẵn tiêu đề, giờ, ghi chú).
Future<void> showEventEditor(
  BuildContext context, {
  required DateTime date,
  CalendarEvent? existing,
  String? title,
  int? time,
  String? note,
}) async {
  final s = AppScope.read(context);
  final titleCtrl = TextEditingController(text: existing?.title ?? title ?? '');
  final noteCtrl = TextEditingController(text: existing?.note ?? note ?? '');
  var day = existing?.date ?? DateTime(date.year, date.month, date.day);
  var minutes = existing?.time ?? time;
  var remind = existing?.remind ?? true;
  final messenger = ScaffoldMessenger.of(context);

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final cs = Theme.of(ctx).colorScheme;
        final draft = CalendarEvent(id: existing?.id ?? '', date: day, title: '', time: minutes, remind: remind);
        final info = DayInfo(day);
        final remindText = !Notifications.instance.supported
            ? 'Thông báo chỉ hoạt động trên điện thoại (Android / iOS)'
            : draft.remindAt.isAfter(DateTime.now())
            ? 'Sẽ nhắc lúc ${two(draft.remindAt.hour)}:${two(draft.remindAt.minute)}, ${fmtDateW(draft.remindAt)}'
            : 'Đã quá thời điểm nhắc (trước 1 ngày)';
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(existing == null ? 'Thêm sự kiện' : 'Sửa sự kiện', style: Theme.of(ctx).textTheme.titleLarge),
                  const SizedBox(height: 14),
                  TextField(
                    controller: titleCtrl,
                    autofocus: existing == null && (title ?? '').isEmpty,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: _field(cs, 'Tiêu đề', Icons.edit_rounded),
                  ),
                  const SizedBox(height: 10),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.calendar_month_rounded),
                    title: Text(fmtDateW(day)),
                    subtitle: Text('Âm lịch ${info.lunar.short} · ngày ${info.canChi}${info.hoangDao ? ' · hoàng đạo' : ''}'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () async {
                      final d = await showDatePicker(
                        context: ctx,
                        initialDate: day,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2035),
                      );
                      if (d != null) set(() => day = d);
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.schedule_rounded),
                    title: Text(minutes == null ? 'Cả ngày' : 'Lúc ${two(minutes! ~/ 60)}:${two(minutes! % 60)}'),
                    subtitle: const Text('Bật để chọn giờ'),
                    value: minutes != null,
                    onChanged: (v) async {
                      if (!v) return set(() => minutes = null);
                      final t = await showTimePicker(context: ctx, initialTime: const TimeOfDay(hour: 9, minute: 0));
                      if (t != null) set(() => minutes = t.hour * 60 + t.minute);
                    },
                  ),
                  if (minutes != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () async {
                          final t = await showTimePicker(
                            context: ctx,
                            initialTime: TimeOfDay(hour: minutes! ~/ 60, minute: minutes! % 60),
                          );
                          if (t != null) set(() => minutes = t.hour * 60 + t.minute);
                        },
                        child: const Text('Đổi giờ'),
                      ),
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.notifications_active_rounded),
                    title: const Text('Nhắc trước 1 ngày'),
                    subtitle: Text(remindText),
                    value: remind,
                    onChanged: (v) => set(() => remind = v),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: noteCtrl,
                    maxLines: 3,
                    minLines: 1,
                    decoration: _field(cs, 'Ghi chú', Icons.notes_rounded),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      if (existing != null) ...[
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(foregroundColor: cs.error),
                            icon: const Icon(Icons.delete_outline_rounded),
                            label: const Text('Xóa'),
                            onPressed: () {
                              s.events.remove(existing);
                              Navigator.pop(ctx);
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        flex: 2,
                        child: FilledButton.icon(
                          icon: const Icon(Icons.check_rounded),
                          label: const Text('Lưu'),
                          onPressed: () async {
                            final t = titleCtrl.text.trim();
                            if (t.isEmpty) return;
                            final e = CalendarEvent(
                              id: existing?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
                              date: day,
                              title: t,
                              time: minutes,
                              note: noteCtrl.text.trim(),
                              remind: remind,
                            );
                            Navigator.pop(ctx);
                            final granted = await s.events.save(e);
                            messenger
                              ..hideCurrentSnackBar()
                              ..showSnackBar(
                                SnackBar(
                                  content: Text(
                                    granted ? 'Đã lưu "$t"' : 'Đã lưu, nhưng app chưa được phép gửi thông báo nhắc',
                                  ),
                                ),
                              );
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

InputDecoration _field(ColorScheme cs, String label, IconData icon) => InputDecoration(
  labelText: label,
  prefixIcon: Icon(icon),
  filled: true,
  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
);
