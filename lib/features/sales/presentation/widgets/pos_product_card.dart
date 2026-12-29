import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../products/domain/models/product.dart';

/// Product card shown inside the POS catalog grid.
class PosProductCard extends StatelessWidget {
  final Product product;
  final VoidCallback onAddToCart;
  final VoidCallback onPickUnits;

  const PosProductCard({
    super.key,
    required this.product,
    required this.onAddToCart,
    required this.onPickUnits,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final action = Theme.of(context).colorScheme.secondary;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: AppShadows.subtle(Theme.of(context).brightness),
      ),
      child: Material(
        color: semantic.cardBackground,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(color: semantic.cardBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onAddToCart,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: semantic.successContainer,
                          borderRadius: AppRadius.pill,
                        ),
                        child: Text(
                          product.baseUnit.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: semantic.successOnContainer,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    if (product.packagingUnits.isNotEmpty) ...[
                      const Spacer(),
                      InkWell(
                        onTap: onPickUnits,
                        borderRadius: AppRadius.pill,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: semantic.infoContainer,
                            borderRadius: AppRadius.pill,
                          ),
                          child: Text(
                            context.tr('+ وحدات أخرى', '+ More units'),
                            style: TextStyle(
                              fontSize: 10.5,
                              color: semantic.infoOnContainer,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: Text(
                    product.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                      height: 1.35,
                      color: semantic.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        context.formatMoney(product.defaultSellingPrice),
                        style: TextStyle(
                          color: semantic.textPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                          fontFeatures: AppTypography.tabularFigures,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: semantic.successContainer,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(AppIcons.add, color: action, size: 18),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
