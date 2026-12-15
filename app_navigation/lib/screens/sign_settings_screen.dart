import 'package:flutter/material.dart';

import '../core/custom_signs.dart';
import '../core/models.dart';
import '../core/settings.dart';
import '../widgets/common.dart';
import '../widgets/traffic_sign.dart';

/// Chọn loại biển báo hiện trên thanh thông tin đường, Chế độ lái xe và Android Auto.
class SignSettingsScreen extends StatelessWidget {
  const SignSettingsScreen({super.key});

  /// Biển mẫu cho từng nhóm.
  static Widget _preview(SignGroup g) {
    const size = 34.0;
    final code = g.codes.first;
    return switch (code) {
      'max_speed' => TrafficSign.maxSpeed(50, size: size),
      'min_speed' => TrafficSign.minSpeed(30, size: size),
      'no_stopping' || 'allowed' => TrafficSign.stopping(code, size: size),
      _ =>
        TrafficSign.fromRoadSign(
              RoadSign(
                code: code,
                value: switch (code) {
                  'max_weight' => '10 t',
                  'speed_camera' => '300 m',
                  _ => null,
                },
                label: g.label,
              ),
              size: size,
            ) ??
            const SizedBox(width: size, height: size),
    };
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Biển báo hiển thị'), backgroundColor: cs.surfaceContainerLow),
      body: ListenableBuilder(
        listenable: AppSettings.instance,
        builder: (context, _) {
          final s = AppSettings.instance;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              SectionHeader(
                'Hiện các biển',
                trailing: TextButton(
                  onPressed: s.hiddenSigns.isEmpty
                      ? null
                      : () async {
                          for (final g in AppSettings.signGroups) {
                            await s.setGroupVisible(g, true);
                          }
                        },
                  child: const Text('Hiện tất cả'),
                ),
              ),
              // Hiện cả hai loại: biển báo (type 1) và biển chỉ dẫn làn đường (type 2).
              for (final (i, MapEntry(key: type, value: name)) in signTypeNames.entries.indexed) ...[
                Padding(
                  padding: EdgeInsets.fromLTRB(16, i == 0 ? 0 : 16, 16, 6),
                  child: Text(
                    name,
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
                SectionCard(
                  children: [
                    for (final g in AppSettings.signGroups)
                      if (g.type == type)
                        SwitchListTile.adaptive(
                          secondary: SizedBox(
                            width: 40,
                            child: Center(child: FittedBox(child: _preview(g))),
                          ),
                          title: Text(g.label),
                          value: s.groupVisible(g),
                          onChanged: (v) => s.setGroupVisible(g, v),
                        ),
                  ],
                ),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(
                  'Ẩn biển chỉ là ẩn khỏi màn hình (cả trên Android Auto). Cảnh báo vượt tốc độ vẫn dùng tốc độ tối đa '
                  'kể cả khi ẩn biển này. Luôn tuân theo biển báo thực tế trên đường.',
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
