import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'api.dart';
import 'native.dart';
import 'settings.dart';
import 'store.dart';

/// Mã khóa app (4 số) của riêng máy này, lưu trên máy để rút mạng cũng không bỏ qua được khóa. Chỉ lưu bản băm; sai nhiều lần phải chờ, đóng mở lại app vẫn phải chờ.
class Passcode extends ChangeNotifier {
  Passcode._();

  static final instance = Passcode._();

  static const length = 4;
  static const _freeTries = 5;
  static const lockAfterOptions = {0: 'Ngay lập tức', 60: 'Sau 1 phút', 300: 'Sau 5 phút', 900: 'Sau 15 phút'};

  bool locked = false;

  /// Đang mở trình chọn tệp của hệ thống: chỉ khóa nếu đi quá 2 phút.
  bool pausing = false;

  bool get enabled => prefs.getString('passcode_hash') != null;
  int get lockAfter => prefs.getInt('passcode_lock_after') ?? 0;

  /// Số giây còn phải chờ trước khi được thử tiếp.
  int get waitLeft {
    final left = (prefs.getInt('passcode_wait_until') ?? 0) - DateTime.now().millisecondsSinceEpoch;
    return left <= 0 ? 0 : (left / 1000).ceil();
  }

  /// Cửa sổ riêng tư có lớp khóa của chế độ riêng tư, không hỏi thêm lần nữa.
  void load() => locked = enabled && !Native.privateWindow;

  void lock() {
    if (!enabled || locked || Native.privateWindow) return;
    locked = true;
    notifyListeners();
  }

  /// Kiểm tra mã. Trả thông báo lỗi, hoặc null nếu đúng.
  Future<String?> check(String code) async {
    // Cửa sổ khác có thể vừa nhập sai.
    await refreshShared();
    if (waitLeft > 0) return 'Thử lại sau $waitLeft giây';
    // Ghi lần thử trước khi so sánh: tắt app giữa chừng hay gửi dồn dập vẫn bị tính.
    final failed = (prefs.getInt('passcode_failed') ?? 0) + 1;
    await prefs.setInt('passcode_failed', failed);
    if (failed >= _freeTries) {
      final wait = Duration(seconds: 30 * (failed - _freeTries + 1));
      await prefs.setInt('passcode_wait_until', DateTime.now().add(wait).millisecondsSinceEpoch);
    }
    final salt = prefs.getString('passcode_salt') ?? '';
    if (await Isolate.run(() => _hash(code, salt)) == prefs.getString('passcode_hash')) {
      await _resetTries();
      return null;
    }
    return failed >= _freeTries
        ? 'Sai mã $failed lần, chờ $waitLeft giây'
        : 'Sai mã, còn ${_freeTries - failed} lần thử';
  }

  Future<String?> unlock(String code) async {
    final error = await check(code);
    if (error == null) {
      locked = false;
      notifyListeners();
    }
    return error;
  }

  /// Lý do không nhận mã mới, null nếu được.
  static String? weakness(String code) {
    if (!RegExp('^\\d{$length}\$').hasMatch(code)) {
      return 'Mã gồm $length chữ số';
    }
    final easy = RegExp(r'^(\d)\1+$').hasMatch(code) || '0123456789'.contains(code) || '9876543210'.contains(code);
    return easy ? 'Mã quá dễ đoán, hãy chọn mã khác' : null;
  }

  Future<void> set(String code) async {
    final r = Random.secure();
    final salt = base64Encode(List.generate(16, (_) => r.nextInt(256)));
    final hash = await Isolate.run(() => _hash(code, salt));
    await prefs.setString('passcode_salt', salt);
    await prefs.setString('passcode_hash', hash);
    await _resetTries();
    notifyListeners();
  }

  Future<void> clear() async {
    await prefs.remove('passcode_hash');
    await prefs.remove('passcode_salt');
    await _resetTries();
    locked = false;
    notifyListeners();
  }

  /// Đã đăng nhập thì lưu lên tài khoản trước (dùng chung cho các điện thoại); lỗi mạng thì giữ nguyên.
  Future<void> setLockAfter(int seconds) async {
    if (Api.instance.token != null) await Settings.instance.save({'lock_after': seconds});
    await applyLockAfter(seconds);
  }

  Future<void> applyLockAfter(int seconds) async {
    if (!lockAfterOptions.containsKey(seconds) || seconds == lockAfter) return;
    await prefs.setInt('passcode_lock_after', seconds);
    notifyListeners();
  }

  Future<void> _resetTries() async {
    await prefs.remove('passcode_failed');
    await prefs.remove('passcode_wait_until');
  }

  static String _hash(String code, String salt) {
    final mac = Hmac(sha256, utf8.encode(code));
    var d = mac.convert(base64Decode(salt)).bytes;
    for (var i = 0; i < 20000; i++) {
      d = mac.convert(d).bytes;
    }
    return base64Encode(d);
  }
}
