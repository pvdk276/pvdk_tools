import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/home_background.dart';
import '../browser/spaces.dart';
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
    listenable: HomeBackground.of(space),
    builder: (context, _) {
      final image = HomeBackground.of(space).imageFor(MediaQuery.orientationOf(context));
      if (image == null) {
        final tint = space.isEmpty ? null : Spaces.instance.find(space)?.tint;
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
