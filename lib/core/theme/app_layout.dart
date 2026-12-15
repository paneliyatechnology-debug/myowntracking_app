import 'package:material_ui/material_ui.dart';

/// Single source of truth for responsive form, dialog, input, and page sizing.
class AppLayout {
  AppLayout._();

  static const double pageMaxWidth = 1200;
  static const double formMaxWidth = 680;
  static const double authCardMaxWidth = 420;
  static const double dialogMaxWidth = 460;

  static const double fieldGap = 14;
  static const double compactGap = 10;
  static const double sectionGap = 16;

  static const double controlHeight = 48;
  static const double buttonHeight = 46;

  static const double inputRadius = 12;
  static const double cardRadius = 14;
  static const double dialogRadius = 18;

  static const EdgeInsets inputPadding =
      EdgeInsets.symmetric(horizontal: 14, vertical: 13);

  static const EdgeInsets dialogInsetPadding =
      EdgeInsets.symmetric(horizontal: 20, vertical: 24);
}
