import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Màu ngữ nghĩa dùng chung (theo bảng màu hệ thống của Apple, chỉnh đậm hơn một chút để chữ đủ tương phản).
class AppColors {
  static const income = Color(0xFF1FA855);
  static const expense = Color(0xFFF0353F);
  static const warning = Color(0xFFFF9500);
  static const seed = Color(0xFF0D9488);

  // Nền & bề mặt kiểu iOS.
  static const groupedLight = Color(0xFFF2F2F7);
  static const groupedDark = Color(0xFF000000);
  static const cardDark = Color(0xFF1C1C1E);
  static const card2Dark = Color(0xFF2C2C2E);
  static const separatorLight = Color(0xFFD1D1D6);
  static const separatorDark = Color(0xFF38383A);
}

/// Màu theme chọn được trong Cài đặt (màu nhấn hệ thống kiểu Apple).
const themeSeeds = <(String, Color)>[
  ('Xanh ngọc', AppColors.seed),
  ('Xanh dương', Color(0xFF007AFF)),
  ('Chàm', Color(0xFF5856D6)),
  ('Tím', Color(0xFFAF52DE)),
  ('Hồng', Color(0xFFFF2D55)),
  ('Cam', Color(0xFFFF9500)),
  ('Xanh lá', Color(0xFF34C759)),
  ('Than chì', Color(0xFF8E8E93)),
];

/// Bán kính bo góc chuẩn (thẻ, nhóm danh sách).
const kRadius = 22.0;

/// Khoảng trống cuối danh sách trên các tab chính, chừa chỗ cho thanh tab nổi.
const kTabBarSpace = 120.0;

