import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../browser/bookmarks.dart';
import '../../core/account.dart';
import '../../core/api.dart';
import '../../core/family.dart';
import '../../core/home_background.dart';
import '../../core/urls.dart';
import '../../remote/remote_client.dart';
import '../../remote/tv_device.dart';
import '../../widgets/common.dart';
import '../../widgets/glass.dart';
import '../../widgets/ad_level_tile.dart';
import '../../widgets/passcode.dart';
import 'crop_screen.dart';
import 'family_screen.dart';
import 'login_screen.dart';
import 'media_panel.dart';
import 'search_screen.dart';
import 'share_screen.dart';

/// Mở [url] trên TV: nối TV gần nhất nếu cần rồi chuyển sang màn điều khiển.
Future<void> sendToTv(BuildContext context, String url) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => RemoteScreen(open: url)));

/// Điện thoại làm remote: vùng cảm ứng, bàn phím, địa chỉ web, âm lượng, phát / dừng.
class RemoteScreen extends StatefulWidget {
  const RemoteScreen({super.key, this.open});

  /// Trang cần mở ngay khi kết nối xong.
  final String? open;

  @override
  State<RemoteScreen> createState() => _RemoteScreenState();
}

class _RemoteScreenState extends State<RemoteScreen> {
  final _tv = RemoteClient.instance;
  final _text = TextEditingController();
  final _focus = FocusNode();
  late String? _open = widget.open;
  bool _typing = false;
  bool _password = false;
  bool _hadInput = false;
  bool _twoFingers = false;
  int? _blocked;

