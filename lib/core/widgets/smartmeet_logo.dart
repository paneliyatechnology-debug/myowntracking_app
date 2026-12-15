import 'package:material_ui/material_ui.dart';
import '../constants/app_constants.dart';
import '../theme/app_colors.dart';

/// Original geometric SmartMeet brand mark matching the Android launcher icon
/// and native splash emblem (Cobalt Blue rounded tile + white calendar check).
class SmartMeetLogo extends StatelessWidget {
  const SmartMeetLogo({
    super.key,
    this.size = 44,
    this.withShadow = false,
  });

  final double size;
  final bool withShadow;

  @override
  Widget build(BuildContext context) {
    final radius = size * 0.25;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.cobaltBlue,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: withShadow
            ? [
                BoxShadow(
                  color: AppColors.cobaltBlue.withValues(alpha: 0.22),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ]
            : null,
      ),
      child: CustomPaint(
        painter: _SmartMeetMarkPainter(),
        size: Size.square(size),
      ),
    );
  }
}

class _SmartMeetMarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final markSize = s * 0.58;
    final cx = s / 2;
    final cy = s / 2;
    final half = markSize / 2;
    final strokeWidth = (markSize * 0.088).clamp(1.6, 12.0);

    final paint = Paint()
      ..color = AppColors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fillPaint = Paint()
      ..color = AppColors.white
      ..style = PaintingStyle.fill;

    // Top tabs
    final tabW = strokeWidth * 1.05;
    final tabH = markSize * 0.16;
    final tabTop = cy - half;
    for (final dx in [-markSize * 0.22, markSize * 0.22]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(cx + dx - tabW / 2, tabTop, tabW, tabH * 1.15),
          Radius.circular(tabW / 2),
        ),
        fillPaint,
      );
    }

    // Rounded calendar body
    final calRect = Rect.fromLTRB(
      cx - half + markSize * 0.04,
      cy - half + markSize * 0.09,
      cx + half - markSize * 0.04,
      cy + half,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(calRect, Radius.circular(markSize * 0.20)),
      paint,
    );

    // Header divider line
    final headerY = calRect.top + markSize * 0.25;
    final linePaint = Paint()
      ..color = AppColors.white
      ..strokeWidth = (strokeWidth * 0.72).clamp(1.3, 10.0)
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(calRect.left + strokeWidth * 0.4, headerY),
      Offset(calRect.right - strokeWidth * 0.4, headerY),
      linePaint,
    );

    // Checkmark
    final bodyCy = (headerY + calRect.bottom) / 2 + markSize * 0.015;
    final path = Path()
      ..moveTo(cx - markSize * 0.18, bodyCy + markSize * 0.01)
      ..lineTo(cx - markSize * 0.04, bodyCy + markSize * 0.145)
      ..lineTo(cx + markSize * 0.20, bodyCy - markSize * 0.115);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Minimal branded launch / error-recovery surface while initial auth or storage settles.
class SmartMeetLaunchView extends StatelessWidget {
  const SmartMeetLaunchView({
    super.key,
    this.errorMessage,
    this.onRetry,
  });

  final String? errorMessage;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SmartMeetLogo(size: 72, withShadow: true),
                const SizedBox(height: 18),
                Text(
                  AppConstants.appName,
                  style: theme.textTheme.headlineMedium,
                ),
                const SizedBox(height: 18),
                if (errorMessage != null) ...[
                  Text(
                    errorMessage!,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                  if (onRetry != null) ...[
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: onRetry,
                      child: const Text('Retry'),
                    ),
                  ],
                ] else
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.2),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
