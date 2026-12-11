import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'models.dart';

/// App bản đồ dùng để dẫn đường (app này chỉ tìm địa điểm, không tự dẫn đường).
enum MapApp {
  google('Google Maps'),

  /// Mở bằng URI `geo:` chuẩn của Android: hiện danh sách app bản đồ đã cài (Vietmap, Waze...).
  other('Vietmap / app bản đồ khác');

  const MapApp(this.label);

  final String label;
}

class MapLauncher {
  static const _prefKey = 'map_app';

  /// Lựa chọn đã ghi nhớ; null = hỏi mỗi lần.
  static Future<MapApp?> preferred() async {
    final v = (await SharedPreferences.getInstance()).getString(_prefKey);
    return MapApp.values.where((a) => a.name == v).firstOrNull;
  }

  static Future<void> setPreferred(MapApp? app) async {
    final prefs = await SharedPreferences.getInstance();
    app == null ? await prefs.remove(_prefKey) : await prefs.setString(_prefKey, app.name);
  }

  /// Mở [place] trong [app]; trả false nếu máy không có app nào mở được.
  static Future<bool> open(Place place, MapApp app) async {
    final lat = place.lat!.toStringAsFixed(6);
    final lng = place.lng!.toStringAsFixed(6);
    final label = Uri.encodeComponent(place.name);
    final candidates = switch (app) {
      MapApp.google => [
        // Vào thẳng chế độ dẫn đường bằng ô tô.
        Uri.parse('google.navigation:q=$lat,$lng&mode=d'),
        // Máy không có app Google Maps: mở bản web.
        Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$lat,$lng&travelmode=driving'),
      ],
      MapApp.other => [Uri.parse('geo:$lat,$lng?q=$lat,$lng($label)')],
    };
    for (final uri in candidates) {
      try {
        if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return true;
      } catch (_) {
        // Thử cách tiếp theo.
      }
    }
    return false;
  }
}
