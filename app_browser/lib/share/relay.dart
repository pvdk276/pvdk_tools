import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;

import '../core/api.dart';

/// Chuyển tệp qua backend_tools khi hai máy không nối trực tiếp được.
///
/// Dữ liệu cắt khúc và mã hóa AES-256-GCM bằng khóa riêng của lượt gửi (trao qua phần bắt tay đã mã hóa):
/// máy chủ chỉ giữ tạm vài khúc không đọc được, bên nhận lấy xong là xóa.
class Relay {
  Relay(this.id, this.key, {required this.running});

  static const chunk = 900 * 1024;
  static const _parallel = 3;
  static const _stall = Duration(minutes: 2);

  static List<int> newKey() {
    final r = Random.secure();
    return List.generate(32, (_) => r.nextInt(256));
  }

  final String id;
  final List<int> key;

  /// false khi lượt gửi bị hủy: ngừng ngay.
  final bool Function() running;
  final _http = http.Client();

  Future<http.Response> _request(String method, String path, [Uint8List? body]) async {
    final req = http.Request(method, Uri.parse('${Api.instance.baseUrl}/browser/share/relay/$id$path'))
      ..headers.addAll({'Accept': 'application/json', 'Authorization': 'Bearer ${Api.instance.token}'});
    if (body != null) {
      req.headers['Content-Type'] = 'application/octet-stream';
      req.bodyBytes = body;
    }
    return http.Response.fromStream(await _http.send(req)).timeout(const Duration(seconds: 60));
  }

  /// Lặp đến khi [accept] trả giá trị; mạng chập chờn hay máy chủ bận thì thử lại, quá 2 phút thì bỏ.
  Future<T?> _retry<T>(Future<http.Response> Function() send, T? Function(http.Response) accept) async {
    final since = DateTime.now();
    var wait = 200;
    while (running()) {
      try {
        final res = await send();
        final v = accept(res);
        if (v != null) return v;
        if (const {401, 403, 404, 413, 422, 507}.contains(res.statusCode)) {
          throw ApiException('Máy chủ từ chối chuyển tệp (${res.statusCode}).', res.statusCode);
        }
      } on ApiException {
        rethrow;
      } on Exception {
        // Mất mạng tạm thời.
      }
      if (DateTime.now().difference(since) > _stall) throw ApiException('Mất kết nối khi chuyển tệp qua máy chủ');
      await Future<void>.delayed(Duration(milliseconds: wait));
      wait = min(wait * 2, 1500);
    }
    return null;
  }

  Future<void> upload(Stream<List<int>> data, void Function(int bytes) onSent) async {
    final jobs = <Future<void>>[];
    var n = 0;
    Future<void> push(Uint8List plain) async {
      final i = n++;
      final job = _uploadOne(i, plain, onSent);
      // Lỗi được báo khi tới lượt chờ khúc này; chặn cảnh báo "lỗi không ai bắt" trong lúc đó.
      job.ignore();
      jobs.add(job);
      if (jobs.length >= _parallel) await jobs.removeAt(0);
    }

    var buffer = BytesBuilder(copy: false);
    await for (final block in data) {
      if (!running()) return;
      var at = 0;
      while (at < block.length) {
        final end = min(at + chunk - buffer.length, block.length);
        buffer.add(block.sublist(at, end));
        at = end;
        if (buffer.length == chunk) {
          await push(buffer.takeBytes());
          buffer = BytesBuilder(copy: false);
        }
      }
    }
    if (buffer.isNotEmpty) await push(buffer.takeBytes());
    for (final j in jobs) {
      await j;
    }
  }

  Future<void> _uploadOne(int n, Uint8List plain, void Function(int) onSent) async {
    final body = await _crypt(plain, key, '$id|$n', encrypt: true);
    final ok = await _retry(() => _request('PUT', '/$n', body), (r) => r.statusCode == 204 ? true : null);
    if (ok != null) onSent(plain.length);
  }

  /// Nhận đủ [total] byte, gọi [onData] đúng thứ tự.
  Future<void> download(int total, void Function(Uint8List data) onData) async {
    final count = (total / chunk).ceil();
    final jobs = <Future<Uint8List?>>[];
    var next = 0;
    for (var n = 0; n < count; n++) {
      while (jobs.length < _parallel && next < count) {
        final job = _downloadOne(next++, n);
        job.ignore();
        jobs.add(job);
      }
      final data = await jobs.removeAt(0);
      if (data == null || !running()) return;
      onData(data);
    }
  }

  Future<Uint8List?> _downloadOne(int n, int done) async {
    final body = await _retry(() => _request('GET', '/$n?done=$done'), (r) => r.statusCode == 200 ? r.bodyBytes : null);
    return body == null ? null : _crypt(body, key, '$id|$n', encrypt: false);
  }

  static Future<Uint8List> _crypt(Uint8List data, List<int> key, String aad, {required bool encrypt}) =>
      Isolate.run(() async {
        final aes = AesGcm.with256bits();
        final k = SecretKey(key);
        if (encrypt) {
          return (await aes.encrypt(data, secretKey: k, aad: utf8.encode(aad))).concatenation();
        }
        final box = SecretBox.fromConcatenation(data, nonceLength: 12, macLength: 16);
        return Uint8List.fromList(await aes.decrypt(box, secretKey: k, aad: utf8.encode(aad)));
      });

  /// Xóa phần còn lại trên máy chủ.
  Future<void> close() async {
    try {
      await _request('DELETE', '').timeout(const Duration(seconds: 10));
    } catch (_) {
      // Máy chủ tự dọn sau 30 phút.
    }
    _http.close();
  }
}
