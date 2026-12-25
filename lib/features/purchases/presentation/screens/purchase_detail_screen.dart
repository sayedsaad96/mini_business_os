import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/documents/business_document_service.dart';
import '../../../../core/files/export_destination.dart';
import '../../../../core/money/money.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
import '../../../returns/domain/repositories/return_repository.dart';
import '../../../returns/domain/models/invoice_revision.dart';
import '../../../returns/presentation/widgets/invoice_notes_section.dart';
import '../../../returns/presentation/widgets/invoice_price_correction_dialog.dart';
import '../../../auth/domain/models/posting_approval_required.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../../auth/presentation/cubit/staff_auth_cubit.dart';
import '../../../auth/presentation/cubit/staff_auth_state.dart';
import '../../../auth/presentation/dialogs/manager_override_dialog.dart';
import '../../../settings/domain/repositories/settings_repository.dart';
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

  Future<void> _exportPurchasePdf(
    PurchaseInvoice purchase,
    List<PurchaseItem> items,
  ) async {
    try {
      var businessName = 'Mini Business OS';
      String? branchName;
      String? taxNumber;
      if (getIt.isRegistered<SettingsRepository>()) {
        try {
          final settings = await getIt<SettingsRepository>().getSettings(
            purchase.merchantId,
            branchId: purchase.branchId,
          );
          businessName = settings.businessName;
          branchName = settings.branchName;
          taxNumber = settings.taxNumber;
        } catch (_) {
          // Keep default header when settings are unavailable.
        }
      }
      final service = getIt.isRegistered<BusinessDocumentService>()
          ? getIt<BusinessDocumentService>()
          : const BusinessDocumentService();
      final destination = getIt.isRegistered<ExportDestination>()
          ? getIt<ExportDestination>()
          : const ExportDestination();
      final snapshot = service.purchaseSnapshot(
        purchase: purchase,
        items: items,
        businessName: businessName,
        branchName: branchName,
        taxNumber: taxNumber,
      );
      final bytes = await service.buildPdf(
        snapshot,
        format: DocumentPaperFormat.a4,
      );
      final result = await destination.deliver(
        name: '${purchase.invoiceNumber}.pdf',
        mimeType: 'application/pdf',
        bytes: bytes,
      );
      if (!mounted || result == ExportResult.cancelled) return;
      showAppSnackBar(
        context,
        result == ExportResult.saved
            ? 'تم حفظ فاتورة المشتريات PDF بنجاح'
            : 'تم تجهيز ملف PDF للمشاركة',
        type: AppSnackBarType.success,
      );
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        'تعذر تصدير PDF: $e',
        type: AppSnackBarType.error,
      );
    }
  }

  Widget _buildPurchase() {
    return BlocBuilder<PurchasesCubit, PurchasesState>(
      builder: (context, state) {
        final purchase = state.selectedPurchase;
        return Scaffold(
          appBar: AppBar(
            title: const Text('تفاصيل فاتورة المشتريات', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            actions: [
              if (purchase != null)
                IconButton(
                  key: const Key('purchase-export-pdf-button'),
                  tooltip: 'تصدير/مشاركة PDF (A4)',
                  icon: const Icon(AppIcons.share),
                  onPressed: () => _exportPurchasePdf(
                    purchase,
                    state.selectedPurchaseItems,
                  ),
                ),
            ],
          ),
          body: AppSwitcher(
            child: state.status == PurchasesStatus.loading && purchase == null
                ? const LoadingView(items: 6, key: ValueKey('purchase-detail-loading'))
                : purchase == null
                    ? KeyedSubtree(
                        key: const ValueKey('purchase-detail-missing'),
                        child: const EmptyStateView(
                          icon: AppIcons.cheques,
                          title: 'لم يتم العثور على الفاتورة',
                        ),
                      )
                    : KeyedSubtree(
                        key: ValueKey('purchase-detail-content-${purchase.id}'),
                        child: _buildContent(context, state),
                      ),
          ),
        );
      },
    );
  }

  Widget _buildContent(BuildContext context, PurchasesState state) {
    final purchase = state.selectedPurchase!;
    final items = state.selectedPurchaseItems;
    final payments = state.selectedPurchasePayments;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (purchase.status == PurchaseStatus.cancelled)
            StaggeredEntrance(index: 0, child: _buildCancellationBanner(purchase)),
          StaggeredEntrance(index: 0, child: _buildHeaderCard(purchase)),
          const SizedBox(height: 16),
          StaggeredEntrance(
            index: 1,
            child: Card(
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
          ),
          const SizedBox(height: 16),
          StaggeredEntrance(index: 2, child: _buildItemsCard(purchase, items)),
          const SizedBox(height: 16),
          StaggeredEntrance(index: 3, child: _buildFinancialSummaryCard(purchase)),
          const SizedBox(height: 16),
          StaggeredEntrance(index: 4, child: _buildPaymentsCard(payments)),
          const SizedBox(height: 20),
          _buildActionsCard(context, purchase),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildHeaderCard(PurchaseInvoice purchase) {
    final semantic = AppSemanticColors.of(context);
    final dateStr = DateFormat('yyyy/MM/dd - hh:mm a').format(purchase.createdAt);

    final AppTone statusTone;
    switch (purchase.paymentStatus) {
      case PurchasePaymentStatus.paid:
        statusTone = AppTone.success;
        break;
      case PurchasePaymentStatus.partiallyPaid:
        statusTone = AppTone.warning;
        break;
      case PurchasePaymentStatus.unpaid:
        statusTone = AppTone.danger;
        break;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        purchase.invoiceNumber,
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: semantic.info),
                      ),
                      if (purchase.supplierInvoiceNumber != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          'فاتورة المورد: ${purchase.supplierInvoiceNumber}',
                          style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                        ),
                      ],
                    ],
                  ),
                ),
                StatusPill(label: purchase.paymentStatus.arabicName, tone: statusTone),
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
    final semantic = AppSemanticColors.of(context);
    return Card(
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
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: semantic.textPrimary),
                          ),
                        ),
                        Text(
                          item.totalCost.formatted,
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: semantic.info),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${item.quantity.toDouble()} ${item.unitName} × ${item.unitCost.formatted}',
                      style: TextStyle(fontSize: 12, color: semantic.textSecondary),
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
                        style: TextStyle(fontSize: 11, color: semantic.info),
                      ),
                    ],
                    const SizedBox(height: 6),
                    // MWA Cost Impact Badge
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: semantic.innerTile,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(AppIcons.autoGraph, size: 14, color: semantic.textSecondary),
                          const SizedBox(width: 4),
                          Text(
                            'متوسط التكلفة عند الاستلام: ${item.previousAverageCost.formatted} ➔ ${item.newAverageCost.formatted}',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: semantic.textPrimary),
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
    final semantic = AppSemanticColors.of(context);
    return Card(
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
              _buildDetailRow('الخصم:', '- ${purchase.discountAmount.formatted}', valueColor: semantic.danger),
            ],
            if (purchase.taxAmount > Money.zero()) ...[
              const SizedBox(height: 6),
              _buildDetailRow('الضريبة:', '+ ${purchase.taxAmount.formatted}'),
            ],
            const Divider(height: 20),
            _buildDetailRow('الصافي الإجمالي:', purchase.totalAmount.formatted, isBold: true, valueColor: semantic.info),
            const SizedBox(height: 6),
            _buildDetailRow(
              (purchase.supplierBalanceCredit.isPositive ||
                      purchase.priceRefundAmount.isPositive) &&
                      purchase.paidAmount > purchase.totalAmount
                  ? 'المدفوع قبل التخفيض:'
                  : 'المدفوع:',
              purchase.paidAmount.formatted,
              valueColor: semantic.success,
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
              valueColor: purchase.remainingAmount > Money.zero() ? semantic.danger : semantic.textSecondary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPaymentsCard(List<PurchasePayment> payments) {
    final semantic = AppSemanticColors.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('مدفوعات إصدار الفاتورة (${payments.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 12),
            if (payments.isEmpty)
              Text('لم تُسجّل دفعات عند إصدار الفاتورة', style: TextStyle(color: semantic.textSecondary, fontSize: 13))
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
                          Text(p.moneyAccountName ?? 'الخزينة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: semantic.textPrimary)),
                          Text('${p.paymentMethod.arabicName} • $payDate', style: TextStyle(fontSize: 11, color: semantic.textSecondary)),
                        ],
                      ),
                      Text(p.amount.formatted, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: semantic.success)),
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
    final semantic = AppSemanticColors.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontSize: 13, color: isBold ? semantic.textPrimary : semantic.textSecondary, fontWeight: isBold ? FontWeight.bold : FontWeight.normal)),
        Text(
          value,
          style: TextStyle(
            fontSize: isBold ? 15 : 13,
            fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
            color: valueColor ?? semantic.textPrimary,
          ),
        ),
      ],
    );
  }

  Widget _buildCancellationBanner(PurchaseInvoice purchase) {
    final semantic = AppSemanticColors.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: semantic.dangerContainer,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: semantic.danger),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(AppIcons.blocked, color: semantic.danger, size: 20),
              const SizedBox(width: 8),
              Text(
                'فاتورة مشتريات ملغاة (VOIDED)',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: semantic.danger),
              ),
            ],
          ),
          if (purchase.cancellationReason != null && purchase.cancellationReason!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'سبب الإلغاء: ${purchase.cancellationReason}',
              style: TextStyle(fontSize: 12, color: semantic.danger),
            ),
          ],
          if (purchase.cancelledAt != null) ...[
            const SizedBox(height: 2),
            Text(
              'تاريخ الإلغاء: ${DateFormat('yyyy/MM/dd - hh:mm a').format(purchase.cancelledAt!)}',
              style: TextStyle(fontSize: 11, color: semantic.danger),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildActionsCard(BuildContext context, PurchaseInvoice purchase) {
    if (purchase.status == PurchaseStatus.cancelled) return const SizedBox.shrink();

    final semantic = AppSemanticColors.of(context);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                icon: const Icon(AppIcons.returns, size: 18),
                label: const Text('إرجاع للمورد (مرتجع مشتريات)'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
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
          icon: Icon(AppIcons.blocked, color: semantic.danger, size: 18),
          label: Text(
            'إلغاء الفاتورة بالكامل (Void)',
            style: TextStyle(color: semantic.danger, fontWeight: FontWeight.bold, fontSize: 13),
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
        final semantic = AppSemanticColors.of(dialogCtx);
        return AlertDialog(
          title: Text('إلغاء فاتورة المشتريات #${purchase.invoiceNumber}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'تنبيه: سيؤدي إلغاء الفاتورة إلى خصم الكميات الموردة من المخزون، وعكس المدفوعات النقدية المسجلة، وتعديل مستحقات المورد، وتسجيل قيد تدقيق. هذا الإجراء غير قابل للتراجع.',
                style: TextStyle(fontSize: 13, color: semantic.danger),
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
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: semantic.danger,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                if (_cancelInProgress) return;
                final reason = reasonController.text.trim();
                if (reason.isEmpty) {
                  showAppSnackBar(context, 'يرجى إدخال سبب الإلغاء', type: AppSnackBarType.error);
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
                    showAppSnackBar(
                      context,
                      'تم إلغاء فاتورة المشتريات وعكس تأثيراتها بنجاح',
                      type: AppSnackBarType.success,
                    );
                  }
                } catch (e) {
                  if (context.mounted) {
                    showAppSnackBar(
                      context,
                      'فشل إلغاء الفاتورة: $e',
                      type: AppSnackBarType.error,
                    );
                  }
                } finally {
                  _cancelInProgress = false;
                }
              },
              child: const Text('تأكيد الإلغاء'),
            ),
          ],
        );
      },
    );
  }
}
