import 'package:flutter/material.dart';

import '../core/notes.dart';

/// Xóa một ghi chú, hiện thanh "Hoàn tác" vài giây.
Future<void> deleteNote(BuildContext context, RoadNote n) async {
  final messenger = ScaffoldMessenger.of(context);
  await Notes.instance.remove(n);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text('Đã xóa ghi chú "${n.text}"', maxLines: 1, overflow: TextOverflow.ellipsis),
        duration: const Duration(seconds: 4),
        persist: false,
        action: SnackBarAction(label: 'Hoàn tác', onPressed: () => Notes.instance.restore(n)),
      ),
    );
}

/// Hỏi lại rồi xóa (dùng khi lái xe — chạm nhầm không mất ghi chú).
Future<void> confirmDeleteNote(BuildContext context, RoadNote n) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Xóa ghi chú?'),
      content: Text(n.text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF3B30)),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Xóa'),
        ),
      ],
    ),
  );
  if (ok == true && context.mounted) await deleteNote(context, n);
}

/// Xóa tất cả ghi chú (có hỏi lại).
Future<void> confirmDeleteAllNotes(BuildContext context) async {
  final count = Notes.instance.items.length;
  if (count == 0) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Xóa tất cả ghi chú?'),
      content: Text('$count ghi chú sẽ bị xóa trên máy này và trên tài khoản (nếu đã đăng nhập).'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF3B30)),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Xóa tất cả'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  await Notes.instance.removeAll();
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Đã xóa $count ghi chú.')));
  }
}
