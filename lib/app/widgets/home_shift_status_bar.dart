import 'package:material_ui/material_ui.dart';

import '../../core/design/app_colors.dart';
import '../../core/design/app_icons.dart';
import '../../core/design/app_tone.dart';
import '../../core/design/design_tokens.dart';
import '../../core/ui/status_pill.dart';
import '../../features/shifts/domain/models/cash_shift.dart';
import '../app_strings.dart';

/// Quiet ledger status strip shown at the top of Merchant Home.
///
/// Communicates whether a cash shift is currently open and when data was last
/// refreshed without duplicating KPI money amounts.
class HomeShiftStatusBar extends StatelessWidget {
  final CashShift? activeShift;
  final bool isLoading;
  final DateTime? lastRefreshedAt;
  final bool canManageShifts;
  final VoidCallback onManageShift;

  const HomeShiftStatusBar({
    super.key,
    required this.activeShift,
    required this.isLoading,
    required this.lastRefreshedAt,
    required this.canManageShifts,
    required this.onManageShift,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final strings = AppStrings.of(context);

    final StatusPill shiftPill;
    if (isLoading) {
      shiftPill = StatusPill(
        label: strings.tr('جارٍ فحص الوردية...', 'Checking shift...'),
        tone: AppTone.neutral,
        icon: AppIcons.shifts,
      );
    } else if (activeShift != null) {
      final openedLabel = strings.formatTime(activeShift!.openedAt.toLocal());
      shiftPill = StatusPill(
        label: strings.tr(
          'الوردية مفتوحة منذ $openedLabel',
          'Shift open since $openedLabel',
        ),
        tone: AppTone.success,
        showDot: true,
      );
    } else {
      shiftPill = StatusPill(
        label: strings.tr('لا توجد وردية مفتوحة', 'No open shift'),
        tone: AppTone.warning,
        showDot: true,
      );
    }

    return Container(
      key: const Key('home-shift-status-bar'),
      margin: const EdgeInsets.only(bottom: AppSpacing.lg),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: semantic.cardBackground,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: semantic.cardBorder),
      ),
      child: Wrap(
        spacing: AppSpacing.md,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              shiftPill,
              if (lastRefreshedAt != null)
                Text(
                  strings.tr(
                    'آخر تحديث ${strings.formatTime(lastRefreshedAt!.toLocal())}',
                    'Updated ${strings.formatTime(lastRefreshedAt!.toLocal())}',
                  ),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: semantic.textSecondary,
                    fontFeatures: AppTypography.tabularFigures,
                  ),
                ),
            ],
          ),
          if (canManageShifts)
            TextButton.icon(
              key: const Key('home-shift-action'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              ),
              onPressed: onManageShift,
              icon: const Icon(AppIcons.shifts, size: 16),
              label: Text(
                activeShift != null
                    ? strings.tr('إدارة الوردية', 'Manage shift')
                    : strings.tr('فتح وردية', 'Open shift'),
              ),
            ),
        ],
      ),
    );
  }
}
