import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../screens/driving_screen.dart';
import 'nav_key.dart';

/// Chế độ lái xe: màn hình to, giữ sáng, cập nhật thông tin đường liên tục — để điện thoại trên giá đỡ
/// trong khi màn hình xe (Android Auto) chạy Google Maps dẫn đường.
/// Bật / tắt bằng tay, hoặc tự mở khi điện thoại kết nối Android Auto (tắt được trong menu).
class DrivingMode extends ChangeNotifier {
  DrivingMode._();

  static final instance = DrivingMode._();

  static const _channel = EventChannel('vn.pvdk.navigation/car_connection');
  static const _prefAuto = 'driving_auto_on_car';

  bool active = false;

  /// Tự mở khi kết nối Android Auto (mặc định bật).
  bool autoOnCar = true;

  /// Điện thoại đang kết nối Android Auto / xe chạy Android Automotive.
  bool carConnected = false;

  Route<void>? _route;
  bool _openedByCar = false;
  StreamSubscription<dynamic>? _sub;

  Future<void> init() async {
    autoOnCar = (await SharedPreferences.getInstance()).getBool(_prefAuto) ?? true;
    if (Platform.isAndroid) {
      _sub ??= _channel.receiveBroadcastStream().listen((t) => _onCar(t is int ? t : 0), onError: (_) {});
    }
    notifyListeners();
  }

  void _onCar(int type) {
    final connected = type != 0;
    if (connected == carConnected) return;
    carConnected = connected;
    notifyListeners();
    if (connected && autoOnCar && !active) {
      open(byCar: true);
    } else if (!connected && active && _openedByCar) {
      // Rút cáp / tắt máy xe: đóng chế độ do xe tự mở (người dùng tự mở thì giữ nguyên).
      close();
    }
  }

  Future<void> setAutoOnCar(bool v) async {
    autoOnCar = v;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setBool(_prefAuto, v);
  }

  void toggle() => active ? close() : open();

  void open({bool byCar = false}) {
    final nav = navigatorKey.currentState;
    if (active) return;
    if (nav == null) {
      // App vừa khởi động (đã cắm xe sẵn): đợi Navigator dựng xong rồi mở.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (navigatorKey.currentState != null) open(byCar: byCar);
      });
      return;
    }
    _openedByCar = byCar;
    final route = MaterialPageRoute<void>(builder: (_) => const DrivingScreen(), fullscreenDialog: true);
    _route = route;
    nav.push(route).whenComplete(() {
      if (_route == route) _route = null;
    });
  }

  void close() {
    final nav = navigatorKey.currentState;
    final route = _route;
    if (nav == null || route == null || !route.isActive) return;
    nav.removeRoute(route);
  }

  /// DrivingScreen báo khi hiện / đóng (kể cả đóng bằng nút Back).
  void setActive(bool v) {
    if (active == v) return;
    active = v;
    if (!v) _openedByCar = false;
    // Gọi từ initState / dispose của DrivingScreen (giữa lúc dựng khung hình): thanh thông tin đường ở đáy là widget
    // cha (MaterialApp.builder) nên không dựng lại được ngay → báo sau khung hình, nếu không thanh đáy vẫn hiện
    // chồng với thông tin đường phía trên của Chế độ lái xe.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => notifyListeners());
    } else {
      notifyListeners();
    }
  }
}
