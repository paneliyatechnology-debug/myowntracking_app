import 'package:material_ui/material_ui.dart';

/// Refined Design System:
/// Base neutrals: Warm Ivory (#FAF9F6), White (#FFFFFF), Graphite (#252A30), Muted Slate (#8495A6).
/// 3 Soft Accent Colors:
/// 1. Cobalt Blue (#3B66F5) — Meetings, Primary Actions, Active Tabs
/// 2. Sage Emerald (#0E9F6E) — Verified Visits, Confirmed & Completed States
/// 3. Warm Amber (#D97706) — Follow-ups, Reminders & Overdue Alerts
class AppColors {
  AppColors._();

  // Base Neutrals
  static const Color warmIvory = Color(0xFFFAF9F6);
  static const Color graphite = Color(0xFF252A30);
  static const Color mutedSlate = Color(0xFF8495A6);

  // 3 Accent Colors (plus aliases used across theme/widgets)
  static const Color cobaltBlue = Color(0xFF3B66F5);
  static const Color cobaltBlueSoft = Color(0x143B66F5);
  static const Color accentBlue = cobaltBlue;
  static const Color accentBlueSoft = cobaltBlueSoft;

  static const Color sageEmerald = Color(0xFF087A55);
  static const Color sageEmeraldSoft = Color(0xFFE1F3EA);
  static const Color accentTeal = sageEmerald;
  static const Color accentTealSoft = sageEmeraldSoft;

  static const Color warmAmber = Color(0xFFD97706);
  static const Color warmAmberSoft = Color(0x14D97706);

  // Light Mode Surfaces & Borders
  static const Color backgroundLight = warmIvory;
  static const Color surfaceLight = Color(0xFFFFFFFF);
  static const Color surfaceSubtleLight = Color(0x0A252A30); // 4% Graphite
  static const Color borderLight = Color(0x16252A30); // ~8.5% Graphite
  static const Color dividerLight = Color(0x12252A30); // 7% Graphite

  // Light Soft Shadows
  static const List<BoxShadow> lightCardShadows = [
    BoxShadow(
      color: Color(0x0A252A30),
      blurRadius: 16,
      spreadRadius: -2,
      offset: Offset(0, 6),
    ),
    BoxShadow(color: Color(0x05252A30), blurRadius: 4, offset: Offset(0, 1)),
  ];
  static const List<BoxShadow> softShadows = lightCardShadows;
  static const List<BoxShadow> floatingShadows = [
    BoxShadow(
      color: Color(0x14252A30),
      blurRadius: 22,
      spreadRadius: -3,
      offset: Offset(0, 8),
    ),
    BoxShadow(color: Color(0x08252A30), blurRadius: 6, offset: Offset(0, 2)),
  ];

  static const List<BoxShadow> darkCardShadows = [
    BoxShadow(color: Color(0x28000000), blurRadius: 14, offset: Offset(0, 4)),
  ];

  // Light Mode Text Hierarchy
  static const Color textPrimaryLight = graphite;
  // Higher-contrast UI copy stays legible on white cards and small mobile screens.
  static const Color textSecondaryLight = Color(0xFF4B5565);
  static const Color textMutedLight = Color(0xFF64748B);

  // Dark Mode Surfaces (Graphite + Warm Ivory + Muted Slate + 3 soft accents)
  static const Color backgroundDark = Color(0xFF1A1D21);
  static const Color surfaceDark = graphite;
  static const Color surfaceSubtleDark = Color(0x14FAF9F6); // 8% Warm Ivory
  static const Color borderDark = Color(0x1EFAF9F6); // 12% Warm Ivory
  static const Color textPrimaryDark = warmIvory;
  static const Color textSecondaryDark = Color(0xC7FAF9F6); // 78% Warm Ivory
  static const Color textMutedDark = mutedSlate;

  // Semantic & Unified Aliases mapped cleanly to the 3 accents
  static const Color white = Color(0xFFFFFFFF);
  static const Color lightGray = surfaceSubtleLight;
  static const Color charcoal = graphite;

  static const Color primary = cobaltBlue;
  static const Color primarySoft = cobaltBlueSoft;
  static const Color primaryDark = cobaltBlue;

  static const Color success = sageEmerald;
  static const Color successSoft = sageEmeraldSoft;

  static const Color warning = warmAmber;
  static const Color warningSoft = warmAmberSoft;

  static const Color danger = warmAmber;
  static const Color dangerSoft = warmAmberSoft;

  static const Color info = cobaltBlue;
  static const Color infoSoft = cobaltBlueSoft;

  static const Color accentAmber = warmAmber;
  static const Color accentAmberSoft = warmAmberSoft;
  static const Color slateInk = graphite;
  static const Color completedSlate = sageEmerald;
  static const Color completedSoft = sageEmeraldSoft;
}
