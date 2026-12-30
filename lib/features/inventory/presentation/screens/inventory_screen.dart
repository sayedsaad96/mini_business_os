import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/quantity_input.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/kpi_card.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
import '../../../activation/domain/models/business_preset.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../auth/domain/services/staff_access_authorizer.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../domain/repositories/production_repository.dart';
import 'production_order_screen.dart';
import '../../domain/models/stock_level.dart';
import '../../domain/repositories/stock_count_repository.dart';
import '../../../products/domain/repositories/product_repository.dart';
import '../../../settings/domain/repositories/settings_repository.dart';
import 'stock_count_screen.dart';
import '../cubit/inventory_cubit.dart';
import '../cubit/inventory_state.dart';

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  String? _branchId;
  String? _factoryId;
  bool _multiWarehouseEnabled = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _initBranch();
  }

  Future<void> _initBranch() async {
    final actRepo = getIt<ActivationRepository>();
    final branch = await actRepo.getActiveBranch();
    final merchant = await actRepo.getActiveMerchant();
    final isFactoryPreset = merchant != null &&
        merchant.id == branch?.merchantId &&
        merchant.businessPreset == BusinessPreset.factoryOperations.code;
    var manufacturingEnabled = isFactoryPreset;
    var multiWarehouseEnabled = isFactoryPreset;
    if (merchant != null &&
        merchant.id == branch?.merchantId &&
        getIt.isRegistered<SettingsRepository>()) {
      try {
        final settings = await getIt<SettingsRepository>().getSettings(
          merchant.id,
          branchId: branch?.id,
        );
        manufacturingEnabled = isFactoryPreset || settings.manufacturingEnabled;
        multiWarehouseEnabled = settings.multiWarehouseEnabled;
      } catch (_) {}
    }

    if (mounted) {
      setState(() {
        _branchId = branch?.id;
        _factoryId =
            (merchant != null &&
                merchant.id == branch?.merchantId &&
                manufacturingEnabled)
            ? merchant.id
            : null;
        _multiWarehouseEnabled = multiWarehouseEnabled;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_branchId == null) {
      return Scaffold(body: Center(child: _loading
          ? const CircularProgressIndicator()
          : Text(
              context.tr(
                'يجب تفعيل الفرع أولاً',
                'Please activate a branch first',
              ),
            )));
    }

    return BlocProvider(
      create: (context) => getIt<InventoryCubit>()..loadInventory(_branchId!),
      child: _InventoryView(
        branchId: _branchId!,
        factoryId: _factoryId,
        multiWarehouseEnabled: _multiWarehouseEnabled,
      ),
    );
  }
}

class _InventoryView extends StatelessWidget {
  final String branchId;
  final String? factoryId;
  final bool multiWarehouseEnabled;
  String get userId => getIt<StaffAuthService>().activeSession?.userId ?? '';

  const _InventoryView({
    required this.branchId,
    required this.factoryId,
    required this.multiWarehouseEnabled,
  });

  Future<void> _produce(BuildContext context) async {
    final posted = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => ProductionOrderScreen(
        merchantId: factoryId!,
        branchId: branchId,
        products: getIt<ProductRepository>(),
        repository: getIt<ProductionRepository>(),
      )),
    );
    if (!context.mounted || posted != true) return;
    context.read<InventoryCubit>().loadInventory(branchId);
    showAppSnackBar(context,
      context.tr('تم صرف الخامات واستلام الإنتاج', 'Materials issued and output received'),
      type: AppSnackBarType.success,
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: AppBarTitle(
            icon: AppIcons.inventory,
            title: context.tr('المخزون وسجل الحركات', 'Inventory & Movements'),
            tone: AppTone.info,
          ),
          bottom: TabBar(
            tabs: [
              Tab(
                icon: const Icon(AppIcons.inventory),
                text: context.tr('أرصدة الأصناف بالمخزن', 'Stock Balances'),
              ),
              Tab(
                icon: const Icon(AppIcons.history),
                text: context.tr('سجل حركات المخزون', 'Movement Ledger'),
              ),
            ],
          ),
          actions: [
            TextButton.icon(
              onPressed: () async {
                final activation = getIt<ActivationRepository>();
                final branch = await activation.getActiveBranch();
                if (!context.mounted) return;
                if (branch == null) {
                  showAppSnackBar(
                    context,
                    context.tr(
                      'يجب تفعيل الفرع أولاً',
                      'Please activate a branch first',
                    ),
                    type: AppSnackBarType.warning,
                  );
                  return;
                }
                await Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => StockCountScreen(
                    branchId: branch.id,
                    merchantId: branch.merchantId,
                    repository: getIt<StockCountRepository>(),
                    products: getIt<ProductRepository>(),
                  ),
                ));
                if (context.mounted) {
                  context.read<InventoryCubit>().loadInventory(branchId);
                }
              },
              icon: const Icon(AppIcons.audit, size: 18),
              label: Text(context.tr('الجرد', 'Stock Count')),
            ),
            IconButton(
              icon: const Icon(AppIcons.refresh),
              tooltip: context.tr('تحديث المخزون', 'Refresh inventory'),
              onPressed: () => context.read<InventoryCubit>().loadInventory(branchId),
            ),
          ],
        ),
        body: BlocBuilder<InventoryCubit, InventoryState>(
          builder: (context, state) {
            if (state is InventoryLoading) {
              return const LoadingView(items: 6);
            }

            if (state is InventoryError) {
              return ErrorStateView(
                message: state.message,
                onRetry: () => context.read<InventoryCubit>().loadInventory(branchId),
              );
            }

            if (state is InventoryLoaded) {
              return PageContainer(
                maxWidth: 1080,
                child: Column(
                  children: [
                      if ((factoryId != null &&
                              (getIt<StaffAccessAuthorizer>().canAccess(
                                    AppCapability.manageInventory,
                                    branchId: branchId,
                                  ) ||
                                  getIt<StaffAccessAuthorizer>().canAccess(
                                    AppCapability.viewManufacturing,
                                    branchId: branchId,
                                  ))) ||
                          multiWarehouseEnabled)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (factoryId != null &&
                                  getIt<StaffAccessAuthorizer>().canAccess(
                                    AppCapability.manageInventory,
                                    branchId: branchId,
                                  ))
                                FilledButton.icon(
                                  key: const Key('inventory-production-order'),
                                  onPressed: () => _produce(context),
                                  icon: const Icon(AppIcons.products),
                                  label: Text(
                                    context.tr(
                                      'أمر إنتاج جديد',
                                      'New production order',
                                    ),
                                  ),
                                ),
                              if (factoryId != null &&
                                  getIt<StaffAccessAuthorizer>().canAccess(
                                    AppCapability.viewManufacturing,
                                    branchId: branchId,
                                  )) ...[
                                OutlinedButton.icon(
                                  key: const Key('inventory-boms-button'),
                                  onPressed: () =>
                                      context.push('/manufacturing/boms'),
                                  icon: const Icon(AppIcons.calculate),
                                  label: Text(
                                    context.tr(
                                      'الوصفات (BOM)',
                                      'Recipes (BOM)',
                                    ),
                                  ),
                                ),
                                OutlinedButton.icon(
                                  key: const Key('inventory-work-orders-button'),
                                  onPressed: () =>
                                      context.push('/manufacturing/orders'),
                                  icon: const Icon(AppIcons.products),
                                  label: Text(
                                    context.tr(
                                      'أوامر التشغيل',
                                      'Work Orders',
                                    ),
                                  ),
                                ),
                                OutlinedButton.icon(
                                  key: const Key('inventory-mrp-button'),
                                  onPressed: () =>
                                      context.push('/manufacturing/mrp'),
                                  icon: const Icon(AppIcons.reports),
                                  label: Text(
                                    context.tr(
                                      'تخطيط الخامات (MRP)',
                                      'Material Planning (MRP)',
                                    ),
                                  ),
                                ),
                              ],
                              if (multiWarehouseEnabled)
                                OutlinedButton.icon(
                                  key: const Key('inventory-warehouses-button'),
                                  onPressed: () =>
                                      context.push('/inventory/warehouses'),
                                  icon: const Icon(AppIcons.inventory),
                                  label: Text(
                                    context.tr(
                                      'المخازن والتحويلات',
                                      'Warehouses & Transfers',
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      _buildKpiCards(context, state),
                    Expanded(
                      child: TabBarView(
                        children: [
                          _buildBalancesTab(context, state),
                          _buildMovementsTab(context, state),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }

            return const SizedBox.shrink();
          },
        ),
      ),
    );
  }

  Widget _buildKpiCards(BuildContext context, InventoryLoaded state) {
    final lowStockCount = state.stockLevels
        .where((s) => s.currentQuantity <= const Quantity(5))
        .length;

    if (MediaQuery.sizeOf(context).width < 620) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 12,
          runSpacing: 4,
          children: [
            Text('${context.tr("قيمة المخزون", "Stock value")} · ${context.formatMoney(state.totalValuation)}',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            Text(context.tr('${state.stockLevels.length} صنف', '${state.stockLevels.length} items')),
            Text(context.tr('$lowStockCount قارب على النفاد', '$lowStockCount low stock')),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: KpiCard(
              label: context.tr(
                'إجمالي قيمة المخزون',
                'Total Inventory Value',
              ),
              value: context.formatMoney(state.totalValuation),
              icon: AppIcons.treasury,
              accentTone: AppTone.success,
              emphasized: true,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: KpiCard(
              label: context.tr('عدد الأصناف المتوفرة', 'Tracked Items'),
              value: context.tr(
                '${state.stockLevels.length} صنف',
                '${state.stockLevels.length} items',
              ),
              icon: AppIcons.category,
              accentTone: AppTone.neutral,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: KpiCard(
              label: context.tr('أصناف قاربت على النفاد', 'Low Stock Items'),
              value: context.tr('$lowStockCount صنف', '$lowStockCount items'),
              icon: AppIcons.warning,
              accentTone: lowStockCount > 0 ? AppTone.warning : AppTone.neutral,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBalancesTab(BuildContext context, InventoryLoaded state) {
    final semantic = AppSemanticColors.of(context);
    if (state.stockLevels.isEmpty) {
      return EmptyStateView(
        icon: AppIcons.inventory,
        title: context.tr(
          'لا توجد أرصدة مخزون مسجلة لهذا الفرع حالياً',
          'No stock balances recorded for this branch yet',
        ),
      );
    }

    return ListView.separated(
      key: const Key('inventory-balances'),
      padding: const EdgeInsets.all(AppSpacing.lg),
      itemCount: state.stockLevels.length,
      separatorBuilder: (context, index) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final level = state.stockLevels[index];
        final qtyStr = level.currentQuantity.toDisplayString();

        return StaggeredEntrance(
          index: index,
          child: AppCard(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: semantic.successContainer,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Icon(AppIcons.products, color: semantic.success, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        (level.productName?.isNotEmpty == true)
                            ? level.productName!
                            : context.tr(
                                'صنف: ${level.productId}',
                                'Product: ${level.productId}',
                              ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14.5,
                          color: semantic.textPrimary,
                        ),
                      ),
                      if (level.needsCatalogReview)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: StatusPill(
                            label: context.tr(
                              'يحتاج إلى مراجعة الفرع',
                              'Needs branch review',
                            ),
                            tone: AppTone.danger,
                            showDot: true,
                          ),
                        ),
                      const SizedBox(height: 2),
                      Text(
                        context.tr(
                          'متوسط التكلفة: ${context.formatMoney(level.averageCost)}',
                          'Avg cost: ${context.formatMoney(level.averageCost)}',
                        ),
                        style: TextStyle(
                          fontSize: 12,
                          fontFeatures: AppTypography.tabularFigures,
                          color: semantic.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      context.tr('الرصيد: $qtyStr', 'On hand: $qtyStr'),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                        fontFeatures: AppTypography.tabularFigures,
                        color: semantic.textPrimary,
                      ),
                    ),
                    Text(
                      level.inventoryValue == null && level.needsValuationReview
                          ? context.tr(
                              'قيمة تقديرية: ${context.formatMoney(level.totalValuation)}',
                              'Est. value: ${context.formatMoney(level.totalValuation)}',
                            )
                          : context.tr(
                              'القيمة: ${context.formatMoney(level.totalValuation)}',
                              'Value: ${context.formatMoney(level.totalValuation)}',
                            ),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        fontFeatures: AppTypography.tabularFigures,
                        color: semantic.success,
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 6),
                PopupMenuButton<String>(
                  tooltip: context.tr('خيارات الصنف', 'Item options'),
                  enabled: !level.needsCatalogReview,
                  onSelected: (val) {
                    if (val == 'adjust') {
                      _showAdjustDialog(context, level);
                    } else if (val == 'damage') {
                      _showDamageDialog(context, level);
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'adjust',
                      child: Text(
                        context.tr('تسوية يدوية', 'Manual Adjustment'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'damage',
                      child: Text(
                        context.tr('تسجيل تالف / هالك', 'Record Damage / Loss'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMovementsTab(BuildContext context, InventoryLoaded state) {
    final semantic = AppSemanticColors.of(context);
    if (state.movements.isEmpty) {
      return EmptyStateView(
        icon: AppIcons.history,
        title: context.tr(
          'لا توجد حركات مخزون مسجلة حتى الآن',
          'No stock movements recorded yet',
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(AppSpacing.lg),
      itemCount: state.movements.length,
      separatorBuilder: (context, index) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final m = state.movements[index];
        final isInc = m.movementType.isIncrement;
        final revaluation = m.movementType.isValueRevaluation;
        final color = isInc ? semantic.success : semantic.danger;
        final sign = isInc ? '+' : '-';
        final qtyStr = m.quantity.toDisplayString();

        return StaggeredEntrance(
          index: index,
          child: AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: isInc ? semantic.successContainer : semantic.dangerContainer,
                  child: Icon(
                    revaluation ? AppIcons.autoGraph : isInc ? AppIcons.moneyIn : AppIcons.moneyOut,
                    color: color,
                    size: 19,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        (m.productName?.isNotEmpty == true)
                            ? m.productName!
                            : m.productId,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                          color: semantic.textPrimary,
                        ),
                      ),
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              m.movementType.localizedName(context.isEnglish),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 12.5,
                                color: semantic.textSecondary,
                              ),
                            ),
                          ),
                          if (!revaluation) ...[
                            const SizedBox(width: 8),
                            Text(
                              '$sign$qtyStr',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontFeatures: AppTypography.tabularFigures,
                                color: color,
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (m.referenceType == 'production_order' && m.referenceId != null)
                        Text(context.tr('أمر إنتاج #${m.referenceId!.split('-').first}',
                            'Order #${m.referenceId!.split('-').first}'),
                          style: TextStyle(fontSize: 12, color: semantic.textSecondary)),
                      if (m.notes != null && m.notes!.isNotEmpty)
                        Text(
                          context.tr(
                            'السبب: ${m.notes!}',
                            'Reason: ${m.notes!}',
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                        ),
                      Text(
                        context.l10n.formatDateTime24(
                          m.createdAt,
                          dateSeparator: '-',
                        ),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: semantic.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  context.formatMoney(m.inventoryValueChange ?? m.costPrice),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: AppTypography.tabularFigures,
                    color: semantic.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Quantity? _parseQuantity(BuildContext context, String text, int scale) {
    try {
      return parseQuantityInput(text, scale: scale);
    } on ArgumentError {
      showAppSnackBar(
        context,
        context.tr(
          'أدخل كمية صحيحة بدقة تناسب الوحدة',
          'Enter a valid quantity matching the unit precision',
        ),
        type: AppSnackBarType.warning,
      );
      return null;
    }
  }

  void _showAdjustDialog(BuildContext context, StockLevel level) {
    final qtyController = TextEditingController();
    final reasonController = TextEditingController(
      text: context.tr('تسوية جردية دورية', 'Routine stock adjustment'),
    );

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(context.tr('تسوية جردية للصنف', 'Adjust Product Stock')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              context.tr(
                'الرصيد الدفتري الحالي: ${level.currentQuantity.toDisplayString()}',
                'Current book balance: ${level.currentQuantity.toDisplayString()}',
              ),
              style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppSemanticColors.of(context).textSecondary),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: qtyController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: context.tr(
                  'الكمية الفعلية بعد الجرد *',
                  'Actual counted quantity *',
                ),
                hintText: context.tr(
                  'أدخل العدد الفعلي الموجود بالمحل',
                  'Enter the actual quantity in stock',
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonController,
              decoration: InputDecoration(
                labelText: context.tr('سبب التسوية *', 'Adjustment reason *'),
                hintText: context.tr(
                  'عجز جرد، خطأ إدخال سابق...',
                  'Count shortage, prior entry error...',
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () {
              final actual = _parseQuantity(context, qtyController.text, level.currentQuantity.scale);
              if (actual == null || actual.isNegative) return;

              context.read<InventoryCubit>().adjustStock(
                    branchId: branchId,
                    productId: level.productId,
                    actualQuantity: actual,
                    reason: reasonController.text.trim(),
                    userId: userId,
                  );
              Navigator.pop(dialogCtx);
            },
            child: Text(context.tr('تطبيق التسوية', 'Apply Adjustment')),
          ),
        ],
      ),
    );
  }

  void _showDamageDialog(BuildContext context, StockLevel level) {
    final qtyController = TextEditingController();
    final reasonController = TextEditingController(
      text: context.tr('تالف / عيب مصنعي', 'Damaged / Manufacturing defect'),
    );

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(context.tr('تسجيل تالف / هالك', 'Record Damage / Loss')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: qtyController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: context.tr('الكمية التالفة *', 'Damaged quantity *'),
                hintText: context.tr(
                  'أدخل عدد الوحدات التالفة',
                  'Enter the damaged quantity',
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonController,
              decoration: InputDecoration(
                labelText: context.tr('سبب التلف *', 'Damage reason *'),
                hintText: context.tr(
                  'تلف ماء، كسر، عيب صباغة...',
                  'Water damage, breakage, defect...',
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () {
              final damaged = _parseQuantity(context, qtyController.text, level.currentQuantity.scale);
              if (damaged == null || !damaged.isPositive) return;

              context.read<InventoryCubit>().recordDamage(
                    branchId: branchId,
                    productId: level.productId,
                    damagedQuantity: damaged,
                    reason: reasonController.text.trim(),
                    userId: userId,
                  );
              Navigator.pop(dialogCtx);
            },
            child: Text(context.tr('تسجيل الهالك', 'Record Damage')),
          ),
        ],
      ),
    );
  }
}
