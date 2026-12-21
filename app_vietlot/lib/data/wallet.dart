import 'games.dart';

/// Một vé người dùng đã mua / định mua, lưu trong Ví vé (trên máy, đồng bộ lên tài khoản khi đăng nhập).
class SavedTicket {
  SavedTicket({
    required this.id,
    required this.game,
    required this.drawId,
    required this.numbers,
    required this.createdAt,
    this.special,
    this.seen = false,
    DateTime? updatedAt,
    this.deleted = false,
  }) : updatedAt = updatedAt ?? DateTime.now().toUtc();

  /// uid đồng bộ (do máy tạo vé sinh ra).
  final String id;
  final GameId game;

  /// Mã kỳ quay mà vé tham gia.
  final int drawId;
  final List<int> numbers;

  /// Số ĐB người chơi chọn (chỉ Lotto 5/35).
  final int? special;
  final DateTime createdAt;

  /// Người dùng đã xem kết quả của vé chưa (để hiện chấm "mới" trên tab).
  final bool seen;

  /// Lần sửa cuối (UTC) — bản mới hơn thắng khi đồng bộ.
  final DateTime updatedAt;

  /// Đã xóa (giữ lại để báo máy khác xóa theo).
  final bool deleted;

  SavedTicket copyWith({bool? seen, bool? deleted}) => SavedTicket(
    id: id,
    game: game,
    drawId: drawId,
    numbers: numbers,
    special: special,
    createdAt: createdAt,
    seen: seen ?? this.seen,
    deleted: deleted ?? this.deleted,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'game': game.name,
    'draw': drawId,
    'numbers': numbers,
    'special': special,
    'created': createdAt.millisecondsSinceEpoch,
    'seen': seen,
    'updated': updatedAt.millisecondsSinceEpoch,
    'deleted': deleted,
  };

  static SavedTicket? fromJson(Map<String, dynamic> j) {
    final game = GameId.values.asNameMap()[j['game']];
    final nums = (j['numbers'] as List?)?.whereType<num>().map((e) => e.toInt()).toList();
    if (game == null || nums == null || j['draw'] is! num) return null;
    final created = DateTime.fromMillisecondsSinceEpoch((j['created'] as num?)?.toInt() ?? 0);
    return SavedTicket(
      id: '${j['id']}',
      game: game,
      drawId: (j['draw'] as num).toInt(),
      numbers: nums..sort(),
      special: (j['special'] as num?)?.toInt(),
      createdAt: created,
      seen: j['seen'] == true,
      updatedAt: j['updated'] is num
          ? DateTime.fromMillisecondsSinceEpoch((j['updated'] as num).toInt(), isUtc: true)
          : created.toUtc(),
      deleted: j['deleted'] == true,
    );
  }

  /// Dạng gửi / nhận API đồng bộ (/vietlott/sync).
  Map<String, dynamic> toSync() => {
    'uid': id,
    'updated_at': updatedAt.toUtc().toIso8601String(),
    'deleted': deleted,
    if (!deleted) ...{
      'game': game.name,
      'draw': drawId,
      'numbers': numbers,
      'special': special,
      'seen': seen,
      'created_at': createdAt.toUtc().toIso8601String(),
    },
  };

  static SavedTicket? fromSync(Map<String, dynamic> j) {
    final updated = DateTime.tryParse('${j['updated_at']}')?.toUtc();
    if (updated == null) return null;
    final game = GameId.values.asNameMap()[j['game']];
    final nums = (j['numbers'] as List?)?.whereType<num>().map((e) => e.toInt()).toList();
    final deleted = j['deleted'] == true;
    if (!deleted && (game == null || nums == null || j['draw'] is! num)) return null;
    return SavedTicket(
      id: '${j['uid']}',
      game: game ?? GameId.mega645,
      drawId: (j['draw'] as num?)?.toInt() ?? 0,
      numbers: (nums ?? [])..sort(),
      special: (j['special'] as num?)?.toInt(),
      createdAt: DateTime.tryParse('${j['created_at']}')?.toLocal() ?? updated.toLocal(),
      seen: j['seen'] == true,
      updatedAt: updated,
      deleted: deleted,
    );
  }
}
