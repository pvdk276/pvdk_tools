import 'dart:async';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../../browser/bookmarks.dart';
import '../../core/account.dart';
import '../../core/passcode.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../../widgets/home_backdrop.dart';

/// Chọn ảnh rồi cắt / phóng to theo khung màn hình đích. Trả về JPEG, null nếu hủy.
Future<Uint8List?> pickBackground(BuildContext context, {required bool forTv}) async {
  final view = View.of(context);
  final XFile? picked;
  // Trình chọn ảnh che app: không coi là rời app để khỏi bị khóa ngay.
  Passcode.instance.pausing = true;
  try {
    // Giới hạn kích thước để ảnh rất lớn không làm đầy RAM; vẫn dư nét khi phóng to.
    picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 4096,
      maxHeight: 4096,
      requestFullMetadata: false,
    );
  } catch (_) {
    toast('Không mở được thư viện ảnh');
    return null;
  } finally {
    Passcode.instance.pausing = false;
  }
  if (picked == null) return null;
  final ui.Image image;
  try {
    final codec = await ui.instantiateImageCodec(await picked.readAsBytes());
    image = (await codec.getNextFrame()).image;
    codec.dispose();
  } catch (_) {
    toast('Không đọc được ảnh này');
    return null;
  }
  if (!context.mounted) {
    image.dispose();
    return null;
  }
  final screen = view.physicalSize;
  final target = forTv ? const Size(1920, 1080) : Size(screen.shortestSide, screen.longestSide);
  return Navigator.push<Uint8List>(
    context,
    MaterialPageRoute(
      builder: (_) => CropScreen(image: image, target: target, forTv: forTv),
    ),
  );
}

/// Nén JPEG dưới giới hạn 1 MB của máy chủ; ảnh nhẹ cũng giúp TV tải nhanh.
Future<Uint8List> encodeBackground(Uint8List rgba, int width, int height) => Isolate.run(() {
  var image = img.Image.fromBytes(width: width, height: height, bytes: rgba.buffer, numChannels: 4);
  var quality = 88;
  var out = img.encodeJpg(image, quality: quality);
  while (out.length > 950 * 1024) {
    // Giảm chất lượng trước; ảnh quá nhiều chi tiết thì thu nhỏ thêm.
    if (quality > 52) {
      quality -= 12;
    } else {
      image = img.copyResize(image, width: image.width * 3 ~/ 4, interpolation: img.Interpolation.average);
    }
    out = img.encodeJpg(image, quality: quality);
  }
  return out;
});

/// Vùng cắt tính theo tọa độ ảnh nên không đổi khi xoay máy.
class CropArea {
  CropArea(this.image, this.aspect) : center = image.center(Offset.zero);

  static const maxZoom = 5.0;

  final Size image;
  final double aspect;
  double zoom = 1;
  Offset center;

  /// Phần ảnh sẽ lấy; luôn nằm trọn trong ảnh.
  Rect get rect {
    final w = min(image.width, image.height * aspect) / zoom;
    return Rect.fromCenter(center: center, width: w, height: w / aspect);
  }

  /// Đổi độ phóng, giữ điểm ảnh [anchor] nằm tại vị trí [at] (0..1) của khung.
  void place(double nextZoom, Offset anchor, Offset at) {
    zoom = nextZoom.clamp(1, maxZoom);
    final r = rect;
    center = anchor - Offset((at.dx - .5) * r.width, (at.dy - .5) * r.height);
    final hw = r.width / 2, hh = r.height / 2;
    center = Offset(center.dx.clamp(hw, max(hw, image.width - hw)), center.dy.clamp(hh, max(hh, image.height - hh)));
  }

  Offset pointAt(Offset at) => rect.topLeft + Offset(at.dx * rect.width, at.dy * rect.height);
}

class CropScreen extends StatefulWidget {
  const CropScreen({super.key, required this.image, required this.target, required this.forTv});

  /// Màn này giữ và giải phóng ảnh.
  final ui.Image image;
  final Size target;
  final bool forTv;

