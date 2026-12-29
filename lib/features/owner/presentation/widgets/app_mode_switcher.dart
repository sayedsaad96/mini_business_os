import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';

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
    final label = isOwnerMode
        ? context.tr('نقطة البيع (الكاشير)', 'Point of Sale (Cashier)')
        : context.tr('وضع المالك', 'Owner Mode');
    final icon = isOwnerMode ? AppIcons.pointOfSale : AppIcons.owner;
    final accentColor = isOwnerMode ? semantic.success : semantic.info;

    return Tooltip(
      message: label,
      child: Material(
        color: Colors.transparent,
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
          borderRadius: AppRadius.pill,
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 10 : 12,
              vertical: 6,
            ),
            decoration: BoxDecoration(
              color: semantic.cardBackground,
              borderRadius: AppRadius.pill,
              border: Border.all(color: semantic.cardBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: accentColor),
                if (!compact) ...[
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: semantic.textPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
