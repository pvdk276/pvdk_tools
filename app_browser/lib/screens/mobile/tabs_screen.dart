import 'dart:async';

import 'package:flutter/material.dart';

import '../../browser/private_mode.dart';
import '../../browser/spaces.dart';
import '../../browser/tabs.dart';
import '../../core/native.dart';
import '../../core/urls.dart';
import '../../widgets/common.dart';
import 'private_screen.dart';

class TabsScreen extends StatelessWidget {
  const TabsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([Tabs.instance, PrivateMode.instance]),
      builder: (context, _) {
        final tabs = Tabs.instance.tabs;
        final space = Spaces.instance.current;
        // Chưa nhập mã khóa thì không lộ tên trang của tab riêng tư.
        final hidden = PrivateMode.instance.locked;
        return PageScaffold(
          title: space.isGeneral ? '${tabs.length} tab' : '${tabs.length} tab · ${space.name}',
          actions: [
            TextButton(
              onPressed: () async {
                if (await confirmDialog('Đóng tất cả tab?', 'Đang mở ${tabs.length} tab.', ok: 'Đóng', danger: true)) {
                  Tabs.instance.closeShown();
                }
              },
              child: const Text('Đóng hết'),
            ),
          ],
          body: Column(
            children: [
              Expanded(
                child: GridView.extent(
                  padding: const EdgeInsets.all(16),
                  maxCrossAxisExtent: 220,
                  childAspectRatio: 1.15,
                  mainAxisSpacing: 14,
                  crossAxisSpacing: 14,
                  children: [
                    for (final t in tabs)
                      Card(
                        key: ValueKey(t.id),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(22),
                          side: BorderSide(
                            color: t == Tabs.instance.current ? cs.primary : Colors.transparent,
                            width: 2.5,
                          ),
                        ),
                        child: InkWell(
                          onTap: () {
                            Tabs.instance.select(t);
                            Navigator.pop(context);
                          },
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 6, 6, 14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    t.private
                                        ? Icon(Icons.visibility_off_rounded, color: cs.primary)
                                        : t.home
                                        ? Icon(Icons.home_rounded, color: cs.primary)
                                        : SiteIcon(t.url, size: 30),
                                    const Spacer(),
                                    IconButton(
                                      tooltip: 'Đóng tab',
                                      icon: const Icon(Icons.close_rounded, size: 20),
                                      onPressed: () => Tabs.instance.close(t),
                                    ),
                                  ],
                                ),
                                const Spacer(),
                                Text(
                                  t.private && (hidden || t.home) ? 'Tab riêng tư' : t.label,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                                if (!t.home && !(t.private && hidden))
                                  Text(
                                    hostOf(t.url),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Wrap(
                  spacing: 12,
                  children: [
                    if (Native.hasPrivate && !Native.privateWindow)
                      FilledButton.tonalIcon(
                        onPressed: () {
                          Navigator.pop(context);
                          unawaited(openPrivateTab());
                        },
                        icon: const Icon(Icons.visibility_off_rounded),
                        label: const Text('Riêng tư'),
                      ),
                    FilledButton.icon(
                      onPressed: () {
                        Tabs.instance.open();
                        Navigator.pop(context);
                      },
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Tab mới'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
