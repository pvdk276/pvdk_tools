import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/files.dart';
import '../../remote/remote_client.dart';
import '../../widgets/glass.dart';

/// Điều khiển phim đang mở trên TV: kéo để tua, tốc độ, phụ đề, toàn màn hình.
class MediaPanel extends StatefulWidget {
  const MediaPanel({super.key, required this.onSend});

  final void Function(String type, [Map<String, Object?> args]) onSend;

  @override
  State<MediaPanel> createState() => _MediaPanelState();
}

class _MediaPanelState extends State<MediaPanel> {
  static const _rates = [.5, .75, 1.0, 1.25, 1.5, 1.75, 2.0];
  late final Timer _timer;

  /// Vị trí đang kéo, hoặc vừa thả và chờ TV báo lại.
  double? _drag;
  Timer? _settle;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    _settle?.cancel();
    super.dispose();
  }

  void _seek(double v) {
    widget.onSend('seek', {'v': v.round()});
    setState(() => _drag = v);
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 1500), () => setState(() => _drag = null));
  }

  static String _rate(double r) => '${r.toString().replaceFirst(RegExp(r'\.0$'), '')}×';

  @override
  Widget build(BuildContext context) {
    final tv = RemoteClient.instance;
    final m = tv.media;
    if (m == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    double n(String k) => (m[k] as num?)?.toDouble() ?? 0;
    final duration = n('dur');
    final now = (_drag ?? tv.mediaPosition).clamp(0.0, duration > 0 ? duration : double.infinity);
    final captions = (m['cc'] as List? ?? const []).cast<String>();
    final caption = (m['ccOn'] as num?)?.toInt() ?? -1;
    final rate = n('rate');
    final time = TextStyle(
      fontSize: 12,
      color: cs.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Glass(
      borderRadius: BorderRadius.circular(26),
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 8, 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(formatTime(now), style: time),
                  Expanded(
                    child: duration > 0
                        ? SizedBox(
                            height: 36,
                            child: Slider(
                              value: now,
                              max: duration,
                              label: formatTime(now),
                              onChanged: (v) => setState(() {
                                _settle?.cancel();
                                _drag = v;
                              }),
                              onChangeEnd: _seek,
                            ),
                          )
                        : const SizedBox(height: 36),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(duration > 0 ? formatTime(duration) : 'Trực tiếp', style: time),
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  PopupMenuButton<double>(
                    tooltip: 'Tốc độ phát',
                    initialValue: rate,
                    onSelected: (v) => widget.onSend('rate', {'v': v}),
                    itemBuilder: (_) => [for (final r in _rates) PopupMenuItem(value: r, child: Text(_rate(r)))],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                      child: Row(
                        spacing: 6,
                        children: [
                          Icon(Icons.speed_rounded, size: 22, color: cs.onSurface),
                          Text(_rate(rate)),
                        ],
                      ),
                    ),
                  ),
                  if (captions.isNotEmpty)
                    PopupMenuButton<int>(
                      tooltip: 'Phụ đề',
                      initialValue: caption,
                      onSelected: (v) => widget.onSend('cc', {'v': v}),
                      icon: Icon(
                        caption >= 0 ? Icons.closed_caption_rounded : Icons.closed_caption_off_rounded,
                        color: caption >= 0 ? cs.primary : cs.onSurface,
                      ),
                      itemBuilder: (_) => [
                        const PopupMenuItem(value: -1, child: Text('Tắt phụ đề')),
                        for (final (i, c) in captions.indexed) PopupMenuItem(value: i, child: Text(c)),
                      ],
                    ),
                  IconButton(
                    tooltip: tv.cinema ? 'Thu nhỏ' : 'Toàn màn hình',
                    icon: Icon(
                      tv.cinema ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                      color: cs.onSurface,
                    ),
                    onPressed: () => widget.onSend('cinema'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
