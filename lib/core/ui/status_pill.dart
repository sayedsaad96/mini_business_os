import 'package:material_ui/material_ui.dart';

import '../design/app_tone.dart';
import '../design/design_tokens.dart';

/// Small rounded status pill (badge) with a semantic tone.
/// Generalizes the inline badges previously hand-built per screen.
class StatusPill extends StatelessWidget {
  final String label;
  final AppTone tone;
  final IconData? icon;
  final bool filled;

  const StatusPill({
    super.key,
    required this.label,
    this.tone = AppTone.neutral,
    this.icon,
    this.filled = true,
  });

  @override
  Widget build(BuildContext context) {
    final (accent, container) = tone.resolveColors(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: filled ? container : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: filled ? null : Border.all(color: accent.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: accent),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: accent,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}
