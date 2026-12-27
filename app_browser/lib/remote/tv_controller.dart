import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/widgets.dart';

import '../browser/bookmarks.dart';
import '../browser/browsing_data.dart' as data;
import '../browser/web_tab.dart';
import '../core/account.dart';
import '../core/api.dart';
import '../core/home_background.dart';
import '../core/native.dart';
import '../core/passcode.dart';
import '../core/settings.dart';
import '../core/store.dart';
import '../core/urls.dart';
import '../widgets/common.dart';
import 'link.dart';
import 'tv_media.dart';

/// Phía TV: một trang web toàn màn hình + con trỏ, nhận lệnh từ remote và từ điện thoại (Pusher).
class TvController extends ChangeNotifier with WidgetsBindingObserver {
  TvController._();

  static final instance = TvController._();

  /// UA máy tính: màn hình ngang rộng nên bản desktop hợp hơn bản di động.
  late final WebTab tab = WebTab(desktop: true)
    ..onInput = _onInput
    ..onLoaded = _onLoaded
    ..onStarted = media.reset
    ..guard = media.allow
    ..addListener(_changed);

  /// Trình phát trên trang đang mở.
  late final media = TvMedia(onPhone: _pushState, currentUrl: () => tab.url);

  /// Đang xem phim kín màn hình.
  bool get cinema => !tab.home && (tab.fullscreen != null || media.cinema);

  RemoteLink? _link;
  Timer? _heartbeat;
  Timer? _stateTimer;
  Map<String, Object?>? _input;
  double zoom = 1;
  Timer? _zoomTimer;

  /// Mức phóng to chỉ nạp một lần sau khi đăng nhập: TV khác đổi thì TV này không tự nhảy cỡ chữ giữa chừng.
  bool _zoomLoaded = false;
  String _typed = '';
  bool _wasOnline = false;

  bool get phoneConnected => _link?.peerOnline ?? false;

  /// Lý do chưa nhận được điều khiển từ điện thoại (hiện nhỏ ở trang bắt đầu).
  String? linkError;

  // ---- Đăng ký với tài khoản ----

