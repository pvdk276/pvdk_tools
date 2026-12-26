/// TV đã đăng nhập cùng tài khoản.
class TvDevice {
  TvDevice.fromJson(Map<String, dynamic> j)
    : uid = j['uid'] as String,
      name = j['name'] as String,
      secret = j['secret'] as String,
      lastSeen = DateTime.tryParse(j['last_seen_at'] as String? ?? '')?.toLocal();

  final String uid;
  final String name;
  final String secret;
  final DateTime? lastSeen;
}
