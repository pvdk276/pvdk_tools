import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/auth.dart';
import '../core/config.dart';
import '../core/custom_signs.dart';
import '../core/driving_mode.dart';
import '../core/location.dart';
import '../core/map_launcher.dart';
import '../core/road_area.dart';
import '../core/settings.dart';
import '../core/sync.dart';
import '../widgets/common.dart';
import '../widgets/open_place.dart';
import 'custom_signs_screen.dart';
import 'login_screen.dart';
import 'regions_screen.dart';
import 'sign_settings_screen.dart';

/// Cài đặt: tài khoản, ẩn / hiện thông báo, ghi chú, tải trước khi mất mạng, lái xe & bản đồ.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  (int, int)? _usage;
  MapApp? _mapApp;
  bool _mapLoaded = false;
  (int, int)? _downloading;

  /// Tình trạng dịch vụ máy chủ; lỗi = chuỗi thông báo.
  Map<String, dynamic>? _status;
  String? _statusError;
  bool _statusLoading = false;

  @override
  void initState() {
    super.initState();
    _refreshUsage();
    _refreshMapApp();
    _refreshStatus();
  }

  Future<void> _refreshStatus() async {
    setState(() => _statusLoading = true);
    try {
      final st = await NavApi.instance.status();
      if (mounted) {
        setState(() {
          _status = st;
          _statusError = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _statusError = '$e');
    } finally {
      if (mounted) setState(() => _statusLoading = false);
    }
  }

  static String _num(int n) => n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');

  /// Mỗi khóa Vietmap một dòng: đã dùng / quota / còn lại, đang dùng hay đang bị từ chối.
  List<Widget> _serviceTiles(ColorScheme cs) {
    if (_status == null) {
      return [
        ListTile(
          leading: _icon(Icons.dns_rounded, const Color(0xFF8E8E93)),
          title: Text(_statusLoading ? 'Đang kiểm tra máy chủ…' : 'Không lấy được tình trạng máy chủ'),
          subtitle: _statusError == null ? null : Text(_statusError!),
          trailing: _statusLoading
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.refresh_rounded),
          onTap: _statusLoading ? null : _refreshStatus,
        ),
      ];
    }
    final keys = [for (final k in _status!['vietmap'] as List? ?? const []) Map<String, dynamic>.from(k as Map)];
    return [
      for (final k in keys)
        () {
          final used = (k['used_total'] as num?)?.toInt() ?? 0;
          final month = (k['used_month'] as num?)?.toInt() ?? 0;
          final quota = (k['quota'] as num?)?.toInt();
          final remaining = (k['remaining'] as num?)?.toInt();
          final rejected = k['rejected'] == true;
          final last = k['last_rejected'] is Map ? Map<String, dynamic>.from(k['last_rejected'] as Map) : null;
          final color = rejected
              ? const Color(0xFFFF3B30)
              : quota != null && remaining! < quota * .1
              ? const Color(0xFFFF9500)
              : const Color(0xFF34C759);
          final lines = [
            quota != null ? 'Tháng này còn ${_num(remaining!)} / ${_num(quota)} lượt' : 'Chưa khai hạn mức tháng (VIETMAP_QUOTA)',
            'Tháng này đã dùng ${_num(month)} · tổng ${_num(used)} lượt',
            if (rejected)
              'Đang bị từ chối${last?['status'] == 423 ? ' (hết quota)' : last?['status'] == 429 ? ' (quá tải)' : ''} — đã chuyển khóa khác',
          ];
          return ListTile(
            leading: _icon(Icons.vpn_key_rounded, color),
            title: Row(
              children: [
                Text('Vietmap · ${k['name']}'),
                if (k['active'] == true) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(color: cs.primary.withValues(alpha: .12), borderRadius: BorderRadius.circular(6)),
                    child: Text('đang dùng', style: TextStyle(fontSize: 11, color: cs.primary, fontWeight: FontWeight.w600)),
                  ),
                ],
              ],
            ),
            subtitle: Text(lines.join('\n')),
            isThreeLine: lines.length > 1,
          );
        }(),
      ListTile(
        leading: _icon(Icons.smart_toy_rounded, _status!['ai_online'] == true ? const Color(0xFF34C759) : const Color(0xFF8E8E93)),
        title: const Text('Trợ lý AI'),
        subtitle: Text(_status!['ai_online'] == true ? 'Đang hoạt động' : 'Đang tắt — trợ lý hiểu câu theo từ khóa'),
      ),
      ListTile(
        leading: _icon(Icons.signpost_rounded, _status!['overpass_down'] == true ? const Color(0xFFFF9500) : const Color(0xFF34C759)),
        title: const Text('Dữ liệu đường (OpenStreetMap)'),
        subtitle: Text(
          '${_status!['overpass_down'] == true ? 'Tạm lỗi — dùng dữ liệu đường đã lưu' : 'Hoạt động'}'
          '${_status!['saved_tiles'] != null ? ' · máy chủ đã lưu ${_status!['saved_tiles']} ô' : ''}',
        ),
        trailing: IconButton(icon: const Icon(Icons.refresh_rounded), tooltip: 'Kiểm tra lại', onPressed: _refreshStatus),
      ),
    ];
  }

  Future<void> _refreshUsage() async {
    final u = await RoadArea.instance.diskUsage();
    if (mounted) setState(() => _usage = u);
  }

  Future<void> _refreshMapApp() async {
    final a = await MapLauncher.preferred();
    if (mounted) {
      setState(() {
        _mapApp = a;
        _mapLoaded = true;
      });
    }
  }

  String _syncStatus() {
    final s = SyncService.instance;
    if (s.running) return 'Đang đồng bộ…';
    if (s.error != null) return 'Chưa đồng bộ được (sẽ tự thử lại): ${s.error}';
    final t = s.lastSync;
    if (t == null) return 'Chưa đồng bộ';
    return 'Đã đồng bộ lúc ${_hm(t)} ${t.day}/${t.month}';
  }

  static String _hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  static String _size(int bytes) =>
      bytes < 1024 * 1024 ? '${(bytes / 1024).toStringAsFixed(0)} KB' : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';

  Future<void> _logout() async {
    if (await Auth.instance.logout()) return;
    if (!mounted) return;
    // Còn thay đổi chưa gửi được (mất mạng): hỏi trước khi xóa khỏi máy.
    final force = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Chưa đồng bộ xong'),
        content: const Text(
          'Một số yêu thích / ghi chú chưa gửi được lên máy chủ (có thể do mất mạng). Đăng xuất bây giờ sẽ mất các thay đổi này.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Ở lại')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Vẫn đăng xuất')),
        ],
      ),
    );
    if (force == true) await Auth.instance.logout(force: true);
  }

  Future<void> _downloadAround() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final pos = await LocationService.current();
      final radius = AppSettings.instance.prefetchKm.clamp(2, 10).toDouble();
      final ok = await RoadArea.instance.downloadAround(pos.latitude, pos.longitude, radius, (done, total) {
        if (mounted) setState(() => _downloading = (done, total));
      });
      messenger.showSnackBar(SnackBar(content: Text('Đã lưu dữ liệu đường $ok ô quanh bạn (bán kính ${radius.toInt()} km).')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _downloading = null);
      _refreshUsage();
    }
  }

  Future<void> _clearTiles() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa dữ liệu đường đã tải?'),
        content: const Text('Khi mất mạng sẽ không tra được thông tin đường cho tới khi app tải lại.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Xóa')),
        ],
      ),
    );
    if (ok != true) return;
    await RoadArea.instance.clear();
    _refreshUsage();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Cài đặt'), backgroundColor: cs.surfaceContainerLow),
      body: ListenableBuilder(
        listenable: Listenable.merge([AppSettings.instance, Auth.instance, SyncService.instance, DrivingMode.instance]),
        builder: (context, _) {
          final s = AppSettings.instance;
          final auth = Auth.instance;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              const SectionHeader('Tài khoản'),
              SectionCard(
                children: [
                  if (auth.loggedIn) ...[
                    ListTile(
                      leading: _icon(Icons.account_circle_rounded, cs.primary),
                      title: Text(auth.name?.isNotEmpty == true ? auth.name! : (auth.email ?? 'Tài khoản')),
                      subtitle: Text(auth.email ?? ''),
                    ),
                    ListTile(
                      leading: _icon(
                        SyncService.instance.error != null ? Icons.cloud_off_rounded : Icons.cloud_done_rounded,
                        SyncService.instance.error != null ? const Color(0xFFFF9500) : const Color(0xFF34C759),
                      ),
                      title: const Text('Đồng bộ yêu thích, ghi chú & biển báo'),
                      subtitle: Text(_syncStatus()),
                      trailing: SyncService.instance.running
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.sync_rounded),
                      onTap: SyncService.instance.running ? null : SyncService.instance.sync,
                    ),
                    ListTile(
                      leading: _icon(Icons.logout_rounded, const Color(0xFFFF3B30)),
                      title: const Text('Đăng xuất', style: TextStyle(color: Color(0xFFFF3B30))),
                      onTap: _logout,
                    ),
                  ] else
                    ListTile(
                      leading: _icon(Icons.account_circle_rounded, cs.primary),
                      title: const Text('Đăng nhập / Đăng ký'),
                      subtitle: const Text('Lưu yêu thích và ghi chú lên máy chủ, dùng trên nhiều máy'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LoginScreen(canSkip: false))),
                    ),
                ],
              ),

              const SectionHeader('Hiển thị & thông báo'),
              SectionCard(
                children: [
                  _switch(
                    Icons.view_agenda_rounded,
                    const Color(0xFF007AFF),
                    'Thanh thông tin đường',
                    'Tên đường, tốc độ, biển báo ở đáy màn hình',
                    s.showRoadBar,
                    s.setShowRoadBar,
                  ),
                  _switch(
                    Icons.info_outline_rounded,
                    const Color(0xFF8E8E93),
                    'Chú thích nguồn dữ liệu',
                    '"Theo OpenStreetMap — luôn tuân theo biển báo thực tế". Mất mạng / lỗi vẫn luôn báo',
                    s.showDataNote,
                    s.setShowDataNote,
                  ),
                  ListTile(
                    leading: _icon(Icons.traffic_rounded, const Color(0xFFFF9500)),
                    title: const Text('Biển báo hiển thị'),
                    subtitle: Text(() {
                      final hidden = AppSettings.signGroups.where((g) => !s.groupVisible(g)).length;
                      return hidden == 0 ? 'Hiện tất cả' : 'Đang ẩn $hidden loại — cả trên Android Auto';
                    }()),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SignSettingsScreen())),
                  ),
                  ListenableBuilder(
                    listenable: CustomSigns.instance,
                    builder: (context, _) => ListTile(
                      leading: _icon(Icons.edit_road_rounded, const Color(0xFFFF3B30)),
                      title: const Text('Sửa biển báo'),
                      subtitle: Text(
                        CustomSigns.instance.items.isEmpty
                            ? 'Thêm biển còn thiếu, sửa hoặc ẩn biển sai ở một đoạn đường'
                            : '${CustomSigns.instance.items.length} biển của bạn — ưu tiên hơn dữ liệu OSM',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CustomSignsScreen())),
                    ),
                  ),
                  _switch(
                    Icons.speed_rounded,
                    const Color(0xFFFF3B30),
                    'Cảnh báo vượt tốc độ',
                    'Tốc độ chuyển màu đỏ khi vượt tốc độ tối đa',
                    s.speedWarning,
                    s.setSpeedWarning,
                  ),
                ],
              ),

              const SectionHeader('Ghi chú đoạn đường'),
              SectionCard(
                children: [
                  _switch(
                    Icons.sticky_note_2_rounded,
                    const Color(0xFFE6A700),
                    'Nhắc khi tới gần ghi chú',
                    'Trên thanh thông tin, Chế độ lái xe và Android Auto',
                    s.noteAlerts,
                    s.setNoteAlerts,
                  ),
                  _switch(
                    Icons.record_voice_over_rounded,
                    const Color(0xFFAF52DE),
                    'Đọc to ghi chú',
                    'Ở Chế độ lái xe',
                    s.noteVoice && s.noteAlerts,
                    s.noteAlerts ? s.setNoteVoice : null,
                  ),
                  _choice(
                    Icons.social_distance_rounded,
                    const Color(0xFF34C759),
                    'Nhắc trước',
                    s.noteDistance,
                    AppSettings.noteDistances,
                    (v) => '$v m',
                    s.noteAlerts ? s.setNoteDistance : null,
                  ),
                ],
              ),

              const SectionHeader('Ngoại tuyến (hầm, đèo, sóng yếu)'),
              SectionCard(
                children: [
                  _switch(
                    Icons.download_for_offline_rounded,
                    const Color(0xFF5856D6),
                    'Tải trước dữ liệu đường',
                    'Đường chính phía trước theo hướng đi, dùng khi mất mạng',
                    s.offlineRoads,
                    s.setOfflineRoads,
                  ),
                  _choice(
                    Icons.route_rounded,
                    const Color(0xFF5856D6),
                    'Tải trước phía trước',
                    s.prefetchKm,
                    AppSettings.prefetchDistances,
                    (v) => '$v km',
                    s.offlineRoads ? s.setPrefetchKm : null,
                  ),
                  _switch(
                    Icons.local_gas_station_rounded,
                    const Color(0xFFFF9500),
                    'Tải sẵn cây xăng & trạm dừng nghỉ',
                    'Khi ở Chế độ lái xe, mỗi ~10 km',
                    s.prefetchPlaces,
                    s.setPrefetchPlaces,
                  ),
                  ListTile(
                    leading: _icon(Icons.travel_explore_rounded, const Color(0xFF007AFF)),
                    title: const Text('Tải ngay khu vực quanh tôi'),
                    subtitle: Text(
                      switch (_downloading) {
                        (final done, final total) => 'Đang tải $done / $total ô…',
                        null => 'Bán kính ${s.prefetchKm.clamp(2, 10)} km — trước khi vào vùng sóng yếu',
                      },
                    ),
                    trailing: _downloading == null
                        ? const Icon(Icons.download_rounded)
                        : const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                    onTap: _downloading == null ? _downloadAround : null,
                  ),
                  ListTile(
                    leading: _icon(Icons.map_rounded, const Color(0xFF34C759)),
                    title: const Text('Vùng bản đồ đã lưu'),
                    subtitle: const Text('Chọn vùng trên bản đồ để máy chủ tải sẵn, rồi tải về máy'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () async {
                      await Navigator.push(context, MaterialPageRoute(builder: (_) => const RegionsScreen()));
                      _refreshUsage();
                    },
                  ),
                  ListTile(
                    leading: _icon(Icons.delete_outline_rounded, const Color(0xFF8E8E93)),
                    title: const Text('Xóa dữ liệu đã tải'),
                    subtitle: Text(_usage == null ? '…' : '${_usage!.$1} ô · ${_size(_usage!.$2)}'),
                    onTap: _downloading == null && (_usage?.$1 ?? 0) > 0 ? _clearTiles : null,
                  ),
                ],
              ),

              const SectionHeader('Lái xe & bản đồ'),
              SectionCard(
                children: [
                  _switch(
                    Icons.directions_car_filled_rounded,
                    const Color(0xFF007AFF),
                    'Tự bật Chế độ lái xe',
                    'Khi điện thoại kết nối Android Auto',
                    DrivingMode.instance.autoOnCar,
                    DrivingMode.instance.setAutoOnCar,
                  ),
                  ListTile(
                    leading: _icon(Icons.map_rounded, const Color(0xFF34C759)),
                    title: const Text('App bản đồ để dẫn đường'),
                    subtitle: Text(!_mapLoaded ? '…' : (_mapApp?.label ?? 'Hỏi mỗi lần')),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () async {
                      await chooseDefaultMapApp(context);
                      _refreshMapApp();
                    },
                  ),
                ],
              ),

              const SectionHeader('Dịch vụ máy chủ'),
              SectionCard(children: _serviceTiles(cs)),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  'Vietmap không có API báo quota còn lại: số lượt do máy chủ tự đếm từ lúc bắt đầu đếm. '
                  'Số chính xác xem trên console Vietmap.',
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
                ),
              ),

              const SectionHeader('Thông tin'),
              SectionCard(
                children: [
                  ListTile(
                    leading: _icon(Icons.privacy_tip_rounded, const Color(0xFF8E8E93)),
                    title: const Text('Chính sách quyền riêng tư'),
                    trailing: const Icon(Icons.open_in_new_rounded, size: 20),
                    onTap: () => launchUrl(_privacyUrl(), mode: LaunchMode.externalApplication),
                  ),
                  const ListTile(
                    leading: SizedBox(width: 32),
                    title: Text('Dữ liệu đường: © OpenStreetMap contributors · Địa điểm: VIETMAP'),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  /// API ".../api" → trang ".../navigation/privacy".
  static Uri _privacyUrl() {
    final api = AppConfig.apiUrl.replaceFirst(RegExp(r'/api/?$'), '');
    return Uri.parse('$api/navigation/privacy');
  }

  /// Ô biểu tượng màu kiểu Cài đặt iOS.
  static Widget _icon(IconData icon, Color color) => Container(
    width: 32,
    height: 32,
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
    child: Icon(icon, color: Colors.white, size: 20),
  );

  Widget _switch(IconData icon, Color color, String title, String subtitle, bool value, Future<void> Function(bool)? onChanged) =>
      SwitchListTile.adaptive(
        secondary: _icon(icon, color),
        title: Text(title),
        subtitle: Text(subtitle),
        value: value,
        onChanged: onChanged,
      );

  Widget _choice(
    IconData icon,
    Color color,
    String title,
    int value,
    List<int> options,
    String Function(int) label,
    Future<void> Function(int)? onChanged,
  ) => ListTile(
    leading: _icon(icon, color),
    title: Text(title),
    enabled: onChanged != null,
    trailing: DropdownButton<int>(
      value: options.contains(value) ? value : options.first,
      underline: const SizedBox(),
      items: [for (final o in options) DropdownMenuItem(value: o, child: Text(label(o)))],
      onChanged: onChanged == null ? null : (v) => v == null ? null : onChanged(v),
    ),
  );
}
