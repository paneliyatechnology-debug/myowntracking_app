import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../theme/app_colors.dart';
import '../theme/app_layout.dart';
import '../theme/app_theme.dart';

enum AppButtonVariant { primary, secondary, subtle, danger }

class AppButton extends StatefulWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.variant = AppButtonVariant.primary,
    this.loading = false,
    this.fullWidth = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final AppButtonVariant variant;
  final bool loading;
  final bool fullWidth;

  @override
  State<AppButton> createState() => _AppButtonState();
}

class _AppButtonState extends State<AppButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final enabled = widget.onPressed != null && !widget.loading;

    final (bg, fg, border) = switch (widget.variant) {
      AppButtonVariant.primary => (
          AppColors.accentBlue,
          AppColors.white,
          Colors.transparent,
        ),
      AppButtonVariant.secondary => (
          isDark ? AppColors.surfaceDark : AppColors.white,
          isDark ? AppColors.white : AppColors.charcoal,
          isDark ? AppColors.borderDark : AppColors.borderLight,
        ),
      AppButtonVariant.danger => (
          isDark ? AppColors.surfaceDark : AppColors.white,
          AppColors.accentAmber,
          AppColors.accentAmber.withValues(alpha: 0.45),
        ),
      AppButtonVariant.subtle => (
          isDark ? AppColors.surfaceSubtleDark : AppColors.accentBlueSoft,
          isDark ? AppColors.white : AppColors.accentBlue,
          Colors.transparent,
        ),
    };

    final btn = AnimatedScale(
      scale: _pressed && enabled ? 0.97 : 1.0,
      duration: const Duration(milliseconds: 120),
      curve: AppTheme.smoothCurve,
      child: Material(
        color: enabled ? bg : bg.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(AppLayout.inputRadius),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppLayout.inputRadius),
          onHighlightChanged: (v) => setState(() => _pressed = v),
          onTap: enabled
              ? () {
                  HapticFeedback.lightImpact();
                  widget.onPressed?.call();
                }
              : null,
          child: Container(
            height: AppLayout.buttonHeight,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppLayout.inputRadius),
              border: border == Colors.transparent
                  ? null
                  : Border.all(color: border, width: 0.9),
            ),
            child: Row(
              mainAxisSize:
                  widget.fullWidth ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (widget.loading)
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: fg,
                    ),
                  )
                else ...[
                  if (widget.icon != null) ...[
                    Icon(widget.icon, size: 17, color: fg),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      widget.label,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            color: fg,
                          ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    return widget.fullWidth ? SizedBox(width: double.infinity, child: btn) : btn;
  }
}

class AppIconButton extends StatelessWidget {
  const AppIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.color,
    this.backgroundColor,
    this.badgeCount = 0,
    this.size = 38,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final Color? color;
  final Color? backgroundColor;
  final int badgeCount;
  final double size;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = backgroundColor ??
        (isDark ? AppColors.surfaceDark : AppColors.white);
    final fg = color ??
        (isDark ? AppColors.white : AppColors.charcoal);
    final border = isDark ? AppColors.borderDark : AppColors.borderLight;

    Widget child = Container(
      decoration: !isDark && bg != Colors.transparent
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(11),
              boxShadow: AppColors.softShadows,
            )
          : null,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(11),
          side: bg == Colors.transparent
              ? BorderSide.none
              : BorderSide(color: border, width: 0.75),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          onTap: onPressed == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onPressed?.call();
                },
          child: SizedBox(
            width: size,
            height: size,
            child: Center(
              child: Badge(
                isLabelVisible: badgeCount > 0,
                label: Text(
                  '$badgeCount',
                  style: const TextStyle(
                    color: AppColors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                backgroundColor: AppColors.accentAmber,
                child: Icon(icon, size: 18, color: fg),
              ),
            ),
          ),
        ),
      ),
    );

    if (tooltip != null) {
      child = Tooltip(message: tooltip!, child: child);
    }
    return child;
  }
}
