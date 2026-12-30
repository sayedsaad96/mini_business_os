import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/quantity/quantity_input.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/kpi_card.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../auth/domain/services/staff_access_authorizer.dart';
import '../../../inventory/domain/models/warehouse.dart';
import '../../../inventory/domain/repositories/warehouse_repository.dart';
import '../../../purchases/domain/models/purchase_prefill.dart';
import '../../../purchases/presentation/screens/purchase_form_screen.dart';
import '../../../settings/domain/repositories/settings_repository.dart';
import '../../domain/models/bill_of_material.dart';
import '../../domain/models/mrp_plan.dart';
import '../../domain/repositories/bom_repository.dart';
import '../../domain/repositories/mrp_repository.dart';

enum _MrpFilter { all, shortages, reorderAlerts }

class MrpPlannerScreen extends StatefulWidget {
  const MrpPlannerScreen({super.key});

  @override
  State<MrpPlannerScreen> createState() => _MrpPlannerScreenState();
}

class _MrpPlannerScreenState extends State<MrpPlannerScreen> {
  final TextEditingController _simQtyController = TextEditingController(
    text: '1',
  );

  String? _merchantId;
  String? _branchId;
  bool _multiWarehouseEnabled = false;
  List<Warehouse> _warehouses = [];
  String? _selectedWarehouseId;
  List<BillOfMaterial> _boms = [];
  BillOfMaterial? _selectedBom;
  final List<MrpDemandTarget> _simulatedTargets = [];
  bool _includeReorderAlerts = true;
  _MrpFilter _filter = _MrpFilter.all;
  MrpPlanSummary? _plan;
  final Set<String> _selectedMaterialIds = {};
  bool _loading = true;
  bool _recalculating = false;
  String? _error;

