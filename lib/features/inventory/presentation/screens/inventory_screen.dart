import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart' hide TextDirection;
import '../../../../core/database/app_database.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/quantity_input.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/kpi_card.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../domain/models/stock_level.dart';
import '../../domain/repositories/stock_count_repository.dart';
import '../../../products/domain/repositories/product_repository.dart';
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
  String? _userId;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _initBranchAndUser();
  }

  Future<void> _initBranchAndUser() async {
    final actRepo = getIt<ActivationRepository>();
    final branch = await actRepo.getActiveBranch();
    final db = getIt<AppDatabase>();
    final user = await (db.select(db.users)..limit(1)).getSingleOrNull();

    if (mounted) {
      setState(() {
        _branchId = branch?.id;
        _userId = user?.id ?? 'default-user';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_branchId == null) {
      return Scaffold(body: Center(child: _loading
          ? const CircularProgressIndicator()
          : const Text('يجب تفعيل الفرع أولاً')));
    }

    return BlocProvider(
      create: (context) => getIt<InventoryCubit>()..loadInventory(_branchId!),
      child: _InventoryView(branchId: _branchId!, userId: _userId ?? 'default-user'),
    );
  }
}

class _InventoryView extends StatelessWidget {
  final String branchId;
  final String userId;

  const _InventoryView({required this.branchId, required this.userId});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('المخزون وسجل الحركات (Inventory Ledger)'),
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(AppIcons.inventory), text: 'أرصدة الأصناف بالمخزن'),
              Tab(icon: Icon(AppIcons.history), text: 'سجل حركات المخزون'),
            ],
          ),
          actions: [
            TextButton.icon(
              onPressed: () async {
                final activation = getIt<ActivationRepository>();
                final branch = await activation.getActiveBranch();
                if (!context.mounted) return;
                if (branch == null) {
                  showAppSnackBar(context, 'يجب تفعيل الفرع أولاً', type: AppSnackBarType.warning);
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
              label: const Text('الجرد'),
            ),
            IconButton(
              icon: const Icon(AppIcons.refresh),
              tooltip: 'تحديث المخزون',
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
              return Column(
                children: [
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

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      color: AppSemanticColors.of(context).cardBackground,
      child: Row(
        children: [
          Expanded(
            child: KpiCard(
              label: 'إجمالي قيمة المخزون',
              value: state.totalValuation.formatArabic(),
              icon: AppIcons.treasury,
              accentTone: AppTone.success,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: KpiCard(
              label: 'عدد الأصناف المتوفرة',
              value: '${state.stockLevels.length} صنف',
              icon: AppIcons.category,
              accentTone: AppTone.neutral,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: KpiCard(
              label: 'أصناف قاربت على النفاد',
              value: '$lowStockCount صنف',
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
      return const EmptyStateView(
        icon: AppIcons.inventory,
        title: 'لا توجد أرصدة مخزون مسجلة لهذا الفرع حالياً',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(AppSpacing.lg),
      itemCount: state.stockLevels.length,
      separatorBuilder: (context, index) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final level = state.stockLevels[index];
        final qtyStr = level.currentQuantity.scale > 1
            ? (level.currentQuantity.rawValue / level.currentQuantity.scale).toStringAsFixed(2)
            : level.currentQuantity.rawValue.toString();

        return StaggeredEntrance(
          index: index,
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: semantic.successContainer,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Icon(AppIcons.products, color: semantic.success, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'صنف: ${level.productId}',
                          style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                              color: semantic.textPrimary),
                        ),
                        if (level.needsCatalogReview)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: StatusPill(
                              label: 'يحتاج إلى مراجعة الفرع',
                              tone: AppTone.danger,
                            ),
                          ),
                        const SizedBox(height: 2),
                        Text(
                          'متوسط التكلفة: ${level.averageCost.formatArabic()}',
                          style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        'الرصيد: $qtyStr',
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                            color: semantic.textPrimary),
                      ),
                      Text(
                        level.inventoryValue == null && level.needsValuationReview
                            ? 'قيمة تقديرية: ${level.totalValuation.formatArabic()}'
                            : 'القيمة: ${level.totalValuation.formatArabic()}',
                        style: TextStyle(fontSize: 12, color: semantic.success),
                      ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  PopupMenuButton<String>(
                    tooltip: 'خيارات الصنف',
                    enabled: !level.needsCatalogReview,
                    onSelected: (val) {
                      if (val == 'adjust') {
                        _showAdjustDialog(context, level);
                      } else if (val == 'damage') {
                        _showDamageDialog(context, level);
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(value: 'adjust', child: Text('تسوية يدوية')),
                      const PopupMenuItem(value: 'damage', child: Text('تسجيل تالف / هالك')),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildMovementsTab(BuildContext context, InventoryLoaded state) {
    final semantic = AppSemanticColors.of(context);
    if (state.movements.isEmpty) {
      return const EmptyStateView(
        icon: AppIcons.history,
        title: 'لا توجد حركات مخزون مسجلة حتى الآن',
      );
    }

    final dateFormat = DateFormat('yyyy-MM-dd HH:mm');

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
        final qtyStr = m.quantity.scale > 1
            ? (m.quantity.rawValue / m.quantity.scale).toStringAsFixed(2)
            : m.quantity.rawValue.toString();

        return StaggeredEntrance(
          index: index,
          child: Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: isInc ? semantic.successContainer : semantic.dangerContainer,
                child: Icon(
                  revaluation ? AppIcons.autoGraph : isInc ? AppIcons.moneyIn : AppIcons.moneyOut,
                  color: color,
                  size: 20,
                ),
              ),
              title: Row(
                children: [
                  Flexible(
                    child: Text(m.movementType.arabicName, style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: semantic.textPrimary)),
                  ),
                  if (!revaluation) ...[
                    const SizedBox(width: 8),
                    Text(
                      '$sign$qtyStr',
                      style: TextStyle(fontWeight: FontWeight.w700, color: color),
                    ),
                  ],
                ],
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (m.notes != null && m.notes!.isNotEmpty) Text('السبب: ${m.notes!}'),
                  Text(dateFormat.format(m.createdAt), style: TextStyle(fontSize: 11, color: semantic.textSecondary)),
                ],
              ),
              trailing: Text(
                (m.inventoryValueChange ?? m.costPrice).formatArabic(),
                style: TextStyle(fontSize: 12, color: semantic.textSecondary),
              ),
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
      showAppSnackBar(context, 'أدخل كمية صحيحة بدقة تناسب الوحدة', type: AppSnackBarType.warning);
      return null;
    }
  }

  void _showAdjustDialog(BuildContext context, StockLevel level) {
    final qtyController = TextEditingController();
    final reasonController = TextEditingController(text: 'تسوية جردية دورية');

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('تسوية جردية للصنف'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'الرصيد الدفتري الحالي: ${level.currentQuantity.toDisplayString()}',
              style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppSemanticColors.of(context).textSecondary),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: qtyController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'الكمية الفعلية بعد الجرد *',
                hintText: 'أدخل العدد الفعلي الموجود بالمحل',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonController,
              decoration: const InputDecoration(
                labelText: 'سبب التسوية *',
                hintText: 'عجز جرد، خطأ إدخال سابق...',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('إلغاء')),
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
            child: const Text('تطبيق التسوية'),
          ),
        ],
      ),
    );
  }

  void _showDamageDialog(BuildContext context, StockLevel level) {
    final qtyController = TextEditingController();
    final reasonController = TextEditingController(text: 'تالف / عيب مصنعي');

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('تسجيل تالف / هالك'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: qtyController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'الكمية التالفة *',
                hintText: 'أدخل عدد الوحدات التالفة',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonController,
              decoration: const InputDecoration(
                labelText: 'سبب التلف *',
                hintText: 'تلف ماء، كسر، عيب صباغة...',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('إلغاء')),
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
            child: const Text('تسجيل الهالك'),
          ),
        ],
      ),
    );
  }
}
