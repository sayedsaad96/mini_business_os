import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart' hide TextDirection;
import '../../../../app/app_theme.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/quantity_input.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../domain/models/stock_level.dart';
import '../../domain/models/stock_movement.dart';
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
            indicatorColor: Colors.white,
            tabs: [
              Tab(icon: Icon(Icons.inventory), text: 'أرصدة الأصناف بالمخزن'),
              Tab(icon: Icon(Icons.history_edu), text: 'سجل حركات المخزون'),
            ],
          ),
          actions: [
            TextButton.icon(
              onPressed: () async {
                final activation = getIt<ActivationRepository>();
                final branch = await activation.getActiveBranch();
                if (!context.mounted) return;
                if (branch == null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('يجب تفعيل الفرع أولاً')),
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
              icon: const Icon(Icons.fact_check_outlined),
              label: const Text('الجرد'),
            ),
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'تحديث المخزون',
              onPressed: () => context.read<InventoryCubit>().loadInventory(branchId),
            ),
          ],
        ),
        body: Directionality(
          textDirection: TextDirection.rtl,
          child: BlocBuilder<InventoryCubit, InventoryState>(
            builder: (context, state) {
              if (state is InventoryLoading) {
                return const Center(child: CircularProgressIndicator());
              }

              if (state is InventoryError) {
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.error_outline, size: 48, color: AppTheme.roseDanger),
                      const SizedBox(height: 12),
                      Text(state.message, style: const TextStyle(color: AppTheme.slateSecondary)),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: () => context.read<InventoryCubit>().loadInventory(branchId),
                        child: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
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
      ),
    );
  }

  Widget _buildKpiCards(BuildContext context, InventoryLoaded state) {
    final lowStockCount = state.stockLevels
        .where((s) => s.currentQuantity <= const Quantity(5))
        .length;

    return Container(
      padding: const EdgeInsets.all(16),
      color: Colors.white,
      child: Row(
        children: [
          Expanded(
            child: _buildMetricCard(
              title: 'إجمالي قيمة المخزون',
              value: state.totalValuation.formatArabic(),
              icon: Icons.savings_outlined,
              color: AppTheme.emeraldAction,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _buildMetricCard(
              title: 'عدد الأصناف المتوفرة',
              value: '${state.stockLevels.length} صنف',
              icon: Icons.category_outlined,
              color: AppTheme.slatePrimary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _buildMetricCard(
              title: 'أصناف قاربت على النفاد',
              value: '$lowStockCount صنف',
              icon: Icons.warning_amber_rounded,
              color: lowStockCount > 0 ? AppTheme.amberWarning : AppTheme.slateSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricCard({
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 28),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary)),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: color),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBalancesTab(BuildContext context, InventoryLoaded state) {
    if (state.stockLevels.isEmpty) {
      return const Center(
        child: Text(
          'لا توجد أرصدة مخزون مسجلة لهذا الفرع حالياً',
          style: TextStyle(color: AppTheme.slateSecondary),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: state.stockLevels.length,
      separatorBuilder: (context, index) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final level = state.stockLevels[index];
        final qtyStr = level.currentQuantity.scale > 1
            ? (level.currentQuantity.rawValue / level.currentQuantity.scale).toStringAsFixed(2)
            : level.currentQuantity.rawValue.toString();

        return Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: Color(0xFFE2E8F0)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.emeraldLight,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.inventory_2, color: AppTheme.emeraldAction, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'صنف: ${level.productId}',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                      if (level.needsCatalogReview)
                        const Text('يحتاج إلى مراجعة الفرع', style: TextStyle(color: AppTheme.roseDanger)),
                      const SizedBox(height: 2),
                      Text(
                        'متوسط التكلفة: ${level.averageCost.formatArabic()}',
                        style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'الرصيد: $qtyStr',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppTheme.slatePrimary),
                    ),
                    Text(
                        level.inventoryValue == null && level.needsValuationReview
                            ? 'قيمة تقديرية: ${level.totalValuation.formatArabic()}'
                            : 'القيمة: ${level.totalValuation.formatArabic()}',
                      style: const TextStyle(fontSize: 12, color: AppTheme.emeraldAction),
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
        );
      },
    );
  }

  Widget _buildMovementsTab(BuildContext context, InventoryLoaded state) {
    if (state.movements.isEmpty) {
      return const Center(
        child: Text(
          'لا توجد حركات مخزون مسجلة حتى الآن',
          style: TextStyle(color: AppTheme.slateSecondary),
        ),
      );
    }

    final dateFormat = DateFormat('yyyy-MM-dd HH:mm');

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: state.movements.length,
      separatorBuilder: (context, index) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final m = state.movements[index];
        final isInc = m.movementType.isIncrement;
        final revaluation = m.movementType == StockMovementType.purchasePriceRevaluation;
        final color = isInc ? AppTheme.emeraldAction : AppTheme.roseDanger;
        final sign = isInc ? '+' : '-';
        final qtyStr = m.quantity.scale > 1
            ? (m.quantity.rawValue / m.quantity.scale).toStringAsFixed(2)
            : m.quantity.rawValue.toString();

        return Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: Color(0xFFE2E8F0)),
          ),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: color.withValues(alpha: 0.1),
              child: Icon(
                revaluation ? Icons.price_change_outlined : isInc ? Icons.arrow_downward : Icons.arrow_upward,
                color: color,
                size: 20,
              ),
            ),
            title: Row(
              children: [
                Flexible(
                  child: Text(m.movementType.arabicName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                ),
                if (!revaluation) ...[
                  const SizedBox(width: 8),
                  Text(
                    '$sign$qtyStr',
                    style: TextStyle(fontWeight: FontWeight.bold, color: color),
                  ),
                ],
              ],
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (m.notes != null && m.notes!.isNotEmpty) Text('السبب: ${m.notes!}'),
                Text(dateFormat.format(m.createdAt), style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary)),
              ],
            ),
            trailing: Text(
              (m.inventoryValueChange ?? m.costPrice).formatArabic(),
              style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل كمية صحيحة بدقة تناسب الوحدة')),
      );
      return null;
    }
  }

  void _showAdjustDialog(BuildContext context, StockLevel level) {
    final qtyController = TextEditingController();
    final reasonController = TextEditingController(text: 'تسوية جردية دورية');

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('تسوية جردية للصنف', textDirection: TextDirection.rtl),
        content: Directionality(
          textDirection: TextDirection.rtl,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'الرصيد الدفتري الحالي: ${level.currentQuantity.toDisplayString()}',
                style: const TextStyle(fontWeight: FontWeight.bold, color: AppTheme.slateSecondary),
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
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('إلغاء')),
          ElevatedButton(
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
        title: const Text('تسجيل تالف / هالك', textDirection: TextDirection.rtl),
        content: Directionality(
          textDirection: TextDirection.rtl,
          child: Column(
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
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('إلغاء')),
          ElevatedButton(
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
