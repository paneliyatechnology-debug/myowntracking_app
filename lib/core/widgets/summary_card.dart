import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../theme/app_colors.dart';
import 'app_card.dart';

class SummaryCard extends StatelessWidget {
  const SummaryCard({
    super.key,
    required this.title,
    required this.count,
    this.icon,
    this.accentColor,
    this.softBackground,
    this.onTap,
  });

  final String title;
  final int count;
  final IconData? icon;
  final Color? accentColor;
  final Color? softBackground;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final tint = accentColor ?? AppColors.accentBlue;
    final iconBg =
        softBackground ?? tint.withValues(alpha: isDark ? 0.22 : 0.12);

    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      onTap: onTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              onTap?.call();
            },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ),
              if (icon != null)
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: iconBg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, size: 14, color: tint),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '$count',
            style: theme.textTheme.headlineLarge?.copyWith(
              fontSize: 24,
              color: isDark ? AppColors.white : AppColors.charcoal,
            ),
          ),
        ],
      ),
    );
  }
}
