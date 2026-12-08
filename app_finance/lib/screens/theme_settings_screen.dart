import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/hero_background.dart';
import '../widgets/responsive.dart';
import '../widgets/style_mark.dart';

/// Cài đặt › Giao diện: màu chủ đạo (có màu tùy chỉnh), chế độ sáng / tối, nền thẻ "Còn lại" ở Tổng quan
/// (chuyển màu, hoa văn hoặc ảnh + lớp phủ). Lưu trên máy.
class ThemeSettingsScreen extends StatelessWidget {
  const ThemeSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('Giao diện')),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            const _HeroPreview(),
            SectionCard(title: 'Màu chủ đạo', icon: Icons.palette_rounded, child: _ColorChoices(s)),
            SectionCard(
              title: 'Chế độ',
              icon: Icons.brightness_6_rounded,
              child: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'system', icon: Icon(Icons.brightness_auto_rounded), label: Text('Theo máy')),
                  ButtonSegment(value: 'light', icon: Icon(Icons.light_mode_rounded), label: Text('Sáng')),
                  ButtonSegment(value: 'dark', icon: Icon(Icons.dark_mode_rounded), label: Text('Tối')),
                ],
                selected: {s.themeMode},
                showSelectedIcon: false,
                onSelectionChanged: (v) => s.setTheme(mode: v.first),
              ),
            ),
            SectionCard(title: 'Nền thẻ Còn lại', icon: Icons.wallpaper_rounded, child: _HeroChoices(s)),
          ],
        ),
      ),
    );
  }
}

/// Tên màu chủ đạo đang dùng (màu có sẵn hoặc "Tùy chỉnh").
String themeColorName(AppState s) {
  final current = s.themeColor ?? AppColors.seed.toARGB32();
  for (final (name, color) in themeSeeds) {
    if (color.toARGB32() == current) return name;
  }
  return 'Tùy chỉnh';
}

/// Xem trước thẻ "Còn lại" với màu + nền đang chọn (hoặc giá trị đang chỉnh ở màn chỉnh ảnh).
class _HeroPreview extends StatelessWidget {
  const _HeroPreview({this.image, this.overlay, this.alignment, this.zoom, this.label = 'Xem trước'});

  final Uint8List? image;
  final double? overlay;
  final Alignment? alignment;
  final double? zoom;
  final String label;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final cs = Theme.of(context).colorScheme;
    final editing = image != null;
    const white70 = Color(0xE6FFFFFF);
    Widget pill(String label, String value) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .18),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: .28), width: .8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(color: white70, fontSize: 11)),
            Text(
              value,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Stack(
          children: [
            Positioned.fill(
              child: HeroBackground(
                style: editing ? 'image' : s.heroStyle,
                color: cs.primary,
                image: image ?? s.heroImage,
                overlay: overlay ?? s.heroOverlay,
                alignment: alignment ?? Alignment(s.heroAlignX, s.heroAlignY),
                zoom: zoom ?? s.heroZoom,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.savings_rounded, color: white70, size: 18),
                      const SizedBox(width: 8),
                      const Text(
                        'Còn lại thực tế',
                        style: TextStyle(color: white70, fontWeight: FontWeight.w600, fontSize: 15),
                      ),
                      const Spacer(),
                      Text(label, style: const TextStyle(color: white70, fontSize: 12)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '12.450.000 ₫',
                    style: TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w700, letterSpacing: -1),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      pill('Kế hoạch', '10.000.000'),
                      const SizedBox(width: 10),
                      pill('Chênh lệch', '+2.450.000'),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ColorChoices extends StatelessWidget {
  const _ColorChoices(this.s);

  final AppState s;

  @override
  Widget build(BuildContext context) {
    final current = s.themeColor ?? AppColors.seed.toARGB32();
    final custom = !themeSeeds.any((t) => t.$2.toARGB32() == current);
    final cs = Theme.of(context).colorScheme;
    Widget swatch({required Widget child, required bool selected, required String tip, required VoidCallback onTap}) =>
        Tooltip(
          message: tip,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Container(
              width: 44,
              height: 44,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: selected ? cs.onSurface : Colors.transparent, width: 2.5),
              ),
              child: child,
            ),
          ),
        );
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final (name, color) in themeSeeds)
          swatch(
            tip: name,
            selected: color.toARGB32() == current,
            onTap: () => s.setTheme(color: color.toARGB32()),
            child: _dot(color, check: color.toARGB32() == current),
          ),
        // Màu tùy chỉnh: vòng cầu vồng; đang dùng màu tùy chỉnh thì hiện chính màu đó.
        swatch(
          tip: 'Tùy chỉnh',
          selected: custom,
          onTap: () async {
            final c = await showColorPicker(context, Color(current));
            if (c != null) await s.setTheme(color: c.toARGB32());
          },
          child: custom
              ? _dot(Color(current), check: true, icon: Icons.edit_rounded)
              : const DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: SweepGradient(
                      colors: [
                        Color(0xFFFF3B30),
                        Color(0xFFFF9500),
                        Color(0xFFFFCC00),
                        Color(0xFF34C759),
                        Color(0xFF007AFF),
                        Color(0xFFAF52DE),
                        Color(0xFFFF3B30),
                      ],
                    ),
                  ),
                  child: Center(child: Icon(Icons.add_rounded, color: Colors.white, size: 20)),
                ),
        ),
      ],
    );
  }

  Widget _dot(Color c, {bool check = false, IconData icon = Icons.check_rounded}) => DecoratedBox(
    decoration: BoxDecoration(color: c, shape: BoxShape.circle),
    child: check ? Center(child: Icon(icon, color: Colors.white, size: 20)) : null,
  );
}

