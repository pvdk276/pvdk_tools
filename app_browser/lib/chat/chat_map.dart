import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/native.dart';
import '../widgets/common.dart';
import 'chat_models.dart';
import 'chat_service.dart';
import 'live_location.dart';

const _live = Color(0xFF30B45A);

/// Bản đồ OpenStreetMap với một điểm.
class _Map extends StatelessWidget {
  const _Map(this.location, {super.key, this.controller, this.interactive = false});

  final ChatLocation location;
  final MapController? controller;
  final bool interactive;

  @override
  Widget build(BuildContext context) {
    final at = LatLng(location.lat, location.lng);
    final color = location.isLive ? _live : const Color(0xFFFF453A);
    return FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: at,
        initialZoom: interactive ? 16 : 15,
        maxZoom: 19,
        interactionOptions: InteractionOptions(
          flags: interactive ? InteractiveFlag.all & ~InteractiveFlag.rotate : InteractiveFlag.none,
        ),
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'vn.pvdk.browser',
          maxNativeZoom: 19,
        ),
        if (interactive && location.accuracy > 0)
          CircleLayer(
            circles: [
              CircleMarker(
                point: at,
                radius: location.accuracy.toDouble(),
                useRadiusInMeter: true,
                color: color.withValues(alpha: .15),
                borderColor: color.withValues(alpha: .5),
                borderStrokeWidth: 1,
              ),
            ],
          ),
        MarkerLayer(
          markers: [
            Marker(
              point: at,
              width: 26,
              height: 26,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color,
                  border: Border.all(color: Colors.white, width: 4),
                ),
              ),
            ),
          ],
        ),
        // Giấy phép OpenStreetMap yêu cầu ghi nguồn trên bản đồ.
        const Align(
          alignment: Alignment.bottomRight,
          child: ColoredBox(
            color: Color(0xB3FFFFFF),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              child: Text('© OpenStreetMap', style: TextStyle(fontSize: 9, color: Colors.black87)),
            ),
          ),
        ),
      ],
    );
  }
}

/// Dòng trạng thái, tự cập nhật thời gian còn lại.
class _Status extends StatefulWidget {
  const _Status(this.location, {this.style});

  final ChatLocation location;
  final TextStyle? style;

  @override
  State<_Status> createState() => _StatusState();
}

class _StatusState extends State<_Status> {
  late final Timer _timer = Timer.periodic(const Duration(seconds: 15), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.location;
    final until = l.liveUntil;
    final now = DateTime.now();
    final String text;
    if (until == null) {
      text = 'Chính xác khoảng ${l.accuracy} m';
    } else if (l.isLive) {
      final old = now.difference(l.at).inMinutes;
      final left = (until.difference(now).inSeconds / 60).ceil();
      text = old >= 3 ? 'Mất tín hiệu $old phút trước' : 'Còn $left phút';
    } else {
      text = 'Đã kết thúc · vị trí cuối ${l.at.hour}:${l.at.minute.toString().padLeft(2, '0')}';
    }
    return Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: widget.style);
  }
}

/// Thẻ vị trí trong khung tin nhắn.
class LocationCard extends StatelessWidget {
  const LocationCard(this.m, {super.key});

  final ChatMessage m;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final l = m.location!;
    return ColoredBox(
      color: dark ? const Color(0xFF3A3A3C) : Colors.white,
      child: SizedBox(
        width: 260,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Vị trí đổi thì dựng lại quanh điểm mới. IgnorePointer: chạm vào thẻ là mở bản đồ lớn.
            SizedBox(
              height: 130,
              child: IgnorePointer(child: _Map(l, key: ValueKey((l.lat, l.lng, l.isLive)))),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 9, 14, 10),
              child: Row(
                children: [
                  Icon(
                    l.liveUntil == null ? Icons.location_on_rounded : Icons.share_location_rounded,
                    color: l.isLive ? _live : cs.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l.liveUntil == null ? 'Vị trí' : 'Vị trí trực tiếp',
                          style: TextStyle(fontWeight: FontWeight.w600, color: cs.onSurface),
                        ),
                        _Status(l, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (m.mine && l.isLive && !Native.isTv)
              TextButton(
                onPressed: () => stopSharing(m),
                child: Text('Dừng chia sẻ', style: TextStyle(color: cs.error)),
              ),
          ],
        ),
      ),
    );
  }
}

Future<void> stopSharing(ChatMessage m) async {
  try {
    await LiveLocation.instance.stop(m.id);
    await ChatService.instance.reloadMessage(m.id);
  } on ApiException catch (e) {
    toast(e.message);
  }
}

/// Bản đồ toàn màn hình, đi theo người đang chia sẻ.
class LocationScreen extends StatefulWidget {
  const LocationScreen(this.m, {super.key});

  final ChatMessage m;

  @override
  State<LocationScreen> createState() => _LocationScreenState();
}

class _LocationScreenState extends State<LocationScreen> {
  final _map = MapController();
  late ChatMessage _m = widget.m;

  @override
  void initState() {
    super.initState();
    ChatService.instance.addListener(_update);
  }

  @override
  void dispose() {
    ChatService.instance.removeListener(_update);
    _map.dispose();
    super.dispose();
  }

  void _update() {
    final next = ChatService.instance.log(_m.thread).items.where((x) => x.id == _m.id).firstOrNull;
    if (next?.location == null || identical(next, _m)) return;
    final moved = next!.location!.lat != _m.location!.lat || next.location!.lng != _m.location!.lng;
    setState(() => _m = next);
    if (moved) _center();
  }

  void _center() => _map.move(LatLng(_m.location!.lat, _m.location!.lng), _map.camera.zoom);

  Future<void> _directions() async {
    final l = _m.location!;
    final uri = Uri.https('www.google.com', '/maps/dir/', {'api': '1', 'destination': '${l.lat},${l.lng}'});
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) toast('Không mở được ứng dụng bản đồ');
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l = _m.location!;
    return Scaffold(
      appBar: Native.isTv ? null : AppBar(title: Text(_m.userName)),
      body: Focus(
        autofocus: true,
        child: Column(
          children: [
            Expanded(child: _Map(l, controller: _map, interactive: true)),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l.liveUntil == null ? 'Vị trí của ${_m.userName}' : 'Vị trí trực tiếp của ${_m.userName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          _Status(l, style: TextStyle(color: cs.onSurfaceVariant)),
                        ],
                      ),
                    ),
                    if (!Native.isTv) ...[
                      IconButton(
                        tooltip: 'Về vị trí này',
                        icon: const Icon(Icons.my_location_rounded),
                        onPressed: _center,
                      ),
                      if (_m.mine && l.isLive)
                        TextButton(
                          onPressed: () => stopSharing(_m),
                          child: Text('Dừng', style: TextStyle(color: cs.error)),
                        )
                      else if (!_m.mine)
                        FilledButton.icon(
                          onPressed: _directions,
                          icon: const Icon(Icons.directions_rounded, size: 18),
                          label: const Text('Chỉ đường'),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
