import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_layout.dart';
import 'app_typography.dart';

class AppTheme {
  AppTheme._();

  static const Duration fastAnim = Duration(milliseconds: 180);
  static const Duration normalAnim = Duration(milliseconds: 220);
  static const Curve smoothCurve = Curves.easeOutCubic;

  static ThemeData light() {
    const colorScheme = ColorScheme.light(
      primary: AppColors.accentBlue,
      onPrimary: AppColors.white,
      secondary: AppColors.accentTeal,
      onSecondary: AppColors.white,
      tertiary: AppColors.accentAmber,
      surface: AppColors.surfaceLight,
      onSurface: AppColors.textPrimaryLight,
      error: AppColors.accentAmber,
      onError: AppColors.white,
      outline: AppColors.borderLight,
    );

    final textTheme = AppTypography.buildTextTheme(
      AppColors.textPrimaryLight,
      AppColors.textSecondaryLight,
      AppColors.textMutedLight,
    );

    return _buildTheme(
      brightness: Brightness.light,
      colorScheme: colorScheme,
      textTheme: textTheme,
      scaffoldBg: AppColors.backgroundLight,
      cardBg: AppColors.surfaceLight,
      cardElevation: 2,
      cardShadow: AppColors.graphite.withValues(alpha: 0.08),
      borderColor: AppColors.borderLight,
      dividerColor: AppColors.dividerLight,
      inputFillColor: AppColors.surfaceLight,
      focusedBorderColor: AppColors.accentBlue,
      iconColor: AppColors.graphite,
      primaryActionBg: AppColors.accentBlue,
      primaryActionFg: AppColors.white,
      outlinedFg: AppColors.graphite,
      textButtonFg: AppColors.accentBlue,
      unselectedTextColor: AppColors.mutedSlate,
      switchInactiveTrack: AppColors.surfaceLight,
      modalBg: AppColors.warmIvory,
      snackBarBg: AppColors.graphite,
      snackBarFg: AppColors.warmIvory,
      secondaryTextColor: AppColors.textSecondaryLight,
      mutedTextColor: AppColors.textMutedLight,
    );
  }

  static ThemeData dark() {
    const colorScheme = ColorScheme.dark(
      primary: AppColors.warmIvory,
      onPrimary: AppColors.graphite,
      secondary: AppColors.mutedSlate,
      onSecondary: AppColors.graphite,
      tertiary: AppColors.accentAmber,
      surface: AppColors.surfaceDark,
      onSurface: AppColors.textPrimaryDark,
      error: AppColors.accentAmber,
      onError: AppColors.graphite,
      outline: AppColors.borderDark,
    );

    final textTheme = AppTypography.buildTextTheme(
      AppColors.textPrimaryDark,
      AppColors.textSecondaryDark,
      AppColors.textMutedDark,
    );

    return _buildTheme(
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      textTheme: textTheme,
      scaffoldBg: AppColors.backgroundDark,
      cardBg: AppColors.surfaceDark,
      cardElevation: 0,
      cardShadow: Colors.transparent,
      borderColor: AppColors.borderDark,
      dividerColor: AppColors.borderDark,
      inputFillColor: AppColors.surfaceSubtleDark,
      focusedBorderColor: AppColors.warmIvory,
      iconColor: AppColors.warmIvory,
      primaryActionBg: AppColors.warmIvory,
      primaryActionFg: AppColors.graphite,
      outlinedFg: AppColors.warmIvory,
      textButtonFg: AppColors.warmIvory,
      unselectedTextColor: AppColors.mutedSlate,
      switchInactiveTrack: AppColors.surfaceDark,
      modalBg: AppColors.surfaceDark,
      snackBarBg: AppColors.warmIvory,
      snackBarFg: AppColors.graphite,
      secondaryTextColor: AppColors.textSecondaryDark,
      mutedTextColor: AppColors.textMutedDark,
    );
  }

