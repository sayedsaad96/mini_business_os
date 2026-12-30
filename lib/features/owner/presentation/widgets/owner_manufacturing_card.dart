import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/status_pill.dart';
import '../../../activation/domain/models/business_preset.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../manufacturing/domain/repositories/mrp_repository.dart';
import '../../../reports/domain/models/manufacturing_report.dart';
import '../../../reports/domain/repositories/report_repository.dart';
import '../../../settings/domain/repositories/settings_repository.dart';

class OwnerManufacturingCard extends StatefulWidget {
  const OwnerManufacturingCard({
    super.key,
    required this.merchantId,
    this.branchId,
    this.isOwnerOnly = false,
    this.refreshTick = 0,
  });

  final String merchantId;
  final String? branchId;
  final bool isOwnerOnly;
  final int refreshTick;

  @override
  State<OwnerManufacturingCard> createState() => _OwnerManufacturingCardState();
}

class _OwnerManufacturingCardState extends State<OwnerManufacturingCard> {
  bool _enabled = false;
  ManufacturingReport? _report;
  int? _shortageCount;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant OwnerManufacturingCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.merchantId != widget.merchantId ||
        oldWidget.branchId != widget.branchId ||
        oldWidget.refreshTick != widget.refreshTick) {
      _load();
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    var enabled = false;
    try {
      if (getIt.isRegistered<ActivationRepository>()) {
        final merchant = await getIt<ActivationRepository>().getActiveMerchant();
        if (merchant != null &&
            merchant.id == widget.merchantId &&
            merchant.businessPreset == BusinessPreset.factoryOperations.code) {
          enabled = true;
        }
      }
      if (!enabled && getIt.isRegistered<SettingsRepository>()) {
        final settings = await getIt<SettingsRepository>().getSettings(
          widget.merchantId,
          branchId: widget.branchId,
        );
        enabled = settings.manufacturingEnabled;
      }
    } catch (_) {
      enabled = false;
    }

    if (!mounted || generation != _generation) return;
    if (!enabled) {
      setState(() {
        _enabled = false;
        _report = null;
        _shortageCount = null;
      });
      return;
    }

    ManufacturingReport? report;
    int? shortageCount;
    try {
      if (getIt.isRegistered<ReportRepository>()) {
        final now = DateTime.now().toUtc();
        final startOfMonth = DateTime.utc(now.year, now.month, 1);
        final endOfMonth = DateTime.utc(now.year, now.month + 1, 1);
        report = await getIt<ReportRepository>().getManufacturingReport(
          merchantId: widget.merchantId,
          branchId: widget.branchId,
          startDate: startOfMonth,
          endDate: endOfMonth,
        );
      }
    } catch (_) {
      report = null;
    }

    if (widget.branchId != null && getIt.isRegistered<MrpRepository>()) {
      try {
        final plan = await getIt<MrpRepository>().calculateRequirements(
          merchantId: widget.merchantId,
          branchId: widget.branchId!,
        );
        shortageCount = plan.shortageItems.length;
      } catch (_) {
        shortageCount = null;
      }
    }

    if (!mounted || generation != _generation) return;
    setState(() {
      _enabled = true;
      _report = report;
      _shortageCount = shortageCount;
    });
  }

  void _navigate(BuildContext context, String route) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_enabled || _report == null) {
      return const SizedBox.shrink();
    }
    final report = _report!;
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;
    final shortageCount = _shortageCount;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppCard(
        key: const Key('owner-manufacturing-pulse-card'),
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(AppIcons.products, size: 18, color: semantic.info),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.tr(
                      'نبض التصنيع والإنتاج',
                      'Manufacturing Pulse',
                    ),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: semantic.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                StatusPill(
                  label: strings.tr(
                    'قيد التشغيل: ${report.inProgressOrdersCount}',
                    'In progress: ${report.inProgressOrdersCount}',
                  ),
                  tone: AppTone.info,
                ),
                StatusPill(
                  label: strings.tr(
                    'مكتمل هذا الشهر: ${report.completedOrdersCount}',
                    'Completed this month: ${report.completedOrdersCount}',
                  ),
                  tone: AppTone.success,
                ),
                StatusPill(
                  label: strings.tr(
                    'تحت التشغيل (WIP): ${strings.formatMoney(report.wipInventoryValue)}',
                    'WIP: ${strings.formatMoney(report.wipInventoryValue)}',
                  ),
                  tone: AppTone.info,
                ),
                StatusPill(
                  label: strings.tr(
                    'تكلفة إنتاج الشهر: ${strings.formatMoney(report.totalProductionCost)}',
                    'Monthly cost: ${strings.formatMoney(report.totalProductionCost)}',
                  ),
                  tone: AppTone.warning,
                ),
                if (report.completedOrdersCount > 0)
                  StatusPill(
                    label: strings.tr(
                      'جودة الإنتاج: ${report.overallYieldPercent.toStringAsFixed(1)}%',
                      'Yield: ${report.overallYieldPercent.toStringAsFixed(1)}%',
                    ),
                    tone: report.ordersWithScrapCount > 0
                        ? AppTone.warning
                        : AppTone.success,
                  ),
                if (shortageCount != null)
                  StatusPill(
                    label: strings.tr(
                      'عجز خامات (MRP): $shortageCount',
                      'MRP shortages: $shortageCount',
                    ),
                    tone: shortageCount > 0 ? AppTone.danger : AppTone.success,
                    showDot: shortageCount > 0,
                  ),
              ],
            ),
            if (!widget.isOwnerOnly) ...[
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: () =>
                        _navigate(context, '/manufacturing/orders'),
                    icon: const Icon(AppIcons.products, size: 16),
                    label: Text(strings.tr('أوامر التشغيل', 'Work Orders')),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _navigate(context, '/manufacturing/mrp'),
                    icon: const Icon(AppIcons.reports, size: 16),
                    label: Text(
                      strings.tr('تخطيط الخامات', 'MRP'),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _navigate(context, '/reports'),
                    icon: const Icon(AppIcons.calculate, size: 16),
                    label: Text(strings.tr('التقارير', 'Reports')),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
