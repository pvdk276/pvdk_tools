import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../state/app_state.dart';
import 'common.dart';

/// Số ngày máy chủ giữ ảnh hóa đơn trước khi tự xóa (khớp ReceiptImageService::KEEP_DAYS).
const receiptKeepDays = 30;

/// Xem ảnh toàn màn hình, phóng to / kéo được.
void showImageViewer(BuildContext context, Uint8List bytes, {String? subtitle}) {
  Navigator.of(context).push(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (c) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: subtitle == null ? null : Text(subtitle, style: const TextStyle(fontSize: 14, color: Colors.white70)),
        ),
        body: Center(child: InteractiveViewer(maxScale: 5, child: Image.memory(bytes))),
      ),
    ),
  );
}

/// Tải ảnh hóa đơn của giao dịch từ máy chủ rồi mở xem. Trả false nếu ảnh không còn (đã tự xóa).
Future<bool> openTransactionReceipt(BuildContext context, int transactionId) async {
  final api = context.read<AppState>().api;
  try {
    final res = await api.get(api.f('transactions/$transactionId/receipt'));
    if (!context.mounted) return true;
    final expires = res['expires_at'];
    showImageViewer(
      context,
      base64Decode(res['image'] as String),
      subtitle: expires == null ? null : 'Ảnh tự xóa ngày ${dateVn(expires)}',
    );
    return true;
  } catch (e) {
    if (context.mounted) showError(context, e);
    return false;
  }
}

/// Dòng "Ảnh hóa đơn" trong form giao dịch: ảnh vừa quét (chờ lưu) hoặc ảnh đã lưu trên máy chủ.
class ReceiptAttachmentTile extends StatelessWidget {
  const ReceiptAttachmentTile({super.key, this.pending, this.onView, this.onRemove, this.saved = false});

  /// Ảnh vừa quét, sẽ tải lên khi bấm Lưu.
  final Uint8List? pending;

  /// Ảnh đã lưu trên máy chủ (giao dịch đang sửa).
  final bool saved;
  final VoidCallback? onView;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final img = pending;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Card(
        child: ListTile(
          onTap: onView,
          contentPadding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: img != null
                ? Image.memory(img, width: 40, height: 48, fit: BoxFit.cover)
                : Container(
                    width: 40,
                    height: 48,
                    color: cs.primary.withValues(alpha: .1),
                    child: Icon(Icons.receipt_long_rounded, color: cs.primary),
                  ),
          ),
          title: const Text('Ảnh hóa đơn', style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(
            img != null
                ? 'Lưu kèm giao dịch · tự xóa sau $receiptKeepDays ngày'
                : 'Chạm để xem · tự xóa sau $receiptKeepDays ngày kể từ lúc lưu',
            style: const TextStyle(fontSize: 12),
          ),
          trailing: onRemove == null
              ? null
              : IconButton(
                  tooltip: img != null ? 'Không lưu ảnh' : 'Xóa ảnh',
                  icon: Icon(Icons.delete_outline_rounded, color: cs.error),
                  onPressed: onRemove,
                ),
        ),
      ),
    );
  }
}
