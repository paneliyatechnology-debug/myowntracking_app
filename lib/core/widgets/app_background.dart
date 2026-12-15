import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

/// A quiet, shared canvas used behind every authenticated page and login.
/// Keeping it here avoids individual screens inventing competing backgrounds.
class AppBackground extends StatelessWidget {
  const AppBackground({super.key, required this.child, this.login = false});

  final Widget child;
  final bool login;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = dark
        ? AppColors.backgroundDark
        : login
        ? const Color(0xFFFAFAFF)
        : AppColors.backgroundLight;
    final blue = dark
        ? AppColors.accentBlue.withValues(alpha: 0.16)
        : const Color(0xFF6C63FF).withValues(alpha: login ? 0.16 : 0.075);
    final green = dark
        ? AppColors.accentTeal.withValues(alpha: 0.12)
        : AppColors.accentTeal.withValues(alpha: login ? 0.11 : 0.06);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: base,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            base,
            Color.lerp(
              base,
              dark ? AppColors.graphite : AppColors.white,
              0.35,
            )!,
          ],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: Stack(
              children: [
                Positioned(
                  top: login ? -130 : -190,
                  right: login ? -95 : -160,
                  child: _Glow(color: blue, size: login ? 330 : 400),
                ),
                Positioned(
                  bottom: login ? -150 : -210,
                  left: login ? -110 : -170,
                  child: _Glow(color: green, size: login ? 300 : 420),
                ),
                if (login && !dark)
                  Positioned(
                    top: -130,
                    right: -125,
                    child: _SoftRing(color: blue, size: 350),
                  ),
                if (login && !dark)
                  Positioned(
                    bottom: -175,
                    left: -145,
                    child: _SoftRing(color: blue, size: 360),
                  ),
              ],
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: color,
      boxShadow: [BoxShadow(color: color, blurRadius: 70, spreadRadius: 18)],
    ),
  );
}

class _SoftRing extends StatelessWidget {
  const _SoftRing({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: color, width: 34),
    ),
  );
}
