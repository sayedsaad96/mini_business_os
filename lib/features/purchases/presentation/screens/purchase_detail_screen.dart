import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
import '../../domain/models/purchase_invoice.dart';
import '../../domain/models/purchase_item.dart';
import '../../domain/models/purchase_payment.dart';
import '../cubit/purchases_cubit.dart';
import '../cubit/purchases_state.dart';

class PurchaseDetailScreen extends StatelessWidget {
  final String purchaseId;

  const PurchaseDetailScreen({super.key, required this.purchaseId});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<PurchasesCubit>(
      create: (_) => getIt<PurchasesCubit>()..loadPurchaseDetails(purchaseId),
      child: _PurchaseDetailScreenView(purchaseId: purchaseId),
    );
  }
}

class _PurchaseDetailScreenView extends StatelessWidget {
  final String purchaseId;

  const _PurchaseDetailScreenView({required this.purchaseId});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('تفاصيل فاتورة المشتريات', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        ),
        body: BlocBuilder<PurchasesCubit, PurchasesState>(
          builder: (context, state) {
            if (state.status == PurchasesStatus.loading && state.selectedPurchase == null) {
              return const Center(child: CircularProgressIndicator());
            }

            final purchase = state.selectedPurchase;
            if (purchase == null) {
              return const Center(
                child: Text('لم يتم العثور على الفاتورة', style: TextStyle(color: AppTheme.slateSecondary)),
              );
            }

            final items = state.selectedPurchaseItems;
            final payments = state.selectedPurchasePayments;

            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeaderCard(purchase),
                  const SizedBox(height: 16),
                  _buildItemsCard(items),
                  const SizedBox(height: 16),
                  _buildFinancialSummaryCard(purchase),
                  const SizedBox(height: 16),
                  _buildPaymentsCard(payments),
                  const SizedBox(height: 24),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeaderCard(PurchaseInvoice purchase) {
    final dateStr = DateFormat('yyyy/MM/dd - hh:mm a').format(purchase.createdAt);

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

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      purchase.invoiceNumber,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Color(0xFF0284C7)),
                    ),
                    if (purchase.supplierInvoiceNumber != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        'فاتورة المورد: ${purchase.supplierInvoiceNumber}',
                        style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
                      ),
                    ],
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: statusBg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    purchase.paymentStatus.arabicName,
                    style: TextStyle(fontWeight: FontWeight.bold, color: statusColor, fontSize: 12),
                  ),
                ),
              ],
            ),
            const Divider(height: 24),
            _buildDetailRow('المورد:', purchase.supplierName ?? 'غير محدد'),
            const SizedBox(height: 6),
            _buildDetailRow('تاريخ الفاتورة:', dateStr),
            const SizedBox(height: 6),
            _buildDetailRow('شروط السداد:', purchase.paymentTerms.arabicName),
            if (purchase.dueDate != null) ...[
              const SizedBox(height: 6),
              _buildDetailRow('تاريخ الاستحقاق:', DateFormat('yyyy/MM/dd').format(purchase.dueDate!)),
            ],
            if (purchase.notes != null && purchase.notes!.isNotEmpty) ...[
              const SizedBox(height: 6),
              _buildDetailRow('ملاحظات:', purchase.notes!),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildItemsCard(List<PurchaseItem> items) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('الأصناف المستلمة وتحديث متوسط التكلفة (${items.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 12),
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: items.length,
              separatorBuilder: (_, _) => const Divider(height: 16),
              itemBuilder: (context, index) {
                final item = items[index];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            item.productName,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                        ),
                        Text(
                          item.totalCost.formatted,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF0284C7)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${item.quantity.toDouble()} ${item.unitName} × ${item.unitCost.formatted}',
                      style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
                    ),
                    if (item.baseUnitMultiplier > 1) ...[
                      const SizedBox(height: 2),
                      Text(
                        'إجمالي الداخل للمخزن: ${item.totalBaseQuantity.toDouble()} وحدة أساسية',
                        style: const TextStyle(fontSize: 11, color: Color(0xFF0284C7)),
                      ),
                    ],
                    const SizedBox(height: 6),
                    // MWA Cost Impact Badge
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.auto_graph, size: 14, color: AppTheme.slateSecondary),
                          const SizedBox(width: 4),
                          Text(
                            'متوسط التكلفة: ${item.previousAverageCost.formatted} ➔ ${item.newAverageCost.formatted}',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.slatePrimary),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFinancialSummaryCard(PurchaseInvoice purchase) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('الملخص المالي', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 12),
            _buildDetailRow('إجمالي الأصناف:', purchase.subtotal.formatted),
            if (purchase.discountAmount > Money.zero()) ...[
              const SizedBox(height: 6),
              _buildDetailRow('الخصم:', '- ${purchase.discountAmount.formatted}', valueColor: AppTheme.emeraldAction),
            ],
            if (purchase.taxAmount > Money.zero()) ...[
              const SizedBox(height: 6),
              _buildDetailRow('الضريبة:', '+ ${purchase.taxAmount.formatted}'),
            ],
            const Divider(height: 20),
            _buildDetailRow('الصافي الإجمالي:', purchase.totalAmount.formatted, isBold: true, valueColor: const Color(0xFF0284C7)),
            const SizedBox(height: 6),
            _buildDetailRow('المدفوع:', purchase.paidAmount.formatted, valueColor: AppTheme.emeraldAction),
            const SizedBox(height: 6),
            _buildDetailRow(
              'المتبقي (آجل للمورد):',
              purchase.remainingAmount.formatted,
              isBold: true,
              valueColor: purchase.remainingAmount > Money.zero() ? AppTheme.roseDanger : AppTheme.slateSecondary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPaymentsCard(List<PurchasePayment> payments) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('المدفوعات المسجلة (${payments.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 12),
            if (payments.isEmpty)
              const Text('لم يتم سداد أي مبالغ نقدية (فاتورة آجلة بالكامل)', style: TextStyle(color: AppTheme.slateSecondary, fontSize: 13))
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: payments.length,
                separatorBuilder: (_, _) => const Divider(height: 12),
                itemBuilder: (context, index) {
                  final p = payments[index];
                  final payDate = DateFormat('yyyy/MM/dd - hh:mm a').format(p.createdAt);
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p.moneyAccountName ?? 'الخزينة', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                          Text('${p.paymentMethod.arabicName} • $payDate', style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary)),
                        ],
                      ),
                      Text(p.amount.formatted, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppTheme.emeraldAction)),
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailRow(String label, String value, {bool isBold = false, Color? valueColor}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontSize: 13, color: isBold ? AppTheme.slatePrimary : AppTheme.slateSecondary, fontWeight: isBold ? FontWeight.bold : FontWeight.normal)),
        Text(
          value,
          style: TextStyle(
            fontSize: isBold ? 15 : 13,
            fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
            color: valueColor ?? AppTheme.slatePrimary,
          ),
        ),
      ],
    );
  }
}
