import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../browser/spaces.dart';
import '../core/home_background.dart';
import '../core/theme.dart';
import 'common.dart';

/// Nền trang bắt đầu: ảnh người dùng chọn cho space, hoặc nền chuyển màu mặc định theo màu của space.
class HomeBackdrop extends StatelessWidget {
  const HomeBackdrop({super.key, required this.builder, this.space = ''});

  /// Space của trang bắt đầu; rỗng = space Chung.
  final String space;

  /// Dựng bên dưới theme của nền: có ảnh thì luôn dùng chữ sáng.
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([HomeBackground.of(space), Spaces.instance]),
    builder: (context, _) {
      final image = HomeBackground.of(space).imageFor(MediaQuery.orientationOf(context));
      if (image == null) {
        // Space Chung chưa đổi màu thì giữ nền ba màu mặc định.
        final here = Spaces.instance.find(space) ?? Space.general;
        final tint = here.isGeneral && Spaces.instance.color == null ? null : here.tint;
        return Ambient(
          tint: tint,
          child: Builder(builder: builder),
        );
      }
      final width = MediaQuery.sizeOf(context).longestSide * MediaQuery.devicePixelRatioOf(context);
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Theme(
          data: buildTheme(Brightness.dark, seed: Spaces.instance.current.tint),
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: Image(
                  image: ResizeImage(image, width: width.round(), height: width.round(), policy: ResizeImagePolicy.fit),
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFF05070F)),
                ),
              ),
              const BackdropShade(),
              // Material đặt lại màu chữ mặc định theo theme tối (nếu không sẽ lấy màu của Scaffold bên ngoài).
              Material(
                type: MaterialType.transparency,
                child: Builder(builder: builder),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Máy tính, máy tính bảng: sau lớp kính mờ của hàng tab và thanh địa chỉ là nền trang bắt đầu, cả khi đang xem trang web. Nền vẽ đúng cỡ cả cửa
/// sổ rồi chỉ lấy phần trên cùng, nên ở trang bắt đầu nó liền với phần nền bên dưới.
class BackdropBar extends StatelessWidget {
  const BackdropBar({super.key, required this.space, required this.height, required this.builder, this.keyboard = 0});

  final String space;
  final double height;

  /// Phần bàn phím ảo che mất của trang bắt đầu.
  final double keyboard;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    final full = MediaQuery.sizeOf(context).height - keyboard;
    return SizedBox(
      height: height,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: full,
          maxHeight: full,
          child: HomeBackdrop(
            space: space,
            builder: (context) => Align(
              alignment: Alignment.topCenter,
              child: SizedBox(height: height, child: _onImage(context)),
            ),
          ),
        ),
      ),
    );
  }

  /// Trên ảnh thì chữ phụ màu xám khó đọc: dùng trắng hơi trong.
  Widget _onImage(BuildContext context) {
    final theme = Theme.of(context);
    if (HomeBackground.of(space).image == null) return builder(context);
    return Theme(
      data: theme.copyWith(colorScheme: theme.colorScheme.copyWith(onSurfaceVariant: const Color(0xD9FFFFFF))),
      child: Builder(builder: builder),
    );
  }
}

/// Lớp tối nhẹ trên ảnh để chữ luôn đọc được.
class BackdropShade extends StatelessWidget {
  const BackdropShade({super.key});

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0x80000000), Color(0x40000000), Color(0x73000000)],
        stops: [0, .45, 1],
      ),
    ),
  );
}