/// Chọn nền thẻ "Còn lại": mặc định, hoa văn, ảnh (+ lớp phủ).
class _HeroChoices extends StatelessWidget {
  const _HeroChoices(this.s);

  final AppState s;

  /// Chọn ảnh rồi mở màn chỉnh vị trí / phóng to cho khớp thẻ; chỉ lưu khi bấm Lưu.
  Future<void> _pickImage(BuildContext context) async {
    final Uint8List bytes;
    try {
      final f = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 82,
      );
      if (f == null) return;
      bytes = await f.readAsBytes();
    } catch (e) {
      if (context.mounted) showError(context, 'Không mở được ảnh: $e');
      return;
    }
    if (context.mounted) await _edit(context, bytes, fresh: true);
  }

  Future<void> _edit(BuildContext context, Uint8List bytes, {bool fresh = false}) async {
    final r = await Navigator.of(context).push<_HeroEdit>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _HeroImageEditor(
          image: bytes,
          alignment: fresh ? Alignment.center : Alignment(s.heroAlignX, s.heroAlignY),
          zoom: fresh ? 1 : s.heroZoom,
          overlay: s.heroOverlay,
        ),
      ),
    );
    if (r == null) return;
    await s.setHero(
      style: 'image',
      image: fresh ? bytes : null,
      overlay: r.overlay,
      alignX: r.alignment.x,
      alignY: r.alignment.y,
      zoom: r.zoom,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final img = s.heroImage;
    final styles = ['gradient', ...markPatterns.keys.where((k) => k != 'none')];
    Widget tile(String label, bool selected, VoidCallback onTap, Widget bg) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            width: 76,
            height: 52,
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: selected ? cs.primary : Colors.transparent, width: 2.5),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  bg,
                  if (selected) const Center(child: Icon(Icons.check_circle_rounded, color: Colors.white, size: 22)),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(label, style: TextStyle(fontSize: 11.5, color: selected ? cs.primary : cs.onSurfaceVariant)),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 10,
          children: [
            for (final st in styles)
              tile(
                st == 'gradient' ? 'Mặc định' : markPatterns[st]!,
                s.heroStyle == st,
                () => s.setHero(style: st),
                HeroBackground(style: st, color: cs.primary, patternUnit: 9),
              ),
            tile(
              'Ảnh',
              s.heroStyle == 'image' && img != null,
              () => img == null ? _pickImage(context) : s.setHero(style: 'image'),
              img == null
                  ? ColoredBox(
                      color: cs.surfaceContainerHigh,
                      child: Icon(Icons.add_photo_alternate_rounded, color: cs.primary),
                    )
                  : HeroBackground(
                      style: 'image',
                      color: cs.primary,
                      image: img,
                      overlay: s.heroOverlay,
                      alignment: Alignment(s.heroAlignX, s.heroAlignY),
                      zoom: s.heroZoom,
                    ),
            ),
          ],
        ),
        if (img != null) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              TextButton.icon(
                onPressed: () => _edit(context, img),
                icon: const Icon(Icons.crop_rounded, size: 18),
                label: const Text('Chỉnh ảnh'),
              ),
              TextButton.icon(
                onPressed: () => _pickImage(context),
                icon: const Icon(Icons.photo_library_rounded, size: 18),
                label: const Text('Đổi ảnh'),
              ),
              const Spacer(),
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: AppColors.expense),
                onPressed: s.clearHeroImage,
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('Xóa ảnh'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Chọn màu tùy chỉnh: sắc độ, độ đậm, độ sáng (HSV) hoặc nhập mã #RRGGBB. Trả null nếu hủy.
Future<Color?> showColorPicker(BuildContext context, Color initial) =>
    showDialog<Color>(context: context, builder: (_) => _ColorPickerDialog(initial));

class _ColorPickerDialog extends StatefulWidget {
  const _ColorPickerDialog(this.initial);

  final Color initial;

  @override
  State<_ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<_ColorPickerDialog> {
  late HSVColor _hsv = HSVColor.fromColor(widget.initial);
  late final _hex = TextEditingController(text: _hexOf(widget.initial));

  static String _hexOf(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  Color get _color => _hsv.toColor();

  void _set(HSVColor v) => setState(() {
    _hsv = v;
    _hex.text = _hexOf(_color);
  });

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final c = _color;
    // Chữ / icon trên màu chủ đạo là màu trắng: màu quá sáng sẽ khó đọc.
    final tooLight = c.computeLuminance() > .5;
    return AppDialog(
      wide: false,
      icon: const Icon(Icons.colorize_rounded),
      title: const Text('Màu tùy chỉnh'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(16)),
            child: const Text(
              'Aa  Còn lại 12.450.000 ₫',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 14),
          _GradientSlider(
            label: 'Sắc độ',
            value: _hsv.hue,
            max: 360,
            colors: [for (var h = 0; h <= 360; h += 60) HSVColor.fromAHSV(1, h.toDouble(), 1, 1).toColor()],
            onChanged: (v) => _set(_hsv.withHue(v)),
          ),
          _GradientSlider(
            label: 'Độ đậm',
            value: _hsv.saturation,
            max: 1,
            colors: [_hsv.withSaturation(0).toColor(), _hsv.withSaturation(1).toColor()],
            onChanged: (v) => _set(_hsv.withSaturation(v)),
          ),
          _GradientSlider(
            label: 'Độ sáng',
            value: _hsv.value,
            max: 1,
            colors: [Colors.black, _hsv.withValue(1).toColor()],
            onChanged: (v) => _set(_hsv.withValue(v)),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _hex,
            decoration: const InputDecoration(labelText: 'Mã màu', prefixIcon: Icon(Icons.tag_rounded), isDense: true),
            onChanged: (v) {
              final parsed = hexColor(v.trim().toUpperCase().startsWith('#') ? v.trim() : '#${v.trim()}');
              if (parsed != null) setState(() => _hsv = HSVColor.fromColor(parsed));
            },
          ),
          if (tooLight)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded, size: 18, color: AppColors.warning),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Màu khá sáng — chữ trắng trên nút, thẻ sẽ khó đọc. Nên giảm độ sáng.',
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Hủy')),
        FilledButton(onPressed: () => Navigator.pop(context, c), child: const Text('Dùng màu này')),
      ],
    );
  }
}

