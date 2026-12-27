/// Chuyển nội dung ô địa chỉ thành URL: địa chỉ web thì mở, còn lại thì tìm Google.
String toUrl(String input) {
  final s = input.trim();
  final u = Uri.tryParse(s);
  if (u != null && isWeb(s)) return s;
  final looksLikeHost = RegExp(r'^([\w-]+(\.[\w-]+)+|localhost)(:\d{1,5})?([/?#].*)?$', unicode: true).hasMatch(s);
  if (looksLikeHost) {
    final local = RegExp(r'^(localhost|\d{1,3}(\.\d{1,3}){3})([:/?#]|$)').hasMatch(s);
    return '${local ? 'http' : 'https'}://$s';
  }
  return Uri.https('www.google.com', '/search', {'q': s}).toString();
}

bool isWeb(String url) {
  final u = Uri.tryParse(url);
  return u != null && (u.scheme == 'http' || u.scheme == 'https') && u.host.isNotEmpty;
}

/// Địa chỉ đăng nhập qua Google, Facebook, Microsoft, Apple, GitHub, Firebase…: phải mở thành cửa sổ nối với trang gốc.
/// Cùng mẫu này ở LoginPopup.kt, WebTools.swift (macOS), AppDelegate.swift (iOS).
bool isLogin(String url) =>
    RegExp(r'^https://[^?#]*/(gsi/|__/auth/|[^/?#]*(oauth|authorize))', caseSensitive: false).hasMatch(url);

/// Tên miền gọn để hiển thị (bỏ www.).
String hostOf(String url) {
  final h = Uri.tryParse(url)?.host ?? '';
  return h.isEmpty ? url : h.replaceFirst('www.', '');
}

/// Cắt chuỗi mà không làm vỡ ký tự ngoài BMP (emoji).
String clip(String s, int max) => s.runes.length <= max ? s : String.fromCharCodes(s.runes.take(max));
