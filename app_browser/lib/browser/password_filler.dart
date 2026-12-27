import 'dart:async';
import 'dart:convert';

import '../core/native.dart';
import '../widgets/password_dialogs.dart';
import 'passwords.dart';
import 'tabs.dart';
import 'web_tab.dart';

/// Theo dõi ô mật khẩu trong một tab: tự điền khi trang có form đăng nhập, hỏi lưu sau khi đăng nhập xong.
///
/// Mọi tin từ trang đều không đáng tin (khung quảng cáo cũng gửi được), nên trang chỉ báo "có form" chứ không bao giờ
/// xin được mật khẩu: app tự chọn theo địa chỉ thật của tab và mã điền kiểm tra lại địa chỉ ngay trong trang.
class PasswordFiller {
  PasswordFiller(this._tab);

  static const channel = 'KPPass';

  final WebTab _tab;
  ({String site, String username, String password, DateTime at})? _typed;
  Timer? _offer;

  static bool get enabled => !Native.isTv;

  /// Gọi khi trang tải xong hoặc đổi địa chỉ; chạy lại nhiều lần không sao.
  void attach() {
    if (enabled && !_tab.home) unawaited(_tab.runJs(_watch));
  }

  /// Sang trang mới: chờ trang đó báo có form hay không rồi mới hỏi.
  void onStarted() => _offer?.cancel();

  void dispose() => _offer?.cancel();

