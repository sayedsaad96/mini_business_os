import 'package:material_ui/material_ui.dart';

import '../design/app_colors.dart';
import '../design/design_tokens.dart';

/// Section title row with an optional trailing action, used to group
/// content inside scrollable screens.
class SectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;

  const SectionHeader({super.key, required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md, top: AppSpacing.xs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: semantic.textPrimary,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
