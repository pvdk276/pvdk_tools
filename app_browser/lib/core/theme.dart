import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Bảng màu kiểu iOS.
class AppColors {
  static const seed = Color(0xFF0A7AFF);
  static const groupedLight = Color(0xFFF2F2F7);
  static const groupedDark = Color(0xFF000000);
  static const cardDark = Color(0xFF1C1C1E);
  static const card2Dark = Color(0xFF2C2C2E);
  static const good = Color(0xFF1FA855);
  static const warning = Color(0xFFFF9500);
}

/// Bán kính bo góc chuẩn.
const kRadius = 22.0;

ThemeData buildTheme(Brightness brightness, {Color seed = AppColors.seed}) {
  final dark = brightness == Brightness.dark;
  final primary = dark ? Color.lerp(seed, Colors.white, .12)! : seed;
  // Thẻ hơi trong để nền ambient phía sau ửng màu nhẹ.
  final card = dark ? AppColors.cardDark.withValues(alpha: .86) : Colors.white.withValues(alpha: .9);
  final bg = dark ? AppColors.groupedDark : AppColors.groupedLight;
  final fill = dark ? const Color(0x3D767680) : const Color(0x1F767680);
  final separator = dark ? const Color(0xFF38383A) : const Color(0xFFD1D1D6);
  final label2 = dark ? const Color(0xFF98989F) : const Color(0xFF6C6C70);
  final cs = ColorScheme.fromSeed(seedColor: seed, brightness: brightness).copyWith(
    primary: primary,
    onPrimary: Colors.white,
    surface: dark ? AppColors.cardDark : Colors.white,
    onSurface: dark ? Colors.white : Colors.black,
    onSurfaceVariant: label2,
    surfaceContainerHigh: dark ? AppColors.card2Dark : const Color(0xFFEFEFF4),
    surfaceContainerHighest: dark ? const Color(0xFF3A3A3C) : const Color(0xFFE5E5EA),
    outline: const Color(0xFF8E8E93),
    outlineVariant: separator,
    surfaceTint: Colors.transparent,
  );
  final base = ThemeData(colorScheme: cs, useMaterial3: true, brightness: brightness);
  final t = base.textTheme;

  return base.copyWith(
    scaffoldBackgroundColor: bg,
    canvasColor: bg,
    splashFactory: NoSplash.splashFactory,
    highlightColor: (dark ? Colors.white : Colors.black).withValues(alpha: .06),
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
      headlineLarge: t.headlineLarge?.copyWith(fontWeight: FontWeight.w800, fontSize: 34, letterSpacing: -1),
      headlineMedium: t.headlineMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -.6),
      titleLarge: t.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -.3),
      titleMedium: t.titleMedium?.copyWith(fontWeight: FontWeight.w600, fontSize: 17, letterSpacing: -.2),
      bodyLarge: t.bodyLarge?.copyWith(fontSize: 16, letterSpacing: -.2),
      bodyMedium: t.bodyMedium?.copyWith(fontSize: 15, letterSpacing: -.1),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(kRadius),
        side: BorderSide(color: dark ? Colors.white.withValues(alpha: .07) : Colors.white, width: 1),
      ),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: fill,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: cs.onSurface,
      centerTitle: true,
      titleTextStyle: t.titleMedium?.copyWith(fontWeight: FontWeight.w600, fontSize: 17, color: cs.onSurface),
    ),
    listTileTheme: ListTileThemeData(iconColor: primary, minVerticalPadding: 12),
    dividerTheme: DividerThemeData(color: separator, space: 1, thickness: .6),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: const StadiumBorder(),
        minimumSize: const Size(64, 48),
        textStyle: t.labelLarge?.copyWith(fontWeight: FontWeight.w600, fontSize: 16),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: const StadiumBorder(),
        minimumSize: const Size(64, 46),
        side: BorderSide.none,
        backgroundColor: primary.withValues(alpha: dark ? .2 : .1),
        foregroundColor: primary,
        textStyle: t.labelLarge?.copyWith(fontWeight: FontWeight.w600, fontSize: 15),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: primary, shape: const StadiumBorder()),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: BorderSide.none,
      backgroundColor: fill,
      selectedColor: primary.withValues(alpha: dark ? .3 : .16),
      labelStyle: t.labelLarge?.copyWith(fontWeight: FontWeight.w600, color: cs.onSurface),
      showCheckmark: false,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      showDragHandle: true,
      backgroundColor: dark ? AppColors.cardDark : bg,
      dragHandleColor: cs.outline.withValues(alpha: .5),
      dragHandleSize: const Size(36, 5),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(34))),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? const Color(0xFF3A3A3C) : const Color(0xFF1C1C1E),
      contentTextStyle: t.bodyMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w500),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: primary, linearTrackColor: fill),
  );
}
