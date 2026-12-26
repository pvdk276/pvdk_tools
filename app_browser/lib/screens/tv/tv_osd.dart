import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/files.dart';
import '../../remote/tv_controller.dart';

/// Thanh thời gian hiện chốc lát khi tua / dừng bằng remote hoặc điện thoại.
class TvOsd extends StatelessWidget {
  const TvOsd({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: TvController.instance.media.osd,
    builder: (context, on, _) => AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      child: on ? const _Bar() : const SizedBox.shrink(),
    ),
  );
}

class _Bar extends StatefulWidget {
  const _Bar();

  @override
  State<_Bar> createState() => _BarState();
}

class _BarState extends State<_Bar> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: TvController.instance.media,
    builder: (context, _) {
      final v = TvController.instance.media.video;
      if (v == null) return const SizedBox.shrink();
      const text = TextStyle(color: Colors.white, fontSize: 16, fontFeatures: [FontFeature.tabularFigures()]);
      return DecoratedBox(
        decoration: BoxDecoration(color: const Color(0xD91C1C1E), borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 22, 10),
          child: Row(
            children: [
              Icon(v.playing ? Icons.play_arrow_rounded : Icons.pause_rounded, color: Colors.white, size: 32),
              const SizedBox(width: 10),
              Text(formatTime(v.now), style: text),
              const SizedBox(width: 16),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: v.duration > 0 ? v.now / v.duration : 1,
                    minHeight: 6,
                    color: Colors.white,
                    backgroundColor: Colors.white24,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Text(v.duration > 0 ? formatTime(v.duration) : 'Trực tiếp', style: text),
            ],
          ),
        ),
      );
    },
  );
}
