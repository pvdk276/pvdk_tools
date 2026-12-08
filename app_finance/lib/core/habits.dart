import 'api_client.dart';

/// Lựa chọn quen dùng của người đang đăng nhập (máy chủ học từ lịch sử giao dịch / kế hoạch, bảng ai_habits):
/// {category_id?, payment_method?, account_id?, card_id?}. Có [text] (nội dung / tên khoản) → theo từ khóa;
/// không có → mặc định chung. Lỗi / chưa có thói quen → map rỗng (form giữ mặc định của nó).
Future<Map<String, dynamic>> fetchHabits(ApiClient api, String kind, {String? text}) async {
  if (kind != 'expense' && kind != 'income') return const {};
  try {
    final r = await api.get(
      api.f('ai/habits'),
      query: {'kind': kind, if ((text ?? '').trim().isNotEmpty) 'text': text!.trim()},
    );
    return r is Map ? Map<String, dynamic>.from(r) : const {};
  } catch (_) {
    return const {};
  }
}
