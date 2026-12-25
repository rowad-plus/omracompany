import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'system_bars.dart';

/// نظام الألوان الأساسي للتطبيق — نفس هوية نموذج إضافة الرحلة (TripStyle).
class AppColors {
  static const bg = Color(0xFFF4F5F7);
  static const surface = Color(0xFFFFFFFF);
  static const surface2 = Color(0xFFEEF0F3);

  static const text = Color(0xFF1C2430);
  static const textSecondary = Color(0xFF5B6472);
  static const textMuted = Color(0xFF6B7480);
  static const border = Color(0xFFDDE1E7);

  static const primary = Color(0xFF7A5A12);
  static const primaryDark = Color(0xFF5F450C);
  static const primaryLight = Color(0xFFFBF6E9);

  static const accent = Color(0xFFB45309);
  static const accentLight = Color(0xFFFFF4E5);

  static const danger = Color(0xFFA32D2D);
  static const dangerLight = Color(0xFFFCEBEB);

  static const success = Color(0xFF3B6D11);
  static const successLight = Color(0xFFEAF3DE);

  static const info = Color(0xFF3F5573);
  static const infoLight = Color(0xFFEDF1F6);
}

class AppTheme {
  static const font = 'IBMPlexSansArabic';

  static ThemeData light() {
    final fallback = [GoogleFonts.tajawal().fontFamily!]; // letters missing from the main font
    TextStyle ts(double size, FontWeight w, [Color? c]) =>
        TextStyle(fontFamily: font, fontFamilyFallback: fallback, fontSize: size, fontWeight: w, color: c);
    RoundedRectangleBorder round(double r, [Color? line]) =>
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(r), side: line == null ? BorderSide.none : BorderSide(color: line));
    OutlineInputBorder box(Color c, [double w = 1]) =>
        OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c, width: w));
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      primary: AppColors.primary,
      onPrimary: Colors.white,
      primaryContainer: AppColors.primaryLight,
      onPrimaryContainer: AppColors.primaryDark,
      secondary: AppColors.primary,
      onSecondary: Colors.white,
      secondaryContainer: AppColors.primaryLight,
      onSecondaryContainer: AppColors.primaryDark,
      tertiary: AppColors.primary,
      error: AppColors.danger,
      surface: AppColors.surface,
      onSurface: AppColors.text,
      onSurfaceVariant: AppColors.textSecondary,
      outline: edge,
      outlineVariant: AppColors.border,
      surfaceTint: Colors.white,
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Colors.white,
      surfaceContainer: Colors.white,
      surfaceContainerHigh: Colors.white,
      surfaceContainerHighest: AppColors.surface2,
    );
    return ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: AppColors.bg,
      fontFamily: font,
      fontFamilyFallback: fallback,
      colorScheme: scheme,
      appBarTheme: AppBarTheme(
        systemOverlayStyle: systemBarsStyle,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        foregroundColor: AppColors.text,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: ts(17, FontWeight.w700, AppColors.text),
      ),
      cardTheme: CardThemeData(color: AppColors.surface, elevation: 0, shape: round(16, AppColors.border), margin: EdgeInsets.zero),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: box(edge),
        enabledBorder: box(edge),
        focusedBorder: box(AppColors.primary, 2),
        labelStyle: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(48),
          shape: round(12),
          elevation: 0,
          textStyle: ts(14, FontWeight.w700),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: round(12), textStyle: ts(14, FontWeight.w700))),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: AppColors.text,
          minimumSize: const Size.fromHeight(48),
          side: const BorderSide(color: edge),
          shape: round(12),
          textStyle: ts(14, FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(shape: round(12), textStyle: ts(14, FontWeight.w600))),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
      chipTheme: ChipThemeData(
        backgroundColor: Colors.white,
        selectedColor: AppColors.primaryLight,
        checkmarkColor: AppColors.primary,
        side: const BorderSide(color: edge),
        shape: round(12),
        labelStyle: ts(13, FontWeight.w600, AppColors.text),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        shape: round(16),
        titleTextStyle: ts(17, FontWeight.w700, AppColors.text),
        contentTextStyle: ts(14, FontWeight.w400, AppColors.text).copyWith(height: 1.6),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: AppColors.primary),
      dividerTheme: const DividerThemeData(color: AppColors.border, thickness: 1),
    );
  }

  static const edge = Color(0xFFC5CBD4);
}
