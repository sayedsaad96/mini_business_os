import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';

class AppModeSwitcher extends StatelessWidget {
  final bool isOwnerMode;
  final bool compact;
  final VoidCallback? onToggle;

  const AppModeSwitcher({
    super.key,
    required this.isOwnerMode,
    this.compact = false,
    this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final label = isOwnerMode ? 'نقطة البيع (الكاشير)' : 'وضع المالك';
    final icon = isOwnerMode ? AppIcons.pointOfSale : AppIcons.owner;
    final accentColor = isOwnerMode ? semantic.success : semantic.info;

    return Tooltip(
      message: label,
      child: InkWell(
        key: const Key('app_mode_switcher_btn'),
        onTap: () {
          if (onToggle != null) {
            onToggle!();
          } else {
            if (isOwnerMode) {
              context.go('/home');
            } else {
              context.go('/owner');
            }
          }
        },
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 12,
            vertical: 6,
          ),
          decoration: BoxDecoration(
            color: semantic.innerTile,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: semantic.cardBorder,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: accentColor,
              ),
              if (!compact) ...[
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    color: semantic.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
