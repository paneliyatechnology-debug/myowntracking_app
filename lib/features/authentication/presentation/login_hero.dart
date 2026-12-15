import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/smartmeet_logo.dart';

class LoginHero extends StatelessWidget {
  const LoginHero({super.key, required this.wide});
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final content = Column(
      crossAxisAlignment: wide
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      mainAxisAlignment: wide
          ? MainAxisAlignment.center
          : MainAxisAlignment.start,
      children: [
        if (wide)
          const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SmartMeetLogo(size: 68, withShadow: true),
              SizedBox(width: 16),
              Text(
                'SmartMeet',
                style: TextStyle(
                  color: AppColors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 31,
                ),
              ),
            ],
          )
        else
          const SizedBox(height: 34),
        if (wide) const SizedBox(height: 52),
        if (!wide)
          Text(
            AppConstants.appName,
            style: Theme.of(context).textTheme.headlineLarge
                ?.copyWith(color: AppColors.white, fontWeight: FontWeight.w800),
          ),
        const SizedBox(height: 26),
        Text(
          'Manage Meetings,\nVisits & Follow-ups',
          textAlign: wide ? TextAlign.start : TextAlign.center,
          style: Theme.of(context).textTheme.displaySmall?.copyWith(
            color: AppColors.white,
            fontWeight: FontWeight.w800,
            height: 1.08,
            fontSize: wide ? null : 34,
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Schedule, track field visits, capture geo-tagged\nselfies, and never miss a follow-up.',
          textAlign: wide ? TextAlign.start : TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
            color: AppColors.white.withValues(alpha: .88),
            height: 1.45,
            fontSize: wide ? null : 17,
          ),
        ),
        if (wide) ...[
          const SizedBox(height: 30),
          const _HeroFeature(
            icon: LucideIcons.calendarCheck,
            title: 'Schedule Meetings',
            text: 'Plan and assign meetings with reminders',
          ),
          const SizedBox(height: 14),
          const _HeroFeature(
            icon: LucideIcons.mapPin,
            title: 'Field Visits',
            text: 'Check-in with selfie & location',
          ),
          const SizedBox(height: 14),
          const _HeroFeature(
            icon: LucideIcons.bell,
            title: 'Smart Reminders',
            text: 'Email & WhatsApp notifications',
          ),
        ],
        SizedBox(height: wide ? 24 : 14),
        Image.asset(
          'assets/branding/login-hero-illustration.png',
          width: wide ? null : MediaQuery.sizeOf(context).width * .9,
          height: wide ? 255 : 142,
          fit: BoxFit.contain,
        ),
      ],
    );
    final panel = Container(
      width: wide ? MediaQuery.sizeOf(context).width * .48 : double.infinity,
      height: wide ? double.infinity : MediaQuery.sizeOf(context).height * .45,
      padding: EdgeInsets.symmetric(horizontal: wide ? 92 : 20),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF5636C9), Color(0xFF9561FF), Color(0xFFB49AFF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        child: content,
      ),
    );
    return Align(
      alignment: wide ? Alignment.centerLeft : Alignment.topCenter,
      child: wide
          ? ClipPath(clipper: _DesktopHeroClipper(), child: panel)
          : panel,
    );
  }
}

class _DesktopHeroClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) => Path()
    ..lineTo(size.width, 0)
    ..cubicTo(
      size.width * .83,
      size.height * .24,
      size.width * .83,
      size.height * .76,
      size.width,
      size.height,
    )
    ..lineTo(0, size.height)
    ..close();
  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _HeroFeature extends StatelessWidget {
  const _HeroFeature({
    required this.icon,
    required this.title,
    required this.text,
  });
  final IconData icon;
  final String title;
  final String text;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .18),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(icon, color: Colors.white),
      ),
      const SizedBox(width: 14),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            text,
            style: TextStyle(color: Colors.white.withValues(alpha: .82)),
          ),
        ],
      ),
    ],
  );
}
