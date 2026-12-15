import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';

class LoginCalendarIllustration extends StatelessWidget {
  const LoginCalendarIllustration({super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 116,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 202,
            height: 76,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(46),
              gradient: LinearGradient(
                colors: [AppColors.accentBlueSoft, AppColors.accentTealSoft],
              ),
            ),
          ),
          Positioned(
            left: 56,
            top: 17,
            child: Transform.rotate(angle: -0.07, child: _CalendarCard()),
          ),
          const Positioned(right: 55, bottom: 15, child: _PlantIllustration()),
        ],
      ),
    );
  }
}

class _CalendarCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 106,
      height: 77,
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 8),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: AppColors.accentBlue.withValues(alpha: 0.25)),
        boxShadow: AppColors.lightCardShadows,
      ),
      child: Column(
        children: [
          Container(
            height: 8,
            decoration: BoxDecoration(
              color: AppColors.accentBlue,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(height: 7),
          Expanded(
            child: GridView.count(
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 4,
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
              children: List.generate(
                8,
                (index) => Icon(
                  index == 5 || index == 6
                      ? LucideIcons.check
                      : LucideIcons.dot,
                  size: index == 5 || index == 6 ? 10 : 12,
                  color: index == 5 || index == 6
                      ? AppColors.accentBlue
                      : AppColors.mutedSlate.withValues(alpha: 0.35),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlantIllustration extends StatelessWidget {
  const _PlantIllustration();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(LucideIcons.sprout, color: AppColors.accentTeal, size: 31),
        Container(
          width: 22,
          height: 17,
          decoration: BoxDecoration(
            color: AppColors.accentBlueSoft,
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(7),
            ),
          ),
        ),
      ],
    );
  }
}

class GradientSignInButton extends StatelessWidget {
  const GradientSignInButton({
    super.key,
    required this.loading,
    required this.onPressed,
  });

  final bool loading;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onPressed == null ? 0.55 : 1,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF5A54FF), Color(0xFF2E36D7)],
          ),
          borderRadius: BorderRadius.circular(15),
          boxShadow: [
            BoxShadow(
              color: AppColors.accentBlue.withValues(alpha: 0.28),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Colors.transparent,
            disabledBackgroundColor: Colors.transparent,
            minimumSize: const Size.fromHeight(56),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(15),
            ),
          ),
          onPressed: onPressed,
          child: loading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.white,
                  ),
                )
              : const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('Sign In'),
                    SizedBox(width: 10),
                    Icon(LucideIcons.arrowRight, size: 20),
                  ],
                ),
        ),
      ),
    );
  }
}
