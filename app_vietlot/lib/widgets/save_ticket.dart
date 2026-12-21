import 'package:flutter/material.dart';

import '../core/format.dart';
import '../data/games.dart';
import 'common.dart';

/// Bảng lưu một dãy số vào Ví vé: chọn kỳ quay (mặc định kỳ tiếp theo).
Future<void> showSaveTicketSheet(
  BuildContext context,
  Game g,
  List<int> numbers,
  int? special, {
  int? drawId,
}) async {
  final s = AppScope.read(context);
  final last = s.latest(g.id);
  if (last == null) return;
  final next = last.id + 1;
  var chosen = drawId ?? next;
  final saved = await showModalBottomSheet<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final cs = Theme.of(ctx).colorScheme;
        final at = s.drawTimeOf(g.id, chosen);
        final note = at == null
            ? 'Kỳ đã quay — sẽ dò ngay'
            : '${chosen == next ? 'Kỳ tiếp theo' : 'Dự kiến'} · ${fmtDateTimeW(at)} · nhắc dò vé sau giờ quay';
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Lưu vào Ví vé', style: Theme.of(ctx).textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(g.name, style: TextStyle(color: cs.onSurfaceVariant)),
                const SizedBox(height: 14),
                BallRow(numbers: numbers, special: special, size: 38),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Kỳ ${fmtDrawId(chosen)}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                          Text(note, style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
                        ],
                      ),
                    ),
                    IconButton.filledTonal(
                      onPressed: chosen > next - 60 ? () => set(() => chosen--) : null,
                      icon: const Icon(Icons.remove_rounded),
                    ),
                    const SizedBox(width: 6),
                    IconButton.filledTonal(
                      onPressed: chosen < next + 60 ? () => set(() => chosen++) : null,
                      icon: const Icon(Icons.add_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => Navigator.pop(ctx, true),
                    icon: const Icon(Icons.bookmark_add_rounded),
                    label: const Text('Lưu vé'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  if (saved != true) return;
  await s.addTicket(g.id, chosen, numbers, special);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text('Đã lưu vé kỳ ${fmtDrawId(chosen)} vào Ví vé')));
}
