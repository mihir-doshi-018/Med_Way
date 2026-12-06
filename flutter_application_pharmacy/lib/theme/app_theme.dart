import 'package:flutter/material.dart';

/// Warm editorial design tokens modeled on SunMac Solar and Surge.
/// Pure white canvas, warm stone hairlines, deep ink, cream cards, and crisp amber accents.
/// Strictly flat surfaces: zero gradients anywhere.
class AppColors {
  AppColors._();

  // Base surfaces
  static const Color background = Color(0xFFFFFFFF);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color cream = Color(0xFFF5F5F0);
  static const Color creamSoft = Color(0xFFFDFBF7);
  static const Color stoneCard = Color(0xFFEFECE8);
  static const Color pureBlack = Color(0xFF000000);

  // Text & ink
  static const Color ink = Color(0xFF1C1917);
  static const Color inkForeground = Color(0xFFFDFBF7);
  static const Color muted = Color(0xFF57534E);
  static const Color subtle = Color(0xFF78716C);

  // Borders
  static const Color stone = Color(0xFFE7E5E4);
  static const Color stoneStrong = Color(0xFFD6D3D1);

  // Brand accent (SunMac Amber)
  static const Color accent = Color(0xFFD97706);
  static const Color accentStrong = Color(0xFFB45309);
  static const Color accentSoft = Color(0xFFFEF3C7);
  static const Color accentBorder = Color(0xFFFDE68A);

  // Semantic statuses (flat, crisp 1px borders)
  static const Color positive = Color(0xFF15803D);
  static const Color positiveSoft = Color(0xFFF0FDF4);
  static const Color positiveBorder = Color(0xFFBBF7D0);

  static const Color warning = Color(0xFFB45309);
  static const Color warningSoft = Color(0xFFFFFBEB);
  static const Color warningBorder = Color(0xFFFDE68A);

  static const Color destructive = Color(0xFFDC2626);
  static const Color destructiveSoft = Color(0xFFFEF2F2);
  static const Color destructiveBorder = Color(0xFFFECACA);

  static const Color info = Color(0xFF1D4ED8);
  static const Color infoSoft = Color(0xFFEFF6FF);
  static const Color infoBorder = Color(0xFFBFDBFE);
}

class AppCurves {
  AppCurves._();

  /// Surge's `--ease-glide` cubic-bezier(0.22, 1, 0.36, 1)
  static const Curve glide = Cubic(0.22, 1.0, 0.36, 1.0);
}

class AppTypography {
  AppTypography._();

  static const String headingFamily = 'Outfit';
  static const String bodyFamily = 'Manrope';
  static const String monoFamily = 'JetBrainsMono';

  static TextStyle heading({
    double size = 24,
    FontWeight weight = FontWeight.w600,
    Color color = AppColors.ink,
    double letterSpacing = -0.5,
    double height = 1.2,
    bool tabular = false,
  }) {
    return TextStyle(
      fontFamily: headingFamily,
      fontSize: size,
      fontWeight: weight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
      fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
    );
  }

  static TextStyle body({
    double size = 14,
    FontWeight weight = FontWeight.w400,
    Color color = AppColors.ink,
    double letterSpacing = 0,
    double height = 1.5,
    bool tabular = false,
  }) {
    return TextStyle(
      fontFamily: bodyFamily,
      fontSize: size,
      fontWeight: weight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
      fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
    );
  }

  static TextStyle mono({
    double size = 12,
    FontWeight weight = FontWeight.w500,
    Color color = AppColors.muted,
    double letterSpacing = 0,
    double height = 1.4,
  }) {
    return TextStyle(
      fontFamily: monoFamily,
      fontSize: size,
      fontWeight: weight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }
}

class AppTheme {
  AppTheme._();

  static ThemeData get lightTheme {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: AppColors.accent,
      brightness: Brightness.light,
      primary: AppColors.ink,
      onPrimary: AppColors.inkForeground,
      secondary: AppColors.cream,
      onSecondary: AppColors.ink,
      surface: AppColors.surface,
      onSurface: AppColors.ink,
      error: AppColors.destructive,
      onError: Colors.white,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      fontFamily: AppTypography.bodyFamily,
      colorScheme: baseScheme,
      scaffoldBackgroundColor: AppColors.background,
      canvasColor: AppColors.background,
      dividerColor: AppColors.stone,
      dividerTheme: const DividerThemeData(
        color: AppColors.stone,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      cardTheme: CardThemeData(
        color: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppColors.stone),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: AppColors.stone),
        ),
        titleTextStyle: AppTypography.heading(size: 18, weight: FontWeight.w600),
        contentTextStyle: AppTypography.body(size: 14, color: AppColors.muted),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.ink,
        contentTextStyle: AppTypography.body(
          size: 13,
          weight: FontWeight.w500,
          color: AppColors.inkForeground,
        ),
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        labelStyle: AppTypography.body(size: 13.5, weight: FontWeight.w500, color: AppColors.muted),
        hintStyle: AppTypography.body(size: 13.5, color: AppColors.subtle),
        prefixIconColor: AppColors.subtle,
        suffixIconColor: AppColors.subtle,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.stone),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.stone),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.accent, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.destructive),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.destructive, width: 1.5),
        ),
      ),
      textTheme: TextTheme(
        displaySmall: AppTypography.heading(size: 32, weight: FontWeight.w300, letterSpacing: -0.8),
        headlineMedium: AppTypography.heading(size: 26, weight: FontWeight.w600, letterSpacing: -0.6),
        headlineSmall: AppTypography.heading(size: 22, weight: FontWeight.w600, letterSpacing: -0.4),
        titleLarge: AppTypography.heading(size: 18, weight: FontWeight.w600, letterSpacing: -0.3),
        titleMedium: AppTypography.heading(size: 16, weight: FontWeight.w600, letterSpacing: -0.2),
        bodyLarge: AppTypography.body(size: 15),
        bodyMedium: AppTypography.body(size: 14, color: AppColors.muted),
        bodySmall: AppTypography.body(size: 12.5, color: AppColors.subtle),
        labelLarge: AppTypography.body(size: 13.5, weight: FontWeight.w600),
      ),
    );
  }
}
