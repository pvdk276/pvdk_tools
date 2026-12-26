import 'api.dart';

class FamilyMember {
  FamilyMember.fromJson(Map<String, dynamic> j)
    : id = j['id'] as int,
      name = j['name'] as String,
      email = j['email'] as String,
      role = j['role'] as String;

  final int id;
  final String name;
  final String email;
  final String role;

  String get roleName => switch (role) {
    'owner' => 'Chủ hộ',
    'admin' => 'Quản trị',
    _ => 'Thành viên',
  };
}

/// Gia đình trên backend_tools, dùng chung với app Family Finance.
class Family {
  Family.fromJson(Map<String, dynamic> j, this.me)
    : id = j['id'] as int,
      name = j['name'] as String,
      role = j['role'] as String? ?? 'member',
      members = [for (final m in j['members'] as List) FamilyMember.fromJson(m as Map<String, dynamic>)];

  final int id;
  final String name;
  final String role;
  final List<FamilyMember> members;

  /// Mã tài khoản đang đăng nhập.
  final int me;

  bool get canManage => role == 'owner' || role == 'admin';

  static List<Family> _read(Map<String, dynamic> res) => [
    for (final f in res['families'] as List) Family.fromJson(f as Map<String, dynamic>, res['me'] as int),
  ];

  static Future<List<Family>> all() async => _read(await Api.instance.get('browser/families'));

  static Future<List<Family>> create(String name) async =>
      _read(await Api.instance.post('browser/families', {'name': name}));

  Future<List<Family>> add(String email) async =>
      _read(await Api.instance.post('browser/families/$id/members', {'email': email}));

  Future<List<Family>> remove(FamilyMember m) async =>
      _read(await Api.instance.delete('browser/families/$id/members/${m.id}'));
}
