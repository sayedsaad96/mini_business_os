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
import '../../../../core/documents/tcp_receipt_printer_service.dart';
import '../../../../core/documents/raster_esc_pos_receipt_builder.dart';
import 'thermal_printer_settings_dialog.dart';
import '../../../../core/files/export_destination.dart';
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
  bool _printingReceipt = false;
  bool _correctingPrice = false;
  int _notesVersion = 0;
  String? _loadedSettingsKey;
  String? _businessName;
  String? _branchName;
  String? _taxNumber;
  ModalRoute<dynamic>? _approvalRoute;

  Future<void> _ensureDocumentHeaderLoaded(SaleInvoice sale) async {
    final key = '${sale.merchantId}:${sale.branchId}';
    if (_loadedSettingsKey == key ||
        !getIt.isRegistered<SettingsRepository>()) {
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
    List<SalePayment> payments, {
    required DocumentLanguage language,
    required String fallbackBusinessName,
  }) {
    final service = getIt.isRegistered<BusinessDocumentService>()
        ? getIt<BusinessDocumentService>()
        : const BusinessDocumentService();
    return service.saleSnapshot(
      sale: sale,
      items: items,
      payments: payments,
      businessName: _businessName ?? fallbackBusinessName,
      branchName: _branchName,
      taxNumber: _taxNumber,
      language: language,
    );
  }

  Future<bool> _configurePrinter(TcpReceiptPrinterService printer) async {
    try {
      final initial = await printer.settings.load();
      if (!mounted) return false;
      return await showDialog<bool>(
            context: context,
            builder: (_) => ThermalPrinterSettingsDialog(
              settings: printer.settings,
              initial: initial,
            ),
          ) ??
          false;
    } catch (_) {
      if (mounted) {
        showAppSnackBar(
          context,
          context.tr(
            'تعذر تحميل إعدادات الطابعة.',
            'Could not load printer settings.',
          ),
          type: AppSnackBarType.error,
        );
      }
      return false;
    }
  }

  Future<void> _printThermalReceipt(
    SaleInvoice sale,
    List<SaleItem> items,
    List<SalePayment> payments,
  ) async {
    if (_printingReceipt) return;
    _printingReceipt = true;
    final strings = context.l10n;
    final docLanguage = strings.isEnglish
        ? DocumentLanguage.english
        : DocumentLanguage.arabic;
    final fallbackBusinessName = strings.tr(
      'محل التجارة الذكية',
      'Smart Trade Store',
    );
    try {
      final printer = getIt.isRegistered<ReceiptPrinterService>()
          ? getIt<ReceiptPrinterService>()
          : const TcpReceiptPrinterService();
      if (printer is TcpReceiptPrinterService &&
          await printer.settings.load() == null) {
        if (!await _configurePrinter(printer)) return;
      }
      if (!mounted) return;
      await _ensureDocumentHeaderLoaded(sale);
      final snapshot = _buildSnapshot(
        sale,
        items,
        payments,
        language: docLanguage,
        fallbackBusinessName: fallbackBusinessName,
      );
      final bytes = await const RasterEscPosReceiptBuilder().build(snapshot);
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
      showAppSnackBar(
        context,
        strings.tr('تعذرت الطباعة الحرارية: $e', 'Thermal printing failed: $e'),
        type: AppSnackBarType.error,
      );
    } finally {
      _printingReceipt = false;
    }
  }

  Future<void> _exportPdf(
    SaleInvoice sale,
    List<SaleItem> items,
    List<SalePayment> payments,
    DocumentPaperFormat format,
  ) async {
    final strings = context.l10n;
    final docLanguage = strings.isEnglish
        ? DocumentLanguage.english
        : DocumentLanguage.arabic;
    final fallbackBusinessName = strings.tr(
      'محل التجارة الذكية',
      'Smart Trade Store',
    );
    try {
      await _ensureDocumentHeaderLoaded(sale);
      final service = getIt.isRegistered<BusinessDocumentService>()
          ? getIt<BusinessDocumentService>()
          : const BusinessDocumentService();
      final destination = getIt.isRegistered<ExportDestination>()
          ? getIt<ExportDestination>()
          : const ExportDestination();
      final snapshot = _buildSnapshot(
        sale,
        items,
        payments,
        language: docLanguage,
        fallbackBusinessName: fallbackBusinessName,
      );
      final bytes = await service.buildPdf(
        snapshot,
        format: format,
        language: docLanguage,
      );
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
            ? strings.tr('تم حفظ ملف PDF بنجاح', 'PDF saved successfully')
            : strings.tr('تم تجهيز ملف PDF للمشاركة', 'PDF ready to share'),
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
            if (auth.activeSession?.id != sessionId &&
                route != null &&
                route.isActive) {
              route.navigator?.removeRoute(route);
            }
          }

          if (auth.activeSession?.id != sessionId) {
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => dismissIfSessionChanged(),
            );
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
            title: AppBarTitle(
              icon: AppIcons.sales,
              title: sale != null
                  ? context.tr(
                      'فاتورة رقم: ${sale.invoiceNumber}',
                      'Invoice #${sale.invoiceNumber}',
                    )
                  : context.tr('تفاصيل الفاتورة', 'Invoice Details'),
              tone: AppTone.success,
            ),
            actions: [
              if (sale != null)
                PopupMenuButton<String>(
                  key: const Key('sale-document-menu'),
                  tooltip: context.tr('الطباعة والتصدير', 'Print & Export'),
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
                    } else if (value == 'printer_settings') {
                      final printer =
                          getIt.isRegistered<ReceiptPrinterService>()
                          ? getIt<ReceiptPrinterService>()
                          : const TcpReceiptPrinterService();
                      if (printer is TcpReceiptPrinterService) {
                        _configurePrinter(printer);
                      }
                    } else if (value == 'thermal_print') {
                      _printThermalReceipt(
                        sale,
                        state.selectedSaleItems,
                        state.selectedSalePayments,
                      );
                    }
                  },
                  itemBuilder: (ctx) => [
                    PopupMenuItem(
                      value: 'pdf_a4',
                      child: Text(
                        ctx.tr('تصدير ومشاركة PDF A4', 'Export / Share PDF A4'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'pdf_80mm',
                      child: Text(
                        ctx.tr(
                          'تصدير ومشاركة إيصال PDF 80مم',
                          'Export / Share 80mm PDF Receipt',
                        ),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'printer_settings',
                      child: Text(ctx.tr('إعداد الطابعة', 'Printer settings')),
                    ),
                    PopupMenuItem(
                      value: 'thermal_print',
                      child: Text(ctx.tr('طباعة حرارية', 'Thermal Print')),
                    ),
                  ],
                ),
            ],
          ),
          body: AppSwitcher(
            child: state.status == SalesStatus.loading
                ? const LoadingView(
                    items: 6,
                    key: ValueKey('sale-detail-loading'),
                  )
                : sale == null
                ? KeyedSubtree(
                    key: const ValueKey('sale-detail-missing'),
                    child: EmptyStateView(
                      icon: AppIcons.sales,
                      title: context.tr(
                        'لم يتم العثور على الفاتورة',
                        'Invoice not found',
                      ),
                    ),
                  )
                : KeyedSubtree(
                    key: ValueKey('sale-detail-content-${sale.id}'),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: PageContainer(
                        maxWidth: 520,
                        child: StaggeredEntrance(
                          index: 0,
                          child: _buildThermalReceiptCard(
                            context,
                            sale,
                            state.selectedSaleItems,
                            state.selectedSalePayments,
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
    final dateStr = context.l10n.formatDateTime(sale.createdAt);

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
                        context.tr('فاتورة ملغاة', 'Voided Invoice'),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: semantic.danger,
                        ),
                      ),
                    ],
                  ),
                  if (sale.cancellationReason != null &&
                      sale.cancellationReason!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      context.tr(
                        'سبب الإلغاء: ${sale.cancellationReason}',
                        'Reason: ${sale.cancellationReason}',
                      ),
                      style: TextStyle(fontSize: 12, color: semantic.danger),
                    ),
                  ],
                  if (sale.cancelledAt != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      context.tr(
                        'تاريخ الإلغاء: ${context.l10n.formatDateTime(sale.cancelledAt!)}',
                        'Voided at: ${context.l10n.formatDateTime(sale.cancelledAt!)}',
                      ),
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
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: semantic.successContainer,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                  ),
                  child: Icon(
                    AppIcons.store,
                    size: 28,
                    color: semantic.success,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  _businessName ??
                      context.tr('محل التجارة الذكية', 'Smart Trade Store'),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                    color: semantic.textPrimary,
                  ),
                ),
                if (_branchName != null && _branchName!.isNotEmpty)
                  Text(
                    _branchName!,
                    style: TextStyle(
                      color: semantic.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                if (_taxNumber != null && _taxNumber!.isNotEmpty)
                  Text(
                    context.tr(
                      'الرقم الضريبي: $_taxNumber',
                      'Tax ID: $_taxNumber',
                    ),
                    style: TextStyle(
                      color: semantic.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                const SizedBox(height: 4),
                StatusPill(
                  label: context.tr(
                    'فاتورة بيع إلكترونية مبسطة',
                    'Simplified Sale Receipt',
                  ),
                  tone: AppTone.neutral,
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
              Text(
                context.tr('رقم الفاتورة:', 'Invoice No:'),
                style: TextStyle(color: semantic.textSecondary, fontSize: 13),
              ),
              Flexible(
                child: Text(
                  sale.invoiceNumber,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: semantic.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                context.tr('التاريخ والوقت:', 'Date & Time:'),
                style: TextStyle(color: semantic.textSecondary, fontSize: 13),
              ),
              Flexible(
                child: Text(
                  dateStr,
                  style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                context.tr('العميل:', 'Customer:'),
                style: TextStyle(color: semantic.textSecondary, fontSize: 13),
              ),
              Flexible(
                child: Text(
                  sale.customerIsWalkIn && context.isEnglish
                      ? 'Walk-in Customer'
                      : (sale.customerName ??
                            context.tr('عميل نقدي عام', 'Walk-in Customer')),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: semantic.textPrimary,
                  ),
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
              Expanded(
                flex: 5,
                child: Text(
                  context.tr('الصنف والوحدة', 'Item & Unit'),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                    color: semantic.textSecondary,
                  ),
                ),
              ),
              Expanded(
                flex: 2,
                child: Center(
                  child: Text(
                    context.tr('الكمية', 'Qty'),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: semantic.textSecondary,
                    ),
                  ),
                ),
              ),
              Expanded(
                flex: 3,
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(
                    context.tr('الإجمالي', 'Total'),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: semantic.textSecondary,
                    ),
                  ),
                ),
              ),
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
                        Text(
                          item.productName,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: semantic.textPrimary,
                          ),
                        ),
                        Text(
                          '${context.formatMoney(item.unitPrice)} × ${item.unitName}',
                          style: TextStyle(
                            color: semantic.textSecondary,
                            fontSize: 11,
                          ),
                        ),
                        if (item.unitPrice.isPositive && _canCorrectPrice(sale))
                          TextButton(
                            onPressed: () => _correctPrice(sale, item),
                            child: Text(
                              context.tr(
                                'تخفيض سعر الوحدة',
                                'Reduce Unit Price',
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Center(
                      child: Text(
                        item.quantity.toDouble().toStringAsFixed(
                          item.quantity.scale > 1 ? 2 : 0,
                        ),
                        style: TextStyle(
                          fontSize: 13,
                          color: semantic.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: Text(
                        context.formatMoney(item.totalPrice),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: semantic.textPrimary,
                        ),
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
              Text(
                context.tr('المجموع الفرعي:', 'Subtotal:'),
                style: TextStyle(color: semantic.textSecondary, fontSize: 13),
              ),
              Text(
                context.formatMoney(sale.subtotal),
                style: TextStyle(
                  fontSize: 13,
                  color: semantic.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          if (sale.discountAmount.isPositive) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  context.tr('الخصم الممنوح:', 'Discount:'),
                  style: TextStyle(color: semantic.danger, fontSize: 13),
                ),
                Text(
                  '- ${context.formatMoney(sale.discountAmount)}',
                  style: TextStyle(color: semantic.danger, fontSize: 13),
                ),
              ],
            ),
          ],
          if (sale.taxAmount.isPositive) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    context.tr('الضريبة', 'Tax'),
                    style: TextStyle(
                      color: semantic.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  context.formatMoney(sale.taxAmount),
                  style: TextStyle(
                    fontSize: 13,
                    color: semantic.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                context.tr('الصافي المطلوب:', 'Net Total:'),
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                  color: semantic.textPrimary,
                ),
              ),
              Text(
                context.formatMoney(sale.totalAmount),
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 19,
                  fontFeatures: AppTypography.tabularFigures,
                  color: semantic.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                (sale.customerBalanceCredit.isPositive ||
                            sale.priceRefundAmount.isPositive) &&
                        sale.paidAmount > sale.totalAmount
                    ? context.tr(
                        'المدفوع قبل التخفيض:',
                        'Paid before adjustment:',
                      )
                    : context.tr('المبلغ المدفوع:', 'Amount Paid:'),
                style: TextStyle(
                  color: semantic.success,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
              Text(
                context.formatMoney(sale.paidAmount),
                style: TextStyle(
                  color: semantic.success,
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                  fontFeatures: AppTypography.tabularFigures,
                ),
              ),
            ],
          ),
          if (sale.customerBalanceCredit.isPositive) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  context.tr(
                    'المضاف إلى حساب العميل:',
                    'Credited to customer account:',
                  ),
                  style: TextStyle(color: semantic.success, fontSize: 13),
                ),
                Text(
                  context.formatMoney(sale.customerBalanceCredit),
                  style: TextStyle(color: semantic.success, fontSize: 13),
                ),
              ],
            ),
          ],
          if (sale.priceRefundAmount.isPositive) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  context.tr(
                    'المسترد بعد تخفيض السعر:',
                    'Refunded after price adjustment:',
                  ),
                  style: TextStyle(color: semantic.success, fontSize: 13),
                ),
                Text(
                  context.formatMoney(sale.priceRefundAmount),
                  style: TextStyle(color: semantic.success, fontSize: 13),
                ),
              ],
            ),
          ],
          if (sale.remainingAmount.isPositive) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  context.tr('المتبقي بالآجل:', 'Balance Due:'),
                  style: TextStyle(
                    color: semantic.danger,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
                Text(
                  context.formatMoney(sale.remainingAmount),
                  style: TextStyle(
                    color: semantic.danger,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ],

          // Payment Methods Breakdown
          if (payments.isNotEmpty) ...[
            const SizedBox(height: 12),
            _buildDashedLine(),
            const SizedBox(height: 8),
            Text(
              context.tr('التحصيل عند إصدار الفاتورة', 'Payments at checkout'),
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 12,
                color: semantic.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            ...payments.map((p) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${p.paymentMethod.localizedName(context.isEnglish)} (${p.moneyAccountName ?? context.tr('الخزينة', 'Treasury')})',
                      style: TextStyle(
                        fontSize: 12,
                        color: semantic.textSecondary,
                      ),
                    ),
                    Text(
                      context.formatMoney(p.amount),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: semantic.textPrimary,
                      ),
                    ),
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
                Text(
                  context.tr(
                    'شكراً لزيارتكم ونسعد بخدمتكم دائماً',
                    'Thank you for your visit. We are always happy to serve you',
                  ),
                  style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                ),
                const SizedBox(height: 2),
                Text(
                  context.tr(
                    'البضاعة المباعة ترد وتستبدل خلال 14 يوماً وفق القانون',
                    'Goods may be returned or exchanged within 14 days per policy',
                  ),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: semantic.textSecondary,
                  ),
                ),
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
                  label: Text(
                    context.tr('طباعة إيصال حراري', 'Print Thermal Receipt'),
                  ),
                  onPressed: () => _printThermalReceipt(sale, items, payments),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                icon: const Icon(AppIcons.share, size: 18),
                label: Text(context.tr('تصدير PDF A4', 'PDF A4')),
                onPressed: () =>
                    _exportPdf(sale, items, payments, DocumentPaperFormat.a4),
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
                    label: Text(context.tr('إرجاع أصناف', 'Return Items')),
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
                    label: Text(context.tr('استبدال', 'Exchange')),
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
                context.tr('إلغاء الفاتورة بالكامل', 'Void Entire Invoice'),
                style: TextStyle(
                  color: semantic.danger,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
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
        final strings = dialogCtx.l10n;
        return AlertDialog(
          title: Text(
            strings.tr(
              'إلغاء الفاتورة #${sale.invoiceNumber}',
              'Void Invoice #${sale.invoiceNumber}',
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.tr(
                  'تنبيه: سيتم إلغاء الفاتورة بالكامل وعكس حركة المخزون واسترداد المبالغ المدفوعة تلقائياً وتسجيل قيد تدقيق. هذا الإجراء غير قابل للتراجع.',
                  'Warning: This will void the entire invoice, reverse stock movements, refund recorded payments automatically, and log an audit entry. This action cannot be undone.',
                ),
                style: TextStyle(fontSize: 13, color: semantic.danger),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: reasonController,
                decoration: InputDecoration(
                  labelText: strings.tr(
                    'سبب الإلغاء (مطلوب)',
                    'Void reason (required)',
                  ),
                  hintText: strings.tr(
                    'مثال: خطأ في الأصناف، إلغاء بأمر العميل...',
                    'e.g., Wrong items, cancelled by customer...',
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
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
                    strings.tr(
                      'يرجى إدخال سبب الإلغاء',
                      'Please enter a void reason',
                    ),
                    type: AppSnackBarType.error,
                  );
                  return;
                }
                _cancelInProgress = true;
                Navigator.pop(dialogCtx);
                try {
                  final returnRepo = getIt<ReturnRepository>();
                  Future<void> post([String? approvalId]) =>
                      returnRepo.cancelSaleInvoice(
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
                      strings.tr(
                        'تم إلغاء الفاتورة وعكس المخزون والمدفوعات بنجاح',
                        'Invoice voided and inventory and payments reversed successfully',
                      ),
                      type: AppSnackBarType.success,
                    );
                  }
                } catch (e) {
                  if (context.mounted) {
                    showAppSnackBar(
                      context,
                      strings.tr(
                        'فشل إلغاء الفاتورة: $e',
                        'Failed to void invoice: $e',
                      ),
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
