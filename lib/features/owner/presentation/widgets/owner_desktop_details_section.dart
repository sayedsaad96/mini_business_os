import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/status_pill.dart';
import '../../../activation/domain/models/business_preset.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../reports/domain/models/debts_aging_report.dart';
import '../../../reports/domain/models/inventory_valuation_report.dart';
import '../../../reports/domain/repositories/report_repository.dart';
import '../../../sales/domain/models/sale_invoice.dart';
import '../../../sales/domain/repositories/sale_repository.dart';
import '../../../settings/domain/repositories/settings_repository.dart';

/// Full-detail desktop panel for shop owners working on a writer PC.
///
/// Gives direct drill-down into all operational screens plus today's full
/// invoice list and inventory/debt alerts. Never shown on mobile or paired
/// read-only owner devices.
class OwnerDesktopDetailsSection extends StatefulWidget {
  final String merchantId;
  final String? branchId;
  final int refreshTick;

  const OwnerDesktopDetailsSection({
    super.key,
    required this.merchantId,
    this.branchId,
    this.refreshTick = 0,
  });

  @override
  State<OwnerDesktopDetailsSection> createState() =>
      _OwnerDesktopDetailsSectionState();
}

class _OwnerDesktopDetailsSectionState
    extends State<OwnerDesktopDetailsSection> {
  List<SaleInvoice> _todaySales = const [];
  InventoryValuationReport? _inventory;
  DebtsAgingReport? _debts;
  bool _manufacturingEnabled = false;
  bool _loading = true;
  bool _hasError = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant OwnerDesktopDetailsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.merchantId != widget.merchantId ||
        oldWidget.branchId != widget.branchId ||
        oldWidget.refreshTick != widget.refreshTick) {
      _load();
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    if (mounted) {
      setState(() {
        _loading = true;
        _hasError = false;
      });
    }
    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day);
    List<SaleInvoice> sales = const [];
    InventoryValuationReport? inventory;
    DebtsAgingReport? debts;
    var manufacturingEnabled = false;
    var failed = false;

    try {
      if (getIt.isRegistered<ActivationRepository>()) {
        final merchant = await getIt<ActivationRepository>().getActiveMerchant();
        if (merchant != null &&
            merchant.id == widget.merchantId &&
            merchant.businessPreset == BusinessPreset.factoryOperations.code) {
          manufacturingEnabled = true;
        }
      }
      if (!manufacturingEnabled && getIt.isRegistered<SettingsRepository>()) {
        try {
          final settings = await getIt<SettingsRepository>().getSettings(
            widget.merchantId,
            branchId: widget.branchId,
          );
          manufacturingEnabled = settings.manufacturingEnabled;
        } catch (_) {}
      }
      if (getIt.isRegistered<SaleRepository>()) {
        final loaded = await getIt<SaleRepository>().getSales(
          merchantId: widget.merchantId,
          branchId: widget.branchId,
          fromDate: startOfDay,
        );
        sales = [...loaded]
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      }
      if (getIt.isRegistered<ReportRepository>()) {
        final reports = getIt<ReportRepository>();
        final results = await Future.wait([
          reports.getInventoryValuationReport(
            merchantId: widget.merchantId,
            branchId: widget.branchId,
          ),
          reports.getDebtsAgingReport(
            merchantId: widget.merchantId,
            branchId: widget.branchId,
          ),
        ]);
        inventory = results[0] as InventoryValuationReport;
        debts = results[1] as DebtsAgingReport;
      }
    } catch (_) {
      failed = true;
    }

    if (!mounted || generation != _generation) return;
    setState(() {
      _todaySales = sales;
      _inventory = inventory;
      _debts = debts;
      _manufacturingEnabled = manufacturingEnabled;
      _hasError = failed;
      _loading = false;
    });
  }

  String _formatTime(DateTime dateTime) {
    final local = dateTime.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  (String, AppTone) _invoiceStatus(AppStrings strings, SaleInvoice sale) {
    if (sale.status == SaleStatus.cancelled) {
      return (strings.tr('ملغاة', 'Cancelled'), AppTone.danger);
    }
    if (sale.status == SaleStatus.refunded) {
      return (strings.tr('مسترجعة', 'Refunded'), AppTone.warning);
    }
    return switch (sale.paymentStatus) {
      PaymentStatus.paid => (strings.tr('مدفوعة', 'Paid'), AppTone.success),
      PaymentStatus.partiallyPaid => (
        strings.tr('مدفوع جزئي', 'Partial'),
        AppTone.warning,
      ),
      PaymentStatus.unpaid => (strings.tr('آجل', 'Credit'), AppTone.danger),
    };
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;

    final modules = <({String label, String route, IconData icon, AppTone tone})>[
      (
        label: strings.tr('فواتير المبيعات', 'Sales Invoices'),
        route: '/sales',
        icon: AppIcons.sales,
        tone: AppTone.success,
      ),
      (
        label: strings.tr('المشتريات', 'Purchases'),
        route: '/purchases',
        icon: AppIcons.purchases,
        tone: AppTone.info,
      ),
      (
        label: strings.tr('العملاء والموردين', 'Parties & Accounts'),
        route: '/parties',
        icon: AppIcons.customers,
        tone: AppTone.warning,
      ),
      (
        label: strings.tr('المخزون', 'Inventory'),
        route: '/inventory',
        icon: AppIcons.inventory,
        tone: AppTone.info,
      ),
      (
        label: strings.tr('المصروفات', 'Expenses'),
        route: '/expenses',
        icon: AppIcons.expenses,
        tone: AppTone.danger,
      ),
      (
        label: strings.tr('الورديات', 'Shifts'),
        route: '/shifts',
        icon: AppIcons.shifts,
        tone: AppTone.neutral,
      ),
      (
        label: strings.tr('التقارير والتحليلات', 'Reports & Analytics'),
        route: '/reports',
        icon: AppIcons.reports,
        tone: AppTone.success,
      ),
      (
        label: strings.tr('الموظفين', 'Staff'),
        route: '/staff',
        icon: AppIcons.staff,
        tone: AppTone.info,
      ),
      (
        label: strings.tr('سياسات الخصم والصلاحيات', 'Discount & Approval Policies'),
        route: '/staff/policies',
        icon: AppIcons.policy,
        tone: AppTone.warning,
      ),
      (
        label: strings.tr('سجل الموافقات والتدقيق', 'Approvals & Audit Log'),
        route: '/staff/audit',
        icon: AppIcons.audit,
        tone: AppTone.neutral,
      ),
      if (_manufacturingEnabled) ...[
        (
          label: strings.tr('أوامر التشغيل', 'Work Orders'),
          route: '/manufacturing/orders',
          icon: AppIcons.products,
          tone: AppTone.info,
        ),
        (
          label: strings.tr('الوصفات (BOM)', 'Recipes (BOM)'),
          route: '/manufacturing/boms',
          icon: AppIcons.calculate,
          tone: AppTone.success,
        ),
        (
          label: strings.tr('تخطيط الخامات (MRP)', 'Material Planning (MRP)'),
          route: '/manufacturing/mrp',
          icon: AppIcons.reports,
          tone: AppTone.warning,
        ),
      ],
    ];

    final inventory = _inventory;
    final debts = _debts;
    final overdueReceivables = debts == null
        ? null
        : debts.receivables0To30 +
              debts.receivables31To60 +
              debts.receivables60Plus;
    final visibleSales = _todaySales.take(25).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          key: const Key('owner-desktop-quick-modules'),
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.tr(
                  'الوصول الكامل للتفاصيل والحسابات',
                  'Full Business Details & Accounts',
                ),
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: semantic.textPrimary,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final module in modules)
                    _ModuleShortcutChip(
                      label: module.label,
                      icon: module.icon,
                      tone: module.tone,
                      onTap: () => context.push(module.route),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AppCard(
          key: const Key('owner-desktop-today-invoices'),
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      strings.tr(
                        'فواتير اليوم والتنبيهات التشغيلية',
                        "Today's Invoices & Operational Alerts",
                      ),
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: semantic.textPrimary,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => context.push('/sales'),
                    icon: const Icon(AppIcons.sales, size: 16),
                    label: Text(
                      strings.tr('عرض كل الفواتير', 'View All Invoices'),
                    ),
                  ),
                ],
              ),
              if (inventory != null || overdueReceivables != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    if (inventory != null) ...[
                      StatusPill(
                        label: strings.tr(
                          'نفذ من المخزون: ${inventory.outOfStockCount}',
                          'Out of stock: ${inventory.outOfStockCount}',
                        ),
                        tone: inventory.outOfStockCount > 0
                            ? AppTone.danger
                            : AppTone.success,
                        icon: AppIcons.inventory,
                      ),
                      StatusPill(
                        label: strings.tr(
                          'مخزون منخفض: ${inventory.lowStockCount}',
                          'Low stock: ${inventory.lowStockCount}',
                        ),
                        tone: inventory.lowStockCount > 0
                            ? AppTone.warning
                            : AppTone.neutral,
                        icon: AppIcons.warning,
                      ),
                      StatusPill(
                        label: strings.tr(
                          'قيمة المخزون: ${strings.formatMoney(inventory.totalCostValue)}',
                          'Stock value: ${strings.formatMoney(inventory.totalCostValue)}',
                        ),
                        tone: AppTone.info,
                        icon: AppIcons.treasury,
                      ),
                    ],
                    if (overdueReceivables != null)
                      StatusPill(
                        label: strings.tr(
                          'مديونيات متأخرة: ${strings.formatMoney(overdueReceivables)}',
                          'Overdue receivables: ${strings.formatMoney(overdueReceivables)}',
                        ),
                        tone: overdueReceivables.minorUnits > 0
                            ? AppTone.warning
                            : AppTone.success,
                        icon: AppIcons.debt,
                      ),
                  ],
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppSpacing.lg),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_hasError)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  child: Text(
                    strings.tr(
                      'تعذّر تحميل تفاصيل فواتير اليوم.',
                      "Unable to load today's invoice details.",
                    ),
                    style: TextStyle(color: semantic.danger),
                  ),
                )
              else if (visibleSales.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                  child: Text(
                    strings.tr(
                      'لا توجد فواتير مسجلة اليوم بعد.',
                      'No invoices recorded today yet.',
                    ),
                    style: TextStyle(color: semantic.textSecondary),
                  ),
                )
              else ...[
                for (var i = 0; i < visibleSales.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: semantic.gridDivider),
                  _InvoiceSummaryRow(
                    sale: visibleSales[i],
                    timeLabel: _formatTime(visibleSales[i].createdAt),
                    status: _invoiceStatus(strings, visibleSales[i]),
                    onTap: () => context.push('/sales/${visibleSales[i].id}'),
                  ),
                ],
                if (_todaySales.length > visibleSales.length) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    strings.tr(
                      'يُعرض أحدث ${visibleSales.length} من أصل ${_todaySales.length} فاتورة اليوم.',
                      'Showing latest ${visibleSales.length} of ${_todaySales.length} invoices today.',
                    ),
                    style: TextStyle(
                      fontSize: 12,
                      color: semantic.textSecondary,
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ModuleShortcutChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final AppTone tone;
  final VoidCallback onTap;

  const _ModuleShortcutChip({
    required this.label,
    required this.icon,
    required this.tone,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final (accent, container) = tone.resolveColors(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: semantic.innerTile,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: semantic.cardBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: container,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Icon(icon, size: 16, color: accent),
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: semantic.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InvoiceSummaryRow extends StatelessWidget {
  final SaleInvoice sale;
  final String timeLabel;
  final (String, AppTone) status;
  final VoidCallback onTap;

  const _InvoiceSummaryRow({
    required this.sale,
    required this.timeLabel,
    required this.status,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final strings = context.l10n;
    final hasDiscount = sale.discountAmount.minorUnits > 0;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: AppSpacing.sm,
          horizontal: AppSpacing.xs,
        ),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          sale.invoiceNumber,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            fontFeatures: AppTypography.tabularFigures,
                            color: semantic.textPrimary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        timeLabel,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: semantic.textSecondary,
                          fontFeatures: AppTypography.tabularFigures,
                        ),
                      ),
                    ],
                  ),
                  if (sale.customerName != null &&
                      sale.customerName!.trim().isNotEmpty)
                    Text(
                      sale.customerName!,
                      style: TextStyle(
                        fontSize: 12,
                        color: semantic.textSecondary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            if (hasDiscount)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  strings.tr(
                    'خصم ${strings.formatMoney(sale.discountAmount)}',
                    'Disc ${strings.formatMoney(sale.discountAmount)}',
                  ),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: semantic.warning,
                    fontFeatures: AppTypography.tabularFigures,
                  ),
                ),
              ),
            Expanded(
              flex: 2,
              child: Text(
                strings.tr(
                  'الإجمالي: ${strings.formatMoney(sale.totalAmount)}',
                  'Total: ${strings.formatMoney(sale.totalAmount)}',
                ),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: semantic.textPrimary,
                  fontFeatures: AppTypography.tabularFigures,
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: Text(
                strings.tr(
                  'مدفوع: ${strings.formatMoney(sale.paidAmount)}',
                  'Paid: ${strings.formatMoney(sale.paidAmount)}',
                ),
                style: TextStyle(
                  fontSize: 12,
                  color: semantic.success,
                  fontFeatures: AppTypography.tabularFigures,
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: Text(
                strings.tr(
                  'متبقي: ${strings.formatMoney(Money(sale.remainingAmount.minorUnits))}',
                  'Due: ${strings.formatMoney(Money(sale.remainingAmount.minorUnits))}',
                ),
                style: TextStyle(
                  fontSize: 12,
                  color: sale.remainingAmount.minorUnits > 0
                      ? semantic.danger
                      : semantic.textSecondary,
                  fontFeatures: AppTypography.tabularFigures,
                ),
              ),
            ),
            const SizedBox(width: 8),
            StatusPill(label: status.$1, tone: status.$2),
          ],
        ),
      ),
    );
  }
}
