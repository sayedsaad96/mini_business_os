import 'package:material_ui/material_ui.dart';

import '../design/app_tone.dart';
import '../design/design_tokens.dart';

/// Small capsule status pill (badge) with a semantic tone.
/// Generalizes the inline badges previously hand-built per screen.
class StatusPill extends StatelessWidget {
  final String label;
  final AppTone tone;
  final IconData? icon;
  final bool filled;
  final bool showDot;

  const StatusPill({
    super.key,
    required this.label,
    this.tone = AppTone.neutral,
    this.icon,
    this.filled = true,
    this.showDot = false,
  });

  @override
  Widget build(BuildContext context) {
    final (accent, container) = tone.resolveColors(context);
    final foreground = filled ? tone.resolveOnContainer(context) : accent;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: filled ? container : Colors.transparent,
        borderRadius: AppRadius.pill,
        border: Border.all(
          color: accent.withValues(alpha: filled ? 0.18 : 0.45),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: accent,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
          ] else if (icon != null) ...[
            Icon(icon, size: 13, color: foreground),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: foreground,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
