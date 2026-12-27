import 'dart:async';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../../browser/bookmarks.dart';
import '../../browser/spaces.dart';
import '../../core/account.dart';
import '../../core/api.dart';
import '../../core/home_background.dart';
import '../../core/passcode.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../../widgets/home_backdrop.dart';

/// Đổi hoặc gỡ ảnh nền trang bắt đầu của một space.
Future<void> editBackground(BuildContext context, String space) async {
  final background = HomeBackground.of(space);
  if (background.image != null) {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_rounded),
              title: const Text('Chọn ảnh khác'),
              onTap: () => Navigator.pop(c, 'pick'),
            ),
            ListTile(
              leading: const Icon(Icons.hide_image_rounded),
              title: const Text('Dùng nền mặc định'),
              onTap: () => Navigator.pop(c, 'clear'),
            ),
          ],
        ),
      ),
    );
    if (action == 'clear') {
      try {
        await background.clear();
      } on ApiException catch (e) {
        toast(e.message);
      }
    }
    if (action != 'pick' || !context.mounted) return;
  }
  final image = await pickBackground(context, forTv: false, space: space);
  if (image == null) return;
  try {
    await background.set(image);
  } on ApiException catch (e) {
    toast(e.message);
  } catch (_) {
    toast('Không lưu được ảnh nền');
  }
}

/// Chọn ảnh rồi cắt / phóng to theo khung màn hình đích: TV một khung ngang, máy này cả khung dọc lẫn ngang.
/// null nếu hủy.
Future<BackgroundImages?> pickBackground(BuildContext context, {required bool forTv, String space = ''}) async {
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
  // Cửa sổ trên máy tính có thể gần vuông hoặc rất lớn: giữ khung đủ dài và không quá cỡ máy chủ nhận.
  final screen = view.physicalSize;
  final long = min(max(screen.longestSide, screen.shortestSide * 1.5), 3840.0);
  final short = long * min(screen.shortestSide / screen.longestSide, 1 / 1.5);
  final targets = forTv ? const [Size(1920, 1080)] : [Size(short, long), Size(long, short)];
  return Navigator.push<BackgroundImages>(
    context,
    MaterialPageRoute(
      builder: (_) => CropScreen(
        image: image,
        targets: targets,
        // Mở sẵn khung đúng hướng màn hình đang cầm.
        initial: !forTv && screen.width > screen.height ? 1 : 0,
        forTv: forTv,
        space: space,
      ),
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
  const CropScreen({
    super.key,
    required this.image,
    required this.targets,
    required this.initial,
    required this.forTv,
    required this.space,
  });

  /// Màn này giữ và giải phóng ảnh.
  final ui.Image image;

  /// Các khung cần cắt: chỉ một (TV), hoặc dọc rồi ngang. Mỗi khung chọn vùng ảnh riêng.
  final List<Size> targets;
  final int initial;
  final bool forTv;
  final String space;

  @override
  State<CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends State<CropScreen> {
  late final _areas = [
    for (final t in widget.targets)
      CropArea(Size(widget.image.width.toDouble(), widget.image.height.toDouble()), t.aspectRatio),
  ];
  late int _index = widget.initial;
  CropArea get _area => _areas[_index];
  Size get _target => widget.targets[_index];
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

  Future<Uint8List> _render(Size size, Rect source) async {
    final recorder = ui.PictureRecorder();
    _CropPainter.draw(Canvas(recorder), size, widget.image, source);
    final picture = recorder.endRecording();
    final w = size.width.round(), h = size.height.round();
    final out = await picture.toImage(w, h);
    picture.dispose();
    final bytes = await out.toByteData(format: ui.ImageByteFormat.rawRgba);
    out.dispose();
    return encodeBackground(bytes!.buffer.asUint8List(), w, h);
  }

  Future<void> _done() async {
    setState(() => _saving = true);
    try {
      final jpegs = await Future.wait([for (final (i, t) in widget.targets.indexed) _render(t, _areas[i].rect)]);
      if (mounted) Navigator.pop(context, (main: jpegs.first, wide: jpegs.elementAtOrNull(1)));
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
    aspectRatio: _target.aspectRatio,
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
                          child: _HomePreview(forTv: widget.forTv, space: widget.space, aspect: _target.aspectRatio),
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
      if (widget.targets.length > 1) ...[
        SegmentedButton<int>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 0, icon: Icon(Icons.stay_current_portrait_rounded), label: Text('Dọc')),
            ButtonSegment(value: 1, icon: Icon(Icons.stay_current_landscape_rounded), label: Text('Ngang')),
          ],
          selected: {_index},
          onSelectionChanged: (v) => setState(() => _index = v.first),
        ),
        const SizedBox(height: 10),
        const Text(
          'Chỉnh từng khung, "Dùng ảnh" sẽ lưu cả hai',
          textAlign: TextAlign.center,
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
      ],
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
  const _HomePreview({required this.forTv, required this.space, required this.aspect});

  final bool forTv;
  final String space;
  final double aspect;

  @override
  Widget build(BuildContext context) {
    final own = Bookmarks.of(space).shown;
    final links = own.isEmpty ? Bookmarks.instance.shown : own;
    final wide = !forTv && aspect > 1;
    // Màn hình lớn xoay ngang có khung widget bên trái, xem _StartPage.
    final columns = wide && MediaQuery.sizeOf(context).shortestSide >= 480;
    final width = forTv ? 960.0 : (columns ? 600.0 : 390.0) * (wide ? aspect : 1);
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
    final title = forTv
        ? '20:30'
        : space.isNotEmpty
        ? Spaces.instance.find(space)?.name ?? ''
        : name.isEmpty
        ? 'Xin chào'
        : 'Chào $name';
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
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
            children: [for (final b in links.take(wide ? 6 : 8)) SizedBox(width: 74, child: tile(b, 60))],
          ),
          const Spacer(),
          if (!columns) glass(const SizedBox(width: double.infinity, height: 50)),
        ],
      ],
    );
    return SizedBox(
      width: width,
      height: width / aspect,
      child: Padding(
        padding: forTv ? const EdgeInsets.fromLTRB(56, 40, 56, 28) : EdgeInsets.fromLTRB(20, wide ? 24 : 60, 20, 20),
        child: columns
            ? Row(
                children: [
                  Expanded(flex: 9, child: glass(const SizedBox.expand())),
                  const SizedBox(width: 20),
                  Expanded(flex: 11, child: content),
                ],
              )
            : Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: wide ? 600 : double.infinity),
                  child: content,
                ),
              ),
      ),
    );
  }
}