/// Thanh trượt có rãnh tô chuyển màu (sắc độ / độ đậm / độ sáng).
class _GradientSlider extends StatelessWidget {
  const _GradientSlider({
    required this.label,
    required this.value,
    required this.max,
    required this.colors,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double max;
  final List<Color> colors;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
        SizedBox(
          height: 36,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Container(
                  height: 12,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    gradient: LinearGradient(colors: colors),
                  ),
                ),
              ),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 12,
                  activeTrackColor: Colors.transparent,
                  inactiveTrackColor: Colors.transparent,
                  thumbColor: Colors.white,
                  overlayColor: Colors.white24,
                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 11, elevation: 3),
                ),
                child: Slider(value: value.clamp(0, max), max: max, onChanged: onChanged),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Kết quả màn chỉnh ảnh nền.
class _HeroEdit {
  const _HeroEdit(this.alignment, this.zoom, this.overlay);

  final Alignment alignment;
  final double zoom;
  final double overlay;
}

/// Chỉnh ảnh nền cho khớp thẻ "Còn lại": kéo để đổi vùng hiển thị, chụm 2 ngón / thanh trượt để phóng to,
/// chỉnh lớp phủ; xem trước đúng hình dạng thẻ kèm chữ.
class _HeroImageEditor extends StatefulWidget {
  const _HeroImageEditor({required this.image, required this.alignment, required this.zoom, required this.overlay});

