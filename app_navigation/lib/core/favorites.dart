import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'models.dart';

/// Địa điểm yêu thích, lưu trên máy (không cần tài khoản).
///
/// Dùng API SharedPreferences cũ (legacy) có chủ ý: trên Android nó ghi vào file "FlutterSharedPreferences"
/// khóa "flutter.favorites" — phần Android Auto (Kotlin, FavoritesStore.kt) đọc trực tiếp file này.
class Favorites extends ChangeNotifier {
  Favorites._();

  static final instance = Favorites._();
  static const _key = 'favorites';

  final List<Place> _items = [];
  bool _loaded = false;

  List<Place> get items => List.unmodifiable(_items);

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw != null) {
      try {
        _items
          ..clear()
          ..addAll([for (final j in jsonDecode(raw) as List) Place.fromJson(Map<String, dynamic>.from(j as Map))]);
      } catch (_) {
        // Dữ liệu hỏng: bỏ qua, không làm sập app.
      }
    }
    notifyListeners();
  }

  /// Khóa so trùng: id Vietmap, không có thì theo tọa độ (~1 m).
  static String keyOf(Place p) =>
      p.id.isNotEmpty ? p.id : '${p.lat?.toStringAsFixed(5)},${p.lng?.toStringAsFixed(5)}';

  bool contains(Place p) => _items.any((x) => keyOf(x) == keyOf(p));

  /// Thêm / bỏ yêu thích. Gợi ý tìm kiếm chưa có tọa độ thì tra trước khi lưu.
  Future<bool> toggle(Place p) async {
    if (contains(p)) {
      _items.removeWhere((x) => keyOf(x) == keyOf(p));
      await _save();
      return false;
    }
    final full = await NavApi.instance.resolve(p);
    _items.insert(0, full);
    await _save();
    return true;
  }

  Future<void> remove(Place p) async {
    _items.removeWhere((x) => keyOf(x) == keyOf(p));
    await _save();
  }

  Future<void> rename(Place p, String name) async {
    final i = _items.indexWhere((x) => keyOf(x) == keyOf(p));
    if (i < 0 || name.trim().isEmpty) return;
    final old = _items[i];
    _items[i] = Place(id: old.id, name: name.trim(), address: old.address, lat: old.lat, lng: old.lng);
    await _save();
  }

  Future<void> add(Place p) async {
    if (contains(p)) return;
    _items.insert(0, p);
    await _save();
  }

  Future<void> _save() async {
    notifyListeners();
    await (await SharedPreferences.getInstance()).setString(
      _key,
      jsonEncode([
        for (final p in _items) {'id': p.id, 'name': p.name, 'address': p.address, 'lat': p.lat, 'lng': p.lng},
      ]),
    );
  }
}