  bool get _canCreatePurchase =>
      _branchId != null &&
      getIt<StaffAccessAuthorizer>().canAccess(
        AppCapability.createPurchase,
        branchId: _branchId,
      );

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _simQtyController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _plan == null;
      _recalculating = _plan != null;
      _error = null;
    });
    try {
      final actRepo = getIt<ActivationRepository>();
      final merchant = await actRepo.getActiveMerchant();
      final branch = await actRepo.getActiveBranch();
      if (merchant == null || branch == null) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _recalculating = false;
          _error = context.tr(
            'يجب تفعيل الفرع أولاً',
            'Please activate a branch first',
          );
        });
        return;
      }

      _merchantId = merchant.id;
      _branchId = branch.id;

      var multiWarehouseEnabled = false;
      if (getIt.isRegistered<SettingsRepository>()) {
        try {
          final settings = await getIt<SettingsRepository>().getSettings(
            merchant.id,
            branchId: branch.id,
          );
          multiWarehouseEnabled = settings.multiWarehouseEnabled;
        } catch (_) {}
      }

      var warehouses = const <Warehouse>[];
      if (multiWarehouseEnabled && getIt.isRegistered<WarehouseRepository>()) {
        try {
          warehouses = (await getIt<WarehouseRepository>().getWarehouses(
            merchantId: merchant.id,
            branchId: branch.id,
          )).where((w) => w.isActive).toList();
        } catch (_) {}
      }

      final boms = (await getIt<BomRepository>().getBoms(
        merchantId: merchant.id,
        branchId: branch.id,
      )).where((b) => b.isActive).toList();

      final validWarehouseId =
          warehouses.any((w) => w.id == _selectedWarehouseId)
          ? _selectedWarehouseId
          : null;

      final plan = await getIt<MrpRepository>().calculateRequirements(
        merchantId: merchant.id,
        branchId: branch.id,
        warehouseId: validWarehouseId,
        simulatedTargets: _simulatedTargets,
        includeReorderAlerts: _includeReorderAlerts,
      );

      final actionableIds = plan.actionableItems
          .map((i) => i.materialProductId)
          .toSet();
      _selectedMaterialIds.removeWhere((id) => !actionableIds.contains(id));

      final selectedBom = _selectedBom != null
          ? boms.where((b) => b.id == _selectedBom!.id).firstOrNull ??
                boms.firstOrNull
          : boms.firstOrNull;

      if (!mounted) return;
      setState(() {
        _multiWarehouseEnabled = multiWarehouseEnabled;
        _warehouses = warehouses;
        _selectedWarehouseId = validWarehouseId;
        _boms = boms;
        _selectedBom = selectedBom;
        _plan = plan;
        _loading = false;
        _recalculating = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _recalculating = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _recalculate() async {
    final merchantId = _merchantId;
    final branchId = _branchId;
    if (merchantId == null || branchId == null) {
      await _load();
      return;
    }
    setState(() {
      _recalculating = true;
      _error = null;
    });
    try {
      final plan = await getIt<MrpRepository>().calculateRequirements(
        merchantId: merchantId,
        branchId: branchId,
        warehouseId: _selectedWarehouseId,
        simulatedTargets: _simulatedTargets,
        includeReorderAlerts: _includeReorderAlerts,
      );
      final actionableIds = plan.actionableItems
          .map((i) => i.materialProductId)
          .toSet();
      _selectedMaterialIds.removeWhere((id) => !actionableIds.contains(id));
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _recalculating = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _recalculating = false;
        _error = e.toString();
      });
    }
  }

  void _addSimulatedTarget() {
    final bom = _selectedBom;
    if (bom == null) return;
    try {
      final qty = parseQuantityInput(
        _simQtyController.text.trim(),
        scale: bom.outputQuantity.scale,
      );
      if (!qty.isPositive) {
        throw ArgumentError(
          context.tr(
            'أدخل كمية إنتاج أكبر من صفر',
            'Enter a production quantity greater than zero',
          ),
        );
      }
      setState(() {
        _simulatedTargets.add(
          MrpDemandTarget(
            productId: bom.outputProductId,
            bomId: bom.id,
            targetQuantity: qty,
            productName: bom.outputProductName ?? bom.name,
            unitSymbol: bom.outputUnitSymbol ?? '',
          ),
        );
      });
      _recalculate();
    } catch (e) {
      showAppSnackBar(
        context,
        e is ArgumentError ? (e.message?.toString() ?? e.toString()) : e.toString(),
        type: AppSnackBarType.warning,
      );
    }
  }

  Future<void> _createPurchaseFromSelected() async {
    final plan = _plan;
    if (plan == null || _selectedMaterialIds.isEmpty) return;
    final prefill = plan.toPurchasePrefill(
      materialProductIds: _selectedMaterialIds,
      notes: context.tr(
        'توريد نواقص الخامات من تخطيط الاحتياجات (MRP)',
        'Material shortage procurement from MRP',
      ),
    );
    if (prefill.isEmpty) return;
    await _openPurchaseForm(prefill);
  }

  Future<void> _openPurchaseForm(PurchasePrefillRequest prefill) async {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      await context.push('/purchases/new', extra: prefill);
    } else {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PurchaseFormScreen(prefill: prefill),
        ),
      );
    }
    if (mounted) {
      await _load();
    }
  }

  List<MrpMaterialRequirement> _visibleItems(MrpPlanSummary plan) =>
      switch (_filter) {
        _MrpFilter.all => plan.items,
        _MrpFilter.shortages => plan.shortageItems,
        _MrpFilter.reorderAlerts => plan.reorderAlertItems,
      };

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    final semantic = AppSemanticColors.of(context);

    return Scaffold(
      appBar: AppBar(
        title: AppBarTitle(
          icon: AppIcons.reports,
          title: context.tr(
            'تخطيط الاحتياجات (MRP)',
            'Material Planning (MRP)',
          ),
          tone: AppTone.info,
        ),
        actions: [
          IconButton(
            icon: const Icon(AppIcons.refresh),
            tooltip: context.tr('تحديث', 'Refresh'),
            onPressed: _load,
          ),
        ],
      ),
      body: _loading
          ? const LoadingView(items: 5)
          : _error != null && plan == null
          ? ErrorStateView(message: _error!, onRetry: _load)
          : plan == null
          ? EmptyStateView(
              icon: AppIcons.reports,
              title: context.tr('لا توجد بيانات للتخطيط', 'No planning data'),
            )
          : PageContainer(
              maxWidth: 1080,
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  if (_recalculating) const LinearProgressIndicator(),
                  _buildControlsCard(context),
                  const SizedBox(height: 12),
                  _buildKpiStrip(context, plan),
                  const SizedBox(height: 12),
                  _buildFilterAndActionsBar(context, plan),
                  const SizedBox(height: 10),
                  if (_visibleItems(plan).isEmpty)
                    AppCard(
                      padding: const EdgeInsets.all(24),
                      child: EmptyStateView(
                        icon: AppIcons.success,
                        title: context.tr(
                          'لا توجد نواقص مطابقة للفلاتر الحالية',
                          'No material shortages match current filters',
                        ),
                        hint: context.tr(
                          'جميع الخامات المطلوبة متوفرة بالرصيد الحالي',
                          'All required materials are covered by available stock',
                        ),
                      ),
                    )
                  else
                    for (final item in _visibleItems(plan)) ...[
                      _buildRequirementCard(context, item, semantic),
                      const SizedBox(height: 10),
                    ],
                ],
              ),
            ),
    );
  }

  Widget _buildControlsCard(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_multiWarehouseEnabled && _warehouses.isNotEmpty) ...[
            DropdownButtonFormField<String?>(
              key: const Key('mrp-warehouse-dropdown'),
              initialValue: _selectedWarehouseId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: context.tr('المخزن', 'Warehouse'),
                isDense: true,
              ),
              items: [
                DropdownMenuItem<String?>(
                  value: null,
                  child: Text(
                    context.tr(
                      'كل المخازن (إجمالي الفرع)',
                      'All Warehouses (Branch Total)',
                    ),
                  ),
                ),
                for (final w in _warehouses)
                  DropdownMenuItem<String?>(
                    value: w.id,
                    child: Text(w.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (next) {
                setState(() => _selectedWarehouseId = next);
                _recalculate();
              },
            ),
            const SizedBox(height: 8),
          ],
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(
              context.tr(
                'تضمين أصناف حد إعادة الطلب',
                'Include Reorder Alerts',
              ),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            value: _includeReorderAlerts,
            onChanged: (val) {
              setState(() => _includeReorderAlerts = val);
              _recalculate();
            },
          ),
          if (_boms.isNotEmpty) ...[
            const Divider(height: 18),
            Text(
              context.tr(
                'محاكاة خطة إنتاج إضافية (ماذا لو؟)',
                'What-If Production Target Simulator',
              ),
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13.5,
                color: semantic.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) {
                final bomField = DropdownButtonFormField<BillOfMaterial>(
                  key: const Key('mrp-sim-bom-dropdown'),
                  initialValue: _selectedBom,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.tr('الوصفة (BOM)', 'Recipe (BOM)'),
                    isDense: true,
                  ),
                  items: _boms
                      .map(
                        (b) => DropdownMenuItem(
                          value: b,
                          child: Text(
                            '${b.name} (${b.outputProductName ?? b.outputProductId})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (next) => setState(() => _selectedBom = next),
                );
                final qtyField = TextField(
                  key: const Key('mrp-sim-qty-field'),
                  controller: _simQtyController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: context.tr('الكمية', 'Quantity'),
                    isDense: true,
                  ),
                );
                final addButton = FilledButton.icon(
                  key: const Key('mrp-add-target-button'),
                  onPressed: _selectedBom == null ? null : _addSimulatedTarget,
                  icon: const Icon(AppIcons.add, size: 18),
                  label: Text(
                    context.tr('إضافة للخطة', 'Add Target'),
                  ),
                );
                if (constraints.maxWidth < 560) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      bomField,
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: qtyField),
                          const SizedBox(width: 8),
                          addButton,
                        ],
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(flex: 3, child: bomField),
                    const SizedBox(width: 8),
                    Expanded(flex: 1, child: qtyField),
                    const SizedBox(width: 8),
                    addButton,
                  ],
                );
              },
            ),
            if (_simulatedTargets.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (var i = 0; i < _simulatedTargets.length; i++)
                    InputChip(
                      label: Text(
                        '${_simulatedTargets[i].productName ?? _simulatedTargets[i].productId}: ${_simulatedTargets[i].targetQuantity.toDisplayString()} ${_simulatedTargets[i].unitSymbol ?? ''}',
                      ),
                      onDeleted: () {
                        setState(() => _simulatedTargets.removeAt(i));
                        _recalculate();
                      },
                    ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildKpiStrip(BuildContext context, MrpPlanSummary plan) {
    if (MediaQuery.sizeOf(context).width < 620) {
      return AppCard(
        padding: const EdgeInsets.all(12),
        child: Wrap(
          alignment: WrapAlignment.spaceAround,
          spacing: 12,
          runSpacing: 6,
          children: [
            Text(
              context.tr(
                'أوامر مفتوحة: ${plan.openWorkOrderCount}',
                'Open orders: ${plan.openWorkOrderCount}',
              ),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            Text(
              context.tr(
                'عجز: ${plan.shortageItems.length}',
                'Shortages: ${plan.shortageItems.length}',
              ),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            Text(
              context.tr(
                'تنبيهات حد الطلب: ${plan.reorderAlertItems.length}',
                'Reorder alerts: ${plan.reorderAlertItems.length}',
              ),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            Text(
              context.tr(
                'التكلفة التقديرية: ${context.formatMoney(plan.totalEstimatedPurchaseCost)}',
                'Est. cost: ${context.formatMoney(plan.totalEstimatedPurchaseCost)}',
              ),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ),
      );
    }

    return Row(
      children: [
        Expanded(
          child: KpiCard(
            label: context.tr('أوامر التشغيل المفتوحة', 'Open Work Orders'),
            value: '${plan.openWorkOrderCount}',
            icon: AppIcons.products,
            accentTone: AppTone.info,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: KpiCard(
            label: context.tr('خامات بها عجز', 'Materials in Shortage'),
            value: '${plan.shortageItems.length}',
            icon: AppIcons.warning,
            accentTone: plan.shortageItems.isNotEmpty
                ? AppTone.danger
                : AppTone.neutral,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: KpiCard(
            label: context.tr('تنبيهات حد الطلب', 'Reorder Alerts'),
            value: '${plan.reorderAlertItems.length}',
            icon: AppIcons.inventory,
            accentTone: plan.reorderAlertItems.isNotEmpty
                ? AppTone.warning
                : AppTone.neutral,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: KpiCard(
            label: context.tr('التكلفة التقديرية للشراء', 'Est. Purchase Cost'),
            value: context.formatMoney(plan.totalEstimatedPurchaseCost),
            icon: AppIcons.purchases,
            accentTone: AppTone.success,
            emphasized: true,
          ),
        ),
      ],
    );
  }

  Widget _buildFilterAndActionsBar(BuildContext context, MrpPlanSummary plan) {
    final actionableIds = plan.actionableItems
        .map((i) => i.materialProductId)
        .toSet();
    final allSelected =
        actionableIds.isNotEmpty &&
        actionableIds.every(_selectedMaterialIds.contains);

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            FilterChip(
              label: Text(context.tr('الكل (${plan.items.length})', 'All (${plan.items.length})')),
              selected: _filter == _MrpFilter.all,
              onSelected: (_) => setState(() => _filter = _MrpFilter.all),
            ),
            FilterChip(
              label: Text(
                context.tr(
                  'عجز تشغيل (${plan.shortageItems.length})',
                  'Shortages (${plan.shortageItems.length})',
                ),
              ),
              selected: _filter == _MrpFilter.shortages,
              onSelected: (_) => setState(() => _filter = _MrpFilter.shortages),
            ),
            FilterChip(
              label: Text(
                context.tr(
                  'حد إعادة الطلب (${plan.reorderAlertItems.length})',
                  'Reorder Alerts (${plan.reorderAlertItems.length})',
                ),
              ),
              selected: _filter == _MrpFilter.reorderAlerts,
              onSelected: (_) =>
                  setState(() => _filter = _MrpFilter.reorderAlerts),
            ),
          ],
        ),
        if (_canCreatePurchase && actionableIds.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              TextButton(
                onPressed: () {
                  setState(() {
                    if (allSelected) {
                      _selectedMaterialIds.clear();
                    } else {
                      _selectedMaterialIds
                        ..clear()
                        ..addAll(actionableIds);
                    }
                  });
                },
                child: Text(
                  allSelected
                      ? context.tr('إلغاء التحديد', 'Clear Selection')
                      : context.tr('تحديد كل النواقص', 'Select All Shortages'),
                ),
              ),
              FilledButton.icon(
                key: const Key('mrp-create-purchase-button'),
                onPressed: _selectedMaterialIds.isEmpty
                    ? null
                    : _createPurchaseFromSelected,
                icon: const Icon(AppIcons.purchases, size: 18),
                label: Text(
                  context.tr(
                    'إنشاء فاتورة مشتريات (${_selectedMaterialIds.length})',
                    'Create Purchase Invoice (${_selectedMaterialIds.length})',
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildRequirementCard(
    BuildContext context,
    MrpMaterialRequirement item,
    AppSemanticColors semantic,
  ) {
    final isSelected = _selectedMaterialIds.contains(item.materialProductId);
    final statusLabel = item.hasShortage
        ? context.tr('عجز تشغيل', 'Production Shortage')
        : item.isBelowReorder
        ? context.tr('تحت حد الطلب', 'Below Reorder')
        : context.tr('متوفر', 'In Stock');
    final statusTone = item.hasShortage
        ? AppTone.danger
        : item.isBelowReorder
        ? AppTone.warning
        : AppTone.success;
    final unit = item.unitSymbol.isEmpty ? '' : ' ${item.unitSymbol}';

    return AppCard(
      key: Key('mrp-item-${item.materialProductId}'),
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (item.needsPurchase && _canCreatePurchase)
            Checkbox(
              key: Key('mrp-select-${item.materialProductId}'),
              value: isSelected,
              onChanged: (checked) {
                setState(() {
                  if (checked == true) {
                    _selectedMaterialIds.add(item.materialProductId);
                  } else {
                    _selectedMaterialIds.remove(item.materialProductId);
                  }
                });
              },
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      item.materialProductName,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    StatusPill(
                      label: item.itemType.localizedName(context.isEnglish),
                      tone: AppTone.neutral,
                    ),
                    StatusPill(
                      label: statusLabel,
                      tone: statusTone,
                      showDot: true,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 14,
                  runSpacing: 4,
                  children: [
                    _metric(
                      context.tr('المتاح:', 'Available:'),
                      '${item.availableStock.toDisplayString()}$unit',
                      semantic,
                    ),
                    _metric(
                      context.tr('المطلوب:', 'Required:'),
                      '${item.totalRequired.toDisplayString()}$unit',
                      semantic,
                    ),
                    if (item.hasShortage)
                      _metric(
                        context.tr('العجز:', 'Shortage:'),
                        '${item.netShortage.toDisplayString()}$unit',
                        semantic,
                        valueColor: semantic.danger,
                      ),
                    if (item.reorderLevel != null && item.reorderLevel!.isPositive)
                      _metric(
                        context.tr('حد الطلب:', 'Reorder:'),
                        '${item.reorderLevel!.toDisplayString()}$unit',
                        semantic,
                      ),
                    if (item.needsPurchase)
                      _metric(
                        context.tr('مقترح الشراء:', 'Recommended:'),
                        '${item.recommendedPurchaseQuantity.toDisplayString()}$unit',
                        semantic,
                        valueColor: semantic.info,
                      ),
                    if (item.needsPurchase)
                      _metric(
                        context.tr('التكلفة التقديرية:', 'Est. cost:'),
                        context.formatMoney(item.estimatedPurchaseCost),
                        semantic,
                        valueColor: semantic.success,
                      ),
                  ],
                ),
                if (item.drivingOrderNumbers.isNotEmpty ||
                    item.lastSupplierName != null) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      if (item.drivingOrderNumbers.isNotEmpty)
                        Text(
                          context.tr(
                            'أوامر: ${item.drivingOrderNumbers.join(', ')}',
                            'Orders: ${item.drivingOrderNumbers.join(', ')}',
                          ),
                          style: TextStyle(
                            fontSize: 12,
                            color: semantic.textSecondary,
                          ),
                        ),
                      if (item.lastSupplierName != null)
                        Text(
                          context.tr(
                            'آخر مورد: ${item.lastSupplierName}',
                            'Last supplier: ${item.lastSupplierName}',
                          ),
                          style: TextStyle(
                            fontSize: 12,
                            color: semantic.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metric(
    String label,
    String value,
    AppSemanticColors semantic, {
    Color? valueColor,
  }) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        '$label ',
        style: TextStyle(fontSize: 12, color: semantic.textSecondary),
      ),
      Text(
        value,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          fontFeatures: AppTypography.tabularFigures,
          color: valueColor ?? semantic.textPrimary,
        ),
      ),
    ],
  );
}
