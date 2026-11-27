import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
import '../../../returns/domain/repositories/return_repository.dart';
import '../../../returns/domain/models/invoice_revision.dart';
import '../../../returns/presentation/widgets/invoice_notes_section.dart';
import '../../../returns/presentation/widgets/invoice_price_correction_dialog.dart';
import '../../../auth/domain/models/posting_approval_required.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../../auth/presentation/cubit/staff_auth_cubit.dart';
import '../../../auth/presentation/cubit/staff_auth_state.dart';
import '../../../auth/presentation/dialogs/manager_override_dialog.dart';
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

class _SaleDetailScreenView extends StatefulWidget {
  const _SaleDetailScreenView();

  @override
  State<_SaleDetailScreenView> createState() => _SaleDetailScreenViewState();
}

class _SaleDetailScreenViewState extends State<_SaleDetailScreenView> {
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
        context: context,
        barrierDismissible: false,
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
        child: _buildSale(),
      );
    }
    return _buildSale();
  }

  Widget _buildSale() {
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
            // Cancellation Notice Banner
            if (sale.status == SaleStatus.cancelled) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.roseLight,
                  borderRadius: BorderRadius.circular(8),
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
                          'فاتورة ملغاة (VOIDED)',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppTheme.roseDanger),
                        ),
                      ],
                    ),
                    if (sale.cancellationReason != null && sale.cancellationReason!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'سبب الإلغاء: ${sale.cancellationReason}',
                        style: const TextStyle(fontSize: 12, color: AppTheme.roseDanger),
                      ),
                    ],
                    if (sale.cancelledAt != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        'تاريخ الإلغاء: ${DateFormat('yyyy/MM/dd - hh:mm a').format(sale.cancelledAt!)}',
                        style: const TextStyle(fontSize: 11, color: AppTheme.roseDanger),
                      ),
                    ],
                  ],
                ),
              ),
            ],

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
                Flexible(child: Text(sale.invoiceNumber, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14))),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('التاريخ والوقت:', style: TextStyle(color: AppTheme.slateSecondary, fontSize: 13)),
                Flexible(child: Text(dateStr, style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary))),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('العميل:', style: TextStyle(color: AppTheme.slateSecondary, fontSize: 13)),
                Flexible(
                  child: Text(
                    sale.customerName ?? 'عميل نقدي عام',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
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
                          if (item.unitPrice.isPositive && _canCorrectPrice(sale))
                            TextButton(
                              onPressed: () => _correctPrice(sale, item),
                              child: const Text('تخفيض سعر الوحدة'),
                            ),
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
            if (sale.taxAmount.isPositive) ...[
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(child: Text('الضريبة', style: TextStyle(color: AppTheme.slateSecondary, fontSize: 13))),
                  const SizedBox(width: 8),
                  Text(sale.taxAmount.formatArabic(), style: const TextStyle(fontSize: 13)),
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
                Text(
                  (sale.customerBalanceCredit.isPositive || sale.priceRefundAmount.isPositive) && sale.paidAmount > sale.totalAmount
                      ? 'المدفوع قبل التخفيض:'
                      : 'المبلغ المدفوع:',
                  style: const TextStyle(color: AppTheme.emeraldAction, fontWeight: FontWeight.bold, fontSize: 14),
                ),
                Text(sale.paidAmount.formatArabic(), style: const TextStyle(color: AppTheme.emeraldAction, fontWeight: FontWeight.bold, fontSize: 14)),
              ],
            ),
            if (sale.customerBalanceCredit.isPositive) ...[
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('المضاف إلى حساب العميل:', style: TextStyle(color: AppTheme.emeraldAction, fontSize: 13)),
                  Text(sale.customerBalanceCredit.formatArabic(), style: const TextStyle(color: AppTheme.emeraldAction, fontSize: 13)),
                ],
              ),
            ],
            if (sale.priceRefundAmount.isPositive) ...[
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('المسترد بعد تخفيض السعر:', style: TextStyle(color: AppTheme.emeraldAction, fontSize: 13)),
                  Text(sale.priceRefundAmount.formatArabic(), style: const TextStyle(color: AppTheme.emeraldAction, fontSize: 13)),
                ],
              ),
            ],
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
              const Text('التحصيل عند إصدار الفاتورة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppTheme.slateSecondary)),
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

            InvoiceNotesSection(
              key: ValueKey('sale-notes-${sale.id}-$_notesVersion'),
              target: InvoiceRevisionTarget(
                kind: InvoiceKind.sale,
                invoiceId: sale.id,
                merchantId: sale.merchantId,
                branchId: sale.branchId,
              ),
              originalNotes: sale.notes,
              invoiceAllowsCorrection: sale.status != SaleStatus.cancelled,
            ),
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
            if (sale.status != SaleStatus.cancelled) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.assignment_return_outlined, size: 18),
                      label: const Text('إرجاع أصناف'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.slatePrimary,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      onPressed: () {
                        context.push('/returns/new?saleId=${sale.id}');
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                      label: const Text('استبدال'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.slatePrimary,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      onPressed: () {
                        context.push('/exchanges/new?saleId=${sale.id}');
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                icon: const Icon(Icons.cancel_outlined, color: AppTheme.roseDanger, size: 18),
                label: const Text(
                  'إلغاء الفاتورة بالكامل (Void)',
                  style: TextStyle(color: AppTheme.roseDanger, fontWeight: FontWeight.bold, fontSize: 13),
                ),
                onPressed: () => _confirmCancelSale(context, sale),
              ),
            ],
          ],
        ),
      ),
    );
  }

  bool _canCorrectPrice(SaleInvoice sale) {
    if (sale.status != SaleStatus.completed ||
        sale.customerIsWalkIn ||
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
        session.merchantId == sale.merchantId &&
        session.branchId == sale.branchId &&
        user.merchantId == sale.merchantId &&
        (user.isAllBranches || user.branchId == sale.branchId);
  }

  Future<void> _correctPrice(SaleInvoice sale, SaleItem item) async {
    if (_correctingPrice || !_canCorrectPrice(sale)) return;
    _correctingPrice = true;
    final sessionId = getIt<StaffAuthService>().activeSession!.id;
    try {
      final changed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => InvoicePriceCorrectionDialog(
          target: InvoiceRevisionTarget(
            kind: InvoiceKind.sale,
            invoiceId: sale.id,
            merchantId: sale.merchantId,
            branchId: sale.branchId,
          ),
          itemId: item.id,
          productName: item.productName,
          unitPrice: item.unitPrice,
          requestApproval: _requestApproval,
          canSubmit: () =>
              mounted &&
              _canCorrectPrice(sale) &&
              getIt<StaffAuthService>().activeSession?.id == sessionId,
        ),
      );
      if (changed == true && mounted) {
        setState(() => _notesVersion++);
        await context.read<SalesCubit>().loadSaleDetails(sale.id);
      }
    } finally {
      _correctingPrice = false;
    }
  }

  void _confirmCancelSale(BuildContext context, SaleInvoice sale) {
    if (_cancelInProgress) return;
    final reasonController = TextEditingController();

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text('إلغاء الفاتورة #${sale.invoiceNumber}'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'تنبيه: سيتم إلغاء الفاتورة بالكامل وعكس حركة المخزون واسترداد المبالغ المدفوعة تلقائياً وتسجيل قيد تدقيق. هذا الإجراء غير قابل للتراجع.',
                  style: TextStyle(fontSize: 13, color: AppTheme.roseDanger),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: reasonController,
                  decoration: InputDecoration(
                    labelText: 'سبب الإلغاء (مطلوب)',
                    hintText: 'مثال: خطأ في الأصناف، إلغاء بأمر العميل...',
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
                    Future<void> post([String? approvalId]) => returnRepo.cancelSaleInvoice(
                      saleId: sale.id,
                      merchantId: sale.merchantId,
                      branchId: sale.branchId,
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
                      context.read<SalesCubit>().loadSaleDetails(sale.id);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('تم إلغاء الفاتورة وعكس المخزون والمدفوعات بنجاح'),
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
