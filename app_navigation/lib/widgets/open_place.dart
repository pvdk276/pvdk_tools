import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/map_launcher.dart';
import '../core/models.dart';

/// Bấm vào địa điểm: lấy tọa độ (nếu là gợi ý tìm kiếm) rồi mở app bản đồ để dẫn đường.
Future<void> openPlace(BuildContext context, Place place) async {
  final messenger = ScaffoldMessenger.of(context);
  Place p;
  try {
    p = await NavApi.instance.resolve(place);
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('$e')));
    return;
  }
  var app = await MapLauncher.preferred();
  if (app == null) {
    if (!context.mounted) return;
    final choice = await showModalBottomSheet<(MapApp, bool)>(
      context: context,
      showDragHandle: true,
      builder: (_) => _ChooseMapApp(place: p),
    );
    if (choice == null) return;
    app = choice.$1;
    if (choice.$2) await MapLauncher.setPreferred(app);
  }
  if (!await MapLauncher.open(p, app)) {
    messenger.showSnackBar(const SnackBar(content: Text('Không tìm thấy app bản đồ nào trên máy.')));
  }
}

/// Đổi app bản đồ mặc định (hoặc chọn "Hỏi mỗi lần").
Future<void> chooseDefaultMapApp(BuildContext context) async {
  final current = await MapLauncher.preferred();
  if (!context.mounted) return;
  final picked = await showModalBottomSheet<Object>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: RadioGroup<Object>(
        groupValue: current ?? 'ask',
        onChanged: (v) => Navigator.pop(ctx, v),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(title: Text('Mở địa điểm bằng', style: TextStyle(fontWeight: FontWeight.w600))),
            for (final a in MapApp.values) RadioListTile<Object>(value: a, title: Text(a.label)),
            const RadioListTile<Object>(value: 'ask', title: Text('Hỏi mỗi lần')),
          ],
        ),
      ),
    ),
  );
  if (picked == null) return;
  await MapLauncher.setPreferred(picked is MapApp ? picked : null);
}

class _ChooseMapApp extends StatefulWidget {
  const _ChooseMapApp({required this.place});

  final Place place;

  @override
  State<_ChooseMapApp> createState() => _ChooseMapAppState();
}

class _ChooseMapAppState extends State<_ChooseMapApp> {
  bool _remember = true;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(widget.place.name, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: widget.place.address.isEmpty ? null : Text(widget.place.address),
          ),
          for (final a in MapApp.values)
            ListTile(
              leading: Icon(a == MapApp.google ? Icons.navigation_rounded : Icons.map_rounded, color: cs.primary),
              title: Text('Dẫn đường bằng ${a.label}'),
              onTap: () => Navigator.pop(context, (a, _remember)),
            ),
          SwitchListTile(
            value: _remember,
            onChanged: (v) => setState(() => _remember = v),
            title: const Text('Ghi nhớ lựa chọn'),
            subtitle: const Text('Đổi lại bằng nút bản đồ ở màn hình chính'),
          ),
        ],
      ),
    );
  }
}
