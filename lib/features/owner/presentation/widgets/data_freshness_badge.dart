import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../domain/models/data_freshness.dart';

class DataFreshnessBadge extends StatelessWidget {
  final DataFreshness freshness;
  final VoidCallback? onRefresh;
  final bool isRefreshing;

  const DataFreshnessBadge({
    super.key,
    required this.freshness,
    this.onRefresh,
    this.isRefreshing = false,
  });

  @override
  Widget build(BuildContext context) {
    final tone = switch (freshness.state) {
      DataFreshnessState.local => AppTone.neutral,
      DataFreshnessState.offline => AppTone.danger,
      DataFreshnessState.incomplete => AppTone.danger,
      DataFreshnessState.stale => AppTone.warning,
      DataFreshnessState.live =>
        freshness.isLive ? AppTone.success : AppTone.warning,
    };
    final (statusColor, containerColor) = tone.resolveColors(context);
    final foreground = tone.resolveOnContainer(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
      decoration: BoxDecoration(
        color: containerColor,
        borderRadius: AppRadius.pill,
        border: Border.all(color: statusColor.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: statusColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              freshness.localizedLabel(context.isEnglish),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: foreground,
              ),
            ),
          ),
          if (onRefresh != null || isRefreshing) ...[
            const SizedBox(width: 4),
            if (isRefreshing)
              Padding(
                padding: const EdgeInsets.all(4),
                child: SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: foreground,
                  ),
                ),
              )
            else
              Semantics(
                button: true,
                label: context.tr('تحديث البيانات', 'Refresh data'),
                child: Tooltip(
                  message: context.tr('تحديث البيانات', 'Refresh data'),
                  child: InkWell(
                    key: const Key('refresh_badge_btn'),
                    onTap: onRefresh,
                    borderRadius: AppRadius.pill,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(
                        AppIcons.refresh,
                        size: 16,
                        color: foreground,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
