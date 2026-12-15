import 'package:material_ui/material_ui.dart';
import '../theme/app_colors.dart';

class AppAvatar extends StatelessWidget {
  const AppAvatar({
    super.key,
    required this.name,
    this.radius = 18,
    this.isPrimary = false,
  });

  final String name;
  final double radius;
  final bool isPrimary;

  String get _initials {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((e) => e.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'SM';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isPrimary
        ? AppColors.accentBlue
        : (isDark ? AppColors.surfaceSubtleDark : AppColors.accentBlueSoft);
    final fg = isPrimary
        ? AppColors.white
        : (isDark ? AppColors.white : AppColors.accentBlue);

    return CircleAvatar(
      radius: radius,
      backgroundColor: bg,
      child: Text(
        _initials,
        style: TextStyle(
          color: fg,
          fontSize: radius * 0.68,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
      ),
    );
  }
}