  static ThemeData _buildTheme({
    required Brightness brightness,
    required ColorScheme colorScheme,
    required TextTheme textTheme,
    required Color scaffoldBg,
    required Color cardBg,
    required double cardElevation,
    required Color cardShadow,
    required Color borderColor,
    required Color dividerColor,
    required Color inputFillColor,
    required Color focusedBorderColor,
    required Color iconColor,
    required Color primaryActionBg,
    required Color primaryActionFg,
    required Color outlinedFg,
    required Color textButtonFg,
    required Color unselectedTextColor,
    required Color switchInactiveTrack,
    required Color modalBg,
    required Color snackBarBg,
    required Color snackBarFg,
    required Color secondaryTextColor,
    required Color mutedTextColor,
  }) {
    final borderWidth = brightness == Brightness.light ? 0.9 : 0.85;
    final buttonTextStyle = textTheme.labelLarge;

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldBg,
      textTheme: textTheme,
      splashFactory: InkSparkle.splashFactory,
      iconTheme: IconThemeData(color: iconColor, size: 18),
      appBarTheme: AppBarTheme(
        backgroundColor: scaffoldBg,
        foregroundColor: iconColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.headlineMedium,
        surfaceTintColor: Colors.transparent,
        iconTheme: IconThemeData(color: iconColor, size: 20),
      ),
      cardTheme: CardThemeData(
        color: cardBg,
        elevation: cardElevation,
        shadowColor: cardShadow,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: borderColor, width: borderWidth),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: inputFillColor,
        isDense: false,
        contentPadding: AppLayout.inputPadding,
        constraints: const BoxConstraints(minHeight: AppLayout.controlHeight),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppLayout.inputRadius),
          borderSide: BorderSide(color: borderColor, width: borderWidth),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppLayout.inputRadius),
          borderSide: BorderSide(color: borderColor, width: borderWidth),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppLayout.inputRadius),
          borderSide: BorderSide(color: focusedBorderColor, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppLayout.inputRadius),
          borderSide: const BorderSide(
            color: AppColors.accentAmber,
            width: 1.1,
          ),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppLayout.inputRadius),
          borderSide: const BorderSide(
            color: AppColors.accentAmber,
            width: 1.4,
          ),
        ),
        errorStyle: textTheme.labelSmall?.copyWith(
          color: AppColors.accentAmber,
        ),
        labelStyle: textTheme.bodyLarge?.copyWith(color: secondaryTextColor),
        floatingLabelStyle: textTheme.labelMedium?.copyWith(
          color: focusedBorderColor,
          fontWeight: FontWeight.w600,
        ),
        hintStyle: textTheme.bodyMedium?.copyWith(color: mutedTextColor),
        helperStyle: textTheme.bodySmall?.copyWith(color: mutedTextColor),
        prefixIconColor: mutedTextColor,
        suffixIconColor: mutedTextColor,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryActionBg,
          foregroundColor: primaryActionFg,
          elevation: 0,
          minimumSize: const Size(0, AppLayout.buttonHeight),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppLayout.inputRadius),
          ),
          textStyle: buttonTextStyle?.copyWith(color: primaryActionFg),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primaryActionBg,
          foregroundColor: primaryActionFg,
          elevation: 0,
          minimumSize: const Size(0, AppLayout.buttonHeight),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppLayout.inputRadius),
          ),
          textStyle: buttonTextStyle?.copyWith(color: primaryActionFg),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: outlinedFg,
          backgroundColor: cardBg,
          side: BorderSide(color: borderColor, width: 0.9),
          minimumSize: const Size(0, AppLayout.buttonHeight),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppLayout.inputRadius),
          ),
          textStyle: buttonTextStyle?.copyWith(color: outlinedFg),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: textButtonFg,
          textStyle: buttonTextStyle?.copyWith(color: textButtonFg),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: cardBg,
        selectedColor: primaryActionBg,
        secondarySelectedColor: primaryActionBg,
        side: BorderSide(color: borderColor, width: 0.9),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        labelStyle: textTheme.labelMedium,
        secondaryLabelStyle: textTheme.labelMedium?.copyWith(
          color: primaryActionFg,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? primaryActionFg
              : unselectedTextColor,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? primaryActionBg
              : switchInactiveTrack,
        ),
        trackOutlineColor: WidgetStateProperty.all(borderColor),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: textButtonFg,
        unselectedLabelColor: unselectedTextColor,
        indicatorColor: textButtonFg,
        dividerColor: dividerColor,
        labelStyle: textTheme.labelLarge,
        unselectedLabelStyle: textTheme.bodyMedium,
      ),
      dividerTheme: DividerThemeData(
        color: dividerColor,
        thickness: 0.7,
        space: 1,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: modalBg,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: modalBg,
        surfaceTintColor: Colors.transparent,
        insetPadding: AppLayout.dialogInsetPadding,
        actionsPadding: const EdgeInsets.fromLTRB(24, 8, 24, 18),
        titleTextStyle: AppTypography.manrope(
          size: 18,
          weight: FontWeight.w600,
          color: colorScheme.onSurface,
          letterSpacing: -0.2,
        ),
        contentTextStyle: textTheme.bodyLarge?.copyWith(
          color: colorScheme.onSurface,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppLayout.dialogRadius),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return primaryActionBg;
            }
            return cardBg;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return primaryActionFg;
            }
            return outlinedFg;
          }),
          side: WidgetStateProperty.all(
            BorderSide(color: borderColor, width: 0.9),
          ),
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: snackBarBg,
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: snackBarFg),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
