// Hiểu câu theo từ khóa trên máy (khi mất mạng) — cùng bộ từ khóa với NavigationRuleParser trên máy chủ.

const _from = 'àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ';
const _to = 'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';

/// "Cây Xăng" → "cay xang".
String unaccent(String s) {
  final lower = s.toLowerCase();
  final b = StringBuffer();
  for (final ch in lower.split('')) {
    final i = _from.indexOf(ch);
    b.write(i >= 0 ? _to[i] : ch);
  }
  return b.toString();
}

const _keywords = {
  'rest_stop': ['tram dung nghi', 'dung nghi', 'tram dung chan'],
  'fuel': ['cay xang', 'tram xang', 'do xang', 'bom xang', 'xang', 'dau diesel', 'nhien lieu'],
  'parking': ['bai do', 'do xe', 'bai xe', 'gui xe', 'cho do', 'parking'],
  'restaurant': ['nha hang', 'quan an', 'an com', 'an trua', 'an toi', 'an sang', 'an uong', 'do an'],
  'store': ['cua hang', 'tap hoa', 'sieu thi', 'tien loi', 'circle k', 'winmart', 'mart'],
};

/// Mã nhóm địa điểm nếu câu nhắc tới (vd "cay xang gan nhat" → fuel), không thì null.
String? matchCategory(String text) {
  final plain = ' ${unaccent(text).replaceAll(RegExp(r'[^a-z0-9]+'), ' ')} ';
  for (final e in _keywords.entries) {
    if (e.value.any((w) => plain.contains(' $w '))) return e.key;
  }
  return null;
}