  void onMessage(String json) {
    final Map<String, dynamic> m;
    try {
      m = jsonDecode(json) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    final username = m['u'];
    switch (m['t']) {
      case 'typed':
        final password = m['p'];
        final site = Passwords.siteOf(_tab.url);
        if (_tab.private || _tab.home || site == null || password is! String || password.isEmpty) return;
        if (password.length > Passwords.maxPassword || m['o'] != Uri.parse(_tab.url).origin) return;
        final name = username is String && username.length <= Passwords.maxUsername ? username.trim() : '';
        _typed = (site: site, username: name, password: password, at: DateTime.now());
      case 'form' when m['h'] == true:
        // Còn form: đăng nhập chưa xong hoặc sai mật khẩu.
        _offer?.cancel();
        if (!_tab.private && Passwords.instance.autofill) {
          unawaited(_auto(username is String ? username.trim() : ''));
        }
      case 'form':
        _offer?.cancel();
        // Form có thể hiện chậm sau khi trang tải xong.
        if (_typed != null) _offer = Timer(const Duration(milliseconds: 1500), () => unawaited(_ask()));
    }
  }

  Future<void> _auto(String username) async {
    // Trang khôi phục lúc mở app có thể tải xong trước danh sách mật khẩu.
    await Passwords.instance.ready;
    final found = Passwords.instance.forPage(_tab.url, _tab.space);
    if (found.isEmpty) return;
    // Trang đã biết tên đăng nhập (bước nhập mật khẩu riêng): chỉ điền đúng tài khoản đó.
    final match = username.isEmpty ? found : found.where((p) => p.username.toLowerCase() == username.toLowerCase());
    if (match.isNotEmpty) await _fill(match.first, force: false);
  }

  /// Người dùng tự chọn tài khoản: ghi đè cả ô đã có chữ.
  Future<void> fill(SavedPassword p) async {
    await _fill(p, force: true);
    await Passwords.instance.markUsed(p);
  }

  Future<void> _fill(SavedPassword p, {required bool force}) async {
    final url = await _tab.controller.currentUrl();
    if (url == null || !Passwords.instance.forPage(url, p.space).any((x) => Passwords.same(x, p))) return;
    final args = [p.username, p.password, force].map(jsonEncode).join(',');
    await _tab.runJs(
      '(function(){if(location.origin===${jsonEncode(Uri.parse(url).origin)}&&window.__kpPass)__kpPass.fill($args)})()',
    );
  }

  Future<void> _ask() async {
    final t = _typed;
    _typed = null;
    final store = Passwords.instance;
    if (t == null || DateTime.now().difference(t.at) > const Duration(minutes: 3)) return;
    if (store.broken) return;
    final all = store.items.where((p) => p.site == t.site).toList();
    final known = all.where((p) => p.space == _tab.space).toList();
    // Vừa chọn điền mật khẩu của space Chung thì cũng không cần lưu lại.
    final same = [
      ...known,
      ...all.where((p) => p.space.isEmpty),
    ].where((p) => p.password == t.password && (t.username.isEmpty || p.username == t.username));
    if (same.isNotEmpty) return store.markUsed(same.first);
    if (!store.offerSave || store.isNever(t.site, _tab.space)) return;
    if (!_tab.embedded && Tabs.instance.current != _tab) return;
    final old = known.where((p) => p.username == t.username).firstOrNull;
    await askSavePassword(site: t.site, username: t.username, password: t.password, space: _tab.space, old: old);
  }

  /// Chỉ chạy ở khung chính của trang.
  static const _watch = r'''
(function(){
if(window!==window.top||window.__kpPass||!window.KPPass)return;
var seen=new WeakSet(),had=null,timer=0;
function send(m){try{KPPass.postMessage(JSON.stringify(m))}catch(x){}}
function vis(e){if(!e.isConnected||e.disabled)return false;var r=e.getBoundingClientRect();
return r.width>1&&r.height>1&&getComputedStyle(e).visibility!=='hidden'}
function list(root){return Array.prototype.slice.call(root.querySelectorAll('input'))}
// Nhớ cả ô mật khẩu đang được bật "hiện mật khẩu" (đổi sang type=text).
function pass(){return list(document).filter(function(e){if(e.type==='password')seen.add(e);return seen.has(e)&&vis(e)})}
function user(p){
var l=list(p.form||document).filter(function(e){
return !seen.has(e)&&/^(text|email|tel)$/.test(e.type)&&(e.compareDocumentPosition(p)&4)});
function named(e){return /username|email/.test(e.autocomplete||'')||e.type==='email'}
var v=l.filter(vis);
return v.filter(named).pop()||v.pop()||l.filter(named).pop()}
function grab(){
var l=pass().filter(function(e){return e.value});if(!l.length)return;
// Form đổi mật khẩu: ô đầu là mật khẩu cũ, ô thứ hai là mật khẩu mới.
var p=l.length>2||(l.length===2&&l[0].value!==l[1].value)?l[1]:l[0],u=user(l[0]);
send({t:'typed',o:location.origin,u:u?u.value:'',p:p.value})}
function check(){timer=0;var l=pass(),h=l.length>0;if(h===had)return;had=h;
var u=h&&user(l[0]);send({t:'form',h:h,u:u?u.value:''})}
function set(e,v){Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(e,v);
['input','change'].forEach(function(t){e.dispatchEvent(new Event(t,{bubbles:true}))})}
Object.defineProperty(window,'__kpPass',{value:Object.freeze({fill:function(u,p,force){
var l=pass().filter(function(e){return !e.readOnly}),e=l[0];
if(!e){
// Trang hỏi tên đăng nhập trước, mật khẩu ở bước sau.
var n=force&&u&&list(document).filter(function(x){
return vis(x)&&!x.readOnly&&(/username|email/.test(x.autocomplete||'')||x.type==='email')})[0];
if(n)set(n,u);return}
var n=user(e);
if(!force&&(l.length>1||e.value||/new-password/.test(e.autocomplete||'')||(n&&n.value&&n.value.trim().toLowerCase()!==u.toLowerCase())))return;
if(n&&u&&!n.readOnly&&n.value!==u)set(n,u);
set(e,p)}})});
addEventListener('submit',grab,true);
addEventListener('click',function(e){var t=e.target;
if(t&&t.closest&&t.closest('button,input[type=submit],input[type=button],input[type=image],[role=button],a'))grab()},true);
addEventListener('keydown',function(e){if(e.key==='Enter')grab()},true);
new MutationObserver(function(){if(!timer)timer=setTimeout(check,400)}).observe(document,
{childList:true,subtree:true,attributes:true,attributeFilter:['type','style','class','hidden']});
check()})()''';
}
