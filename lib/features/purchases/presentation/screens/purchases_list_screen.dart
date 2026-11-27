import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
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
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('سجل فواتير المشتريات والتوريدات', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          actions: [
            IconButton(
              tooltip: 'تحديث',
              icon: const Icon(Icons.refresh),
              onPressed: () => context.read<PurchasesCubit>().loadPurchases(),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: const Color(0xFF0284C7),
          foregroundColor: Colors.white,
          icon: const Icon(Icons.add_shopping_cart),
          label: const Text('فاتورة مشتريات جديدة'),
          onPressed: () => context.push('/purchases/new'),
        ),
        body: BlocBuilder<PurchasesCubit, PurchasesState>(
          builder: (context, state) {
            if (state.status == PurchasesStatus.loading && state.purchases.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }

            final totalPurchases = state.purchases.fold(Money.zero(), (sum, p) => sum + p.totalAmount);
            final totalPaid = state.purchases.fold(Money.zero(), (sum, p) => sum + p.paidAmount);
            final totalRemaining = state.purchases.fold(Money.zero(), (sum, p) => sum + p.remainingAmount);

            return Column(
              children: [
                // Top Search and Date Filter
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Column(
                    children: [
                      TextField(
                        controller: _searchController,
                        decoration: const InputDecoration(
                          hintText: 'بحث برقم الفاتورة أو اسم المورد...',
                          prefixIcon: Icon(Icons.search, color: AppTheme.slateSecondary),
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        ),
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
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  color: const Color(0xFFF1F5F9),
                  child: Row(
                    children: [
                      Expanded(
                        child: _buildMetricCard(
                          'إجمالي المشتريات',
                          totalPurchases.formatted,
                          const Color(0xFF0284C7),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildMetricCard(
                          'المسدد نقداً',
                          totalPaid.formatted,
                          AppTheme.emeraldAction,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildMetricCard(
                          'آجل للموردين',
                          totalRemaining.formatted,
                          AppTheme.roseDanger,
                        ),
                      ),
                    ],
                  ),
                ),

                // Invoices List
                Expanded(
                  child: state.purchases.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.receipt_long_outlined, size: 64, color: Color(0xFFCBD5E1)),
                              const SizedBox(height: 12),
                              const Text('لا توجد فواتير مشتريات مسجلة', style: TextStyle(fontSize: 16, color: AppTheme.slateSecondary)),
                              const SizedBox(height: 16),
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
                                icon: const Icon(Icons.add_shopping_cart, color: Colors.white),
                                label: const Text('تسجيل أول فاتورة مشتريات', style: TextStyle(color: Colors.white)),
                                onPressed: () => context.push('/purchases/new'),
                              ),
                            ],
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(16),
                          itemCount: state.purchases.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final purchase = state.purchases[index];
                            return _buildPurchaseCard(context, purchase);
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildFilterChip(String label, int index) {
    final isSelected = _selectedDateFilterIndex == index;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) => _applyDateFilter(index),
      selectedColor: const Color(0xFF0284C7).withValues(alpha: 0.15),
      labelStyle: TextStyle(
        color: isSelected ? const Color(0xFF0284C7) : AppTheme.slateSecondary,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        fontSize: 13,
      ),
    );
  }

  Widget _buildMetricCard(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary)),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPurchaseCard(BuildContext context, PurchaseInvoice purchase) {
    Color statusBg;
    Color statusColor;
    switch (purchase.paymentStatus) {
      case PurchasePaymentStatus.paid:
        statusBg = AppTheme.emeraldLight;
        statusColor = AppTheme.emeraldAction;
        break;
      case PurchasePaymentStatus.partiallyPaid:
        statusBg = AppTheme.amberLight;
        statusColor = AppTheme.amberWarning;
        break;
      case PurchasePaymentStatus.unpaid:
        statusBg = AppTheme.roseLight;
        statusColor = AppTheme.roseDanger;
        break;
    }

    final dateStr = DateFormat('yyyy/MM/dd - hh:mm a').format(purchase.createdAt);

    return InkWell(
      onTap: () => context.push('/purchases/${purchase.id}'),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE0F2FE),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        purchase.invoiceNumber,
                        style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF0284C7), fontSize: 13),
                      ),
                    ),
                    if (purchase.supplierInvoiceNumber != null) ...[
                      const SizedBox(width: 6),
                      Text(
                        '(${purchase.supplierInvoiceNumber})',
                        style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary),
                      ),
                    ],
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: statusBg,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    purchase.paymentStatus.arabicName,
                    style: TextStyle(fontWeight: FontWeight.w600, color: statusColor, fontSize: 11),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.local_shipping_outlined, size: 16, color: AppTheme.slateSecondary),
                const SizedBox(width: 4),
                Text(
                  purchase.supplierName ?? 'مورد غير محدد',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
                const Spacer(),
                Text(
                  purchase.totalAmount.formatted,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF0284C7)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(dateStr, style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary)),
                if (purchase.remainingAmount > Money.zero())
                  Text(
                    'متبقي: ${purchase.remainingAmount.formatted}',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.roseDanger),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
