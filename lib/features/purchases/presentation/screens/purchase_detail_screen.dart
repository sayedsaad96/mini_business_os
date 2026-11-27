import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
import '../../../returns/domain/repositories/return_repository.dart';
import '../../../returns/domain/models/invoice_revision.dart';
import '../../../returns/presentation/widgets/invoice_notes_section.dart';
import '../../../returns/presentation/widgets/invoice_price_correction_dialog.dart';
import '../../../auth/domain/models/posting_approval_required.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../../auth/presentation/cubit/staff_auth_cubit.dart';
import '../../../auth/presentation/cubit/staff_auth_state.dart';
import '../../../auth/presentation/dialogs/manager_override_dialog.dart';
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

class _PurchaseDetailScreenView extends StatefulWidget {
  final String purchaseId;

  const _PurchaseDetailScreenView({required this.purchaseId});

  @override
  State<_PurchaseDetailScreenView> createState() => _PurchaseDetailScreenViewState();
}

class _PurchaseDetailScreenViewState extends State<_PurchaseDetailScreenView> {
  String get purchaseId => widget.purchaseId;
  bool _cancelInProgress = false;
  bool _correctingPrice = false;
  int _notesVersion = 0;
  ModalRoute<dynamic>? _approvalRoute;

  @override
  void dispose() {
    final route = _approvalRoute;
    if (route != null && route.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isActive) route.navigator?.removeRoute(route);
      });
    }
    super.dispose();
  }

  Future<String?> _requestApproval(PostingApprovalRequired review) async {
    if (!mounted) return null;
    final auth = getIt<StaffAuthService>();
    final sessionId = review.context.sessionId;
    if (auth.activeSession?.id != sessionId) return null;
    try {
      final result = await showDialog<String>(
        context: context, barrierDismissible: false,
        builder: (dialogContext) {
          final route = ModalRoute.of(dialogContext);
          _approvalRoute = route;
          void dismissIfSessionChanged() {
            if (auth.activeSession?.id != sessionId && route != null && route.isActive) {
              route.navigator?.removeRoute(route);
            }
          }
          if (auth.activeSession?.id != sessionId) {
            WidgetsBinding.instance.addPostFrameCallback((_) => dismissIfSessionChanged());
            return const SizedBox.shrink();
          }
          return BlocListener<StaffAuthCubit, StaffAuthState>(
            bloc: getIt<StaffAuthCubit>(),
            listener: (_, _) => dismissIfSessionChanged(),
            child: ManagerOverrideDialog.forReturn(review),
          );
        },
      );
      return mounted && auth.activeSession?.id == sessionId ? result : null;
    } finally {
      _approvalRoute = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (getIt.isRegistered<StaffAuthCubit>()) {
      return BlocListener<StaffAuthCubit, StaffAuthState>(
        bloc: getIt<StaffAuthCubit>(),
        listener: (_, _) => setState(() {}),
        child: _buildPurchase(),
      );
    }
    return _buildPurchase();
  }

  Widget _buildPurchase() {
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
                  if (purchase.status == PurchaseStatus.cancelled)
                    _buildCancellationBanner(purchase),
                  _buildHeaderCard(purchase),
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: InvoiceNotesSection(
                        key: ValueKey('purchase-notes-${purchase.id}-$_notesVersion'),
                        target: InvoiceRevisionTarget(
                          kind: InvoiceKind.purchase,
                          invoiceId: purchase.id,
                          merchantId: purchase.merchantId,
                          branchId: purchase.branchId,
                        ),
                        originalNotes: purchase.notes,
                        invoiceAllowsCorrection: purchase.status == PurchaseStatus.received,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildItemsCard(purchase, items),
                  const SizedBox(height: 16),
                  _buildFinancialSummaryCard(purchase),
                  const SizedBox(height: 16),
                  _buildPaymentsCard(payments),
                  const SizedBox(height: 20),
                  _buildActionsCard(context, purchase),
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
          ],
        ),
      ),
    );
  }

  Widget _buildItemsCard(PurchaseInvoice purchase, List<PurchaseItem> items) {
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
                    if (item.unitCost.isPositive && _canCorrectPrice(purchase))
                      TextButton(
                        onPressed: () => _correctPrice(purchase, item),
                        child: const Text('تخفيض سعر الوحدة'),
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
                            'متوسط التكلفة عند الاستلام: ${item.previousAverageCost.formatted} ➔ ${item.newAverageCost.formatted}',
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

  bool _canCorrectPrice(PurchaseInvoice purchase) {
    if (purchase.status != PurchaseStatus.received ||
        !getIt.isRegistered<StaffAuthService>()) {
      return false;
    }
    final auth = getIt<StaffAuthService>();
    final session = auth.activeSession;
    final user = auth.activeUser;
    return !auth.isLocked &&
        session != null &&
        user != null &&
        user.isActive &&
        (user.isOwner || user.isManager) &&
        session.userId == user.id &&
        session.merchantId == purchase.merchantId &&
        session.branchId == purchase.branchId &&
        user.merchantId == purchase.merchantId &&
        (user.isAllBranches || user.branchId == purchase.branchId);
  }

  Future<void> _correctPrice(PurchaseInvoice purchase, PurchaseItem item) async {
    if (_correctingPrice || !_canCorrectPrice(purchase)) return;
    _correctingPrice = true;
    final sessionId = getIt<StaffAuthService>().activeSession!.id;
    try {
      final changed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => InvoicePriceCorrectionDialog(
          target: InvoiceRevisionTarget(
            kind: InvoiceKind.purchase,
            invoiceId: purchase.id,
            merchantId: purchase.merchantId,
            branchId: purchase.branchId,
          ),
          itemId: item.id,
          productName: item.productName,
          unitPrice: item.unitCost,
          requestApproval: _requestApproval,
          canSubmit: () => mounted &&
              _canCorrectPrice(purchase) &&
              getIt<StaffAuthService>().activeSession?.id == sessionId,
        ),
      );
      if (changed == true && mounted) {
        setState(() => _notesVersion++);
        await context.read<PurchasesCubit>().loadPurchaseDetails(purchase.id);
      }
    } finally {
      _correctingPrice = false;
    }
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
            _buildDetailRow(
              (purchase.supplierBalanceCredit.isPositive ||
                      purchase.priceRefundAmount.isPositive) &&
                      purchase.paidAmount > purchase.totalAmount
                  ? 'المدفوع قبل التخفيض:'
                  : 'المدفوع:',
              purchase.paidAmount.formatted,
              valueColor: AppTheme.emeraldAction,
            ),
            if (purchase.supplierBalanceCredit.isPositive) ...[
              const SizedBox(height: 6),
              _buildDetailRow(
                'المضاف إلى حساب المورد:',
                purchase.supplierBalanceCredit.formatted,
              ),
            ],
            if (purchase.priceRefundAmount.isPositive) ...[
              const SizedBox(height: 6),
              _buildDetailRow(
                'المسترد من المورد:',
                purchase.priceRefundAmount.formatted,
              ),
            ],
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
            Text('مدفوعات إصدار الفاتورة (${payments.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 12),
            if (payments.isEmpty)
              const Text('لم تُسجّل دفعات عند إصدار الفاتورة', style: TextStyle(color: AppTheme.slateSecondary, fontSize: 13))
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

  Widget _buildCancellationBanner(PurchaseInvoice purchase) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.roseLight,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.roseDanger),
      ),
      child: Column(
        children: [
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.cancel_outlined, color: AppTheme.roseDanger, size: 20),
              SizedBox(width: 8),
              Text(
                'فاتورة مشتريات ملغاة (VOIDED)',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppTheme.roseDanger),
              ),
            ],
          ),
          if (purchase.cancellationReason != null && purchase.cancellationReason!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'سبب الإلغاء: ${purchase.cancellationReason}',
              style: const TextStyle(fontSize: 12, color: AppTheme.roseDanger),
            ),
          ],
          if (purchase.cancelledAt != null) ...[
            const SizedBox(height: 2),
            Text(
              'تاريخ الإلغاء: ${DateFormat('yyyy/MM/dd - hh:mm a').format(purchase.cancelledAt!)}',
              style: const TextStyle(fontSize: 11, color: AppTheme.roseDanger),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildActionsCard(BuildContext context, PurchaseInvoice purchase) {
    if (purchase.status == PurchaseStatus.cancelled) return const SizedBox.shrink();

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                icon: const Icon(Icons.keyboard_return_rounded, size: 18),
                label: const Text('إرجاع للمورد (مرتجع مشتريات)'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0284C7),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () {
                  context.push('/returns/new?purchaseId=${purchase.id}');
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextButton.icon(
          icon: const Icon(Icons.cancel_outlined, color: AppTheme.roseDanger, size: 18),
          label: const Text(
            'إلغاء الفاتورة بالكامل (Void)',
            style: TextStyle(color: AppTheme.roseDanger, fontWeight: FontWeight.bold, fontSize: 13),
          ),
          onPressed: () => _confirmCancelPurchase(context, purchase),
        ),
      ],
    );
  }

  void _confirmCancelPurchase(BuildContext context, PurchaseInvoice purchase) {
    if (_cancelInProgress) return;
    final reasonController = TextEditingController();

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text('إلغاء فاتورة المشتريات #${purchase.invoiceNumber}'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'تنبيه: سيؤدي إلغاء الفاتورة إلى خصم الكميات الموردة من المخزون، وعكس المدفوعات النقدية المسجلة، وتعديل مستحقات المورد، وتسجيل قيد تدقيق. هذا الإجراء غير قابل للتراجع.',
                  style: TextStyle(fontSize: 13, color: AppTheme.roseDanger),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: reasonController,
                  decoration: InputDecoration(
                    labelText: 'سبب الإلغاء (مطلوب)',
                    hintText: 'مثال: خطأ في استلام البضاعة، إلغاء أمر التوريد...',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  maxLines: 2,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: const Text('تراجع'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.roseDanger,
                  foregroundColor: Colors.white,
                ),
                onPressed: () async {
                  if (_cancelInProgress) return;
                  final reason = reasonController.text.trim();
                  if (reason.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('يرجى إدخال سبب الإلغاء'),
                        backgroundColor: AppTheme.roseDanger,
                      ),
                    );
                    return;
                  }
                  _cancelInProgress = true;
                  Navigator.pop(dialogCtx);
                  try {
                    final returnRepo = getIt<ReturnRepository>();
                    Future<void> post([String? approvalId]) => returnRepo.cancelPurchaseInvoice(
                      purchaseId: purchase.id,
                      merchantId: purchase.merchantId,
                      branchId: purchase.branchId,
                      reason: reason,
                      approvalId: approvalId,
                    );
                    try {
                      await post();
                    } on PostingApprovalRequired catch (review) {
                      final approvalId = await _requestApproval(review);
                      if (!mounted || approvalId == null) return;
                      await post(approvalId);
                    }
                    if (context.mounted) {
                      context.read<PurchasesCubit>().loadPurchaseDetails(purchase.id);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('تم إلغاء فاتورة المشتريات وعكس تأثيراتها بنجاح'),
                          backgroundColor: AppTheme.emeraldAction,
                        ),
                      );
                    }
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('فشل إلغاء الفاتورة: $e'),
                          backgroundColor: AppTheme.roseDanger,
                        ),
                      );
                    }
                  } finally {
                    _cancelInProgress = false;
                  }
                },
                child: const Text('تأكيد الإلغاء'),
              ),
            ],
          ),
        );
      },
    );
  }
}
