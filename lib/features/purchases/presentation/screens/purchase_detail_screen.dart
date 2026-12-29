import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/documents/business_document_service.dart';
import '../../../../core/files/export_destination.dart';
import '../../../../core/money/money.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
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
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted) return false;
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    final isEscape = event.logicalKey == LogicalKeyboardKey.escape;
    final isAltLeft =
        event.logicalKey == LogicalKeyboardKey.arrowLeft &&
        HardwareKeyboard.instance.isAltPressed;
    if (!isEscape && !isAltLeft) return false;
    _goBackOrPurchases(context);
    return true;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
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
    final strings = context.l10n;
    final docLanguage = strings.isEnglish
        ? DocumentLanguage.english
        : DocumentLanguage.arabic;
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
        language: docLanguage,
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
            ? strings.tr(
                'تم حفظ فاتورة المشتريات PDF بنجاح',
                'Purchase invoice PDF saved successfully',
              )
            : strings.tr(
                'تم تجهيز ملف PDF للمشاركة',
                'PDF ready to share',
              ),
        type: AppSnackBarType.success,
      );
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        strings.tr('تعذر تصدير PDF: $e', 'Failed to export PDF: $e'),
        type: AppSnackBarType.error,
      );
    }
  }

  void _goBackOrPurchases(BuildContext context) {
    if (Navigator.of(context).canPop()) {
      context.pop();
    } else {
      context.go('/purchases');
    }
  }

  Widget _buildPurchase() {
    return BlocBuilder<PurchasesCubit, PurchasesState>(
      builder: (context, state) {
        final purchase = state.selectedPurchase;
        final canPop = Navigator.of(context).canPop();
        return Scaffold(
          appBar: AppBar(
            leading: canPop
                ? null
                : IconButton(
                    key: const Key('purchase-detail-back-button'),
                    tooltip: context.tr(
                      'العودة للمشتريات',
                      'Back to Purchases',
                    ),
                    icon: const Icon(AppIcons.purchases),
                    onPressed: () => context.go('/purchases'),
                  ),
            title: AppBarTitle(
              icon: AppIcons.purchases,
              title: context.tr(
                'تفاصيل فاتورة المشتريات',
                'Purchase Invoice Details',
              ),
              tone: AppTone.info,
            ),
            actions: [
              if (purchase != null)
                IconButton(
                  key: const Key('purchase-export-pdf-button'),
                  tooltip: context.tr(
                    'تصدير ومشاركة PDF A4',
                    'Export / Share PDF A4',
                  ),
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
                ? const LoadingView(
                    items: 6,
                    key: ValueKey('purchase-detail-loading'),
                  )
                : purchase == null
                ? KeyedSubtree(
                    key: const ValueKey('purchase-detail-missing'),
                    child: EmptyStateView(
                      icon: AppIcons.cheques,
                      title: context.tr(
                        'لم يتم العثور على الفاتورة',
                        'Invoice not found',
                      ),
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
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: PageContainer(
        maxWidth: 960,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (purchase.status == PurchaseStatus.cancelled)
              StaggeredEntrance(index: 0, child: _buildCancellationBanner(purchase)),
            StaggeredEntrance(index: 0, child: _buildHeaderCard(purchase)),
            const SizedBox(height: 16),
            StaggeredEntrance(
              index: 1,
              child: AppCard(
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
      ),
    );
  }

  Widget _buildHeaderCard(PurchaseInvoice purchase) {
    final semantic = AppSemanticColors.of(context);
    final dateStr = context.l10n.formatDateTime(purchase.createdAt);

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
      case PurchasePaymentStatus.settledByReturn:
        statusTone = AppTone.info;
        break;
    }

    return AppCard(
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
                      purchase.displayReference,
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: semantic.info),
                    ),
                    if (purchase.hasTechnicalReference) ...[
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              context.tr(
                                'المعرف الفني: ${purchase.invoiceNumber}',
                                'Technical ID: ${purchase.invoiceNumber}',
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: semantic.textSecondary,
                              ),
                            ),
                          ),
                          IconButton(
                            key: const Key('copy-purchase-technical-id'),
                            tooltip: context.tr(
                              'نسخ المعرف الفني',
                              'Copy technical ID',
                            ),
                            visualDensity: VisualDensity.compact,
                            iconSize: 15,
                            padding: const EdgeInsets.all(4),
                            constraints: const BoxConstraints(),
                            icon: const Icon(Icons.copy_outlined),
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: purchase.invoiceNumber),
                              );
                              showAppSnackBar(
                                context,
                                context.tr(
                                  'تم نسخ المعرف الفني',
                                  'Technical ID copied',
                                ),
                                type: AppSnackBarType.success,
                              );
                            },
                          ),
                        ],
                      ),
                    ],
                    if (purchase.supplierInvoiceNumber != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        context.tr(
                          'فاتورة المورد: ${purchase.supplierInvoiceNumber}',
                          'Supplier invoice: ${purchase.supplierInvoiceNumber}',
                        ),
                        style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                      ),
                    ],
                  ],
                ),
              ),
              StatusPill(label: purchase.paymentStatus.localizedName(context.isEnglish), tone: statusTone, showDot: true),
            ],
          ),
          const Divider(height: 24),
          _buildDetailRow(context.tr('المورد:', 'Supplier:'), purchase.supplierName ?? context.tr('غير محدد', 'Not specified')),
          const SizedBox(height: 6),
          _buildDetailRow(context.tr('تاريخ الفاتورة:', 'Invoice Date:'), dateStr),
          const SizedBox(height: 6),
          _buildDetailRow(context.tr('شروط السداد:', 'Payment Terms:'), purchase.paymentTerms.localizedName(context.isEnglish)),
          if (purchase.dueDate != null) ...[
            const SizedBox(height: 6),
            _buildDetailRow(context.tr('تاريخ الاستحقاق:', 'Due Date:'), context.l10n.formatDate(purchase.dueDate!)),
          ],
        ],
      ),
    );
  }

  Widget _buildItemsCard(PurchaseInvoice purchase, List<PurchaseItem> items) {
    final semantic = AppSemanticColors.of(context);
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.tr(
              'الأصناف المستلمة وتحديث متوسط التكلفة (${items.length})',
              'Received Items & Average Cost Impact (${items.length})',
            ),
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
          ),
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
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: semantic.textPrimary),
                        ),
                      ),
                      Text(
                        context.formatMoney(item.totalCost),
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                          fontFeatures: AppTypography.tabularFigures,
                          color: semantic.info,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${item.quantity.toDouble()} ${item.unitName} × ${context.formatMoney(item.unitCost)}',
                    style: TextStyle(
                      fontSize: 12,
                      fontFeatures: AppTypography.tabularFigures,
                      color: semantic.textSecondary,
                    ),
                  ),
                  if (item.unitCost.isPositive && _canCorrectPrice(purchase))
                    TextButton(
                      onPressed: () => _correctPrice(purchase, item),
                      child: Text(context.tr('تخفيض سعر الوحدة', 'Reduce Unit Price')),
                    ),
                  if (item.baseUnitMultiplier > 1) ...[
                    const SizedBox(height: 2),
                    Text(
                      context.tr(
                        'إجمالي الداخل للمخزن: ${item.totalBaseQuantity.toDouble()} وحدة أساسية',
                        'Total stock received: ${item.totalBaseQuantity.toDouble()} base units',
                      ),
                      style: TextStyle(fontSize: 11, color: semantic.info),
                    ),
                  ],
                  const SizedBox(height: 6),
                  // MWA Cost Impact Badge
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: semantic.innerTile,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(AppIcons.autoGraph, size: 14, color: semantic.textSecondary),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            context.tr(
                              'متوسط التكلفة عند الاستلام: ${context.formatMoney(item.previousAverageCost)} ➔ ${context.formatMoney(item.newAverageCost)}',
                              'Average cost on receipt: ${context.formatMoney(item.previousAverageCost)} ➔ ${context.formatMoney(item.newAverageCost)}',
                            ),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              fontFeatures: AppTypography.tabularFigures,
                              color: semantic.textPrimary,
                            ),
                          ),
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
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.tr('الملخص المالي', 'Financial Summary'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          const SizedBox(height: 12),
          _buildDetailRow(context.tr('إجمالي الأصناف:', 'Items subtotal:'), context.formatMoney(purchase.subtotal)),
          if (purchase.discountAmount > Money.zero()) ...[
            const SizedBox(height: 6),
            _buildDetailRow(context.tr('الخصم:', 'Discount:'), '- ${context.formatMoney(purchase.discountAmount)}', valueColor: semantic.danger),
          ],
          if (purchase.taxAmount > Money.zero()) ...[
            const SizedBox(height: 6),
            _buildDetailRow(context.tr('الضريبة:', 'Tax:'), '+ ${context.formatMoney(purchase.taxAmount)}'),
          ],
          const Divider(height: 20),
          _buildDetailRow(context.tr('الصافي الإجمالي:', 'Net Total:'), context.formatMoney(purchase.totalAmount), isBold: true, valueColor: semantic.info),
          const SizedBox(height: 6),
          _buildDetailRow(
            (purchase.supplierBalanceCredit.isPositive ||
                    purchase.priceRefundAmount.isPositive) &&
                    purchase.paidAmount > purchase.totalAmount
                ? context.tr('المدفوع قبل التخفيض:', 'Paid before adjustment:')
                : context.tr('المدفوع:', 'Paid:'),
            context.formatMoney(purchase.paidAmount),
            valueColor: semantic.success,
          ),
          if (purchase.returnedCreditAmount.isPositive) ...[
            const SizedBox(height: 6),
            _buildDetailRow(
              context.tr('مسوّى بالمرتجع:', 'Returned / Credited:'),
              context.formatMoney(purchase.returnedCreditAmount),
              valueColor: semantic.info,
            ),
          ],
          if (purchase.supplierBalanceCredit.isPositive) ...[
            const SizedBox(height: 6),
            _buildDetailRow(
              context.tr('المضاف إلى حساب المورد:', 'Credited to supplier account:'),
              context.formatMoney(purchase.supplierBalanceCredit),
            ),
          ],
          if (purchase.priceRefundAmount.isPositive) ...[
            const SizedBox(height: 6),
            _buildDetailRow(
              context.tr('المسترد من المورد:', 'Refunded by supplier:'),
              context.formatMoney(purchase.priceRefundAmount),
            ),
          ],
          const SizedBox(height: 6),
          _buildDetailRow(
            context.tr('المتبقي (آجل للمورد):', 'Remaining (Supplier Due):'),
            context.formatMoney(purchase.remainingAmount),
            isBold: true,
            valueColor: purchase.remainingAmount > Money.zero() ? semantic.danger : semantic.textSecondary,
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentsCard(List<PurchasePayment> payments) {
    final semantic = AppSemanticColors.of(context);
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.tr(
              'مدفوعات إصدار الفاتورة (${payments.length})',
              'Invoice Issue Payments (${payments.length})',
            ),
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
          ),
          const SizedBox(height: 12),
          if (payments.isEmpty)
            Text(
              context.tr('لم تُسجّل دفعات عند إصدار الفاتورة', 'No payments were recorded when this invoice was issued'),
              style: TextStyle(color: semantic.textSecondary, fontSize: 13),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: payments.length,
              separatorBuilder: (_, _) => const Divider(height: 12),
              itemBuilder: (context, index) {
                final p = payments[index];
                final payDate = context.l10n.formatDateTime(p.createdAt);
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p.moneyAccountName ?? context.tr('الخزينة', 'Treasury'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: semantic.textPrimary)),
                          Text('${p.paymentMethod.localizedName(context.isEnglish)} • $payDate', style: TextStyle(fontSize: 11, color: semantic.textSecondary)),
                        ],
                      ),
                    ),
                    Text(
                      context.formatMoney(p.amount),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        fontFeatures: AppTypography.tabularFigures,
                        color: semantic.success,
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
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
                context.tr('فاتورة مشتريات ملغاة', 'Voided Purchase Invoice'),
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: semantic.danger),
              ),
            ],
          ),
          if (purchase.cancellationReason != null && purchase.cancellationReason!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              context.tr(
                'سبب الإلغاء: ${purchase.cancellationReason}',
                'Reason: ${purchase.cancellationReason}',
              ),
              style: TextStyle(fontSize: 12, color: semantic.danger),
            ),
          ],
          if (purchase.cancelledAt != null) ...[
            const SizedBox(height: 2),
            Text(
              context.tr(
                'تاريخ الإلغاء: ${context.l10n.formatDateTime(purchase.cancelledAt!)}',
                'Voided at: ${context.l10n.formatDateTime(purchase.cancelledAt!)}',
              ),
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
                label: Text(context.tr('إرجاع للمورد (مرتجع مشتريات)', 'Return to Supplier')),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                onPressed: () async {
                  final returned = await context.push<bool>(
                    '/returns/new?purchaseId=${purchase.id}',
                  );
                  if (!context.mounted) return;
                  if (returned == true) {
                    setState(() => _notesVersion++);
                  }
                  await context
                      .read<PurchasesCubit>()
                      .loadPurchaseDetails(purchaseId);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextButton.icon(
          icon: Icon(AppIcons.blocked, color: semantic.danger, size: 18),
          label: Text(
            context.tr('إلغاء الفاتورة بالكامل', 'Void Entire Invoice'),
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
        final strings = dialogCtx.l10n;
        return AlertDialog(
          title: Text(
            strings.tr(
              'إلغاء فاتورة المشتريات #${purchase.invoiceNumber}',
              'Void Purchase Invoice #${purchase.invoiceNumber}',
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.tr(
                  'تنبيه: سيؤدي إلغاء الفاتورة إلى خصم الكميات الموردة من المخزون، وعكس المدفوعات النقدية المسجلة، وتعديل مستحقات المورد، وتسجيل قيد تدقيق. هذا الإجراء غير قابل للتراجع.',
                  'Warning: Voiding this invoice deducts received quantities from inventory, reverses recorded cash payments, adjusts supplier dues, and logs an audit entry. This action cannot be undone.',
                ),
                style: TextStyle(fontSize: 13, color: semantic.danger),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: reasonController,
                decoration: InputDecoration(
                  labelText: strings.tr('سبب الإلغاء (مطلوب)', 'Void reason (required)'),
                  hintText: strings.tr(
                    'مثال: خطأ في استلام البضاعة، إلغاء أمر التوريد...',
                    'e.g., Receiving error, cancelled supply order...',
                  ),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                ),
                maxLines: 2,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: Text(strings.tr('تراجع', 'Back')),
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
                  showAppSnackBar(
                    context,
                    strings.tr('يرجى إدخال سبب الإلغاء', 'Please enter a void reason'),
                    type: AppSnackBarType.error,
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
                    showAppSnackBar(
                      context,
                      strings.tr(
                        'تم إلغاء فاتورة المشتريات وعكس تأثيراتها بنجاح',
                        'Purchase invoice voided and its effects reversed successfully',
                      ),
                      type: AppSnackBarType.success,
                    );
                  }
                } catch (e) {
                  if (context.mounted) {
                    showAppSnackBar(
                      context,
                      strings.tr('فشل إلغاء الفاتورة: $e', 'Failed to void invoice: $e'),
                      type: AppSnackBarType.error,
                    );
                  }
                } finally {
                  _cancelInProgress = false;
                }
              },
              child: Text(strings.tr('تأكيد الإلغاء', 'Confirm Void')),
            ),
          ],
        );
      },
    );
  }
}
