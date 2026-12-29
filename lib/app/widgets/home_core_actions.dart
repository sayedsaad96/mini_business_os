import 'package:material_ui/material_ui.dart';

import '../../core/design/app_colors.dart';
import '../../core/design/app_icons.dart';
import '../../core/design/app_tone.dart';
import '../../core/design/design_tokens.dart';
import '../../core/motion/motion.dart';
import '../../core/ui/app_card.dart';
import '../app_strings.dart';

/// Two-tier action layout for Merchant Home ("دفتر اليوم"):
/// - Row 1: Primary Sell hero ("بعت") + Secondary prominent Collect ("قبضت")
/// - Row 2: Supporting verbs ("اشتريت"، "دفعت"، "صرفت")
class HomeCoreActions extends StatelessWidget {
  final bool canCreateSale;
  final bool canRecordReceipt;
  final bool canCreatePurchase;
  final bool canRecordDisbursement;
  final bool canCreateExpense;
  final VoidCallback onSell;
  final VoidCallback onCollect;
  final VoidCallback onBuy;
  final VoidCallback onPay;
  final VoidCallback onSpend;

  const HomeCoreActions({
    super.key,
    required this.canCreateSale,
    required this.canRecordReceipt,
    required this.canCreatePurchase,
    required this.canRecordDisbursement,
    required this.canCreateExpense,
    required this.onSell,
    required this.onCollect,
    required this.onBuy,
    required this.onPay,
    required this.onSpend,
  });

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1);

    final sellTile = _HomeActionTile(
      index: 0,
      title: strings.soldTitle,
      subtitle: strings.soldSubtitle,
      icon: AppIcons.pointOfSale,
      tone: AppTone.success,
      emphasis: _TileEmphasis.primaryHero,
      enabled: canCreateSale,
      onTap: onSell,
    );

    final collectTile = _HomeActionTile(
      index: 1,
      title: strings.collectedTitle,
      subtitle: strings.collectedSubtitle,
      icon: AppIcons.moneyIn,
      tone: AppTone.success,
      emphasis: _TileEmphasis.secondaryProminent,
      enabled: canRecordReceipt,
      onTap: onCollect,
    );

    final supportTiles = [
      _HomeActionTile(
        index: 2,
        title: strings.boughtTitle,
        subtitle: strings.boughtSubtitle,
        icon: AppIcons.import,
        tone: AppTone.info,
        emphasis: _TileEmphasis.standard,
        enabled: canCreatePurchase,
        onTap: onBuy,
      ),
      _HomeActionTile(
        index: 3,
        title: strings.paidTitle,
        subtitle: strings.paidSubtitle,
        icon: AppIcons.moneyOut,
        tone: AppTone.warning,
        emphasis: _TileEmphasis.standard,
        enabled: canRecordDisbursement,
        onTap: onPay,
      ),
      _HomeActionTile(
        index: 4,
        title: strings.spentTitle,
        subtitle: strings.spentSubtitle,
        icon: AppIcons.expenses,
        tone: AppTone.danger,
        emphasis: _TileEmphasis.standard,
        enabled: canCreateExpense,
        onTap: onSpend,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 600 && textScale <= 1.3;
        final medium =
            constraints.maxWidth >= 340 &&
            constraints.maxWidth < 600 &&
            textScale <= 1.3;

        if (wide) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 3, child: sellTile),
                    const SizedBox(width: 12),
                    Expanded(flex: 2, child: collectTile),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < supportTiles.length; i++) ...[
                      if (i > 0) const SizedBox(width: 10),
                      Expanded(child: supportTiles[i]),
                    ],
                  ],
                ),
              ),
            ],
          );
        }

        if (medium) {
          const gap = 10.0;
          final halfWidth = (constraints.maxWidth - gap) / 2;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              sellTile,
              const SizedBox(height: gap),
              collectTile,
              const SizedBox(height: gap),
              Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  SizedBox(width: halfWidth, child: supportTiles[0]),
                  SizedBox(width: halfWidth, child: supportTiles[1]),
                  SizedBox(
                    width: constraints.maxWidth,
                    child: supportTiles[2],
                  ),
                ],
              ),
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            sellTile,
            const SizedBox(height: 10),
            collectTile,
            for (final tile in supportTiles) ...[
              const SizedBox(height: 8),
              tile,
            ],
          ],
        );
      },
    );
  }
}

enum _TileEmphasis { primaryHero, secondaryProminent, standard }

class _HomeActionTile extends StatelessWidget {
  final int index;
  final String title;
  final String subtitle;
  final IconData icon;
  final AppTone tone;
  final _TileEmphasis emphasis;
  final bool enabled;
  final VoidCallback onTap;

  const _HomeActionTile({
    required this.index,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.tone,
    required this.emphasis,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (accent, container) = tone.resolveColors(context);

    if (emphasis == _TileEmphasis.primaryHero) {
      final gradient = LinearGradient(
        begin: AlignmentDirectional.topStart,
        end: AlignmentDirectional.bottomEnd,
        colors: dark
            ? const [Color(0xFF134E3E), Color(0xFF0D382C)]
            : const [Color(0xFF0A7A5A), Color(0xFF065F46)],
      );

      return StaggeredEntrance(
        index: index,
        child: Opacity(
          opacity: enabled ? 1 : 0.48,
          child: AppCard(
            padding: const EdgeInsets.all(16),
            gradient: gradient,
            borderColor: Colors.white.withValues(alpha: dark ? 0.08 : 0.12),
            shadows: AppShadows.elevated(Theme.of(context).brightness),
            onTap: enabled ? onTap : null,
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Icon(icon, color: Colors.white, size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 17.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Colors.white.withValues(alpha: 0.9),
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  enabled ? AppIcons.chevronForward : Icons.lock_outline,
                  size: 18,
                  color: Colors.white.withValues(alpha: 0.9),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final isSecondary = emphasis == _TileEmphasis.secondaryProminent;

    return StaggeredEntrance(
      index: index,
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        child: AppCard(
          padding: EdgeInsets.all(isSecondary ? 16 : 14),
          borderColor: isSecondary
              ? semantic.success.withValues(alpha: 0.35)
              : semantic.cardBorder,
          onTap: enabled ? onTap : null,
          child: Row(
            children: [
              Container(
                width: isSecondary ? 44 : 40,
                height: isSecondary ? 44 : 40,
                decoration: BoxDecoration(
                  color: container,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Icon(icon, color: accent, size: isSecondary ? 22 : 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: isSecondary ? 16 : 15,
                        fontWeight: FontWeight.w800,
                        color: semantic.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: semantic.textSecondary,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                enabled ? AppIcons.chevronForward : Icons.lock_outline,
                size: 16,
                color: semantic.textFaint,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
