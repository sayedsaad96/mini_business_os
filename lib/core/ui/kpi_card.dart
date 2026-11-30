import 'package:material_ui/material_ui.dart';

import '../design/app_colors.dart';
import '../design/app_tone.dart';
import '../design/design_tokens.dart';
import '../motion/motion.dart';

/// Metric tile used on dashboards and report headers.
///
/// Set [numericValue] to get a count-up on load; [accentTone] picks the
/// semantic color pair for the icon tile and the value.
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
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final (accent, container) = accentTone.resolveColors(context);

    final valueStyle = TextStyle(
      fontSize: 18,
      fontWeight: FontWeight.w800,
      color: accent,
      height: 1.3,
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
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: semantic.cardBackground,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: semantic.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: semantic.textSecondary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (icon != null)
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: container,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Icon(icon, color: accent, size: 18),
                ),
            ],
          ),
          const SizedBox(height: 10),
          valueText,
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              style: TextStyle(fontSize: 10, color: semantic.textFaint),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}
