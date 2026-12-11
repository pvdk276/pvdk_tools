import 'api.dart';
import 'models.dart';
import 'sync.dart';

/// Một địa điểm yêu thích kèm thông tin đồng bộ.
class FavoriteEntry {
  const FavoriteEntry(this.uid, this.updatedAt, this.place);

  final String uid;
  final DateTime updatedAt;
  final Place place;
}

/// Địa điểm yêu thích: lưu trên máy (dùng được khi mất mạng, Android Auto đọc khóa "flutter.favorites"
/// trong FavoritesStore.kt) và đồng bộ lên tài khoản khi đã đăng nhập.
class Favorites extends SyncedList<FavoriteEntry> {
  Favorites._();

  static final instance = Favorites._();

  @override
  String get prefsKey => 'favorites';

  @override
  String uidOf(FavoriteEntry x) => x.uid;

  @override
  DateTime updatedOf(FavoriteEntry x) => x.updatedAt;

  @override
  Map<String, dynamic> encode(FavoriteEntry x) => {
    'uid': x.uid,
    'id': x.place.id,
    'name': x.place.name,
    'address': x.place.address,
    'lat': x.place.lat,
    'lng': x.place.lng,
    'updated_at': x.updatedAt.toIso8601String(),
  };

  @override
  FavoriteEntry decode(Map<String, dynamic> j) => FavoriteEntry(
    '${j['uid'] ?? newUid()}',
    DateTime.tryParse('${j['updated_at']}')?.toUtc() ?? syncNow(),
    Place(
      id: '${j['id'] ?? ''}',
      name: '${j['name'] ?? ''}',
      address: '${j['address'] ?? ''}',
      lat: (j['lat'] as num?)?.toDouble(),
      lng: (j['lng'] as num?)?.toDouble(),
    ),
  );

  /// Cùng một địa điểm được lưu trên hai máy (hai uid): giữ một.
  @override
  void afterRemote() {
    final seen = <String>{};
    for (final e in [...entries]) {
      if (!seen.add(keyOf(e.place))) forget(e.uid);
    }
  }

  List<Place> get items => [for (final e in entries) e.place];

  /// Khóa so trùng: id Vietmap, không có thì theo tọa độ (~1 m).
  static String keyOf(Place p) =>
      p.id.isNotEmpty ? p.id : '${p.lat?.toStringAsFixed(5)},${p.lng?.toStringAsFixed(5)}';

  FavoriteEntry? _find(Place p) {
    final k = keyOf(p);
    for (final e in entries) {
      if (keyOf(e.place) == k) return e;
    }
    return null;
  }

  bool contains(Place p) => _find(p) != null;

  /// Thêm / bỏ yêu thích. Gợi ý tìm kiếm chưa có tọa độ thì tra trước khi lưu.
  Future<bool> toggle(Place p) async {
    if (_find(p) case final e?) {
      await delete(e.uid);
      return false;
    }
    final full = await NavApi.instance.resolve(p);
    await add(full);
    return true;
  }

  Future<void> remove(Place p) async {
    if (_find(p) case final e?) await delete(e.uid);
  }

  Future<void> rename(Place p, String name) async {
    final e = _find(p);
    if (e == null || name.trim().isEmpty) return;
    final old = e.place;
    await put(
      FavoriteEntry(e.uid, syncNow(), Place(id: old.id, name: name.trim(), address: old.address, lat: old.lat, lng: old.lng)),
    );
  }

  Future<void> add(Place p) async {
    await load();
    if (contains(p)) return;
    final clean = Place(id: p.id, name: p.name, address: p.address, lat: p.lat, lng: p.lng);
    await put(FavoriteEntry(newUid(), syncNow(), clean));
  }
}
