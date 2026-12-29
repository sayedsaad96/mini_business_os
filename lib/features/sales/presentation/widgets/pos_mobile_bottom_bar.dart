import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../domain/models/cart.dart';

/// Docked mobile cart summary bar rendered in normal column flow below the
/// catalog pane so it never overlaps the last product row at any text scale.
class PosMobileBottomBar extends StatelessWidget {
  final Cart cart;
  final VoidCallback onViewCart;
  final VoidCallback onCheckout;

  const PosMobileBottomBar({
    super.key,
    required this.cart,
    required this.onViewCart,
    required this.onCheckout,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final action = Theme.of(context).colorScheme.secondary;
    final disableAnimations = MediaQuery.of(context).disableAnimations;

    final bar = cart.isEmpty
        ? const SizedBox.shrink()
        : SafeArea(
            top: false,
            child: Container(
              key: const Key('pos-mobile-bottom-bar'),
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: semantic.cardBackground,
                border: Border(top: BorderSide(color: semantic.cardBorder)),
                boxShadow: AppShadows.elevated(Theme.of(context).brightness),
              ),
              child: Row(
                children: [
                  Badge(
                    label: Text('${cart.itemCount}'),
                    child: IconButton(
                      tooltip: context.tr('عرض السلة', 'View cart'),
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      icon: Icon(AppIcons.cart, color: semantic.textPrimary),
                      onPressed: onViewCart,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          context.tr('المطلوب:', 'Total:'),
                          style: TextStyle(
                            fontSize: 12,
                            color: semantic.textSecondary,
                          ),
                        ),
                        Text(
                          context.formatMoney(cart.total),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16.5,
                            fontFeatures: AppTypography.tabularFigures,
                            color: action,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(76, 48),
                    ),
                    onPressed: onCheckout,
                    child: Text(context.tr('دفع', 'Pay')),
                  ),
                ],
              ),
            ),
          );

    if (disableAnimations) {
      return bar;
    }

    return AnimatedSize(
      duration: const Duration(milliseconds: 160),
      curve: AppCurves.enter,
      alignment: Alignment.topCenter,
      child: bar,
    );
  }
}
