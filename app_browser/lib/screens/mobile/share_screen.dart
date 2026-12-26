import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/account.dart';
import '../../core/files.dart';
import '../../core/native.dart';
import '../../share/share_service.dart';
import '../../widgets/common.dart';
import '../../widgets/glass.dart';
import 'login_screen.dart';

/// Gửi tệp trực tiếp tới máy khác cùng tài khoản.
class ShareScreen extends StatefulWidget {
  const ShareScreen({super.key});

  /// Đang hiện màn này (khỏi mở chồng khi có tệp gửi tới).
  static bool visible = false;

  @override
  State<ShareScreen> createState() => _ShareScreenState();
}

class _ShareScreenState extends State<ShareScreen> {
  @override
  void initState() {
    super.initState();
    ShareScreen.visible = true;
  }

  @override
  void dispose() {
    ShareScreen.visible = false;
    super.dispose();
  }

  Future<void> _send(SharePeer peer) async {
    try {
      final files = await pickFiles();
      await ShareService.instance.send(peer, files);
    } catch (e) {
      toast('Không mở được tệp đã chọn');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([ShareService.instance, Account.instance]),
    builder: (context, _) {
      final share = ShareService.instance;
      final cs = Theme.of(context).colorScheme;
      final muted = TextStyle(color: cs.onSurfaceVariant);
      return PageScaffold(
        title: 'Gửi tệp',
        actions: [
          if (share.transfers.any((t) => !t.running))
            TextButton(onPressed: share.clearFinished, child: const Text('Dọn')),
        ],
        body: !Account.instance.loggedIn
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Đăng nhập cùng tài khoản trên các máy để gửi tệp cho nhau.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () =>
                          Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const LoginScreen())),
                      child: const Text('Đăng nhập'),
                    ),
                  ],
                ),
              )
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Glass(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Máy đang mở', style: Theme.of(context).textTheme.titleLarge),
                        const SizedBox(height: 4),
                        Text(
                          share.error ??
                              (share.peers.isEmpty
                                  ? 'Mở KP Browser trên TV hoặc điện thoại khác, đăng nhập cùng tài khoản.'
                                  : 'Chọn máy nhận. Tệp đi thẳng giữa hai máy; khác mạng không nối được thì chuyển qua máy chủ (đã mã hóa).'),
                          style: share.error != null ? TextStyle(color: cs.error) : muted,
                        ),
                        if (share.peers.isNotEmpty) const SizedBox(height: 16),
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            for (final p in share.peers)
                              InkWell(
                                borderRadius: BorderRadius.circular(20),
                                onTap: () => _send(p),
                                child: SizedBox(
                                  width: 92,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    child: Column(
                                      children: [
                                        CircleAvatar(
                                          radius: 30,
                                          backgroundColor: cs.primary,
                                          child: Icon(
                                            p.tv ? Icons.tv_rounded : Icons.smartphone_rounded,
                                            color: Colors.white,
                                            size: 28,
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          p.name,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(fontSize: 13),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (share.transfers.isNotEmpty)
                    Section(
                      title: 'Lượt gửi và nhận',
                      footer: Platform.isIOS
                          ? 'Tệp nhận nằm trong app Tệp → KP Browser.'
                          : 'Tệp nhận nằm trong thư mục Download. Giữ app mở khi đang truyền.',
                      children: [for (final t in share.transfers) TransferTile(t)],
                    ),
                ],
              ),
      );
    },
  );
}

class TransferTile extends StatelessWidget {
  const TransferTile(this.transfer, {super.key});

  final Transfer transfer;

  @override
  Widget build(BuildContext context) {
    final t = transfer;
    final cs = Theme.of(context).colorScheme;
    final name = t.files.length == 1 ? t.files.first.name : '${t.files.length} tệp';
    final status = switch (t.state) {
      TransferState.waiting => t.incoming ? 'Chờ bạn đồng ý' : 'Chờ ${t.peer.name} đồng ý',
      TransferState.connecting => 'Đang nối với ${t.peer.name}',
      TransferState.active =>
        '${formatSize(t.transferred)} / ${formatSize(t.total)}  ·  ${t.peer.name}${t.viaServer ? ' (qua máy chủ)' : ''}',
      TransferState.done => '${t.incoming ? 'Nhận từ' : 'Đã gửi tới'} ${t.peer.name}  ·  ${formatSize(t.total)}',
      _ => t.error ?? 'Đã hủy',
    };
    return ListTile(
      leading: Icon(t.incoming ? Icons.download_rounded : Icons.upload_rounded),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(status, style: TextStyle(color: t.state == TransferState.failed ? cs.error : cs.onSurfaceVariant)),
          if (t.running) ...[
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: t.state == TransferState.active ? t.progress : null,
              borderRadius: BorderRadius.circular(4),
            ),
          ],
        ],
      ),
      trailing: t.running
          ? IconButton(
              tooltip: 'Hủy',
              icon: const Icon(Icons.close_rounded),
              onPressed: () => ShareService.instance.cancel(t),
            )
          : t.state == TransferState.done && t.incoming && canOpenReceived && t.files.length == 1
          ? TextButton(
              onPressed: () async {
                if (!await openReceived(t.files.first.path)) {
                  toast(Native.isDesktop ? 'Tệp không còn ở chỗ cũ' : 'Không có ứng dụng mở được tệp này');
                }
              },
              child: Text(Native.isDesktop ? 'Mở thư mục' : 'Mở'),
            )
          : null,
    );
  }
}
