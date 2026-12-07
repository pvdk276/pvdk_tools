import 'package:flutter/material.dart';

/// Màu ngữ nghĩa dùng chung.
class AppColors {
  static const income = Color(0xFF16A34A);
  static const expense = Color(0xFFE11D48);
  static const warning = Color(0xFFF59E0B);
  static const seed = Color(0xFF0D9488);
}

/// Màu theme chọn được trong Cài đặt (màu gốc của bảng màu).
const themeSeeds = <(String, Color)>[
  ('Xanh ngọc', AppColors.seed),
  ('Xanh dương', Color(0xFF2563EB)),
  ('Chàm', Color(0xFF4F46E5)),
  ('Tím', Color(0xFF7C3AED)),
  ('Hồng', Color(0xFFDB2777)),
  ('Cam', Color(0xFFEA580C)),
  ('Xanh lá', Color(0xFF15803D)),
  ('Xám', Color(0xFF475569)),
];

ThemeData buildTheme(Brightness brightness, {Color seed = AppColors.seed}) {
  final dark = brightness == Brightness.dark;
  var cs = ColorScheme.fromSeed(
    seedColor: seed,
    brightness: brightness,
    dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
  );
  // Container sáng, dịu để icon/chữ trên nền chọn luôn đủ tương phản.
  final isDefault = seed.toARGB32() == AppColors.seed.toARGB32();
  cs = dark
      ? cs.copyWith(
          primaryContainer: isDefault ? const Color(0xFF134E48) : Color.lerp(seed, Colors.black, .6),
          onPrimaryContainer: isDefault ? const Color(0xFFB2F0E6) : Color.lerp(seed, Colors.white, .75),
        )
      : cs.copyWith(
          primaryContainer: isDefault ? const Color(0xFFCDF3EC) : Color.lerp(seed, Colors.white, .82),
          onPrimaryContainer: isDefault ? const Color(0xFF00403A) : Color.lerp(seed, Colors.black, .6),
        );
  final base = ThemeData(colorScheme: cs, useMaterial3: true, brightness: brightness);
  final radius = BorderRadius.circular(20);

  return base.copyWith(
    scaffoldBackgroundColor: dark ? cs.surface : const Color(0xFFF5F7F8),
    textTheme: base.textTheme.copyWith(
      headlineMedium: base.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5),
      headlineSmall: base.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.3),
      titleLarge: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      titleMedium: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      titleSmall: base.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: dark ? cs.surface : const Color(0xFFF5F7F8),
      surfaceTintColor: Colors.transparent,
      titleTextStyle: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: cs.onSurface),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: dark ? cs.surfaceContainer : Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: radius),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
    ),
    listTileTheme: ListTileThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      iconColor: cs.onSurfaceVariant,
    ),
    dividerTheme: DividerThemeData(color: cs.outlineVariant.withValues(alpha: .5), space: 1, thickness: 1),
    inputDecorationTheme: InputDecorationTheme(
      border: UnderlineInputBorder(borderSide: BorderSide(color: cs.outlineVariant)),
      enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: cs.outlineVariant)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        textStyle: base.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        side: BorderSide(color: cs.outlineVariant),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: BorderSide(color: cs.outlineVariant.withValues(alpha: .6)),
      showCheckmark: false,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        shape: const StadiumBorder(),
        selectedBackgroundColor: cs.primary,
        selectedForegroundColor: cs.onPrimary,
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: cs.primary,
      foregroundColor: cs.onPrimary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      elevation: 2,
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 68,
      elevation: 0,
      backgroundColor: dark ? cs.surfaceContainer : Colors.white,
      indicatorColor: cs.primaryContainer,
      surfaceTintColor: Colors.transparent,
      labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
      labelTextStyle: WidgetStatePropertyAll(
        base.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700, color: cs.onSurface),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(color: s.contains(WidgetState.selected) ? cs.onPrimaryContainer : cs.onSurfaceVariant),
      ),
    ),
    // iPad / màn hình rộng: thanh điều hướng dọc, cùng phong cách với thanh dưới.
    navigationRailTheme: NavigationRailThemeData(
      elevation: 0,
      backgroundColor: dark ? cs.surfaceContainer : Colors.white,
      indicatorColor: cs.primaryContainer,
      minWidth: 88,
      minExtendedWidth: 220,
      selectedIconTheme: IconThemeData(color: cs.onPrimaryContainer),
      unselectedIconTheme: IconThemeData(color: cs.onSurfaceVariant),
      selectedLabelTextStyle: base.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700, color: cs.onSurface),
      unselectedLabelTextStyle: base.textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant),
    ),
    tabBarTheme: TabBarThemeData(
      dividerColor: Colors.transparent,
      indicatorSize: TabBarIndicatorSize.tab,
      indicator: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(30)),
      labelColor: cs.onPrimaryContainer,
      unselectedLabelColor: cs.onSurfaceVariant,
      labelStyle: base.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      unselectedLabelStyle: base.textTheme.titleSmall,
      splashBorderRadius: BorderRadius.circular(30),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      showDragHandle: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    dialogTheme: DialogThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28))),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      linearTrackColor: cs.surfaceContainerHighest,
      linearMinHeight: 6,
      borderRadius: BorderRadius.circular(6),
    ),
  );
}
