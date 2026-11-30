import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/search_field.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
import '../../domain/models/purchase_invoice.dart';
import '../cubit/purchases_cubit.dart';
import '../cubit/purchases_state.dart';

class PurchasesListScreen extends StatelessWidget {
  const PurchasesListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<PurchasesCubit>(
      create: (_) => getIt<PurchasesCubit>()..loadPurchases(),
      child: const _PurchasesListScreenView(),
    );
  }
}

class _PurchasesListScreenView extends StatefulWidget {
  const _PurchasesListScreenView();

  @override
  State<_PurchasesListScreenView> createState() => _PurchasesListScreenViewState();
}

class _PurchasesListScreenViewState extends State<_PurchasesListScreenView> {
  final TextEditingController _searchController = TextEditingController();
  int _selectedDateFilterIndex = 0; // 0: All, 1: Today, 2: This Week, 3: This Month

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _applyDateFilter(int index) {
    setState(() => _selectedDateFilterIndex = index);
    final now = DateTime.now();
    DateTime? from;
    DateTime? to;

    if (index == 1) {
      from = DateTime(now.year, now.month, now.day);
      to = DateTime(now.year, now.month, now.day, 23, 59, 59);
    } else if (index == 2) {
      final startOfWeek = now.subtract(Duration(days: now.weekday % 7));
      from = DateTime(startOfWeek.year, startOfWeek.month, startOfWeek.day);
      to = now;
    } else if (index == 3) {
      from = DateTime(now.year, now.month, 1);
      to = now;
    }

    context.read<PurchasesCubit>().setDateFilter(fromDate: from, toDate: to);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('سجل فواتير المشتريات والتوريدات'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            icon: const Icon(AppIcons.refresh),
            onPressed: () => context.read<PurchasesCubit>().loadPurchases(),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(AppIcons.cart),
        label: const Text('فاتورة مشتريات جديدة'),
        onPressed: () => context.push('/purchases/new'),
      ),
      body: BlocBuilder<PurchasesCubit, PurchasesState>(
        builder: (context, state) {
          Widget content;
          if (state.status == PurchasesStatus.loading && state.purchases.isEmpty) {
            content = const KeyedSubtree(
              key: ValueKey('loading'),
              child: LoadingView(items: 6),
            );
          } else {
            content = KeyedSubtree(
              key: const ValueKey('content'),
              child: _buildContent(context, state),
            );
          }
          return AppSwitcher(child: content);
        },
      ),
    );
  }

  Widget _buildContent(BuildContext context, PurchasesState state) {
    final semantic = AppSemanticColors.of(context);
    final totalPurchases = state.purchases.fold(Money.zero(), (sum, p) => sum + p.totalAmount);
    final totalPaid = state.purchases.fold(Money.zero(), (sum, p) => sum + p.paidAmount);
    final totalRemaining = state.purchases.fold(Money.zero(), (sum, p) => sum + p.remainingAmount);

    return Column(
      children: [
        // Top Search and Date Filter
        Padding(
          padding:
              const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.sm),
          child: Column(
            children: [
              SearchField(
                controller: _searchController,
                hintText: 'بحث برقم الفاتورة أو اسم المورد...',
                onChanged: (q) => context.read<PurchasesCubit>().search(q),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _buildFilterChip('الكل', 0),
                    const SizedBox(width: 8),
                    _buildFilterChip('اليوم', 1),
                    const SizedBox(width: 8),
                    _buildFilterChip('هذا الأسبوع', 2),
                    const SizedBox(width: 8),
                    _buildFilterChip('هذا الشهر', 3),
                  ],
                ),
              ),
            ],
          ),
        ),

        // KPI Header
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
          child: Row(
            children: [
              Expanded(
                child: _buildMetricCard(
                  context,
                  'إجمالي المشتريات',
                  totalPurchases.formatted,
                  semantic.info,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildMetricCard(
                  context,
                  'المسدد نقداً',
                  totalPaid.formatted,
                  semantic.success,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildMetricCard(
                  context,
                  'آجل للموردين',
                  totalRemaining.formatted,
                  semantic.danger,
                ),
              ),
            ],
          ),
        ),

        // Invoices List
        Expanded(
          child: state.purchases.isEmpty
              ? EmptyStateView(
                  icon: AppIcons.purchases,
                  title: 'لا توجد فواتير مشتريات مسجلة',
                  hint: 'سجّل أول فاتورة توريد لمتابعة المشتريات ومستحقات الموردين',
                  action: FilledButton.icon(
                    icon: const Icon(AppIcons.cart),
                    label: const Text('تسجيل أول فاتورة مشتريات'),
                    onPressed: () => context.push('/purchases/new'),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  itemCount: state.purchases.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final purchase = state.purchases[index];
                    return StaggeredEntrance(
                      index: index,
                      child: _buildPurchaseCard(context, purchase),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildFilterChip(String label, int index) {
    final isSelected = _selectedDateFilterIndex == index;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) => _applyDateFilter(index),
    );
  }

  Widget _buildMetricCard(BuildContext context, String label, String value, Color accent) {
    final semantic = AppSemanticColors.of(context);
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 11, color: semantic.textSecondary),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: accent),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPurchaseCard(BuildContext context, PurchaseInvoice purchase) {
    final semantic = AppSemanticColors.of(context);
    final statusTone = switch (purchase.paymentStatus) {
      PurchasePaymentStatus.paid => AppTone.success,
      PurchasePaymentStatus.partiallyPaid => AppTone.warning,
      PurchasePaymentStatus.unpaid => AppTone.danger,
    };

    final dateStr = DateFormat('yyyy/MM/dd - hh:mm a').format(purchase.createdAt);

    return AppCard(
      onTap: () => context.push('/purchases/${purchase.id}'),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Tooltip(
                        message: purchase.invoiceNumber,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: semantic.infoContainer,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            purchase.invoiceNumber,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: semantic.info,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (purchase.supplierInvoiceNumber != null) ...[
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          '(${purchase.supplierInvoiceNumber})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: semantic.textSecondary),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusPill(
                label: purchase.paymentStatus.arabicName,
                tone: statusTone,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(AppIcons.purchases, size: 16, color: semantic.textSecondary),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  purchase.supplierName ?? 'مورد غير محدد',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: semantic.textPrimary,
                  ),
                ),
              ),
              Text(
                purchase.totalAmount.formatted,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: semantic.info,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(dateStr, style: TextStyle(fontSize: 11, color: semantic.textSecondary)),
              if (purchase.remainingAmount > Money.zero())
                Text(
                  'متبقي: ${purchase.remainingAmount.formatted}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: semantic.danger,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
