import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../domain/models/sale_invoice.dart';
import '../../domain/models/sale_item.dart';
import '../../domain/models/sale_payment.dart';
import '../cubit/sales_cubit.dart';
import '../cubit/sales_state.dart';

class SaleDetailScreen extends StatelessWidget {
  final String saleId;

  const SaleDetailScreen({super.key, required this.saleId});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<SalesCubit>(
      create: (_) => getIt<SalesCubit>()..loadSaleDetails(saleId),
      child: const _SaleDetailScreenView(),
    );
  }
}

class _SaleDetailScreenView extends StatelessWidget {
  const _SaleDetailScreenView();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SalesCubit, SalesState>(
      builder: (context, state) {
        final sale = state.selectedSale;

        return Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            appBar: AppBar(
              title: Text(
                sale != null ? 'فاتورة رقم: ${sale.invoiceNumber}' : 'تفاصيل الفاتورة',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              actions: [
                if (sale != null)
                  IconButton(
                    tooltip: 'طباعة الإيصال',
                    icon: const Icon(Icons.print_outlined),
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('تم إرسال الفاتورة إلى طابعة الإيصالات الحرارية (ESC/POS)'),
                          backgroundColor: AppTheme.emeraldAction,
                        ),
                      );
                    },
                  ),
              ],
            ),
            body: state.status == SalesStatus.loading
                ? const Center(child: CircularProgressIndicator())
                : sale == null
                    ? const Center(child: Text('لم يتم العثور على الفاتورة'))
                    : SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 480),
                            child: _buildThermalReceiptCard(context, sale, state.selectedSaleItems, state.selectedSalePayments),
                          ),
                        ),
                      ),
          ),
        );
      },
    );
  }

  Widget _buildThermalReceiptCard(
    BuildContext context,
    SaleInvoice sale,
    List<SaleItem> items,
    List<SalePayment> payments,
  ) {
    final dateStr = DateFormat('yyyy/MM/dd - hh:mm a').format(sale.createdAt);

    return Card(
      elevation: 2,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFCBD5E1)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Store & Receipt Header
            const Center(
              child: Column(
                children: [
                  Icon(Icons.store_rounded, size: 40, color: AppTheme.slatePrimary),
                  SizedBox(height: 6),
                  Text(
                    'محل التجارة الذكية',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                  ),
                  Text(
                    'فاتورة بيع إلكترونية مبسطة',
                    style: TextStyle(color: AppTheme.slateSecondary, fontSize: 13),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _buildDashedLine(),
            const SizedBox(height: 12),

            // Metadata: Invoice No, Date, Customer
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('رقم الفاتورة:', style: TextStyle(color: AppTheme.slateSecondary, fontSize: 13)),
                Text(sale.invoiceNumber, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('التاريخ والوقت:', style: TextStyle(color: AppTheme.slateSecondary, fontSize: 13)),
                Text(dateStr, style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary)),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('العميل:', style: TextStyle(color: AppTheme.slateSecondary, fontSize: 13)),
                Text(
                  sale.customerName ?? 'عميل نقدي عام',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _buildDashedLine(),
            const SizedBox(height: 10),

            // Line Items Table
            const Row(
              children: [
                Expanded(flex: 5, child: Text('الصنف والوحدة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                Expanded(flex: 2, child: Center(child: Text('الكمية', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)))),
                Expanded(flex: 3, child: Align(alignment: Alignment.centerLeft, child: Text('الإجمالي', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)))),
              ],
            ),
            const SizedBox(height: 6),
            const Divider(height: 1),
            const SizedBox(height: 6),

            ...items.map((item) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      flex: 5,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item.productName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                          Text('${item.unitPrice.formatArabic()} × ${item.unitName}', style: const TextStyle(color: AppTheme.slateSecondary, fontSize: 11)),
                        ],
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Center(
                        child: Text(
                          item.quantity.toDouble().toStringAsFixed(item.quantity.scale > 1 ? 2 : 0),
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          item.totalPrice.formatArabic(),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),

            const SizedBox(height: 10),
            _buildDashedLine(),
            const SizedBox(height: 10),

            // Financial Summary
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('المجموع الفرعي:', style: TextStyle(color: AppTheme.slateSecondary, fontSize: 13)),
                Text(sale.subtotal.formatArabic(), style: const TextStyle(fontSize: 13)),
              ],
            ),
            if (sale.discountAmount.isPositive) ...[
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('الخصم الممنوح:', style: TextStyle(color: AppTheme.roseDanger, fontSize: 13)),
                  Text('- ${sale.discountAmount.formatArabic()}', style: const TextStyle(color: AppTheme.roseDanger, fontSize: 13)),
                ],
              ),
            ],
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('الصافي المطلوب:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                Text(
                  sale.totalAmount.formatArabic(),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: AppTheme.slatePrimary),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('المبلغ المدفوع:', style: TextStyle(color: AppTheme.emeraldAction, fontWeight: FontWeight.bold, fontSize: 14)),
                Text(sale.paidAmount.formatArabic(), style: const TextStyle(color: AppTheme.emeraldAction, fontWeight: FontWeight.bold, fontSize: 14)),
              ],
            ),
            if (sale.remainingAmount.isPositive) ...[
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('المتبقي بالآجل:', style: TextStyle(color: AppTheme.roseDanger, fontWeight: FontWeight.bold, fontSize: 14)),
                  Text(sale.remainingAmount.formatArabic(), style: const TextStyle(color: AppTheme.roseDanger, fontWeight: FontWeight.bold, fontSize: 14)),
                ],
              ),
            ],

            // Payment Methods Breakdown
            if (payments.isNotEmpty) ...[
              const SizedBox(height: 12),
              _buildDashedLine(),
              const SizedBox(height: 8),
              const Text('طرق التحصيل:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppTheme.slateSecondary)),
              const SizedBox(height: 4),
              ...payments.map((p) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${p.paymentMethod.arabicName} (${p.moneyAccountName ?? 'الخزينة'})',
                        style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
                      ),
                      Text(p.amount.formatArabic(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    ],
                  ),
                );
              }),
            ],

            const SizedBox(height: 16),
            _buildDashedLine(),
            const SizedBox(height: 12),

            // Receipt Footer Message
            const Center(
              child: Column(
                children: [
                  Text('شكراً لزيارتكم ونسعد بخدمتكم دائماً', style: TextStyle(fontSize: 12, color: AppTheme.slateSecondary)),
                  SizedBox(height: 2),
                  Text('البضاعة المباعة ترد وتستبدل خلال 14 يوماً وفق القانون', style: TextStyle(fontSize: 10, color: Color(0xFF94A3B8))),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Bottom Actions
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.print_outlined),
                    label: const Text('طباعة إيصال حراري'),
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('جاري إرسال أمر الطباعة إلى الطابعة المحددة'),
                          backgroundColor: AppTheme.emeraldAction,
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDashedLine() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final boxWidth = constraints.constrainWidth();
        const dashWidth = 5.0;
        const dashHeight = 1.0;
        final dashCount = (boxWidth / (2 * dashWidth)).floor();
        return Flex(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          direction: Axis.horizontal,
          children: List.generate(dashCount, (_) {
            return const SizedBox(
              width: dashWidth,
              height: dashHeight,
              child: DecoratedBox(
                decoration: BoxDecoration(color: Color(0xFF94A3B8)),
              ),
            );
          }),
        );
      },
    );
  }
}
