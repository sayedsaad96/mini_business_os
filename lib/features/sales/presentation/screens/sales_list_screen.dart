import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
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
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('سجل المبيعات والفواتير', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          actions: [
            IconButton(
              tooltip: 'تحديث',
              icon: const Icon(Icons.refresh),
              onPressed: () => context.read<SalesCubit>().loadSales(),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: AppTheme.emeraldAction,
          foregroundColor: Colors.white,
          icon: const Icon(Icons.add_shopping_cart),
          label: const Text('بيع جديد (POS)'),
          onPressed: () => context.push('/pos'),
        ),
        body: BlocBuilder<SalesCubit, SalesState>(
          builder: (context, state) {
            if (state.status == SalesStatus.loading && state.sales.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }

            final totalSalesRevenue = state.sales.fold(Money.zero(), (sum, s) => sum + s.totalAmount);
            final totalPaidRevenue = state.sales.fold(Money.zero(), (sum, s) => sum + s.paidAmount);

            return Column(
              children: [
                // Top Search and Date Filter Card
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Column(
                    children: [
                      TextField(
                        controller: _searchController,
                        decoration: const InputDecoration(
                          hintText: 'بحث برقم الفاتورة أو اسم العميل...',
                          prefixIcon: Icon(Icons.search, color: AppTheme.slateSecondary),
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        ),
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

                // Revenue Summary Metrics Banner
                Container(
                  margin: const EdgeInsets.all(12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppTheme.slatePrimary,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      Column(
                        children: [
                          const Text('إجمالي المبيعات', style: TextStyle(color: Colors.white70, fontSize: 12)),
                          const SizedBox(height: 4),
                          Text(
                            totalSalesRevenue.formatArabic(),
                            style: const TextStyle(color: Color(0xFF34D399), fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                        ],
                      ),
                      Container(height: 30, width: 1, color: Colors.white24),
                      Column(
                        children: [
                          const Text('المحصل نقداً وبنكياً', style: TextStyle(color: Colors.white70, fontSize: 12)),
                          const SizedBox(height: 4),
                          Text(
                            totalPaidRevenue.formatArabic(),
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                        ],
                      ),
                      Container(height: 30, width: 1, color: Colors.white24),
                      Column(
                        children: [
                          const Text('عدد الفواتير', style: TextStyle(color: Colors.white70, fontSize: 12)),
                          const SizedBox(height: 4),
                          Text(
                            '${state.sales.length}',
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // Invoices List
                Expanded(
                  child: state.sales.isEmpty
                      ? const Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.receipt_long_outlined, size: 56, color: AppTheme.slateSecondary),
                              SizedBox(height: 12),
                              Text('لا توجد فواتير مبيعات مسجلة', style: TextStyle(fontSize: 16, color: AppTheme.slateSecondary)),
                            ],
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          itemCount: state.sales.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final sale = state.sales[index];
                            return _buildInvoiceCard(context, sale);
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
    final dateStr = DateFormat('yyyy/MM/dd - hh:mm a').format(sale.createdAt);

    return Card(
      elevation: 0.5,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => context.push('/sales/${sale.id}'),
        child: Padding(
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
                          color: AppTheme.emeraldLight,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.receipt_rounded, color: AppTheme.emeraldAction, size: 20),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            sale.invoiceNumber,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                          Text(
                            sale.customerName ?? 'عميل نقدي عام',
                            style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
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
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppTheme.slatePrimary),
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
                      const Icon(Icons.access_time, size: 14, color: AppTheme.slateSecondary),
                      const SizedBox(width: 4),
                      Text(dateStr, style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary)),
                    ],
                  ),
                  const Row(
                    children: [
                      Text('عرض التفاصيل', style: TextStyle(fontSize: 12, color: AppTheme.emeraldAction, fontWeight: FontWeight.bold)),
                      SizedBox(width: 2),
                      Icon(Icons.arrow_forward_ios, size: 12, color: AppTheme.emeraldAction),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPaymentBadge(SaleInvoice sale) {
    if (sale.isFullyPaid) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: AppTheme.emeraldLight,
          borderRadius: BorderRadius.circular(6),
        ),
        child: const Text('مدفوع', style: TextStyle(fontSize: 11, color: AppTheme.emeraldAction, fontWeight: FontWeight.bold)),
      );
    } else if (sale.isCreditSale) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: AppTheme.roseLight,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text('آجل (${sale.remainingAmount.formatArabic()})', style: const TextStyle(fontSize: 11, color: AppTheme.roseDanger, fontWeight: FontWeight.bold)),
      );
    } else {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: AppTheme.amberLight,
          borderRadius: BorderRadius.circular(6),
        ),
        child: const Text('مدفوع جزئياً', style: TextStyle(fontSize: 11, color: AppTheme.amberWarning, fontWeight: FontWeight.bold)),
      );
    }
  }
}
