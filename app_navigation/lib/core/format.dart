String formatDistance(num? m) {
  if (m == null) return '';
  if (m < 1000) return '${(m / 10).round() * 10} m';
  final km = m / 1000;
  return '${km < 10 ? km.toStringAsFixed(1).replaceAll('.', ',') : km.round()} km';
}

String formatDuration(int seconds) {
  final min = (seconds / 60).round();
  if (min < 60) return '${min < 1 ? 1 : min} phút';
  final h = min ~/ 60;
  final m = min % 60;
  return m == 0 ? '$h giờ' : '$h giờ $m phút';
}

/// Giờ đến nơi dự kiến, vd "14:35".
String formatArrival(int seconds) {
  final t = DateTime.now().add(Duration(seconds: seconds));
  return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}