  final Uint8List image;
  final Alignment alignment;
  final double zoom;
  final double overlay;

  @override
  State<_HeroImageEditor> createState() => _HeroImageEditorState();
}

class _HeroImageEditorState extends State<_HeroImageEditor> {
  late Alignment _align = widget.alignment;
  late double _zoom = widget.zoom;
  late double _overlay = widget.overlay;
  double _startZoom = 1;

  void _reset() => setState(() {
    _align = Alignment.center;
    _zoom = 1;
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chỉnh ảnh nền'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, _HeroEdit(_align, _zoom, _overlay)),
            child: const Text('Lưu', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Text(
                'Kéo ảnh để chọn vùng hiển thị, chụm hai ngón (hoặc dùng thanh trượt) để phóng to. Chạm đúp để đặt lại.',
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
              ),
            ),
            LayoutBuilder(
              builder: (context, box) {
                final w = box.maxWidth - 32;
                return GestureDetector(
                  onDoubleTap: _reset,
                  onScaleStart: (_) => _startZoom = _zoom,
                  onScaleUpdate: (d) => setState(() {
                    if (d.pointerCount > 1) _zoom = (_startZoom * d.scale).clamp(1.0, 4.0);
                    // Kéo ảnh sang phải → thấy phần bên trái của ảnh (điểm neo lùi về -1).
                    final k = 2.2 / (w * _zoom);
                    _align = Alignment(
                      (_align.x - d.focalPointDelta.dx * k).clamp(-1.0, 1.0),
                      (_align.y - d.focalPointDelta.dy * k * 2).clamp(-1.0, 1.0),
                    );
                  }),
                  child: _HeroPreview(
                    image: widget.image,
                    overlay: _overlay,
                    alignment: _align,
                    zoom: _zoom,
                    label: 'Kéo · chụm để chỉnh',
                  ),
                );
              },
            ),
            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _sliderRow(
                    Icons.zoom_in_rounded,
                    'Phóng to',
                    '${(_zoom * 100).round()}%',
                    Slider(value: _zoom, min: 1, max: 4, onChanged: (v) => setState(() => _zoom = v)),
                  ),
                  _sliderRow(
                    Icons.contrast_rounded,
                    'Lớp phủ',
                    '${(_overlay * 100).round()}%',
                    Slider(value: _overlay, min: .2, max: .85, onChanged: (v) => setState(() => _overlay = v)),
                  ),
                  Text(
                    'Lớp phủ tối pha màu chủ đạo giúp chữ trắng luôn đọc rõ. Ảnh sáng / nhiều chi tiết nên phủ đậm hơn.',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _reset,
                      icon: const Icon(Icons.restart_alt_rounded, size: 18),
                      label: const Text('Đặt lại vị trí'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: () => Navigator.pop(context, _HeroEdit(_align, _zoom, _overlay)),
            icon: const Icon(Icons.check_rounded),
            label: const Text('Dùng ảnh này'),
          ),
        ),
      ),
    );
  }

  Widget _sliderRow(IconData icon, String label, String value, Widget slider) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(icon, size: 20, color: cs.onSurfaceVariant),
            const SizedBox(width: 8),
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
            const Spacer(),
            Text(value, style: TextStyle(color: cs.onSurfaceVariant)),
          ],
        ),
        slider,
      ],
    );
  }
}