  void start() {
    WidgetsBinding.instance.addObserver(this);
    Account.instance.addListener(_sync);
    Passcode.instance.addListener(_onPasscode);
    HomeBackground.instance.addListener(_pushState);
    dialogOpen.addListener(_updateCapture);
    Native.onKey = _onKey;
    Native.onMedia = media.onMessage;
    media.addListener(_onMediaChanged);
    media.configure();
    Native.onOpenUrl = tab.load;
    final first = Native.initialUrl;
    if (first != null) unawaited(tab.load(first));
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _closeLink();
      _pauseAll();
    } else if (state == AppLifecycleState.resumed) {
      _sync();
    }
  }

  String get _uid {
    var id = prefs.getString('device_uid');
    if (id == null) {
      final r = Random.secure();
      final b = List.generate(16, (_) => r.nextInt(256));
      b[6] = (b[6] & 0x0f) | 0x40;
      b[8] = (b[8] & 0x3f) | 0x80;
      final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
      id =
          '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
      unawaited(prefs.setString('device_uid', id));
    }
    return id;
  }

  /// Khóa mã hóa lệnh; mỗi lần đăng nhập dùng khóa mới.
  String get _secret {
    var s = prefs.getString('tv_secret');
    if (s == null) {
      final r = Random.secure();
      s = base64Encode(List.generate(32, (_) => r.nextInt(256)));
      unawaited(prefs.setString('tv_secret', s));
    }
    return s;
  }

  void _sync() {
    if (!Account.instance.loggedIn) {
      _closeLink();
      unawaited(prefs.remove('tv_secret'));
      _zoomTimer?.cancel();
      _zoomLoaded = false;
      zoom = 1;
      notifyListeners();
      return;
    }
    if (_heartbeat != null) return;
    _heartbeat = Timer.periodic(const Duration(minutes: 5), (_) => _register());
    unawaited(_register());
  }

  /// Báo máy chủ TV đang mở. true: máy chủ yêu cầu đổi khóa.
  Future<bool> _report() async {
    final res = await Api.instance.put('browser/devices/$_uid', {
      'name': clip(Native.deviceName, 100),
      'secret': _secret,
    });
    return res['rotate'] == true;
  }

  bool _registering = false;

  Future<void> _register() async {
    if (_registering) return;
    _registering = true;
    try {
      await _registerNow();
    } finally {
      _registering = false;
    }
  }

  Future<void> _registerNow() async {
    try {
      if (await _report()) {
        // Có người vừa mất quyền điều khiển: đổi khóa, người còn quyền tự lấy khóa mới.
        unawaited(_link?.close());
        _link = null;
        _onLinkChanged();
        unawaited(prefs.remove('tv_secret'));
        await _report();
      }
      // Trong lúc chờ có thể đã đăng xuất hoặc rời app.
      if (_heartbeat == null || !Account.instance.loggedIn) return;
      linkError = null;
      _link ??= RemoteLink(
        uid: _uid,
        secret: _secret,
        isTv: true,
        onMessage: _onMessage,
        onChanged: _onLinkChanged,
        onError: (m) {
          linkError = m;
          notifyListeners();
        },
      );
      unawaited(Bookmarks.instance.sync());
      unawaited(_loadSettings());
      unawaited(History.instance.sync());
    } on ApiException catch (e) {
      linkError = e.message;
      // Lỗi tạm thời: thử lại sớm hơn chu kỳ 5 phút.
      if (_link == null && _heartbeat != null) {
        Timer(const Duration(seconds: 15), () {
          if (_link == null && _heartbeat != null) unawaited(_register());
        });
      }
    }
    notifyListeners();
  }

  Future<void> _loadSettings() async {
    await Settings.instance.sync();
    final sw = Settings.instance.switches;
    final direct = media.direct;
    media.configure(
      autoFullscreen: sw['auto_fullscreen'] ?? true,
      adLevel: Settings.instance.adLevel ?? 2,
      direct: sw['direct_video'] ?? false,
    );
    if (media.direct != direct) notifyListeners();
    _pushState();
    final saved = Settings.instance.zoom;
    if (_zoomLoaded || saved == null || !Account.instance.loggedIn) return;
    _zoomLoaded = true;
    zoom = saved.clamp(.5, 2.5);
    if (!tab.home) await _applyZoom();
    _pushState();
  }

  /// Bấm liên tục chỉ gửi mức cuối cùng.
  void _saveZoom() {
    _zoomLoaded = true;
    _zoomTimer?.cancel();
    _zoomTimer = Timer(const Duration(seconds: 2), () async {
      if (!Account.instance.loggedIn) return;
      try {
        await Settings.instance.save({'zoom': zoom});
      } on ApiException catch (e) {
        debugPrint('TvController: chưa lưu được mức phóng to: $e');
      }
    });
  }

  void _closeLink() {
    _heartbeat?.cancel();
    _heartbeat = null;
    unawaited(_link?.close());
    _link = null;
    _wasOnline = false;
    unawaited(Native.suppressIme(false));
  }

  Future<void> unregister() async {
    _closeLink();
    if (!Account.instance.loggedIn) return;
    try {
      await Api.instance.delete('browser/devices/$_uid').timeout(const Duration(seconds: 6));
    } catch (_) {
      // Mất mạng: khóa bị xóa khỏi máy nên điện thoại cũ cũng không điều khiển được nữa.
    }
  }

  void _onLinkChanged() {
    final online = phoneConnected;
    if (_link?.joined ?? false) linkError = null;
    if (online != _wasOnline) {
      _wasOnline = online;
      unawaited(Native.suppressIme(online));
    }
    notifyListeners();
  }

  // ---- Gửi trạng thái cho điện thoại ----

  void _changed() {
    _updateCapture();
    notifyListeners();
    _pushState();
  }

  void _onPasscode() {
    if (Passcode.instance.locked) {
      tab.exitFullscreen();
      media.leaveCinema();
      _pauseAll();
      _held.clear();
    }
    _changed();
  }

  void _pushState() {
    if (!phoneConnected) return;
    _stateTimer ??= Timer(const Duration(milliseconds: 250), () {
      _stateTimer = null;
      _link?.send(_state());
    });
  }

  Map<String, Object?> _state() {
    final locked = Passcode.instance.locked;
    return {
      't': 'state',
      'locked': locked,
      'passcode': Passcode.instance.enabled,
      // Đang khóa thì không lộ trang đang xem.
      if (!locked) ...{
        'home': tab.home,
        'url': tab.home ? '' : clip(tab.url, 1500),
        'title': tab.home ? '' : clip(tab.title, 150),
        'loading': tab.loading,
        'back': tab.canBack,
        'forward': tab.canForward,
        'fullscreen': tab.fullscreen != null,
        'zoom': zoom,
        'input': _input,
        'background': HomeBackground.instance.image != null,
        'auto_fullscreen': media.autoFullscreen,
        'ad_level': media.adLevel,
        'direct_video': media.direct,
        if (!tab.home) 'media': ?media.video?.toJson(),
        if (media.blockedCount > 0) 'blocked': {'n': media.blockedCount, 'url': media.blocked},
      },
    };
  }

  // ---- Lệnh từ điện thoại ----

  Future<void> _onMessage(Map<String, dynamic> m, bool owner) async {
    final type = m['t'];
    if (type == 'hello') {
      _link?.send(_state());
      return;
    }
    if (type == 'unlock') {
      final error = Passcode.instance.locked ? await Passcode.instance.unlock('${m['code']}') : null;
      _link?.send({'t': 'result', 'id': m['id'], 'error': error});
      return;
    }
    // Điện thoại vừa đổi cài đặt TV hoặc quyền điều khiển trên máy chủ; đang khóa vẫn cập nhật được.
    if (type == 'settings') {
      await _register();
      return;
    }
    if (Passcode.instance.locked) return;
    // Người khác trong gia đình chỉ điều khiển, không đổi mã khóa hay đăng xuất TV.
    if (!owner && (type == 'passcode' || type == 'signout')) {
      _link?.send({'t': 'result', 'id': m['id'], 'error': 'Chỉ chủ TV thực hiện được'});
      return;
    }
    double n(String k) => ((m[k] as num?) ?? 0).toDouble();
    switch (type) {
      case 'open':
        final u = '${m['url']}';
        if (!isWeb(u)) return;
        // Đang xem tệp hay danh sách thì đóng lại, không thì trang mở ra bị che.
        navigatorKey.currentState?.popUntil((r) => r.isFirst);
        await tab.load(u);
      case 'move':
        moveBy(n('x'), n('y'));
      case 'scroll':
        _scroll += Offset(n('x'), n('y'));
        _wake();
      case 'tap':
        await tapAtCursor();
      case 'back':
        await _back();
      case 'forward':
        await tab.forward();
      case 'reload':
        await tab.reload();
      case 'home':
        await tab.goHome();
      case 'media':
        await _media(n('seek'));
      case 'seek':
        media.command('to', n('v'));
      case 'rate':
        media.command('rate', n('v'));
      case 'cc':
        media.command('cc', n('v').toInt());
      case 'cinema':
        cinema ? _leaveCinema() : media.command('enter');
      case 'option':
        await _setOption('${m['k']}', m['v']);
      case 'app':
        final ok = await Native.openInApp(tab.url, const [
          'com.google.android.youtube.tv',
          'com.google.android.youtube',
        ]);
        _link?.send({'t': 'result', 'id': m['id'], 'error': ok ? null : 'TV chưa cài app YouTube'});
      case 'volume':
        await Native.volume(n('d').toInt().sign);
      case 'zoom':
        zoom = (zoom + n('d')).clamp(.5, 2.5);
        await _applyZoom();
        _pushState();
        _saveZoom();
      case 'text':
        await _setText('${m['v']}');
      case 'enter':
        await _key(Keys.enter);
      case 'lock':
        Passcode.instance.lock();
      case 'passcode':
        _link?.send({'t': 'result', 'id': m['id'], 'error': await _changePasscode(m['old'], m['new'])});
      case 'bookmarks':
        await Bookmarks.instance.sync();
      case 'signout':
        await data.signOut();
    }
  }

  Future<void> _setOption(String key, Object? value) async {
    final on = value == true;
    switch (key) {
      case 'auto_fullscreen':
        media.configure(autoFullscreen: on);
      case 'ad_level':
        if (value is! int || value < 0 || value > 3) return;
        media.configure(adLevel: value);
      case 'direct_video':
        media.configure(direct: on);
        // Dựng lại khung hiển thị trang.
        notifyListeners();
      default:
        return;
    }
    _pushState();
    if (!Account.instance.loggedIn) return;
    try {
      await Settings.instance.save({key: value});
    } on ApiException catch (e) {
      debugPrint('TvController: chưa lưu được $key: $e');
    }
  }

  Future<String?> _changePasscode(Object? old, Object? next) async {
    final p = Passcode.instance;
    if (p.enabled) {
      final error = await p.check('$old');
      if (error != null) return error;
    }
    if (next == null) {
      await p.clear();
      return null;
    }
    final weak = Passcode.weakness('$next');
    if (weak == null) await p.set('$next');
    return weak;
  }

  // ---- Nhập chữ ----

  /// Theo dõi ô nhập đang chọn để điện thoại tự bật bàn phím. Không gửi nội dung ô mật khẩu.
  static const _watchInput = '''
(function(){if(window.__kpInput)return;window.__kpInput=1;
function send(){var e=document.activeElement;while(e&&e.shadowRoot&&e.shadowRoot.activeElement)e=e.shadowRoot.activeElement;
var t=e?e.tagName:'';var skip=['button','submit','checkbox','radio','file','range','color','image','reset','hidden'];
var ok=e&&!e.readOnly&&!e.disabled&&((t==='INPUT'&&skip.indexOf(e.type)<0)||t==='TEXTAREA'||e.isContentEditable);
var pw=ok&&e.type==='password';
KPInput.postMessage(ok?JSON.stringify({type:pw?'password':(t==='INPUT'?e.type:'multiline'),
value:pw?'':String((t==='INPUT'||t==='TEXTAREA'?e.value:e.innerText)||'').slice(0,1000)}):'null')}
document.addEventListener('focusin',function(){setTimeout(send,30)},true);
document.addEventListener('focusout',function(){setTimeout(send,60)},true);send()})()''';

  /// Thay nội dung ô đang chọn, kể cả ô do React / Vue quản lý. false: ô nằm trong khung của trang khác.
  static const _fillInput = '''
(function(v){var e=document.activeElement;
try{for(;;){if(e&&e.shadowRoot&&e.shadowRoot.activeElement)e=e.shadowRoot.activeElement;
else if(e&&e.tagName==='IFRAME')e=e.contentDocument.activeElement;else break}}catch(x){return false}
if(!e)return false;var d=e.ownerDocument,f=e.tagName==='INPUT'||e.tagName==='TEXTAREA';
if(!f&&!e.isContentEditable)return false;
if(f)e.select();else d.execCommand('selectAll');
if(v)d.execCommand('insertText',false,v);else d.execCommand('delete');
if(f&&e.value!==v){var w=d.defaultView;
Object.getOwnPropertyDescriptor((e.tagName==='INPUT'?w.HTMLInputElement:w.HTMLTextAreaElement).prototype,'value').set.call(e,v);
e.dispatchEvent(new w.Event('input',{bubbles:true}))}return true})''';

  void _onInput(String json) {
    Map<String, Object?>? next;
    try {
      final j = jsonDecode(json);
      if (j is Map) {
        next = {'type': clip('${j['type']}', 20), 'value': clip('${j['value']}', 1000)};
      }
    } on FormatException {
      return;
    }
    _input = next;
    _typed = '';
    _pushState();
  }

  Future<void> _setText(String v) async {
    if (tab.home) return;
    if (await tab.askJs('$_fillInput(${jsonEncode(v)})')) return;
    // Ô nằm trong khung khác tên miền: gõ phần khác biệt so với lần trước bằng phím thật.
    final id = tab.nativeId;
    if (id == null) return;
    var same = 0;
    while (same < v.length && same < _typed.length && v[same] == _typed[same]) {
      same++;
    }
    final remove = _typed.length - same;
    if (remove > 0) await Native.key(id, Keys.del, times: remove);
    if (same < v.length) await Native.type(id, v.substring(same));
    _typed = v;
  }

  Future<void> _key(int code) async {
    final id = tab.nativeId;
    if (id != null && !tab.home) await Native.key(id, code);
  }

  void _onLoaded() {
    _input = null;
    _typed = '';
    unawaited(tab.runJs(_watchInput));
    if (zoom != 1) unawaited(_applyZoom());
  }

  Future<void> _applyZoom() => tab.runJs("document.documentElement.style.zoom='$zoom'");

  // ---- Remote của TV ----

  /// Đang xem web: phím remote điều khiển con trỏ; còn lại để giao diện Flutter dùng.
  bool _wasHome = true;

  void _updateCapture() {
    if (tab.home != _wasHome) {
      _wasHome = tab.home;
      final id = tab.nativeId;
      if (tab.home) _pauseAll();
      if (id != null) unawaited(Native.webActive(id, !tab.home));
    }
    final capture = !tab.home && !Passcode.instance.locked && !dialogOpen.value;
    if (capture == _capturing) return;
    _capturing = capture;
    _held.clear();
    unawaited(Native.captureKeys(capture));
    if (capture) _showCursor();
  }

  bool _capturing = false;
  final _held = <int>{};
  double _holdTime = 0;

  void _onKey(int code, bool down, int repeat) {
    const arrows = {Keys.up, Keys.down, Keys.left, Keys.right};
    if (arrows.contains(code)) {
      if (cinema && (code == Keys.left || code == Keys.right)) {
        if (down) unawaited(_media(code == Keys.left ? -10 : 10));
        return;
      }
      if (down) {
        if (_held.isEmpty) _holdTime = 0;
        _held.add(code);
        _wake();
      } else {
        _held.remove(code);
      }
      return;
    }
    if (!down || repeat > 0) return;
    switch (code) {
      case Keys.center || Keys.enter || Keys.numpadEnter:
        unawaited(cinema ? _media(0) : tapAtCursor());
      case Keys.back:
        unawaited(_back());
      case Keys.menu:
        unawaited(tab.goHome());
      case Keys.playPause || Keys.play || Keys.pause:
        unawaited(_media(0));
      case Keys.rewind:
        unawaited(_media(-10));
      case Keys.forward:
        unawaited(_media(10));
      case Keys.previous:
        unawaited(_media(-60));
      case Keys.next:
        unawaited(_media(60));
      case Keys.stop:
        _pauseAll();
        if (cinema) _leaveCinema();
      case Keys.captions:
        // Lần lượt: tắt → từng phụ đề → tắt.
        final v = media.video;
        if (v != null && v.captions.isNotEmpty) {
          media.command('cc', v.caption + 1 < v.captions.length ? v.caption + 1 : -1);
        }
    }
  }

  Future<void> _back() async {
    if (dialogOpen.value) {
      navigatorKey.currentState?.pop(false);
    } else if (cinema) {
      _leaveCinema();
    } else if (tab.home && (navigatorKey.currentState?.canPop() ?? false)) {
      navigatorKey.currentState!.pop();
    } else {
      await tab.back();
    }
  }

  /// seek = 0: phát / dừng; khác 0: tua số giây đó. Không tìm thấy video trên trang thì chạm tại con trỏ.
  Future<void> _media(double seek) async {
    if (tab.home) return;
    if (seek == 0 ? media.command('toggle') : media.command('seek', seek)) return;
    final ok = await tab.askJs('''
(function(s){var a=[].slice.call(document.querySelectorAll('video,audio'));
if(!a.length)return false;
var m=a.filter(function(x){return !x.paused})[0]||a.sort(function(x,y){return y.clientWidth*y.clientHeight-x.clientWidth*x.clientHeight})[0];
if(s)m.currentTime=Math.max(0,m.currentTime+s);else if(m.paused)m.play();else m.pause();return true})($seek)''');
    if (!ok && seek == 0) await tapAtCursor();
  }

  void _leaveCinema() {
    media.leaveCinema();
    tab.exitFullscreen();
  }

  void _pauseAll() {
    media.pauseAll();
    unawaited(tab.pauseMedia());
  }

  bool _wasCinema = false;

  void _onMediaChanged() {
    if (cinema == _wasCinema) return;
    _wasCinema = cinema;
    if (cinema) {
      _hide?.cancel();
      cursorVisible.value = false;
    }
  }

  // ---- Con trỏ ----

  /// Vị trí đang vẽ (tỉ lệ 0..1); trượt dần về [_target] nên vẫn mượt dù lệnh từ điện thoại đến theo lô.
  final cursor = ValueNotifier(const Offset(.5, .5));
  final cursorVisible = ValueNotifier(false);

  /// Màn hình TV chạy ticker khi giá trị này bật.
  final active = ValueNotifier(false);
  Offset _target = const Offset(.5, .5);
  Offset _scroll = Offset.zero;
  Timer? _hide;

  /// Kích thước màn hình (dp) và mật độ điểm ảnh, do màn hình TV cập nhật.
  Size screen = const Size(960, 540);
  double pixelRatio = 2;

  void moveBy(double dx, double dy) {
    _target = Offset((_target.dx + dx / screen.width).clamp(0, 1), (_target.dy + dy / screen.height).clamp(0, 1));
    _wake();
  }

  void _wake() {
    _showCursor();
    active.value = true;
  }

  void _showCursor() {
    cursorVisible.value = true;
    _hide?.cancel();
    _hide = Timer(Duration(seconds: cinema ? 2 : 5), () => cursorVisible.value = false);
  }

  void tick(double dt) {
    if (_held.isNotEmpty) {
      _holdTime += dt;
      final step = min(280 + 1100 * _holdTime, 1300) * dt;
      double axis(int neg, int pos) => (_held.contains(pos) ? 1.0 : 0) - (_held.contains(neg) ? 1.0 : 0);
      final dx = axis(Keys.left, Keys.right) * step;
      final dy = axis(Keys.up, Keys.down) * step;
      // Chạm mép trên / dưới thì cuộn trang.
      if ((dy < 0 && _target.dy <= .02) || (dy > 0 && _target.dy >= .98)) {
        _scroll -= Offset(0, dy);
        moveBy(dx, 0);
      } else {
        moveBy(dx, dy);
      }
    }
    final k = 1 - exp(-dt * 16);
    final id = tab.home ? null : tab.nativeId;
    final gap = _target - cursor.value;
    if (gap.distance > .0005) {
      cursor.value = gap.distance < .001 ? _target : cursor.value + gap * k;
      if (id != null) unawaited(Native.hover(id, cursor.value));
    }
    if (_scroll.distance > .5) {
      final part = _scroll.distance < 4 ? _scroll : _scroll * k;
      _scroll -= part;
      // Một nấc lăn chuột của Android tương ứng 64 dp.
      if (id != null) {
        unawaited(Native.scroll(id, cursor.value, -part.dx / 64, part.dy / 64));
      }
    } else {
      _scroll = Offset.zero;
    }
    if (_held.isEmpty && _scroll == Offset.zero && gap.distance <= .0005) {
      active.value = false;
    }
  }

  Future<void> tapAtCursor() async {
    if (dialogOpen.value) {
      navigatorKey.currentState?.pop(true);
      return;
    }
    cursor.value = _target;
    _showCursor();
    await Native.tap(Offset(_target.dx * screen.width, _target.dy * screen.height) * pixelRatio);
  }
}
