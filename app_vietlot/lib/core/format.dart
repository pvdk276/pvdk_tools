String two(int n) => n.toString().padLeft(2, '0');

const _weekdays = ['', 'Thứ 2', 'Thứ 3', 'Thứ 4', 'Thứ 5', 'Thứ 6', 'Thứ 7', 'CN'];

String fmtDate(DateTime d) => '${two(d.day)}/${two(d.month)}/${d.year}';
String fmtDateW(DateTime d) => '${_weekdays[d.weekday]}, ${fmtDate(d)}';
String fmtDateTimeW(DateTime d) => '${_weekdays[d.weekday]} ${two(d.hour)}:${two(d.minute)}, ${fmtDate(d)}';
String fmtDrawId(int id) => '#${id.toString().padLeft(5, '0')}';

String fmtAgo(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'vừa xong';
  if (d.inHours < 1) return '${d.inMinutes} phút trước';
  if (d.inDays < 1) return '${d.inHours} giờ trước';
  return '${d.inDays} ngày trước';
}

String fmtUntil(DateTime t) {
  final d = t.difference(DateTime.now());
  if (d.isNegative) return 'đang quay';
  if (d.inHours < 1) return 'còn ${d.inMinutes} phút';
  if (d.inDays < 1) return 'còn ${d.inHours} giờ ${d.inMinutes % 60} phút';
  return 'còn ${d.inDays} ngày ${d.inHours % 24} giờ';
}

String pct(double v, [int digits = 0]) => '${(v * 100).toStringAsFixed(digits)}%';

/// 30000 → "30.000đ"
String fmtMoney(int v) {
  final s = v.abs().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
    b.write(s[i]);
  }
  return '${v < 0 ? '-' : ''}$bđ';
}