  /// Giữ nguyên ô gõ (và bàn phím) khi xoay máy lúc đang nhập.
  final _fieldKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _tv.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) => _connect());
  }

  @override
  void dispose() {
    _tv.removeListener(_changed);
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    if (!Account.instance.loggedIn) {
      final ok = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const LoginScreen()));
      if (!mounted) return;
      if (ok != true) return Navigator.pop(context);
    }
    try {
      if (!await _tv.ensure() && mounted) await _pickDevice();
    } catch (e) {
      toast('$e');
    }
    _changed();
  }

  Future<void> _pickDevice() => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const DevicesScreen()));

  void _changed() {
    if (!mounted) return;
    if (_open != null && _tv.connected && !_tv.locked) {
      _tv.open(_open!);
      _open = null;
    }
    final b = _tv.state?['blocked'] as Map<String, dynamic>?;
    if (_tv.connected) {
      final n = (b?['n'] as num?)?.toInt() ?? 0;
      // Lần đầu nối chỉ ghi nhận, không báo lại chuyện cũ.
      if (_blocked != null && n > _blocked!) _showBlocked('${b!['url']}');
      _blocked = n;
    }
    // Chọn ô nhập trên TV → bật bàn phím điện thoại với nội dung sẵn có; rời ô → cất bàn phím.
    final input = _tv.input;
    if ((input != null) != _hadInput) {
      _hadInput = input != null;
      _hadInput ? _startTyping(input) : _stopTyping();
    }
    setState(() {});
  }

  void _showBlocked(String url) => messengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text('TV đã chặn ${hostOf(url)}', maxLines: 1, overflow: TextOverflow.ellipsis),
        action: SnackBarAction(label: 'Vẫn mở', onPressed: () => _tv.open(url)),
        duration: const Duration(seconds: 4),
        persist: false,
      ),
    );

  Future<void> _openYouTube() async {
    final error = await _tv.ask('app', const {});
    if (error != null) toast(error);
  }

  void _startTyping([Map<String, dynamic>? input]) {
    _text.text = input?['value'] as String? ?? '';
    setState(() {
      _password = input?['type'] == 'password';
      _typing = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  void _stopTyping() {
    _focus.unfocus();
    setState(() => _typing = false);
  }

  void _send(String type, [Map<String, Object?> args = const {}]) {
    HapticFeedback.selectionClick();
    _tv.send(type, args);
  }

  Future<void> _search() async {
    final url = await openSearch(context, initial: _tv.url, forTv: true);
    if (url != null) _tv.open(url);
  }

  @override
  Widget build(BuildContext context) {
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Ambient(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        // Màn ngang rất thấp: thu gọn thanh tiêu đề, đang gõ thì bỏ hẳn.
        appBar: landscape && keyboard ? null : _appBar(landscape),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: landscape ? double.infinity : 560),
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, landscape ? 0 : 4, 16, landscape ? 8 : 12),
                child: !_tv.connected
                    ? _Waiting(onRetry: _connect, onPick: _pickDevice)
                    : _tv.locked
                    ? Center(
                        child: SingleChildScrollView(
                          child: PasscodePad(
                            title: 'TV đang khóa',
                            subtitle: 'Nhập mã khóa của TV',
                            onSubmit: (code) => _tv.ask('unlock', {'code': code}),
                          ),
                        ),
                      )
                    : landscape
                    ? _landscape()
                    : _portrait(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _appBar(bool landscape) => AppBar(
    toolbarHeight: landscape ? 44 : null,
    title: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: Account.instance.loggedIn ? _pickDevice : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _tv.connected ? const Color(0xFF30D158) : Theme.of(context).colorScheme.outline,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(child: Text(_tv.device?.name ?? 'Chọn TV', overflow: TextOverflow.ellipsis)),
            const Icon(Icons.expand_more_rounded, size: 20),
          ],
        ),
      ),
    ),
    actions: [
      if (_tv.connected && !_tv.locked)
        IconButton(tooltip: 'Tùy chọn TV', icon: const Icon(Icons.tune_rounded), onPressed: _options),
    ],
  );

  /// TV ở trang bắt đầu thì chọn trang yêu thích; đang xem web thì là trackpad điều khiển con trỏ.
  Widget get _pad => _tv.url.isEmpty ? _favorites(context) : _trackpad(context);

  Widget _portrait() => Column(
    children: [
      _address(),
      const SizedBox(height: 12),
      Expanded(child: _pad),
      const SizedBox(height: 12),
      if (_typing)
        _keyboardField()
      else ...[
        if (_tv.media != null) ...[MediaPanel(onSend: _send), const SizedBox(height: 12)],
        _mainButtons(54),
        const SizedBox(height: 12),
        _mediaButtons(),
      ],
    ],
  );

  /// Trackpad chiếm phần lớn màn hình, nút gom về bên phải cho ngón cái.
  Widget _landscape() {
    if (_typing) {
      return Column(
        children: [
          Expanded(child: _pad),
          const SizedBox(height: 8),
          _keyboardField(),
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: _pad),
        const SizedBox(width: 14),
        SizedBox(
          width: 292,
          child: Center(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  _address(),
                  const SizedBox(height: 14),
                  if (_tv.media != null) ...[MediaPanel(onSend: _send), const SizedBox(height: 14)],
                  _mainButtons(46),
                  const SizedBox(height: 14),
                  _mediaButtons(),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _address() {
    final home = _tv.url.isEmpty;
    return Glass(
      borderRadius: BorderRadius.circular(24),
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
          dense: true,
          leading: home ? const Icon(Icons.search_rounded) : SiteIcon(_tv.url, size: 32),
          title: Text(
            home ? 'Tìm hoặc mở trang trên TV' : (_tv.title.isEmpty ? hostOf(_tv.url) : _tv.title),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          subtitle: home ? null : Text(hostOf(_tv.url), maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: home
              ? null
              : IconButton(
                  tooltip: 'Tải lại',
                  icon: _tv.state?['loading'] == true
                      ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.refresh_rounded),
                  onPressed: () => _send('reload'),
                ),
          onTap: _search,
        ),
      ),
    );
  }

  Widget _keyboardField() => Row(
    key: _fieldKey,
    children: [
      Expanded(
        child: Glass(
          borderRadius: BorderRadius.circular(26),
          child: TextField(
            controller: _text,
            focusNode: _focus,
            obscureText: _password,
            autocorrect: !_password,
            enableSuggestions: !_password,
            maxLength: 1000,
            textInputAction: TextInputAction.go,
            // Giữ bàn phím mở sau khi gửi (tìm kiếm tiếp, chat…).
            onEditingComplete: () {},
            onChanged: (v) => _tv.send('text', {'v': v}),
            onSubmitted: (_) => _send('enter'),
            decoration: const InputDecoration(filled: false, counterText: '', hintText: 'Gõ vào ô đang chọn trên TV'),
          ),
        ),
      ),
      IconButton(tooltip: 'Đóng bàn phím', icon: const Icon(Icons.keyboard_hide_rounded), onPressed: _stopTyping),
    ],
  );

  Widget _mainButtons(double size) {
    final cs = Theme.of(context).colorScheme;
    Widget button(IconData icon, String tip, VoidCallback onTap) =>
        GlassIconButton(size: size, icon: icon, tooltip: tip, iconColor: cs.onSurface, onPressed: onTap);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        button(Icons.arrow_back_ios_new_rounded, 'Quay lại', () => _send('back')),
        button(Icons.home_rounded, 'Trang bắt đầu', () => _send('home')),
        GlassIconButton(
          size: size + 10,
          icon: _tv.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
          tooltip: 'Phát / dừng',
          tint: cs.primary,
          onPressed: () => _send('media'),
        ),
        button(Icons.keyboard_rounded, 'Bàn phím', () => _startTyping(_tv.input)),
        button(Icons.arrow_forward_ios_rounded, 'Tiến tới', () => _send('forward')),
      ],
    );
  }

  Widget _mediaButtons() => Glass(
    borderRadius: BorderRadius.circular(26),
    child: Material(
      type: MaterialType.transparency,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (final (icon, tip, type, args) in const [
            (Icons.replay_10_rounded, 'Lùi 10 giây', 'media', {'seek': -10}),
            (Icons.volume_down_rounded, 'Giảm âm lượng', 'volume', {'d': -1}),
            (Icons.volume_off_rounded, 'Tắt / bật tiếng', 'volume', {'d': 0}),
            (Icons.volume_up_rounded, 'Tăng âm lượng', 'volume', {'d': 1}),
            (Icons.forward_10_rounded, 'Tới 10 giây', 'media', {'seek': 10}),
          ])
            IconButton(
              tooltip: tip,
              constraints: const BoxConstraints.tightFor(width: 52, height: 52),
              icon: Icon(icon, color: Theme.of(context).colorScheme.onSurface),
              onPressed: () => _send(type, args),
            ),
        ],
      ),
    ),
  );

  Widget _trackpad(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Vùng cảm ứng điều khiển con trỏ trên TV',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _send('tap'),
        onScaleStart: (d) => _twoFingers = d.pointerCount > 1,
        onScaleUpdate: (d) {
          final p = d.focalPointDelta;
          if (d.pointerCount > 1) _twoFingers = true;
          if (_twoFingers) {
            // Nhấc một ngón giữa chừng: không để con trỏ nhảy theo ngón còn lại.
            if (d.pointerCount > 1) {
              _tv.send('scroll', {'x': p.dx * 1.6, 'y': p.dy * 1.6});
            }
            return;
          }
          // Vuốt nhanh đi xa hơn, vuốt chậm để nhắm chính xác.
          final gain = 1.3 + (p.distance / 9).clamp(0, 1.9);
          _tv.send('move', {'x': p.dx * gain, 'y': p.dy * gain});
        },
        child: Glass(
          borderRadius: BorderRadius.circular(34),
          child: Center(
            child: SingleChildScrollView(
              physics: const NeverScrollableScrollPhysics(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.touch_app_rounded, size: 34, color: cs.outline.withValues(alpha: .6)),
                  const SizedBox(height: 8),
                  Text(
                    'Một ngón: con trỏ  ·  Chạm: chọn\nHai ngón: cuộn trang',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// TV đang ở trang bắt đầu: chọn thẳng trang yêu thích thay cho rê con trỏ.
  Widget _favorites(BuildContext context) => Glass(
    borderRadius: BorderRadius.circular(34),
    child: GridView.extent(
      padding: const EdgeInsets.all(18),
      maxCrossAxisExtent: 96,
      mainAxisExtent: 100,
      crossAxisSpacing: 8,
      children: [
        for (final b in Bookmarks.instance.shown)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              HapticFeedback.selectionClick();
              _tv.open(b.url);
            },
            child: Column(
              children: [
                SiteIcon(b.url),
                const SizedBox(height: 7),
                Text(b.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
      ],
    ),
  );

  void _options() {
    final url = _tv.url;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        minimum: const EdgeInsets.all(16),
        child: ListenableBuilder(
          listenable: _tv,
          builder: (c, _) => ListView(
            shrinkWrap: true,
            children: [
              Section(
                children: [
                  if (url.isNotEmpty) ...[
                    ListTile(
                      leading: const Icon(Icons.text_fields_rounded),
                      title: const Text('Cỡ trang'),
                      subtitle: Text('${(((_tv.state?['zoom'] as num?) ?? 1) * 100).round()}%'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Nhỏ hơn',
                            icon: const Icon(Icons.remove_rounded),
                            onPressed: () => _send('zoom', {'d': -.1}),
                          ),
                          IconButton(
                            tooltip: 'Lớn hơn',
                            icon: const Icon(Icons.add_rounded),
                            onPressed: () => _send('zoom', {'d': .1}),
                          ),
                        ],
                      ),
                    ),
                    ListTile(
                      leading: Icon(Bookmarks.instance.has(url) ? Icons.star_rounded : Icons.star_border_rounded),
                      title: Text(Bookmarks.instance.has(url) ? 'Bỏ khỏi yêu thích' : 'Thêm vào yêu thích'),
                      onTap: () async {
                        Navigator.pop(c);
                        await Bookmarks.instance.toggle(url, _tv.title);
                        await Bookmarks.instance.sync();
                        _tv.send('bookmarks');
                      },
                    ),
                  ],
                  if (RegExp(r'(^|\.)(youtube\.com|youtu\.be)$').hasMatch(Uri.tryParse(url)?.host ?? ''))
                    ListTile(
                      leading: const Icon(Icons.smart_display_rounded),
                      title: const Text('Mở bằng app YouTube'),
                      subtitle: const Text('Xem được 4K; điều khiển bằng remote TV'),
                      onTap: () {
                        Navigator.pop(c);
                        unawaited(_openYouTube());
                      },
                    ),
                  if (_tv.state?['ad_level'] is int)
                    AdLevelTile(
                      value: _tv.state!['ad_level'] as int,
                      onChanged: (v) => _send('option', {'k': 'ad_level', 'v': v}),
                    ),
                  for (final (key, icon, title, note) in const [
                    ('auto_fullscreen', Icons.fullscreen_rounded, 'Tự phóng to phim', 'Khi phim bắt đầu phát'),
                    ('direct_video', Icons.hd_rounded, 'Hiển thị video trực tiếp', 'Thử nghiệm: bật nếu phim bị giật'),
                  ])
                    if (_tv.state?[key] is bool)
                      SwitchListTile(
                        secondary: Icon(icon),
                        title: Text(title),
                        subtitle: Text(note),
                        value: _tv.state![key] as bool,
                        onChanged: (v) => _send('option', {'k': key, 'v': v}),
                      ),
                  if (_tv.device?.owner ?? false) ...[
                    ListTile(
                      leading: const Icon(Icons.send_rounded),
                      title: const Text('Gửi tệp lên TV'),
                      onTap: () {
                        Navigator.pop(c);
                        Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ShareScreen()));
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.wallpaper_rounded),
                      title: const Text('Ảnh nền trang bắt đầu của TV'),
                      onTap: () {
                        Navigator.pop(c);
                        _setTvBackground();
                      },
                    ),
                    if (_tv.state?['background'] == true)
                      ListTile(
                        leading: const Icon(Icons.hide_image_rounded),
                        title: const Text('Gỡ ảnh nền của TV'),
                        onTap: () {
                          Navigator.pop(c);
                          _changeTvBackground(
                            () => HomeBackground.remove(HomeBackground.settingsPath('tv')),
                            'Đã gỡ ảnh nền TV',
                          );
                        },
                      ),
                  ],
                  if (_tv.hasPasscode)
                    ListTile(
                      leading: const Icon(Icons.lock_rounded),
                      title: const Text('Khóa TV ngay'),
                      onTap: () {
                        Navigator.pop(c);
                        _send('lock');
                      },
                    ),
                  if (_tv.device?.owner ?? false) ...[
                    ListTile(
                      leading: const Icon(Icons.password_rounded),
                      title: Text(_tv.hasPasscode ? 'Đổi mã khóa TV' : 'Đặt mã khóa TV'),
                      onTap: () {
                        Navigator.pop(c);
                        _setTvPasscode();
                      },
                    ),
                    if (_tv.hasPasscode)
                      ListTile(
                        leading: const Icon(Icons.lock_open_rounded),
                        title: const Text('Tắt mã khóa TV'),
                        onTap: () {
                          Navigator.pop(c);
                          _clearTvPasscode();
                        },
                      ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Lưu lên tài khoản rồi báo TV tải lại; TV đang tắt thì nhận ảnh ở lần mở sau.
  Future<void> _setTvBackground() async {
    final image = await pickBackground(context, forTv: true);
    if (image == null) return;
    toast('Đang lưu ảnh nền TV…');
    await _changeTvBackground(
      () => HomeBackground.upload(HomeBackground.settingsPath('tv'), image),
      'Đã đổi ảnh nền TV',
    );
  }

  Future<void> _changeTvBackground(Future<void> Function() change, String done) async {
    try {
      await change();
    } on ApiException catch (e) {
      toast(e.message);
      return;
    }
    toast(done);
    // Mở trình chọn ảnh làm app tạm ngắt: chờ nối lại rồi mới báo. Không kịp thì TV tự cập nhật trong 5 phút.
    for (var i = 0; i < 20 && !_tv.connected; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    _tv.send('settings');
  }

  Future<void> _setTvPasscode() async {
    String? old;
    if (_tv.hasPasscode) {
      final ok = await openPad(
        context,
        'Mã khóa TV',
        (c) => PasscodePad(
          title: 'Nhập mã hiện tại của TV',
          onSubmit: (code) async {
            old = code;
            Navigator.pop(c, true);
            return null;
          },
        ),
      );
      if (!ok || !mounted) return;
    }
    final ok = await openPad(
      context,
      'Mã khóa TV',
      (c) => NewPasscodePad(
        onDone: (code) async {
          final error = await _tv.ask('passcode', {'old': old, 'new': code});
          if (error == null && c.mounted) Navigator.pop(c, true);
          return error;
        },
      ),
    );
    if (ok) toast('Đã đặt mã khóa cho TV');
  }

  Future<void> _clearTvPasscode() async {
    final ok = await openPad(
      context,
      'Mã khóa TV',
      (c) => PasscodePad(
        title: 'Nhập mã hiện tại của TV',
        onSubmit: (code) async {
          final error = await _tv.ask('passcode', {'old': code, 'new': null});
          if (error == null && c.mounted) Navigator.pop(c, true);
          return error;
        },
      ),
    );
    if (ok) toast('Đã tắt mã khóa TV');
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting({required this.onRetry, required this.onPick});

  final VoidCallback onRetry;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final tv = RemoteClient.instance;
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.tv_rounded, size: 64, color: cs.outline),
          const SizedBox(height: 16),
          Text(
            tv.device == null ? 'Chưa chọn TV' : 'Đang chờ ${tv.device!.name}',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(
            tv.error ?? 'Mở KP Browser trên TV và kiểm tra cả hai máy đều có mạng.',
            textAlign: TextAlign.center,
            style: TextStyle(color: tv.error != null ? cs.error : cs.onSurfaceVariant),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: tv.device == null ? onRetry : () => tv.connect(tv.device!),
            child: const Text('Kết nối lại'),
          ),
          TextButton(onPressed: onPick, child: const Text('Chọn hoặc thêm TV')),
        ],
      ),
    );
  }
}

/// Danh sách TV của mình và của gia đình + thêm TV bằng mã 6 số.
class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  final _tv = RemoteClient.instance;
  final _code = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      await _tv.refresh();
    } catch (e) {
      toast('$e');
    }
  }

  Future<void> _add() async {
    if (_busy || _code.text.length != 6) return;
    setState(() => _busy = true);
    try {
      final before = {for (final d in _tv.devices) d.uid: d.secret};
      final name = await _tv.approve(_code.text);
      _code.clear();
      toast('Đã thêm $name');
      // TV nhận mã sau vài giây rồi mới tự đăng ký; đăng nhập lại TV cũ thì khóa sẽ đổi.
      for (var i = 0; i < 8 && mounted; i++) {
        await Future<void>.delayed(const Duration(seconds: 2));
        await _tv.refresh();
        final fresh = _tv.devices.where((d) => before[d.uid] != d.secret).firstOrNull;
        if (fresh == null) continue;
        _tv.connect(fresh);
        if (mounted) await _share(fresh, onlyIfFamily: true);
        if (mounted) Navigator.pop(context);
        return;
      }
    } catch (e) {
      toast('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Chọn ai được điều khiển TV. [onlyIfFamily]: chưa có gia đình thì không hỏi.
  Future<void> _share(TvDevice d, {bool onlyIfFamily = false}) async {
    try {
      final families = await Family.all();
      if (!mounted || (families.isEmpty && onlyIfFamily)) return;
      final picked = await showModalBottomSheet<int>(
        context: context,
        isScrollControlled: true,
        builder: (c) {
          Widget option(int id, IconData icon, String title, String subtitle, {bool selected = false}) => ListTile(
            leading: Icon(icon),
            title: Text(title),
            subtitle: Text(subtitle),
            trailing: selected ? const Icon(Icons.check_rounded) : null,
            onTap: () => Navigator.pop(c, id),
          );
          return SafeArea(
            minimum: const EdgeInsets.all(16),
            child: ListView(
              shrinkWrap: true,
              children: [
                Section(
                  title: 'Ai được điều khiển ${d.name}?',
                  footer: 'Người trong gia đình thấy trang TV đang mở, nhưng không đổi được mã khóa hay gỡ TV.',
                  children: [
                    option(
                      0,
                      Icons.person_rounded,
                      'Chỉ mình tôi',
                      'Các điện thoại dùng tài khoản này',
                      selected: d.familyId == null,
                    ),
                    for (final f in families)
                      option(
                        f.id,
                        Icons.family_restroom_rounded,
                        f.name,
                        '${f.members.length} thành viên',
                        selected: d.familyId == f.id,
                      ),
                    if (families.isEmpty)
                      option(-1, Icons.group_add_rounded, 'Tạo gia đình', 'Thêm người cùng điều khiển TV'),
                  ],
                ),
              ],
            ),
          );
        },
      );
      if (picked == null || !mounted) return;
      if (picked < 0) {
        await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const FamilyScreen()));
        return;
      }
      await _tv.share(d, picked == 0 ? null : picked);
      toast(picked == 0 ? 'Chỉ bạn điều khiển được ${d.name}' : 'Đã chia sẻ ${d.name} cho gia đình');
    } on ApiException catch (e) {
      toast(e.message);
    }
  }

  Future<void> _removeTv(TvDevice d) async {
    if (!await confirmDialog(
      'Gỡ ${d.name}?',
      'TV sẽ đăng xuất và không điều khiển được từ tài khoản này nữa.',
      ok: 'Gỡ',
      danger: true,
    )) {
      return;
    }
    try {
      await _tv.remove(d);
    } catch (e) {
      toast('$e');
    }
  }

  void _use(TvDevice d) {
    _tv.connect(d);
    Navigator.pop(context);
  }

  String _seen(DateTime? at) {
    if (at == null) return '';
    final d = DateTime.now().difference(at);
    if (d.inMinutes < 7) return 'Đang mở';
    if (d.inHours < 1) return 'Mở ${d.inMinutes} phút trước';
    return d.inDays < 1 ? 'Mở ${d.inHours} giờ trước' : 'Mở ${d.inDays} ngày trước';
  }

  @override
  Widget build(BuildContext context) => PageScaffold(
    title: 'Chọn TV',
    body: ListenableBuilder(
      listenable: _tv,
      builder: (context, _) => RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Glass(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Thêm TV', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 4),
                  const Text('Mở KP Browser trên TV rồi nhập mã 6 số đang hiện.'),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _code,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    maxLength: 6,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: const TextStyle(fontSize: 26, letterSpacing: 10, fontWeight: FontWeight.w700),
                    decoration: const InputDecoration(hintText: '000000', counterText: ''),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _add(),
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: _busy || _code.text.length != 6 ? null : _add,
                    child: Text(_busy ? 'Đang kết nối TV…' : 'Thêm TV'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            if (_tv.devices.any((d) => d.owner))
              Section(
                title: 'TV của tôi',
                children: [
                  for (final d in _tv.devices.where((d) => d.owner))
                    ListTile(
                      leading: const Icon(Icons.tv_rounded),
                      title: Text(d.name),
                      subtitle: Text(
                        [_seen(d.lastSeen), if (d.familyName != null) 'Chia sẻ: ${d.familyName}'].join(' · '),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Chia sẻ cho gia đình',
                            icon: Icon(d.familyId == null ? Icons.group_add_outlined : Icons.group_rounded),
                            onPressed: () => _share(d),
                          ),
                          IconButton(
                            tooltip: 'Gỡ TV',
                            icon: const Icon(Icons.delete_outline_rounded),
                            onPressed: () => _removeTv(d),
                          ),
                        ],
                      ),
                      onTap: () => _use(d),
                    ),
                ],
              ),
            if (_tv.devices.any((d) => !d.owner))
              Section(
                title: 'TV của gia đình',
                children: [
                  for (final d in _tv.devices.where((d) => !d.owner))
                    ListTile(
                      leading: const Icon(Icons.tv_rounded),
                      title: Text(d.name),
                      subtitle: Text(['Của ${d.ownerName}', _seen(d.lastSeen)].join(' · ')),
                      onTap: () => _use(d),
                    ),
                ],
              ),
          ],
        ),
      ),
    ),
  );
}
