import 'package:flutter/material.dart';

import '../core/account.dart';
import '../core/settings.dart';
import '../core/store.dart';
import '../core/urls.dart';
import 'spaces.dart';
import 'web_tab.dart';

enum WidgetKind { chat, ai, url, off }

/// Widget ở trang bắt đầu. Lưu thành một chuỗi: `chat`, `off`, `ai:<mã>` hoặc địa chỉ trang web.
class HomeWidget {
  const HomeWidget(this.value);

  static const chat = HomeWidget('chat');
  static const off = HomeWidget('off');

  static const ais = {
    'chatgpt': ('ChatGPT', 'https://chatgpt.com/'),
    'gemini': ('Gemini', 'https://gemini.google.com/app'),
    'claude': ('Claude', 'https://claude.ai/new'),
    'copilot': ('Copilot', 'https://copilot.microsoft.com/'),
    'perplexity': ('Perplexity', 'https://www.perplexity.ai/'),
    'deepseek': ('DeepSeek', 'https://chat.deepseek.com/'),
    'grok': ('Grok', 'https://grok.com/'),
  };

  final String value;

  WidgetKind get kind => switch (value) {
    'off' => WidgetKind.off,
    _ when value.startsWith('ai:') => WidgetKind.ai,
    _ when isWeb(value) => WidgetKind.url,
    _ => WidgetKind.chat,
  };

  /// Mã AI; bản app khác có thể đã thêm loại mà bản này chưa biết.
  String get ai => ais.containsKey(value.substring(3)) ? value.substring(3) : ais.keys.first;

  /// Trang cần mở; null với chat và tắt.
  String? get url => switch (kind) {
    WidgetKind.ai => ais[ai]!.$2,
    WidgetKind.url => value,
    _ => null,
  };

  String get label => switch (kind) {
    WidgetKind.chat => 'Tin nhắn',
    WidgetKind.ai => ais[ai]!.$1,
    WidgetKind.url => hostOf(value),
    WidgetKind.off => 'Tắt',
  };

  IconData get icon => switch (kind) {
    WidgetKind.chat => Icons.forum_rounded,
    WidgetKind.ai => Icons.auto_awesome_rounded,
    WidgetKind.url => Icons.language_rounded,
    WidgetKind.off => Icons.visibility_off_rounded,
  };
}

/// Lựa chọn widget của từng space. Space Chung lưu trong [Settings], space khác lưu cùng space; chưa chọn thì theo Chung.
class HomeWidgets extends ChangeNotifier {
  HomeWidgets._();

  static final instance = HomeWidgets._();

  /// Số lần người dùng tự đổi, để bỏ kết quả đồng bộ đã cũ.
  int edits = 0;

  HomeWidget get general => HomeWidget(prefs.getString('home_widget') ?? HomeWidget.chat.value);

  /// Lựa chọn riêng của space; null = theo space Chung.
  HomeWidget? own(String space) {
    if (space.isEmpty) return general;
    final v = Spaces.instance.find(space)?.widget ?? '';
    return v.isEmpty ? null : HomeWidget(v);
  }

  HomeWidget of(String space) => own(space) ?? general;

  /// Đổi widget của một space; [w] null = theo space Chung.
  Future<void> set(String space, HomeWidget? w) async {
    if (space.isNotEmpty) {
      await Spaces.instance.update(space, widget: w?.value ?? '');
    } else {
      final v = (w ?? HomeWidget.chat).value;
      edits++;
      if (Account.instance.loggedIn) await Settings.instance.save({'widget': v});
      edits++;
      await prefs.setString('home_widget', v);
    }
    // Trang đang mở không còn là widget của space đó nữa thì đóng hẳn.
    final open = _tab;
    if (open != null && _key != '${open.space} ${of(open.space).url}') _discard();
    notifyListeners();
  }

  /// Bản trên tài khoản.
  Future<void> apply(String value) async {
    if (value == general.value) return;
    await prefs.setString('home_widget', value);
    notifyListeners();
  }

  /// Đăng xuất: về mặc định trên máy này.
  Future<void> forget() async {
    await prefs.remove('home_widget');
    closePanel();
  }

  // ---- Trang web trong widget ----

  WebTab? _tab;
  String? _key;

  /// Đang xóa dữ liệu duyệt web: chưa mở lại trang trong widget.
  bool held = false;

  /// Trang đang mở trong widget. Giữ lại khi rời trang bắt đầu để quay về không phải tải lại; đổi space hay đổi địa chỉ
  /// thì bỏ trang cũ.
  WebTab panel(String space, String url) {
    final key = '$space $url';
    if (_tab == null || _key != key) {
      _discard();
      _tab = WebTab(url: url, space: space, embedded: true);
      _key = key;
    }
    return _tab!;
  }

  void closePanel({bool hold = false}) {
    held = hold;
    _discard();
    notifyListeners();
  }

  void release() {
    held = false;
    notifyListeners();
  }

  /// Hủy sau khi giao diện đã thôi dùng trang này.
  void _discard() {
    final old = _tab;
    _tab = null;
    if (old == null) return;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => old.dispose())
      ..ensureVisualUpdate();
  }
}
