import 'package:flutter/material.dart';

import '../core/settings.dart';

/// Chọn mức chặn quảng cáo.
class AdLevelTile extends StatelessWidget {
  const AdLevelTile({super.key, required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => PopupMenuButton<int>(
    tooltip: 'Chọn mức chặn quảng cáo',
    initialValue: value,
    onSelected: onChanged,
    itemBuilder: (_) => [for (final e in Settings.adLevels.entries) PopupMenuItem(value: e.key, child: Text(e.value))],
    child: ListTile(
      leading: const Icon(Icons.block_rounded),
      title: const Text('Chặn quảng cáo'),
      subtitle: Text(Settings.adLevels[value] ?? ''),
      trailing: const Icon(Icons.unfold_more_rounded, size: 20),
    ),
  );
}
