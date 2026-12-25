import 'package:material_ui/material_ui.dart';

import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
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

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: containerColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: statusColor.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: statusColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            freshness.label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: statusColor,
            ),
          ),
          if (onRefresh != null || isRefreshing) ...[
            const SizedBox(width: 8),
            if (isRefreshing)
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: statusColor,
                ),
              )
            else
              InkWell(
                key: const Key('refresh_badge_btn'),
                onTap: onRefresh,
                borderRadius: BorderRadius.circular(12),
                child: Icon(
                  AppIcons.refresh,
                  size: 16,
                  color: statusColor,
                ),
              ),
          ],
        ],
      ),
    );
  }
}
