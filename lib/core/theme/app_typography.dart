import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

/// Refined Typography System:
/// - Headings: Manrope (clean, geometric Apple-inspired warmth)
/// - Body & Labels: Inter (crisp UI legibility at small and medium sizes)
class AppTypography {
  AppTypography._();

  static TextStyle manrope({
    required double size,
    FontWeight weight = FontWeight.w600,
    Color? color,
    double? height,
    double? letterSpacing,
    List<FontFeature>? fontFeatures,
  }) {
    try {
      return GoogleFonts.manrope(
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
        letterSpacing: letterSpacing,
        fontFeatures: fontFeatures,
      );
    } catch (_) {
      return TextStyle(
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
        letterSpacing: letterSpacing,
        fontFeatures: fontFeatures,
      );
    }
  }

  static TextStyle inter({
    required double size,
    FontWeight weight = FontWeight.w400,
    Color? color,
    double? height,
    double? letterSpacing,
    List<FontFeature>? fontFeatures,
  }) {
    try {
      return GoogleFonts.inter(
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
        letterSpacing: letterSpacing,
        fontFeatures: fontFeatures,
      );
    } catch (_) {
      return TextStyle(
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
        letterSpacing: letterSpacing,
        fontFeatures: fontFeatures,
      );
    }
  }

  static TextTheme buildTextTheme(Color primary, Color secondary, Color muted) {
    return TextTheme(
      headlineLarge: manrope(
        size: 24,
        weight: FontWeight.w700,
        color: primary,
        letterSpacing: -0.45,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      headlineMedium: manrope(
        size: 22,
        weight: FontWeight.w600,
        color: primary,
        letterSpacing: -0.35,
      ),
      headlineSmall: manrope(
        size: 16,
        weight: FontWeight.w600,
        color: primary,
        letterSpacing: -0.2,
      ),
      titleLarge: manrope(
        size: 15.5,
        weight: FontWeight.w600,
        color: primary,
        letterSpacing: -0.15,
      ),
      titleMedium: inter(
        size: 14,
        weight: FontWeight.w500,
        color: primary,
        letterSpacing: -0.1,
      ),
      titleSmall: inter(size: 14, weight: FontWeight.w500, color: primary),
      bodyLarge: inter(
        size: 14,
        weight: FontWeight.w400,
        color: primary,
        height: 1.45,
      ),
      bodyMedium: inter(
        size: 13.5,
        weight: FontWeight.w500,
        color: secondary,
        height: 1.4,
      ),
      bodySmall: inter(
        size: 12.5,
        weight: FontWeight.w500,
        color: muted,
        height: 1.35,
      ),
      labelLarge: inter(size: 13, weight: FontWeight.w500, color: primary),
      labelMedium: inter(size: 12.5, weight: FontWeight.w500, color: secondary),
      labelSmall: inter(size: 11.5, weight: FontWeight.w500, color: muted),
    );
  }
}
