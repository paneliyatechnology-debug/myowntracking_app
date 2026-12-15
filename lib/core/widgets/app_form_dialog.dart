import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_layout.dart';

/// Responsive, uniformly sized modal dialog for forms and details across mobile, tablet, and web.
class AppFormDialog extends StatelessWidget {
  const AppFormDialog({
    super.key,
    required this.title,
    required this.children,
    this.actions,
    this.formKey,
    this.errorMessage,
    this.maxWidth = AppLayout.dialogMaxWidth,
    this.fieldSpacing = AppLayout.fieldGap,
  });

  final String title;
  final List<Widget> children;
  final List<Widget>? actions;
  final GlobalKey<FormState>? formKey;
  final String? errorMessage;
  final double maxWidth;
  final double fieldSpacing;

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final horizontalInset = AppLayout.dialogInsetPadding.horizontal;
    final dialogWidth = math.min(
      maxWidth,
      math.max(240.0, screenWidth - horizontalInset),
    );

    final spaced = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) spaced.add(SizedBox(height: fieldSpacing));
      spaced.add(children[i]);
    }

    if (errorMessage != null && errorMessage!.isNotEmpty) {
      if (spaced.isNotEmpty) spaced.add(SizedBox(height: fieldSpacing));
      spaced.add(
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.danger.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: AppColors.danger.withValues(alpha: 0.35),
            ),
          ),
          child: Text(
            errorMessage!,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.danger,
                  fontWeight: FontWeight.w500,
                ),
          ),
        ),
      );
    }

    Widget contentBody = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: spaced,
    );

    if (formKey != null) {
      contentBody = Form(key: formKey, child: contentBody);
    }

    return AlertDialog(
      title: Text(title),
      titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 10),
      contentPadding: const EdgeInsets.fromLTRB(24, 10, 24, 16),
      content: SizedBox(
        width: dialogWidth,
        child: SingleChildScrollView(child: contentBody),
      ),
      actions: actions,
    );
  }
}
