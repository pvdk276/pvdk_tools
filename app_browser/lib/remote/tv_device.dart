/// TV điều khiển được: của tài khoản này, hoặc được chia sẻ cho gia đình.
class TvDevice {
  TvDevice.fromJson(Map<String, dynamic> j)
    : uid = j['uid'] as String,
      name = j['name'] as String,
      secret = j['secret'] as String,
      owner = j['owner'] != false,
      ownerName = j['owner_name'] as String? ?? '',
      familyId = j['family_id'] as int?,
      familyName = j['family_name'] as String?,
      lastSeen = DateTime.tryParse(j['last_seen_at'] as String? ?? '')?.toLocal();

  final String uid;
  final String name;
  final String secret;

  /// false: TV của người khác trong gia đình (không đổi được mã khóa, ảnh nền, không gỡ được).
  final bool owner;
  final String ownerName;
  final int? familyId;
  final String? familyName;
  final DateTime? lastSeen;

  Map<String, Object?> toJson() => {
    'uid': uid,
    'name': name,
    'secret': secret,
    'owner': owner,
    'owner_name': ownerName,
    'family_id': familyId,
    'family_name': familyName,
  };
}
