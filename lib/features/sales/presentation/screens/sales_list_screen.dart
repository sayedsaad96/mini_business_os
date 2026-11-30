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
        title: const Text('سجل المبيعات والفواتير'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            icon: const Icon(AppIcons.refresh),
            onPressed: () => context.read<SalesCubit>().loadSales(),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(AppIcons.cart),
        label: const Text('بيع جديد (POS)'),
        onPressed: () => context.push('/pos'),
      ),
      body: BlocBuilder<SalesCubit, SalesState>(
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
    );
  }

  Widget _buildContent(BuildContext context, SalesState state) {
    final semantic = AppSemanticColors.of(context);
    final totalSalesRevenue = state.sales.fold(Money.zero(), (sum, s) => sum + s.totalAmount);
    final totalPaidRevenue = state.sales.fold(Money.zero(), (sum, s) => sum + s.paidAmount);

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
                hintText: 'بحث برقم الفاتورة أو اسم العميل...',
                onChanged: (q) => context.read<SalesCubit>().search(q),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _buildFilterChip('الكل', 0),
                    _buildFilterChip('اليوم', 1),
                    _buildFilterChip('هذا الأسبوع', 2),
                    _buildFilterChip('هذا الشهر', 3),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Revenue Summary Metrics Card
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: AppCard(
            padding: const EdgeInsets.all(14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                Column(
                  children: [
                    Text('إجمالي المبيعات', style: TextStyle(color: semantic.textSecondary, fontSize: 12)),
                    const SizedBox(height: 4),
                    Text(
                      totalSalesRevenue.formatArabic(),
                      style: TextStyle(
                        color: semantic.success,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ],
                ),
                Container(height: 30, width: 1, color: semantic.gridDivider),
                Column(
                  children: [
                    Text('المحصل نقداً وبنكياً',
                        style: TextStyle(color: semantic.textSecondary, fontSize: 12)),
                    const SizedBox(height: 4),
                    Text(
                      totalPaidRevenue.formatArabic(),
                      style: TextStyle(
                        color: semantic.textPrimary,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ],
                ),
                Container(height: 30, width: 1, color: semantic.gridDivider),
                Column(
                  children: [
                    Text('عدد الفواتير', style: TextStyle(color: semantic.textSecondary, fontSize: 12)),
                    const SizedBox(height: 4),
                    Text(
                      '${state.sales.length}',
                      style: TextStyle(
                        color: semantic.textPrimary,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        // Invoices List
        Expanded(
          child: state.sales.isEmpty
              ? const EmptyStateView(
                  icon: AppIcons.sales,
                  title: 'لا توجد فواتير مبيعات مسجلة',
                  hint: 'سجّل أول فاتورة بيع من نقطة البيع (POS)',
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  itemCount: state.sales.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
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
    final dateStr = DateFormat('yyyy/MM/dd - hh:mm a').format(sale.createdAt);

    return AppCard(
      onTap: () => context.push('/sales/${sale.id}'),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: container,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    child: Icon(AppIcons.cheques, color: accent, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        sale.invoiceNumber,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: semantic.textPrimary,
                        ),
                      ),
                      Text(
                        sale.customerName ?? 'عميل نقدي عام',
                        style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                      ),
                    ],
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    sale.totalAmount.formatArabic(),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: semantic.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  _buildPaymentBadge(sale),
                ],
              ),
            ],
          ),
          const Divider(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(AppIcons.shifts, size: 14, color: semantic.textSecondary),
                  const SizedBox(width: 4),
                  Text(dateStr, style: TextStyle(fontSize: 11, color: semantic.textSecondary)),
                ],
              ),
              Row(
                children: [
                  Text(
                    'عرض التفاصيل',
                    style: TextStyle(
                      fontSize: 12,
                      color: semantic.success,
                      fontWeight: FontWeight.bold,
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

  Widget _buildPaymentBadge(SaleInvoice sale) {
    if (sale.isFullyPaid) {
      return const StatusPill(label: 'مدفوع', tone: AppTone.success);
    } else if (sale.isCreditSale) {
      return StatusPill(
        label: 'آجل (${sale.remainingAmount.formatArabic()})',
        tone: AppTone.danger,
      );
    } else {
      return const StatusPill(label: 'مدفوع جزئياً', tone: AppTone.warning);
    }
  }
}