ThemeData buildTheme(Brightness brightness, {Color seed = AppColors.seed}) {
  final dark = brightness == Brightness.dark;
  var cs = ColorScheme.fromSeed(
    seedColor: seed,
    brightness: brightness,
    dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
  );
  final primary = dark ? Color.lerp(seed, Colors.white, .12)! : seed;
  final card = dark ? AppColors.cardDark : Colors.white;
  final bg = dark ? AppColors.groupedDark : AppColors.groupedLight;
  // "Fill" kiểu iOS: xám trong suốt dùng cho ô nhập, rãnh, nút phụ.
  final fill = dark ? const Color(0x3D767680) : const Color(0x1F767680);
  final separator = dark ? AppColors.separatorDark : AppColors.separatorLight;
  final label2 = dark ? const Color(0xFF98989F) : const Color(0xFF6C6C70);
  cs = cs.copyWith(
    primary: primary,
    onPrimary: Colors.white,
    primaryContainer: dark ? Color.lerp(seed, Colors.black, .62) : Color.lerp(seed, Colors.white, .84),
    onPrimaryContainer: dark ? Color.lerp(seed, Colors.white, .78) : Color.lerp(seed, Colors.black, .55),
    surface: card,
    onSurface: dark ? Colors.white : Colors.black,
    onSurfaceVariant: label2,
    surfaceContainerLowest: card,
    surfaceContainerLow: dark ? AppColors.cardDark : const Color(0xFFF7F7FA),
    surfaceContainer: dark ? AppColors.cardDark : Colors.white,
    surfaceContainerHigh: dark ? AppColors.card2Dark : const Color(0xFFEFEFF4),
    surfaceContainerHighest: dark ? const Color(0xFF3A3A3C) : const Color(0xFFE5E5EA),
    outline: const Color(0xFF8E8E93),
    outlineVariant: separator,
    error: AppColors.expense,
    surfaceTint: Colors.transparent,
  );
  final base = ThemeData(colorScheme: cs, useMaterial3: true, brightness: brightness);
  final t = base.textTheme;
  final radius = BorderRadius.circular(kRadius);
  InsetFillBorder field([Color? c, double w = 1.5]) => InsetFillBorder(
    borderSide: c == null ? BorderSide.none : BorderSide(color: c, width: w),
  );

  return base.copyWith(
    scaffoldBackgroundColor: bg,
    canvasColor: bg,
    // Không gợn sóng (ripple) như Android: chỉ làm tối nhẹ khi chạm — giống iOS.
    splashFactory: NoSplash.splashFactory,
    highlightColor: (dark ? Colors.white : Colors.black).withValues(alpha: .06),
    hoverColor: (dark ? Colors.white : Colors.black).withValues(alpha: .04),
    // Chuyển trang trượt ngang + vuốt để quay lại (iOS) trên mọi nền tảng.
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
        TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
      },
    ),
    cupertinoOverrideTheme: CupertinoThemeData(primaryColor: primary, brightness: brightness),
    textTheme: t.copyWith(
      displaySmall: t.displaySmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -1),
      headlineLarge: t.headlineLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -.8),
      headlineMedium: t.headlineMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -.6),
      headlineSmall: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -.4),
      titleLarge: t.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -.3),
      titleMedium: t.titleMedium?.copyWith(fontWeight: FontWeight.w600, fontSize: 17, letterSpacing: -.2),
      titleSmall: t.titleSmall?.copyWith(fontWeight: FontWeight.w600),
      bodyLarge: t.bodyLarge?.copyWith(fontSize: 16, letterSpacing: -.2),
      bodyMedium: t.bodyMedium?.copyWith(fontSize: 15, letterSpacing: -.1),
      labelLarge: t.labelLarge?.copyWith(fontWeight: FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      // Cuộn nội dung dưới thanh tiêu đề: nền chuyển sang màu thẻ, như thanh kính mờ của iOS.
      backgroundColor: WidgetStateColor.resolveWith(
        (s) => s.contains(WidgetState.scrolledUnder) ? (dark ? const Color(0xF0121212) : const Color(0xF2F9F9F9)) : bg,
      ),
      surfaceTintColor: Colors.transparent,
      foregroundColor: cs.onSurface,
      iconTheme: IconThemeData(color: primary),
      actionsIconTheme: IconThemeData(color: primary),
      titleTextStyle: t.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        fontSize: 22,
        letterSpacing: -.5,
        color: cs.onSurface,
      ),
    ),
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (_) => const Icon(Icons.arrow_back_ios_new_rounded, size: 22),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: radius),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
    ),
    listTileTheme: ListTileThemeData(
      iconColor: cs.onSurfaceVariant,
      titleTextStyle: t.bodyLarge?.copyWith(fontSize: 16, letterSpacing: -.2, color: cs.onSurface),
      subtitleTextStyle: t.bodyMedium?.copyWith(fontSize: 13, color: label2),
      minVerticalPadding: 10,
    ),
    dividerTheme: DividerThemeData(color: separator, space: 1, thickness: .6),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: fill,
      isDense: false,
      contentPadding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      border: field(),
      enabledBorder: field(),
      disabledBorder: field(),
      focusedBorder: field(primary),
      errorBorder: field(AppColors.expense, 1),
      focusedErrorBorder: field(AppColors.expense),
      labelStyle: TextStyle(color: label2),
      floatingLabelStyle: WidgetStateTextStyle.resolveWith(
        (s) => TextStyle(
          color: s.contains(WidgetState.error)
              ? AppColors.expense
              : (s.contains(WidgetState.focused) ? primary : label2),
          fontWeight: FontWeight.w600,
        ),
      ),
      prefixIconColor: label2,
      suffixIconColor: label2,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: const StadiumBorder(),
        minimumSize: const Size(64, 48),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        textStyle: t.labelLarge?.copyWith(fontWeight: FontWeight.w600, fontSize: 16, letterSpacing: -.2),
      ),
    ),
    // Nút viền → nút "tinted" kiểu Apple: nền màu nhấn nhạt, không viền.
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: const StadiumBorder(),
        minimumSize: const Size(64, 46),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        side: BorderSide.none,
        backgroundColor: primary.withValues(alpha: dark ? .2 : .1),
        foregroundColor: primary,
        textStyle: t.labelLarge?.copyWith(fontWeight: FontWeight.w600, fontSize: 15),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: primary,
        shape: const StadiumBorder(),
        textStyle: t.labelLarge?.copyWith(fontWeight: FontWeight.w600, fontSize: 15),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: primary)),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: BorderSide.none,
      backgroundColor: fill,
      selectedColor: primary.withValues(alpha: dark ? .3 : .16),
      labelStyle: t.labelLarge?.copyWith(fontWeight: FontWeight.w600, color: cs.onSurface),
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    ),
    // Segmented control kiểu iOS: rãnh xám, mục chọn là viên sáng nổi.
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
        side: const WidgetStatePropertyAll(BorderSide.none),
        backgroundColor: WidgetStateColor.resolveWith(
          (s) => s.contains(WidgetState.selected) ? (dark ? const Color(0xFF636366) : Colors.white) : fill,
        ),
        foregroundColor: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? cs.onSurface : label2),
        textStyle: WidgetStatePropertyAll(t.labelLarge?.copyWith(fontWeight: FontWeight.w600)),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateColor.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? const Color(0xFF34C759)
            : (dark ? const Color(0xFF39393D) : const Color(0xFFE9E9EA)),
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      thumbIcon: const WidgetStatePropertyAll(Icon(null)),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: const CircleBorder(),
      side: BorderSide(color: cs.outline, width: 1.5),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: primary,
      foregroundColor: Colors.white,
      shape: const StadiumBorder(),
      elevation: 3,
      highlightElevation: 4,
      extendedTextStyle: t.labelLarge?.copyWith(fontWeight: FontWeight.w600, fontSize: 15),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 64,
      elevation: 0,
      backgroundColor: card,
      indicatorColor: primary.withValues(alpha: .14),
      surfaceTintColor: Colors.transparent,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
    ),
    // iPad / màn hình rộng: thanh điều hướng dọc kiểu sidebar.
    navigationRailTheme: NavigationRailThemeData(
      elevation: 0,
      backgroundColor: Colors.transparent,
      indicatorColor: primary.withValues(alpha: dark ? .28 : .14),
      indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      minWidth: 84,
      minExtendedWidth: 232,
      selectedIconTheme: IconThemeData(color: primary),
      unselectedIconTheme: IconThemeData(color: label2),
      selectedLabelTextStyle: t.labelLarge?.copyWith(fontWeight: FontWeight.w700, color: primary),
      unselectedLabelTextStyle: t.labelLarge?.copyWith(color: cs.onSurface),
    ),
    tabBarTheme: TabBarThemeData(
      dividerColor: Colors.transparent,
      indicatorSize: TabBarIndicatorSize.tab,
      indicator: BoxDecoration(
        color: dark ? const Color(0xFF636366) : Colors.white,
        borderRadius: BorderRadius.circular(30),
        boxShadow: dark ? null : const [BoxShadow(color: Color(0x1F000000), blurRadius: 6, offset: Offset(0, 2))],
      ),
      labelColor: cs.onSurface,
      unselectedLabelColor: label2,
      labelStyle: t.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      unselectedLabelStyle: t.titleSmall,
      splashBorderRadius: BorderRadius.circular(30),
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      showDragHandle: true,
      backgroundColor: dark ? AppColors.cardDark : bg,
      dragHandleColor: cs.outline.withValues(alpha: .5),
      dragHandleSize: const Size(36, 5),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(34))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: dark ? AppColors.cardDark : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
      titleTextStyle: t.titleMedium?.copyWith(fontWeight: FontWeight.w700, fontSize: 18, color: cs.onSurface),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: dark ? AppColors.card2Dark : Colors.white,
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: .25),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)))),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      elevation: 6,
      backgroundColor: dark ? const Color(0xFF3A3A3C) : const Color(0xFF1C1C1E),
      contentTextStyle: t.bodyMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w500),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF3A3A3C) : const Color(0xE61C1C1E),
        borderRadius: BorderRadius.circular(10),
      ),
    ),
    badgeTheme: const BadgeThemeData(backgroundColor: AppColors.expense),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: primary,
      linearTrackColor: fill,
      linearMinHeight: 6,
      borderRadius: BorderRadius.circular(6),
    ),
  );
}

