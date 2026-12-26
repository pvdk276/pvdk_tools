import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/account.dart';
import '../../core/api.dart';
import '../../core/native.dart';
import '../../core/urls.dart';
import '../../widgets/common.dart';
import '../../widgets/glass.dart';

/// TV đăng nhập bằng mã: hiện 6 số, người dùng nhập trên điện thoại đã đăng nhập — không phải gõ mật khẩu bằng remote.
class TvPairScreen extends StatefulWidget {
  const TvPairScreen({super.key});

  @override
  State<TvPairScreen> createState() => _TvPairScreenState();
}

class _TvPairScreenState extends State<TvPairScreen> {
  String? _code;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  /// Xin mã → hỏi kết quả mỗi 3 giây → hết hạn thì xin mã mới, đến khi đăng nhập xong hoặc rời màn hình.
  Future<void> _run() async {
    while (mounted) {
      try {
        final res = await Api.instance.post('browser/pair', {'device_name': clip(Native.deviceName, 100)});
        if (!mounted) return;
        setState(() {
          _code = res['code'] as String;
          _error = null;
        });
        if (await _poll(res['device_code'] as String)) return;
      } on ApiException catch (e) {
        if (!mounted) return;
        setState(() {
          _code = null;
          _error = e.message;
        });
        await Future<void>.delayed(const Duration(seconds: 10));
      }
    }
  }

  Future<bool> _poll(String deviceCode) async {
    while (mounted) {
      await Future<void>.delayed(const Duration(seconds: 3));
      if (!mounted) return true;
      try {
        final res = await Api.instance.post('browser/pair/poll', {
          'device_code': deviceCode,
          'device_name': clip(Native.deviceName, 80),
        });
        if (res['status'] == 'approved') {
          await Account.instance.accept(res);
          return true;
        }
      } on ApiException catch (e) {
        // 410: mã hết hạn. Lỗi khác (mất mạng): hỏi tiếp với mã cũ.
        if (e.status == 410) return false;
      }
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    Widget step(String n, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          CircleAvatar(
            radius: 15,
            backgroundColor: cs.primary,
            child: Text(
              n,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(child: Text(text, style: tt.bodyLarge)),
        ],
      ),
    );
    return Ambient(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Center(
          child: SizedBox(
            width: 800,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Kết nối điện thoại', style: tt.headlineLarge),
                      const SizedBox(height: 22),
                      step('1', 'Mở KP Browser trên điện thoại và đăng nhập'),
                      step('2', 'Chọn Điều khiển TV → Thêm TV'),
                      step('3', 'Nhập mã bên cạnh'),
                      const SizedBox(height: 10),
                      TextButton(
                        autofocus: true,
                        onPressed: Account.instance.skip,
                        child: const Text('Dùng không cần đăng nhập'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 40),
                Glass(
                  borderRadius: BorderRadius.circular(36),
                  child: SizedBox(
                    width: 330,
                    height: 210,
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Center(
                        child: _code != null
                            ? Text(
                                '${_code!.substring(0, 3)} ${_code!.substring(3)}',
                                style: const TextStyle(fontSize: 62, fontWeight: FontWeight.w700, letterSpacing: 2),
                              )
                            : _error != null
                            ? Text(_error!, textAlign: TextAlign.center)
                            : const CircularProgressIndicator(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
