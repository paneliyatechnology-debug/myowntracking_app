import 'package:material_ui/material_ui.dart';
import '../theme/app_colors.dart';
import 'app_card.dart';

typedef LoadingSkeletonList = AppLoadingState;

class AppLoadingState extends StatelessWidget {
  const AppLoadingState({super.key, this.itemCount = 4});

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final boxColor =
        isDark ? AppColors.surfaceSubtleDark : AppColors.surfaceSubtleLight;

    return Column(
      children: List.generate(
        itemCount,
        (i) => AppCard(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 36,
                decoration: BoxDecoration(
                  color: boxColor,
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 12,
                      width: 130,
                      decoration: BoxDecoration(
                        color: boxColor,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Container(
                      height: 10,
                      width: 190,
                      decoration: BoxDecoration(
                        color: boxColor,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
