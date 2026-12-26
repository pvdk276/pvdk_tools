import 'dart:async';

import 'package:flutter/material.dart';

import '../../browser/tabs.dart';
import '../../chat/chat_models.dart';
import '../../chat/chat_service.dart';
import '../../chat/chat_view.dart';
import '../../chat/push.dart';
import '../../core/account.dart';
import '../../widgets/common.dart';
import 'family_screen.dart';
import 'login_screen.dart';

/// Danh sách cuộc trò chuyện: cả nhà và riêng với từng người trong gia đình.
class ThreadsScreen extends StatefulWidget {
  const ThreadsScreen({super.key});

  @override
  State<ThreadsScreen> createState() => _ThreadsScreenState();
}

class _ThreadsScreenState extends State<ThreadsScreen> {
  final _chat = ChatService.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_chat.refresh());
    if (Account.instance.loggedIn) unawaited(Push.askPermission());
  }

  @override
  Widget build(BuildContext context) => PageScaffold(
    title: 'Tin nhắn',
    actions: [
      if (Account.instance.loggedIn)
        IconButton(
          tooltip: 'Gia đình',
          icon: const Icon(Icons.family_restroom_rounded),
          onPressed: () => _push(const FamilyScreen()),
        ),
    ],
    body: ListenableBuilder(
      listenable: Listenable.merge([_chat, Account.instance]),
      builder: (context, _) {
        final cs = Theme.of(context).colorScheme;
        if (!Account.instance.loggedIn) {
          return _Message(
            'Đăng nhập để nhắn tin với gia đình',
            action: 'Đăng nhập',
            onTap: () => _push(const LoginScreen()),
          );
        }
        if (!_chat.loaded && _chat.error == null) return const Center(child: CircularProgressIndicator());
        if (_chat.threads.isEmpty) {
          return _chat.loaded
              ? _Message(
                  'Tạo gia đình và thêm thành viên để bắt đầu nhắn tin',
                  action: 'Mở Gia đình',
                  onTap: () => _push(const FamilyScreen()),
                )
              : _Message(_chat.error!, action: 'Thử lại', onTap: _chat.refresh);
        }
        return RefreshIndicator(
          onRefresh: _chat.refresh,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Section(
                footer: 'Tin nhắn và tệp tự xóa sau 6 tháng.',
                children: [
                  for (final t in _chat.threads)
                    ListTile(
                      leading: CircleAvatar(
                        backgroundColor: cs.primary.withValues(alpha: .16),
                        child: Icon(t.group ? Icons.groups_rounded : Icons.person_rounded, color: cs.primary),
                      ),
                      title: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(_preview(t), maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: t.unread == 0 ? null : Badge(label: Text('${t.unread}')),
                      onTap: () => _push(ChatScreen(t.key)),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    ),
  );

  String _preview(ChatThread t) {
    final m = t.last;
    if (m == null) return t.group ? '${t.members} thành viên' : 'Chưa có tin nhắn';
    if (m.mine) return 'Bạn: ${m.summary}';
    return t.group ? '${m.userName}: ${m.summary}' : m.summary;
  }

  Future<void> _push(Widget page) async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
    unawaited(_chat.refresh());
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text, {required this.action, required this.onTap});

  final String text;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(onPressed: onTap, child: Text(action)),
        ],
      ),
    ),
  );
}

class ChatScreen extends StatelessWidget {
  const ChatScreen(this.thread, {super.key});

  final String thread;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ChatService.instance,
    builder: (context, child) =>
        PageScaffold(title: ChatService.instance.thread(thread)?.name ?? 'Tin nhắn', body: child!),
    child: ChatView(
      thread,
      onOpenUrl: (url) {
        Navigator.popUntil(context, (r) => r.isFirst);
        Tabs.instance.open(url: url);
      },
    ),
  );
}
