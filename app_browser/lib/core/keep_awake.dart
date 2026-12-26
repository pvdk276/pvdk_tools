import 'dart:async';

import 'package:wakelock_plus/wakelock_plus.dart';

/// Giữ màn hình sáng khi còn ít nhất một lý do (đang truyền tệp, đang xem phim…).
class KeepAwake {
  KeepAwake._();

  static final _reasons = <String>{};

  static void set(String reason, {required bool on}) {
    final before = _reasons.isNotEmpty;
    on ? _reasons.add(reason) : _reasons.remove(reason);
    if (_reasons.isNotEmpty != before) unawaited(WakelockPlus.toggle(enable: !before));
  }
}
