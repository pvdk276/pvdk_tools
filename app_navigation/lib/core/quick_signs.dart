import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'custom_signs.dart';

/// Một biển đặt nhanh: loại + giá trị (vd max_speed / "60").
typedef QuickSign = ({String code, String? value});

String quickSignKey(QuickSign s) => '${s.code}|${s.value ?? ''}';

/// Biển đặt nhanh ở Chế độ lái xe, xếp theo hay dùng nhất: số lần bấm nhanh + số biển cùng loại đã tự thêm.
class QuickSigns extends ChangeNotifier {
  QuickSigns._();

  static final instance = QuickSigns._();

  static const _prefKey = 'quick_sign_usage';

  /// Mặc định khi chưa dùng: thứ tự này cũng là thứ tự phụ khi số lần dùng bằng nhau.
  static const defaults = <QuickSign>[
    (code: 'max_speed', value: '50'),
    (code: 'max_speed', value: '60'),
    (code: 'max_speed', value: '40'),
    (code: 'max_speed', value: '80'),
    (code: 'no_parking', value: null),
    (code: 'no_stopping', value: null),
    (code: 'allowed', value: null),
    (code: 'no_overtaking', value: null),
    (code: 'no_left_turn', value: null),
    (code: 'no_right_turn', value: null),
    (code: 'no_u_turn', value: null),
    (code: 'speed_camera', value: null),
    (code: 'max_speed', value: '70'),
    (code: 'max_speed', value: '30'),
    (code: 'one_way', value: null),
  ];

  /// Số biển tối đa trên thanh.
  static const maxShown = 16;

  final Map<String, int> _usage = {};
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final raw = (await SharedPreferences.getInstance()).getString(_prefKey);
    if (raw != null) {
      try {
        _usage.addAll(Map<String, int>.from(jsonDecode(raw) as Map));
      } catch (_) {
        // Dữ liệu hỏng: bắt đầu lại.
      }
    }
    notifyListeners();
  }

  Future<void> used(QuickSign s) async {
    _usage.update(quickSignKey(s), (n) => n + 1, ifAbsent: () => 1);
    notifyListeners();
    (await SharedPreferences.getInstance()).setString(_prefKey, jsonEncode(_usage));
  }

  /// Danh sách đã xếp: hay dùng nhất trước.
  List<QuickSign> get ranked {
    final count = <String, int>{..._usage};
    final all = <String, QuickSign>{for (final d in defaults) quickSignKey(d): d};
    for (final c in CustomSigns.instance.items) {
      if (c.hides) continue;
      final t = signType(c.code);
      // Loại cần giá trị mà biển chưa có giá trị thì không đặt nhanh được.
      if ((t.kind == 'speed' || t.kind == 'measure') && c.value == null) continue;
      final q = (code: c.code, value: c.value);
      final k = quickSignKey(q);
      all.putIfAbsent(k, () => q);
      count.update(k, (n) => n + 1, ifAbsent: () => 1);
    }
    for (final k in _usage.keys) {
      if (all.containsKey(k)) continue;
      final i = k.indexOf('|');
      if (i <= 0) continue;
      final v = k.substring(i + 1);
      all[k] = (code: k.substring(0, i), value: v.isEmpty ? null : v);
    }
    final order = all.keys.toList();
    int rank(String k) {
      final d = defaults.indexWhere((x) => quickSignKey(x) == k);
      return d < 0 ? defaults.length + order.indexOf(k) : d;
    }

    order.sort((a, b) {
      final c = (count[b] ?? 0).compareTo(count[a] ?? 0);
      return c != 0 ? c : rank(a).compareTo(rank(b));
    });
    return [for (final k in order.take(maxShown)) all[k]!];
  }
}
