import 'package:flutter/material.dart';

import '../../browser/home_widget.dart';
import '../../browser/spaces.dart';
import '../../core/api.dart';
import '../../core/urls.dart';
import '../../widgets/common.dart';
import 'spaces_screen.dart';

/// Quản lý widget ở trang bắt đầu, riêng cho từng space.
class WidgetsScreen extends StatefulWidget {
  const WidgetsScreen({super.key});

  @override
  State<WidgetsScreen> createState() => _WidgetsScreenState();
}

class _WidgetsScreenState extends State<WidgetsScreen> {
  final _widgets = HomeWidgets.instance;
  String _picked = Spaces.instance.current.id;

  Future<void> _set(HomeWidget? w) async {
    try {
      await _widgets.set(_picked, w);
    } on ApiException catch (e) {
      toast(e.message);
    }
  }

  Future<void> _askUrl(HomeWidget? now) async {
    final input = await promptDialog('Địa chỉ trang web', initial: now?.kind == WidgetKind.url ? now!.value : '');
    final s = input?.trim() ?? '';
    if (s.isEmpty) return;
    final url = Uri.parse(toUrl(s)).toString();
    // toUrl trả về trang tìm kiếm khi chữ nhập vào không phải địa chỉ.
    if (!isWeb(s) && url.startsWith('https://www.google.com/search?') || url.length > 2000) {
      return toast('Địa chỉ không hợp lệ');
    }
    await _set(HomeWidget(url));
  }

  @override
  Widget build(BuildContext context) => PageScaffold(
    title: 'Widget',
    body: ListenableBuilder(
      listenable: Listenable.merge([_widgets, Spaces.instance]),
      builder: (context, _) {
        final spaces = Spaces.instance;
        // Space có thể vừa bị xóa từ máy khác.
        final space = spaces.find(_picked) ?? Space.general;
        _picked = space.id;
        final own = _widgets.own(space.id);
        final primary = Theme.of(context).colorScheme.primary;
        Widget option(IconData icon, String title, String subtitle, bool on, VoidCallback onTap) => ListTile(
          leading: Icon(icon, color: on ? primary : null),
          title: Text(title),
          subtitle: Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
          selected: on,
          trailing: on ? Icon(Icons.check_rounded, color: primary) : null,
          onTap: onTap,
        );
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (spaces.items.isNotEmpty) ...[
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final s in spaces.all)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          showCheckmark: false,
                          avatar: SpaceIcon(s, size: 22),
                          label: Text(s.name),
                          selected: s.id == space.id,
                          onSelected: (_) => setState(() => _picked = s.id),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            Section(
              title: 'Hiện ở trang bắt đầu',
              footer:
                  'Màn hình lớn: widget nằm ở cột trái. Điện thoại: widget là một thẻ, chạm để mở. '
                  'AI và trang web dùng phiên đăng nhập của chính space đó.',
              children: [
                if (!space.isGeneral)
                  option(
                    Icons.public_rounded,
                    'Theo space Chung',
                    'Đang là: ${_widgets.general.label}',
                    own == null,
                    () => _set(null),
                  ),
                option(
                  HomeWidget.chat.icon,
                  'Chat',
                  'Tin nhắn trong gia đình',
                  own?.kind == WidgetKind.chat,
                  () => _set(HomeWidget.chat),
                ),
                option(
                  Icons.auto_awesome_rounded,
                  'AI',
                  own?.kind == WidgetKind.ai ? own!.label : 'ChatGPT, Gemini, Claude…',
                  own?.kind == WidgetKind.ai,
                  () => own?.kind == WidgetKind.ai ? null : _set(HomeWidget('ai:${HomeWidget.ais.keys.first}')),
                ),
                if (own?.kind == WidgetKind.ai)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                    child: SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final e in HomeWidget.ais.entries)
                            ChoiceChip(
                              label: Text(e.value.$1),
                              selected: own!.ai == e.key,
                              onSelected: (_) => _set(HomeWidget('ai:${e.key}')),
                            ),
                        ],
                      ),
                    ),
                  ),
                option(
                  Icons.language_rounded,
                  'Trang web',
                  own?.kind == WidgetKind.url ? own!.value : 'Nhập địa chỉ để hiện ở trang bắt đầu',
                  own?.kind == WidgetKind.url,
                  () => _askUrl(own),
                ),
                option(
                  HomeWidget.off.icon,
                  'Tắt',
                  'Không hiện khung này',
                  own?.kind == WidgetKind.off,
                  () => _set(HomeWidget.off),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );
}
