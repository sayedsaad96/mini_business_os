import 'package:material_ui/material_ui.dart';

import '../design/app_colors.dart';
import '../design/app_tone.dart';
import '../design/design_tokens.dart';
import '../motion/motion.dart';

/// Metric tile used on dashboards and report headers.
///
/// Set [numericValue] to get a count-up on load; [accentTone] picks the
/// semantic color pair for the icon tile. Set [emphasized] on the lead KPI
/// to give it subtle border prominence and accent value ink.
class KpiCard extends StatelessWidget {
  final String label;
  final String value;

  /// When non-null (and [animateValue] is true) the value counts up on mount.
  final double? numericValue;
  final bool animateValue;

  /// Formats intermediate count-up values; defaults to showing [value] as-is.
  final String Function(double animatedValue)? valueFormatter;
  final String? subtitle;
  final IconData? icon;
  final AppTone accentTone;
  final bool emphasized;
  final bool compact;

  const KpiCard({
    super.key,
    required this.label,
    required this.value,
    this.numericValue,
    this.animateValue = true,
    this.valueFormatter,
    this.subtitle,
    this.icon,
    this.accentTone = AppTone.neutral,
    this.emphasized = false,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final brightness = Theme.of(context).brightness;
    final (accent, container) = accentTone.resolveColors(context);

    final valueStyle = TextStyle(
      fontSize: compact ? 16 : 21,
      fontWeight: FontWeight.w800,
      color: emphasized ? accent : semantic.textPrimary,
      height: 1.25,
      fontFeatures: AppTypography.tabularFigures,
    );

    final valueText = (numericValue != null && animateValue)
        ? CountUpText(
            value: numericValue!,
            formatter: valueFormatter ?? (_) => value,
            style: valueStyle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          )
        : Text(
            value,
            style: valueStyle,
            maxLines: compact ? null : 1,
            overflow: compact ? TextOverflow.visible : TextOverflow.ellipsis,
          );

    return Container(
      padding: EdgeInsets.all(compact ? AppSpacing.sm : AppSpacing.lg),
      decoration: BoxDecoration(
        color: semantic.cardBackground,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(
          color: emphasized ? accent.withValues(alpha: 0.28) : semantic.cardBorder,
        ),
        boxShadow: emphasized
            ? AppShadows.elevated(brightness)
            : AppShadows.subtle(brightness),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: semantic.textSecondary,
                  ),
                  maxLines: compact ? 3 : 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (icon != null) ...[
                const SizedBox(width: AppSpacing.sm),
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: container,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Icon(icon, color: accent, size: 19),
                ),
              ],
            ],
          ),
          SizedBox(height: compact ? AppSpacing.xs : AppSpacing.md),
          valueText,
          if (subtitle != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              subtitle!,
              style: TextStyle(fontSize: 12, color: semantic.textSecondary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}
