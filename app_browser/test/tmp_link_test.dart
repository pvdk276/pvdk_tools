import 'dart:async';
import 'dart:io';
import 'package:app_browser/core/api.dart';
import 'package:app_browser/core/store.dart';
import 'package:app_browser/remote/link.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('link', () async {
    HttpOverrides.global = null;
    final l = File('/tmp/claude-1000/s/330058940274/scratchpad/link.txt').readAsLinesSync();
    SharedPreferences.setMockInitialValues({'api_url': 'http://127.0.0.1:8099/api'});
    await initStore();
    Api.instance.token = l[0];
    final got = <Map<String, dynamic>>[];
    final sw = Stopwatch()..start();
    late RemoteLink tv, ph;
    final stateSeen = Completer<void>();
    final done = Completer<void>();
    tv = RemoteLink(uid: l[2], secret: l[3], isTv: true, onChanged: () {}, onError: (e) => print('tv err $e'), onMessage: (m) {
      if (m['t'] == 'hello') return tv.send({'t': 'state', 'title': 'Xin chào 👋'});
      got.add(m);
      if (m['t'] == 'enter') done.complete();
    });
    while (!tv.joined && sw.elapsed.inSeconds < 15) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    print('tv joined ${sw.elapsedMilliseconds}ms');
    var hi = false;
    ph = RemoteLink(uid: l[2], secret: l[3], isTv: false, onError: (e) => print('phone err $e'), onChanged: () {
      if (ph.peerOnline && !hi) { hi = true; ph.send({'t': 'hello'}); }
    }, onMessage: (m) { print('phone got $m'); if (!stateSeen.isCompleted) stateSeen.complete(); });
    await stateSeen.future.timeout(const Duration(seconds: 15));
    // 3 giay re lien tuc 60Hz
    for (var i = 0; i < 180; i++) {
      ph.send({'t': 'move', 'x': 1.0, 'y': .5});
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    final t = sw.elapsedMilliseconds;
    ph.send({'t': 'text', 'v': 'mật khẩu 123'});
    ph.send({'t': 'enter'});
    await done.future.timeout(const Duration(seconds: 10));
    final moves = got.where((m) => m['t'] == 'move');
    print('last cmd latency ${sw.elapsedMilliseconds - t}ms; batches ${moves.length}; sum x ${moves.fold<double>(0, (a, m) => a + m['x'])}; text ${got.where((m) => m['t'] == 'text')}');
    await tv.close();
    await ph.close();
  }, timeout: const Timeout(Duration(seconds: 50)));
}
