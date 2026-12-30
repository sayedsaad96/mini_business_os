import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/currency.dart';
import '../../../../core/money/money.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/search_field.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
import '../../domain/models/sale_invoice.dart';
import '../cubit/sales_cubit.dart';
import '../cubit/sales_state.dart';

class SalesListScreen extends StatelessWidget {
  const SalesListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<SalesCubit>(
      create: (_) => getIt<SalesCubit>()..loadSales(),
      child: const _SalesListScreenView(),
    );
  }
}

class _SalesListScreenView extends StatefulWidget {
  const _SalesListScreenView();

  @override
  State<_SalesListScreenView> createState() => _SalesListScreenViewState();
}

class _SalesListScreenViewState extends State<_SalesListScreenView> {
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
      // Today
      from = DateTime(now.year, now.month, now.day);
      to = DateTime(now.year, now.month, now.day, 23, 59, 59);
    } else if (index == 2) {
      // This Week
      final startOfWeek = now.subtract(Duration(days: now.weekday % 7));
      from = DateTime(startOfWeek.year, startOfWeek.month, startOfWeek.day);
      to = now;
    } else if (index == 3) {
      // This Month
      from = DateTime(now.year, now.month, 1);
      to = now;
    }

    context.read<SalesCubit>().setDateFilter(fromDate: from, toDate: to);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: AppBarTitle(
          icon: AppIcons.sales,
          title: context.tr('سجل المبيعات والفواتير', 'Sales Log & Invoices'),
          tone: AppTone.success,
        ),
        actions: [
          IconButton(
            tooltip: context.tr('تحديث', 'Refresh'),
            icon: const Icon(AppIcons.refresh),
            onPressed: () => context.read<SalesCubit>().loadSales(),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(AppIcons.cart),
        label: Text(context.tr('بيع جديد', 'New Sale')),
        onPressed: () => context.push('/pos'),
      ),
      body: PageContainer(
        maxWidth: 1080,
        child: BlocBuilder<SalesCubit, SalesState>(
          builder: (context, state) {
            Widget content;
            if (state.status == SalesStatus.loading && state.sales.isEmpty) {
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
      ),
    );
  }

  Widget _buildContent(BuildContext context, SalesState state) {
    final semantic = AppSemanticColors.of(context);
    final currency = state.sales.isEmpty
        ? Currency.egp
        : state.sales.first.totalAmount.currency;
    final totalSalesRevenue = state.sales.fold(
      Money.zero(currency: currency),
      (sum, s) => sum + s.totalAmount,
    );
    final totalPaidRevenue = state.sales.fold(
      Money.zero(currency: currency),
      (sum, s) => sum + s.paidAmount,
    );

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
                hintText: context.tr('بحث برقم الفاتورة أو اسم العميل...', 'Search by invoice number or customer...'),
                onChanged: (q) => context.read<SalesCubit>().search(q),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _buildFilterChip(context.tr('الكل', 'All'), 0),
                    _buildFilterChip(context.tr('اليوم', 'Today'), 1),
                    _buildFilterChip(context.tr('هذا الأسبوع', 'This Week'), 2),
                    _buildFilterChip(context.tr('هذا الشهر', 'This Month'), 3),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Revenue Summary Metrics Card
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: AppCard(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                Flexible(
                  child: Column(
                    children: [
                      Text(context.tr('إجمالي المبيعات', 'Total Sales'), style: TextStyle(color: semantic.textSecondary, fontSize: 12)),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          context.formatMoney(totalSalesRevenue),
                          style: TextStyle(
                            color: semantic.success,
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                            fontFeatures: AppTypography.tabularFigures,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(height: 32, width: 1, color: semantic.gridDivider),
                Flexible(
                  child: Column(
                    children: [
                      Text(context.tr('المحصل نقداً وبنكياً', 'Collected'),
                          style: TextStyle(color: semantic.textSecondary, fontSize: 12)),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          context.formatMoney(totalPaidRevenue),
                          style: TextStyle(
                            color: semantic.textPrimary,
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                            fontFeatures: AppTypography.tabularFigures,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(height: 32, width: 1, color: semantic.gridDivider),
                Flexible(
                  child: Column(
                    children: [
                      Text(context.tr('عدد الفواتير', 'Invoices'), style: TextStyle(color: semantic.textSecondary, fontSize: 12)),
                      const SizedBox(height: 4),
                      Text(
                        '${state.sales.length}',
                        style: TextStyle(
                          color: semantic.textPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                          fontFeatures: AppTypography.tabularFigures,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Invoices List
        Expanded(
          child: state.sales.isEmpty
              ? EmptyStateView(
                  icon: AppIcons.sales,
                  title: context.tr('لا توجد فواتير مبيعات مسجلة', 'No sales invoices recorded'),
                  hint: context.tr('سجّل أول فاتورة بيع من نقطة البيع', 'Record your first sale from Point of Sale'),
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 4),
                  itemCount: state.sales.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final sale = state.sales[index];
                    return StaggeredEntrance(
                      index: index,
                      child: _buildInvoiceCard(context, sale),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildFilterChip(String label, int index) {
    final isSelected = _selectedDateFilterIndex == index;
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: ChoiceChip(
        label: Text(label),
        selected: isSelected,
        onSelected: (_) => _applyDateFilter(index),
      ),
    );
  }

  Widget _buildInvoiceCard(BuildContext context, SaleInvoice sale) {
    final semantic = AppSemanticColors.of(context);
    final (accent, container) = AppTone.success.resolveColors(context);
    final dateStr = context.l10n.formatDateTime(sale.createdAt);

    return AppCard(
      onTap: () => context.push('/sales/${sale.id}'),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: container,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      child: Icon(AppIcons.cheques, color: accent, size: 20),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            sale.invoiceNumber,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                              color: semantic.textPrimary,
                            ),
                          ),
                          Text(
                            sale.customerIsWalkIn && context.isEnglish
                                ? 'Walk-in Customer'
                                : (sale.customerName ??
                                      context.tr('عميل نقدي عام', 'Walk-in Customer')),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                          ),
                        ],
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
                    context.formatMoney(sale.totalAmount),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                      fontFeatures: AppTypography.tabularFigures,
                      color: semantic.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  _buildPaymentBadge(context, sale),
                ],
              ),
            ],
          ),
          const Divider(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Row(
                  children: [
                    Icon(AppIcons.shifts, size: 14, color: semantic.textSecondary),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        dateStr,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: semantic.textSecondary),
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    context.tr('عرض التفاصيل', 'View Details'),
                    style: TextStyle(
                      fontSize: 12,
                      color: semantic.success,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(AppIcons.chevronForward, size: 12, color: semantic.success),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentBadge(BuildContext context, SaleInvoice sale) {
    if (sale.isFullyPaid) {
      return StatusPill(label: context.tr('مدفوع', 'Paid'), tone: AppTone.success, showDot: true);
    } else if (sale.isCreditSale) {
      return StatusPill(
        label: context.tr(
          'آجل (${context.formatMoney(sale.remainingAmount)})',
          'Credit (${context.formatMoney(sale.remainingAmount)})',
        ),
        tone: AppTone.danger,
        showDot: true,
      );
    } else {
      return StatusPill(label: context.tr('مدفوع جزئياً', 'Partially Paid'), tone: AppTone.warning, showDot: true);
    }
  }
}
