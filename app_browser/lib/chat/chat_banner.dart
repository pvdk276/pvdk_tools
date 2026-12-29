import 'package:flutter/material.dart';

import '../core/native.dart';
import '../remote/tv_controller.dart';
import '../widgets/glass.dart';
import '../widgets/over_page.dart';
import 'chat_service.dart';

/// Thông báo tin mới, nổi trên mọi màn hình kể cả trang web và video toàn màn hình.
/// Nằm dưới màn khóa nên khi app đang khóa thì không lộ nội dung.
class ChatBanner extends StatelessWidget {
  const ChatBanner({super.key, required this.child, required this.onOpen});

  final Widget child;
  final void Function(String thread) onOpen;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      child,
      SafeArea(
        minimum: EdgeInsets.all(Native.isTv ? 28 : 10),
        child: Align(
          alignment: Native.isTv ? Alignment.topRight : Alignment.topCenter,
          child: ValueListenableBuilder(
            valueListenable: ChatService.instance.banner,
            builder: (context, m, _) => AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              transitionBuilder: (w, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(
                  position: Tween(begin: const Offset(0, -.4), end: Offset.zero).animate(a),
                  child: w,
                ),
              ),
              child: m == null
                  ? const SizedBox.shrink()
                  // TV: không nhận phím hay chạm để không cản con trỏ đang điều khiển trang web.
                  : IgnorePointer(
                      key: ValueKey(m.id),
                      ignoring: Native.isTv,
                      child: OverPage(child: _card(context)),
                    ),
            ),
          ),
        ),
      ),
    ],
  );

  Widget _card(BuildContext context) {
    final chat = ChatService.instance;
    final m = chat.banner.value!;
    final cs = Theme.of(context).colorScheme;
    final t = chat.thread(m.thread);
    // Đang xem phim: chỉ một dòng nhỏ, không hiện nội dung tin.
    if (Native.isTv && TvController.instance.cinema) {
      return DecoratedBox(
        decoration: BoxDecoration(color: const Color(0xB31C1C1E), borderRadius: BorderRadius.circular(18)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              const Icon(Icons.chat_bubble_rounded, size: 16, color: Colors.white),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 220),
                child: Text(
                  m.userName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 14, decoration: TextDecoration.none),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final from = t != null && t.group ? '${m.userName} · ${t.name}' : m.userName;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: Native.isTv ? 360 : 460),
      child: Glass(
        borderRadius: BorderRadius.circular(24),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            canRequestFocus: false,
            onTap: () {
              chat.hideBanner();
              onOpen(m.thread);
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
              child: Row(
                children: [
                  Icon(Icons.chat_bubble_rounded, color: cs.primary),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          from,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(m.summary, maxLines: 2, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                  if (Native.isTv)
                    const SizedBox(width: 8)
                  else
                    IconButton(icon: const Icon(Icons.close_rounded, size: 20), onPressed: chat.hideBanner),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
