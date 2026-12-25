import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/documents/business_document_service.dart';
import '../../../../core/files/export_destination.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/state_views.dart';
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
  String? _loadedSettingsKey;
  String _businessName = 'محل التجارة الذكية';
  String? _branchName;
  String? _taxNumber;
  ModalRoute<dynamic>? _approvalRoute;

  Future<void> _ensureDocumentHeaderLoaded(SaleInvoice sale) async {
    final key = '${sale.merchantId}:${sale.branchId}';
    if (_loadedSettingsKey == key || !getIt.isRegistered<SettingsRepository>()) {
      return;
    }
    _loadedSettingsKey = key;
    try {
      final settings = await getIt<SettingsRepository>().getSettings(
        sale.merchantId,
        branchId: sale.branchId,
      );
      if (!mounted) return;
      setState(() {
        _businessName = settings.businessName;
        _branchName = settings.branchName;
        _taxNumber = settings.taxNumber;
      });
    } catch (_) {
      // Keep fallback header when settings are unavailable in limited views.
    }
  }

  BusinessDocumentSnapshot _buildSnapshot(
    SaleInvoice sale,
    List<SaleItem> items,
    List<SalePayment> payments,
  ) {
    final service = getIt.isRegistered<BusinessDocumentService>()
        ? getIt<BusinessDocumentService>()
        : const BusinessDocumentService();
    return service.saleSnapshot(
      sale: sale,
      items: items,
      payments: payments,
      businessName: _businessName,
      branchName: _branchName,
      taxNumber: _taxNumber,
    );
  }

  Future<void> _printThermalReceipt(
    SaleInvoice sale,
    List<SaleItem> items,
    List<SalePayment> payments,
  ) async {
    try {
      await _ensureDocumentHeaderLoaded(sale);
      final snapshot = _buildSnapshot(sale, items, payments);
      final bytes = const EscPosReceiptBuilder().build(snapshot);
      final printer = getIt.isRegistered<ReceiptPrinterService>()
          ? getIt<ReceiptPrinterService>()
          : const OfflineThermalPrinterService();
      final outcome = await printer.printReceipt(bytes);
      if (!mounted) return;
      final type = outcome.status == PrinterOutcomeStatus.printed
          ? AppSnackBarType.success
          : (outcome.status == PrinterOutcomeStatus.printerDisconnected
                ? AppSnackBarType.warning
                : AppSnackBarType.error);
      showAppSnackBar(context, outcome.message, type: type);
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, 'تعذرت الطباعة الحرارية: $e', type: AppSnackBarType.error);
    }
  }

  Future<void> _exportPdf(
    SaleInvoice sale,
    List<SaleItem> items,
    List<SalePayment> payments,
    DocumentPaperFormat format,
  ) async {
    try {
      await _ensureDocumentHeaderLoaded(sale);
      final service = getIt.isRegistered<BusinessDocumentService>()
          ? getIt<BusinessDocumentService>()
          : const BusinessDocumentService();
      final destination = getIt.isRegistered<ExportDestination>()
          ? getIt<ExportDestination>()
          : const ExportDestination();
      final snapshot = _buildSnapshot(sale, items, payments);
      final bytes = await service.buildPdf(snapshot, format: format);
      final suffix = format == DocumentPaperFormat.thermal80mm ? '80mm' : 'A4';
      final result = await destination.deliver(
        name: '${sale.invoiceNumber}-$suffix.pdf',
        mimeType: 'application/pdf',
        bytes: bytes,
      );
      if (!mounted || result == ExportResult.cancelled) return;
      showAppSnackBar(
        context,
        result == ExportResult.saved
            ? 'تم حفظ ملف PDF بنجاح'
            : 'تم تجهيز ملف PDF للمشاركة',
        type: AppSnackBarType.success,
      );
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, 'تعذر تصدير PDF: $e', type: AppSnackBarType.error);
    }
  }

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
        if (sale != null) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _ensureDocumentHeaderLoaded(sale),
          );
        }

        return Scaffold(
          appBar: AppBar(
            title: Text(
              sale != null ? 'فاتورة رقم: ${sale.invoiceNumber}' : 'تفاصيل الفاتورة',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            actions: [
              if (sale != null)
                PopupMenuButton<String>(
                  key: const Key('sale-document-menu'),
                  tooltip: 'الطباعة والتصدير',
                  icon: const Icon(AppIcons.print),
                  onSelected: (value) {
                    if (value == 'pdf_a4') {
                      _exportPdf(
                        sale,
                        state.selectedSaleItems,
                        state.selectedSalePayments,
                        DocumentPaperFormat.a4,
                      );
                    } else if (value == 'pdf_80mm') {
                      _exportPdf(
                        sale,
                        state.selectedSaleItems,
                        state.selectedSalePayments,
                        DocumentPaperFormat.thermal80mm,
                      );
                    } else if (value == 'thermal_print') {
                      _printThermalReceipt(
                        sale,
                        state.selectedSaleItems,
                        state.selectedSalePayments,
                      );
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'pdf_a4',
                      child: Text('تصدير/مشاركة PDF (A4)'),
                    ),
                    PopupMenuItem(
                      value: 'pdf_80mm',
                      child: Text('تصدير/مشاركة إيصال PDF (80mm)'),
                    ),
                    PopupMenuItem(
                      value: 'thermal_print',
                      child: Text('طباعة حرارية (ESC/POS)'),
                    ),
                  ],
                ),
            ],
          ),
          body: AppSwitcher(
            child: state.status == SalesStatus.loading
                ? const LoadingView(items: 6, key: ValueKey('sale-detail-loading'))
                : sale == null
                    ? const KeyedSubtree(
                        key: ValueKey('sale-detail-missing'),
                        child: EmptyStateView(
                          icon: AppIcons.sales,
                          title: 'لم يتم العثور على الفاتورة',
                        ),
                      )
                    : KeyedSubtree(
                        key: ValueKey('sale-detail-content-${sale.id}'),
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 480),
                              child: StaggeredEntrance(
                                index: 0,
                                child: _buildThermalReceiptCard(context, sale, state.selectedSaleItems, state.selectedSalePayments),
                              ),
                            ),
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
    final semantic = AppSemanticColors.of(context);
    final dateStr = DateFormat('yyyy/MM/dd - hh:mm a').format(sale.createdAt);

    return AppCard(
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
                color: semantic.dangerContainer,
                borderRadius: BorderRadius.circular(8),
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
                        'فاتورة ملغاة (VOIDED)',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: semantic.danger),
                      ),
                    ],
                  ),
                  if (sale.cancellationReason != null && sale.cancellationReason!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'سبب الإلغاء: ${sale.cancellationReason}',
                      style: TextStyle(fontSize: 12, color: semantic.danger),
                    ),
                  ],
                  if (sale.cancelledAt != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      'تاريخ الإلغاء: ${DateFormat('yyyy/MM/dd - hh:mm a').format(sale.cancelledAt!)}',
                      style: TextStyle(fontSize: 11, color: semantic.danger),
                    ),
                  ],
                ],
              ),
            ),
          ],

          // Store & Receipt Header
          Center(
            child: Column(
              children: [
                Icon(AppIcons.store, size: 40, color: semantic.textPrimary),
                const SizedBox(height: 6),
                Text(
                  _businessName,
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: semantic.textPrimary),
                ),
                if (_branchName != null && _branchName!.isNotEmpty)
                  Text(
                    _branchName!,
                    style: TextStyle(color: semantic.textSecondary, fontSize: 12),
                  ),
                if (_taxNumber != null && _taxNumber!.isNotEmpty)
                  Text(
                    'الرقم الضريبي: $_taxNumber',
                    style: TextStyle(color: semantic.textSecondary, fontSize: 11),
                  ),
                Text(
                  'فاتورة بيع إلكترونية مبسطة',
                  style: TextStyle(color: semantic.textSecondary, fontSize: 13),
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
              Text('رقم الفاتورة:', style: TextStyle(color: semantic.textSecondary, fontSize: 13)),
              Flexible(child: Text(sale.invoiceNumber, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: semantic.textPrimary))),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('التاريخ والوقت:', style: TextStyle(color: semantic.textSecondary, fontSize: 13)),
              Flexible(child: Text(dateStr, style: TextStyle(fontSize: 12, color: semantic.textSecondary))),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('العميل:', style: TextStyle(color: semantic.textSecondary, fontSize: 13)),
              Flexible(
                child: Text(
                  sale.customerName ?? 'عميل نقدي عام',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: semantic.textPrimary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildDashedLine(),
          const SizedBox(height: 10),

          // Line Items Table
          Row(
            children: [
              Expanded(flex: 5, child: Text('الصنف والوحدة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: semantic.textSecondary))),
              Expanded(flex: 2, child: Center(child: Text('الكمية', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: semantic.textSecondary)))),
              Expanded(flex: 3, child: Align(alignment: AlignmentDirectional.centerEnd, child: Text('الإجمالي', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: semantic.textSecondary)))),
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
                        Text(item.productName, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: semantic.textPrimary)),
                        Text('${item.unitPrice.formatArabic()} × ${item.unitName}', style: TextStyle(color: semantic.textSecondary, fontSize: 11)),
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
                        style: TextStyle(fontSize: 13, color: semantic.textPrimary),
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: Text(
                        item.totalPrice.formatArabic(),
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: semantic.textPrimary),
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
              Text('المجموع الفرعي:', style: TextStyle(color: semantic.textSecondary, fontSize: 13)),
              Text(sale.subtotal.formatArabic(), style: TextStyle(fontSize: 13, color: semantic.textPrimary, fontWeight: FontWeight.w700)),
            ],
          ),
          if (sale.discountAmount.isPositive) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('الخصم الممنوح:', style: TextStyle(color: semantic.danger, fontSize: 13)),
                Text('- ${sale.discountAmount.formatArabic()}', style: TextStyle(color: semantic.danger, fontSize: 13)),
              ],
            ),
          ],
          if (sale.taxAmount.isPositive) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(child: Text('الضريبة', style: TextStyle(color: semantic.textSecondary, fontSize: 13))),
                const SizedBox(width: 8),
                Text(sale.taxAmount.formatArabic(), style: TextStyle(fontSize: 13, color: semantic.textPrimary, fontWeight: FontWeight.w700)),
              ],
            ),
          ],
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('الصافي المطلوب:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: semantic.textPrimary)),
              Text(
                sale.totalAmount.formatArabic(),
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: semantic.textPrimary),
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
                style: TextStyle(color: semantic.success, fontWeight: FontWeight.bold, fontSize: 14),
              ),
              Text(sale.paidAmount.formatArabic(), style: TextStyle(color: semantic.success, fontWeight: FontWeight.bold, fontSize: 14)),
            ],
          ),
          if (sale.customerBalanceCredit.isPositive) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('المضاف إلى حساب العميل:', style: TextStyle(color: semantic.success, fontSize: 13)),
                Text(sale.customerBalanceCredit.formatArabic(), style: TextStyle(color: semantic.success, fontSize: 13)),
              ],
            ),
          ],
          if (sale.priceRefundAmount.isPositive) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('المسترد بعد تخفيض السعر:', style: TextStyle(color: semantic.success, fontSize: 13)),
                Text(sale.priceRefundAmount.formatArabic(), style: TextStyle(color: semantic.success, fontSize: 13)),
              ],
            ),
          ],
          if (sale.remainingAmount.isPositive) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('المتبقي بالآجل:', style: TextStyle(color: semantic.danger, fontWeight: FontWeight.bold, fontSize: 14)),
                Text(sale.remainingAmount.formatArabic(), style: TextStyle(color: semantic.danger, fontWeight: FontWeight.bold, fontSize: 14)),
              ],
            ),
          ],

          // Payment Methods Breakdown
          if (payments.isNotEmpty) ...[
            const SizedBox(height: 12),
            _buildDashedLine(),
            const SizedBox(height: 8),
            Text('التحصيل عند إصدار الفاتورة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: semantic.textSecondary)),
            const SizedBox(height: 4),
            ...payments.map((p) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${p.paymentMethod.arabicName} (${p.moneyAccountName ?? 'الخزينة'})',
                      style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                    ),
                    Text(p.amount.formatArabic(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: semantic.textPrimary)),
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
          Center(
            child: Column(
              children: [
                Text('شكراً لزيارتكم ونسعد بخدمتكم دائماً', style: TextStyle(fontSize: 12, color: semantic.textSecondary)),
                const SizedBox(height: 2),
                Text('البضاعة المباعة ترد وتستبدل خلال 14 يوماً وفق القانون', style: TextStyle(fontSize: 10, color: semantic.textFaint)),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Bottom Actions
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  icon: const Icon(AppIcons.print),
                  label: const Text('طباعة إيصال حراري'),
                  onPressed: () => _printThermalReceipt(sale, items, payments),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                icon: const Icon(AppIcons.share, size: 18),
                label: const Text('PDF A4'),
                onPressed: () => _exportPdf(
                  sale,
                  items,
                  payments,
                  DocumentPaperFormat.a4,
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
                    icon: const Icon(AppIcons.returns, size: 18),
                    label: const Text('إرجاع أصناف'),
                    style: OutlinedButton.styleFrom(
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
                    icon: const Icon(AppIcons.exchange, size: 18),
                    label: const Text('استبدال'),
                    style: OutlinedButton.styleFrom(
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
              icon: Icon(AppIcons.blocked, color: semantic.danger, size: 18),
              label: Text(
                'إلغاء الفاتورة بالكامل (Void)',
                style: TextStyle(color: semantic.danger, fontWeight: FontWeight.bold, fontSize: 13),
              ),
              onPressed: () => _confirmCancelSale(context, sale),
            ),
          ],
        ],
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
        final semantic = AppSemanticColors.of(dialogCtx);
        return AlertDialog(
          title: Text('إلغاء الفاتورة #${sale.invoiceNumber}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'تنبيه: سيتم إلغاء الفاتورة بالكامل وعكس حركة المخزون واسترداد المبالغ المدفوعة تلقائياً وتسجيل قيد تدقيق. هذا الإجراء غير قابل للتراجع.',
                style: TextStyle(fontSize: 13, color: semantic.danger),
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
                    showAppSnackBar(
                      context,
                      'تم إلغاء الفاتورة وعكس المخزون والمدفوعات بنجاح',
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

  Widget _buildDashedLine() {
    final semantic = AppSemanticColors.of(context);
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
            return SizedBox(
              width: dashWidth,
              height: dashHeight,
              child: DecoratedBox(
                decoration: BoxDecoration(color: semantic.textFaint),
              ),
            );
          }),
        );
      },
    );
  }
}
