import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/system_notifications.dart';

const _text = Color(0xFFF2F2F7);
const _sub = Color(0xFF9A9AA2);
const _blue = Color(0xFF0A84FF);
const _panel = Color(0xFF1C1C1E);

/// Mở thông báo mới nhất rồi đánh dấu đã xem. Báo lỗi nếu app gửi không cho mở.
Future<void> _openLatest(BuildContext context, SystemNotification n) async {
  HapticFeedback.selectionClick();
  final s = SystemNotifications.instance;
  final messenger = ScaffoldMessenger.of(context);
  final ok = await s.open(n);
  s.dismiss();
  if (!ok) messenger.showSnackBar(const SnackBar(content: Text('Không mở được thông báo này.')));
}

/// Dòng tiêu đề thanh trên của Chế độ lái xe: thông báo mới nhất ("Zalo · An: tối nay đi ăn không?") nếu có,
/// không thì [fallback] (vd "Chế độ lái xe"). Bấm thông báo để mở.
class SystemNotificationTitle extends StatelessWidget {
  const SystemNotificationTitle({super.key, required this.fallback});

  final Widget fallback;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: SystemNotifications.instance,
    builder: (context, _) {
      final n = SystemNotifications.instance.visible;
      return AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        layoutBuilder: (cur, prev) => Stack(alignment: Alignment.centerLeft, children: [...prev, ?cur]),
        child: n == null
            ? KeyedSubtree(key: const ValueKey('fallback'), child: fallback)
            : GestureDetector(
                key: ValueKey(n.key),
                behavior: HitTestBehavior.opaque,
                onTap: () => _openLatest(context, n),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${n.app} · ${_ago(n.time)}  ',
                        style: const TextStyle(color: _sub, fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      TextSpan(
                        text: [n.title, n.text].whereType<String>().where((x) => x.trim().isNotEmpty).join(': ').replaceAll('\n', ' '),
                        style: const TextStyle(color: _text, fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
      );
    },
  );

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'vừa xong';
    if (d.inHours < 1) return '${d.inMinutes} phút';
    if (d.inDays < 1) return '${d.inHours} giờ';
    return '${d.inDays} ngày';
  }
}

/// Nút chuông cạnh nút Thoát. Chấm xanh = có thông báo chưa xem.
/// - Chưa cấp quyền: hỏi bật quyền "Truy cập thông báo".
/// - Có thông báo: mở nó (rồi đánh dấu đã xem). Không có: báo "Chưa có thông báo mới".
class SystemNotificationBell extends StatelessWidget {
  const SystemNotificationBell({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: SystemNotifications.instance,
    builder: (context, _) {
      final s = SystemNotifications.instance;
      if (!s.supported) return const SizedBox.shrink();
      final n = s.visible;
      return SizedBox(
        width: 48,
        height: 44,
        child: Material(
          color: _panel,
          borderRadius: BorderRadius.circular(22),
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: () {
              if (!s.hasAccess) {
                _askAccess(context);
                return;
              }
              if (n != null) {
                _openLatest(context, n);
                return;
              }
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(const SnackBar(content: Text('Chưa có thông báo mới.')));
            },
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(
                  !s.hasAccess
                      ? Icons.notifications_off_outlined
                      : n != null
                      ? Icons.notifications_active_rounded
                      : Icons.notifications_none_rounded,
                  color: n != null ? _blue : (s.hasAccess ? _text : _sub),
                ),
                if (n != null)
                  Positioned(
                    top: 9,
                    right: 12,
                    child: Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFF453A),
                        shape: BoxShape.circle,
                        border: Border.all(color: _panel, width: 1.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );

  static Future<void> _askAccess(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hiện thông báo khi lái xe?'),
        content: const Text(
          'Thông báo mới nhất (tin nhắn, cuộc gọi nhỡ…) sẽ hiện ở thanh trên cùng. '
          'Bật "KP Auto" trong màn Truy cập thông báo của Android. '
          'Thông báo chỉ hiện trên máy này, không lưu và không gửi đi đâu.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Để sau')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Mở cài đặt')),
        ],
      ),
    );
    if (ok == true) await SystemNotifications.instance.openSettings();
  }
}