/// Viền ô nhập kiểu iOS: nền xám bo góc, lùi vào [inset] ở trên và dưới.
/// Nhờ vậy các ô xếp liền nhau trong form vẫn có khe hở mà không cần thêm khoảng cách ở từng màn hình.
class InsetFillBorder extends InputBorder {
  const InsetFillBorder({super.borderSide = BorderSide.none, this.radius = 14, this.inset = 4});

  final double radius;
  final double inset;

  RRect _rrect(Rect rect) {
    final r = Rect.fromLTRB(rect.left, rect.top + inset, rect.right, rect.bottom - inset);
    return RRect.fromRectAndRadius(r, Radius.circular(radius));
  }

  @override
  bool get isOutline => false;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.symmetric(vertical: inset);

  @override
  InsetFillBorder copyWith({BorderSide? borderSide, double? radius, double? inset}) => InsetFillBorder(
    borderSide: borderSide ?? this.borderSide,
    radius: radius ?? this.radius,
    inset: inset ?? this.inset,
  );

  @override
  ShapeBorder scale(double t) => InsetFillBorder(borderSide: borderSide.scale(t), radius: radius * t, inset: inset * t);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRRect(_rrect(rect).deflate(borderSide.width));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => Path()..addRRect(_rrect(rect));

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0.0,
    double gapPercentage = 0.0,
    TextDirection? textDirection,
  }) {
    if (borderSide.style == BorderStyle.none || borderSide.width == 0) return;
    canvas.drawRRect(_rrect(rect).deflate(borderSide.width / 2), borderSide.toPaint());
  }

  @override
  bool operator ==(Object other) =>
      other is InsetFillBorder && other.borderSide == borderSide && other.radius == radius && other.inset == inset;

  @override
  int get hashCode => Object.hash(borderSide, radius, inset);
}