  @override
  State<CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends State<CropScreen> {
  late final _area = CropArea(
    Size(widget.image.width.toDouble(), widget.image.height.toDouble()),
    widget.target.aspectRatio,
  );
  bool _preview = true;
  bool _touching = false;
  bool _saving = false;
  double _startZoom = 1;
  Offset _anchor = Offset.zero;

  @override
  void dispose() {
    widget.image.dispose();
    super.dispose();
  }

  Future<void> _done() async {
    setState(() => _saving = true);
    try {
      final recorder = ui.PictureRecorder();
      _CropPainter.draw(Canvas(recorder), widget.target, widget.image, _area.rect);
      final picture = recorder.endRecording();
      final out = await picture.toImage(widget.target.width.round(), widget.target.height.round());
      picture.dispose();
      final bytes = await out.toByteData(format: ui.ImageByteFormat.rawRgba);
      out.dispose();
      final jpeg = await encodeBackground(
        bytes!.buffer.asUint8List(),
        widget.target.width.round(),
        widget.target.height.round(),
      );
      if (mounted) Navigator.pop(context, jpeg);
    } catch (_) {
      toast('Không xử lý được ảnh');
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: buildTheme(Brightness.dark),
    child: Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        toolbarHeight: MediaQuery.orientationOf(context) == Orientation.landscape ? 44 : null,
        title: Text(widget.forTv ? 'Ảnh nền TV' : 'Ảnh nền'),
        actions: [TextButton(onPressed: _saving ? null : _done, child: Text(_saving ? 'Đang xử lý…' : 'Dùng ảnh'))],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: OrientationBuilder(
            builder: (context, o) => Flex(
              direction: o == Orientation.portrait ? Axis.vertical : Axis.horizontal,
              children: [
                Expanded(child: Center(child: _frame())),
                const SizedBox.square(dimension: 16),
                SizedBox(width: o == Orientation.portrait ? null : 260, child: _controls()),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _frame() => AspectRatio(
    aspectRatio: widget.target.aspectRatio,
    child: LayoutBuilder(
      builder: (context, box) {
        Offset at(Offset p) => Offset(p.dx / box.maxWidth, p.dy / box.maxHeight);
        return GestureDetector(
          onScaleStart: (d) => setState(() {
            _touching = true;
            _startZoom = _area.zoom;
            _anchor = _area.pointAt(at(d.localFocalPoint));
          }),
          onScaleUpdate: (d) => setState(() => _area.place(_startZoom * d.scale, _anchor, at(d.localFocalPoint))),
          onScaleEnd: (_) => setState(() => _touching = false),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(painter: _CropPainter(widget.image, _area.rect)),
                // Đang kéo / chụm thì ẩn phần xem trước để nhìn rõ ảnh.
                IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _preview && !_touching ? 1 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        const BackdropShade(),
                        FittedBox(
                          child: _HomePreview(forTv: widget.forTv, aspect: widget.target.aspectRatio),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );

  Widget _controls() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Text('Chụm hai ngón để phóng to, kéo để chọn vùng ảnh', textAlign: TextAlign.center),
      Row(
        children: [
          const Icon(Icons.photo_size_select_small_rounded, size: 20),
          Expanded(
            child: Slider(
              value: _area.zoom,
              min: 1,
              max: CropArea.maxZoom,
              label: 'Phóng to',
              onChanged: (v) => setState(() => _area.place(v, _area.center, const Offset(.5, .5))),
            ),
          ),
          const Icon(Icons.photo_size_select_large_rounded, size: 24),
        ],
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Xem trước trang bắt đầu'),
        value: _preview,
        onChanged: (v) => setState(() => _preview = v),
      ),
    ],
  );
}

class _CropPainter extends CustomPainter {
  _CropPainter(this.image, this.source);

  final ui.Image image;
  final Rect source;

  static void draw(Canvas canvas, Size size, ui.Image image, Rect source) =>
      canvas.drawImageRect(image, source, Offset.zero & size, Paint()..filterQuality = FilterQuality.medium);

  @override
  void paint(Canvas canvas, Size size) => draw(canvas, size, image, source);

  @override
  bool shouldRepaint(_CropPainter old) => old.source != source || old.image != image;
}

/// Bản thu nhỏ của trang bắt đầu, đủ để thấy chữ và biểu tượng nằm đâu trên ảnh.
class _HomePreview extends StatelessWidget {
  const _HomePreview({required this.forTv, required this.aspect});

  final bool forTv;
  final double aspect;

  @override
  Widget build(BuildContext context) {
    final links = Bookmarks.instance.shown;
    final width = forTv ? 960.0 : 390.0;
    Widget tile(PageLink b, double size) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SiteIcon(b.url, size: size),
        const SizedBox(height: 7),
        Text(b.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
      ],
    );
    Widget glass(Widget child) => DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .14),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: Colors.white.withValues(alpha: .18)),
      ),
      child: child,
    );
    final name = Account.instance.name ?? '';
    return SizedBox(
      width: width,
      height: width / aspect,
      child: Padding(
        padding: forTv ? const EdgeInsets.fromLTRB(56, 40, 56, 28) : const EdgeInsets.fromLTRB(20, 60, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              forTv ? '20:30' : (name.isEmpty ? 'Xin chào' : 'Chào $name'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: forTv ? 54 : 34, fontWeight: FontWeight.w700),
            ),
            SizedBox(height: forTv ? 44 : 20),
            if (forTv)
              Wrap(
                spacing: 16,
                runSpacing: 16,
                children: [
                  for (final b in links.take(5))
                    glass(SizedBox(width: 152, height: 142, child: Center(child: tile(b, 60)))),
                ],
              )
            else ...[
              glass(const SizedBox(width: double.infinity, height: 76)),
              const SizedBox(height: 28),
              Wrap(
                spacing: 16,
                runSpacing: 18,
                children: [for (final b in links.take(8)) SizedBox(width: 74, child: tile(b, 60))],
              ),
              const Spacer(),
              glass(const SizedBox(width: double.infinity, height: 50)),
            ],
          ],
        ),
      ),
    );
  }
}
