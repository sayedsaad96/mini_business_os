import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/documents/business_document_service.dart';
import '../../../../core/files/export_destination.dart';
import '../../../../core/money/currency.dart';
import '../../../../core/money/money.dart';
import '../../../../core/money/money_input.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/quantity_input.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../auth/domain/services/staff_access_authorizer.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../../products/domain/models/product.dart';
import '../../../products/domain/repositories/product_repository.dart';
import '../../../purchases/domain/models/purchase_prefill.dart';
import '../../../purchases/presentation/screens/purchase_form_screen.dart';
import '../../../settings/domain/repositories/settings_repository.dart';
import '../../domain/models/bill_of_material.dart';
import '../../domain/models/work_order.dart';
import '../../domain/repositories/bom_repository.dart';
import '../../domain/repositories/work_order_repository.dart';

class WorkOrderDetailScreen extends StatefulWidget {
  const WorkOrderDetailScreen({
    super.key,
    required this.orderId,
    this.exportDestination = const ExportDestination(),
  });

  final String orderId;
  final ExportDestination exportDestination;

  @override
  State<WorkOrderDetailScreen> createState() => _WorkOrderDetailScreenState();
}

class _WorkOrderDetailScreenState extends State<WorkOrderDetailScreen> {
  String? _merchantId;
  String? _branchId;
  String? _businessName;
  String? _branchName;
  Currency _currency = Currency.egp;
  WorkOrder? _order;
  BomCostEstimate? _bomEstimate;
  List<Product> _products = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  bool get _canManage =>
      _branchId != null &&
      getIt<StaffAccessAuthorizer>().canAccess(
        AppCapability.manageManufacturing,
        branchId: _branchId,
      );

  bool get _canCreatePurchase =>
      _branchId != null &&
      getIt<StaffAccessAuthorizer>().canAccess(
        AppCapability.createPurchase,
        branchId: _branchId,
      );

  Future<void> _orderShortages(WorkOrder order) async {
    final lines = order.materials
        .where((m) => m.shortageQuantity.isPositive)
        .map(
          (m) => PurchasePrefillLine(
            productId: m.materialProductId,
            quantity: m.shortageQuantity,
            unitCost: m.unitCostSnapshot.isPositive ? m.unitCostSnapshot : null,
          ),
        )
        .toList();
    if (lines.isEmpty) return;
    final prefill = PurchasePrefillRequest(
      notes: context.tr(
        'توريد نواقص خامات أمر التشغيل ${order.orderNumber}',
        'Missing materials for work order ${order.orderNumber}',
      ),
      lines: lines,
    );
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      await context.push('/purchases/new', extra: prefill);
    } else {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PurchaseFormScreen(prefill: prefill),
        ),
      );
    }
    if (mounted) await _load();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final actRepo = getIt<ActivationRepository>();
      final merchant = await actRepo.getActiveMerchant();
      final branch = await actRepo.getActiveBranch();
      if (merchant == null || branch == null) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = context.tr(
            'يجب تفعيل الفرع أولاً',
            'Please activate a branch first',
          );
        });
        return;
      }
      _merchantId = merchant.id;
      _branchId = branch.id;
      _currency = Currency.fromCode(merchant.currency);
      var businessName = merchant.businessName;
      if (getIt.isRegistered<SettingsRepository>()) {
        try {
          final settings = await getIt<SettingsRepository>().getSettings(
            merchant.id,
            branchId: branch.id,
          );
          if (settings.businessName.trim().isNotEmpty) {
            businessName = settings.businessName.trim();
          }
        } catch (_) {}
      }
      _businessName = businessName;
      _branchName = branch.name;

      final order = await getIt<WorkOrderRepository>().getWorkOrderById(
        widget.orderId,
        merchantId: merchant.id,
        branchId: branch.id,
      );
      BomCostEstimate? bomEstimate;
      if (order?.bomId != null && getIt.isRegistered<BomRepository>()) {
        try {
          bomEstimate = await getIt<BomRepository>().estimateBomCost(
            order!.bomId!,
            merchantId: merchant.id,
            branchId: branch.id,
          );
        } catch (_) {
          bomEstimate = null;
        }
      }
      final products = (await getIt<ProductRepository>().getProducts(
        merchantId: merchant.id,
        branchId: branch.id,
      )).where((p) => p.isActive && p.trackStock).toList();
      if (!mounted) return;
      setState(() {
        _order = order;
        _bomEstimate = bomEstimate;
        _products = products;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _runAction(Future<WorkOrder> Function() action, String okMsg) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final updated = await action();
      if (!mounted) return;
      setState(() {
        _order = updated;
        _busy = false;
      });
      showAppSnackBar(context, okMsg, type: AppSnackBarType.success);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showAppSnackBar(
        context,
        e is StateError
            ? e.message
            : e is ArgumentError
            ? (e.message?.toString() ?? e.toString())
            : e.toString(),
        type: AppSnackBarType.error,
      );
    }
  }

  Future<void> _showAddCostDialog() async {
    final order = _order;
    if (order == null) return;
    var type = WorkOrderCostType.labor;
    final descController = TextEditingController();
    final amountController = TextEditingController();
    final symbol = _currency.localizedSymbol(context.isEnglish);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => _OwnedControllers(
        controllers: [descController, amountController],
        child: StatefulBuilder(
          builder: (dialogCtx, setDialogState) => AlertDialog(
          title: Text(
            context.tr('إضافة تكلفة صناعية', 'Add Manufacturing Cost'),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<WorkOrderCostType>(
                  key: const Key('wo-cost-type-dropdown'),
                  initialValue: type,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.tr('نوع التكلفة', 'Cost Type'),
                  ),
                  items: WorkOrderCostType.values
                      .map(
                        (t) => DropdownMenuItem(
                          value: t,
                          child: Text(t.localizedName(context.isEnglish)),
                        ),
                      )
                      .toList(),
                  onChanged: (next) {
                    if (next != null) setDialogState(() => type = next);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('wo-cost-desc-field'),
                  controller: descController,
                  decoration: InputDecoration(
                    labelText: context.tr('الوصف *', 'Description *'),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('wo-cost-amount-field'),
                  controller: amountController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: context.tr(
                      'المبلغ ($symbol) *',
                      'Amount ($symbol) *',
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx, false),
              child: Text(context.tr('إلغاء', 'Cancel')),
            ),
            FilledButton(
              key: const Key('wo-cost-save-button'),
              onPressed: () => Navigator.pop(dialogCtx, true),
              child: Text(context.tr('إضافة', 'Add')),
            ),
          ],
        ),
        ),
      ),
    );

    final desc = descController.text.trim();
    final amountText = amountController.text.trim();
    if (confirmed != true || !mounted) return;

    try {
      final amount = parseOptionalNonNegativeMoney(
        amountText,
        currency: _currency,
      );
      if (amount == null || !amount.isPositive) {
        throw ArgumentError(
          context.tr(
            'قيمة التكلفة يجب أن تكون أكبر من صفر',
            'Cost amount must be greater than zero',
          ),
        );
      }
      await _runAction(
        () => getIt<WorkOrderRepository>().addCost(
          orderId: order.id,
          merchantId: _merchantId!,
          branchId: _branchId!,
          costType: type,
          description: desc,
          amount: amount,
          createdByUserId: getIt<StaffAuthService>().activeSession?.userId,
        ),
        context.tr('تمت إضافة التكلفة', 'Cost added'),
      );
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        e is ArgumentError ? (e.message?.toString() ?? e.toString()) : e.toString(),
        type: AppSnackBarType.warning,
      );
    }
  }

  Future<void> _showMaterialAdjustDialog({required bool isReturn}) async {
    final order = _order;
    if (order == null) return;
    final candidates = isReturn
        ? order.materials
              .where((m) => m.netIssuedQuantity.isPositive)
              .map(
                (m) => (
                  id: m.materialProductId,
                  name: m.materialProductName ?? m.materialProductId,
                  unit: m.unitSymbol ?? '',
                  scale: m.issuedQuantity.scale,
                ),
              )
              .toList()
        : _products
              .where((p) => p.id != order.outputProductId)
              .map(
                (p) => (
                  id: p.id,
                  name: p.name,
                  unit: p.baseUnit.symbol,
                  scale: p.baseUnit.scale,
                ),
              )
              .toList();
    if (candidates.isEmpty) return;

    var selected = candidates.first;
    final qtyController = TextEditingController(text: '1');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => _OwnedControllers(
        controllers: [qtyController],
        child: StatefulBuilder(
          builder: (dialogCtx, setDialogState) => AlertDialog(
          title: Text(
            isReturn
                ? context.tr('رد فائض خامات', 'Return Excess Material')
                : context.tr('صرف خامات إضافية', 'Issue Additional Material'),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: selected.id,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: context.tr('الخامة', 'Material'),
                ),
                items: candidates
                    .map(
                      (c) => DropdownMenuItem(
                        value: c.id,
                        child: Text('${c.name} (${c.unit})'),
                      ),
                    )
                    .toList(),
                onChanged: (nextId) {
                  if (nextId != null) {
                    setDialogState(
                      () => selected = candidates.firstWhere(
                        (c) => c.id == nextId,
                      ),
                    );
                  }
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: qtyController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: context.tr(
                    'الكمية (${selected.unit})',
                    'Quantity (${selected.unit})',
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx, false),
              child: Text(context.tr('إلغاء', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogCtx, true),
              child: Text(context.tr('تأكيد', 'Confirm')),
            ),
          ],
        ),
        ),
      ),
    );
    final qtyText = qtyController.text.trim();
    if (confirmed != true || !mounted) return;

    try {
      final qty = parseQuantityInput(qtyText, scale: selected.scale);
      await _runAction(
        () => isReturn
            ? getIt<WorkOrderRepository>().returnMaterial(
                orderId: order.id,
                merchantId: _merchantId!,
                branchId: _branchId!,
                materialProductId: selected.id,
                quantity: qty,
              )
            : getIt<WorkOrderRepository>().issueAdditionalMaterial(
                orderId: order.id,
                merchantId: _merchantId!,
                branchId: _branchId!,
                materialProductId: selected.id,
                quantity: qty,
              ),
        isReturn
            ? context.tr('تم رد الخامات للمخزون', 'Material returned')
            : context.tr('تم صرف الخامات الإضافية', 'Additional material issued'),
      );
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, e.toString(), type: AppSnackBarType.warning);
    }
  }

  Future<void> _showCompleteDialog() async {
    final order = _order;
    if (order == null) return;
    final producedController = TextEditingController(
      text: order.plannedQuantity.toDisplayString(),
    );
    final scrapController = TextEditingController(text: '0');

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => _OwnedControllers(
        controllers: [producedController, scrapController],
        child: AlertDialog(
        title: Text(
          context.tr(
            'إقفال الأمر واستلام الإنتاج',
            'Complete Order & Receive Output',
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('wo-produced-qty-field'),
              controller: producedController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: context.tr(
                  'الكمية السليمة المنتجة (${order.outputUnitSymbol ?? ''})',
                  'Produced Good Qty (${order.outputUnitSymbol ?? ''})',
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('wo-scrap-qty-field'),
              controller: scrapController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: context.tr(
                  'كمية الهالك / الفاقد (${order.outputUnitSymbol ?? ''})',
                  'Scrap / Rejected Qty (${order.outputUnitSymbol ?? ''})',
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: Text(context.tr('إلغاء', 'Cancel')),
          ),
          FilledButton(
            key: const Key('wo-complete-confirm-button'),
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: Text(context.tr('إقفال وتوريد', 'Complete & Receive')),
          ),
        ],
      ),
      ),
    );
    final prodText = producedController.text.trim();
    final scrapText = scrapController.text.trim();
    if (confirmed != true || !mounted) return;

    try {
      final scale = order.plannedQuantity.scale;
      final produced = parseQuantityInput(prodText, scale: scale);
      final scrap = scrapText.isEmpty
          ? Quantity.zero(scale: scale)
          : parseQuantityInput(scrapText, scale: scale);
      await _runAction(
        () => getIt<WorkOrderRepository>().completeWorkOrder(
          orderId: order.id,
          merchantId: _merchantId!,
          branchId: _branchId!,
          producedQuantity: produced,
          scrapQuantity: scrap,
        ),
        context.tr(
          'تم إقفال الأمر وتوريد المنتج التام للمخزون',
          'Order completed and finished goods received',
        ),
      );
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, e.toString(), type: AppSnackBarType.warning);
    }
  }

  Future<void> _confirmCancel() async {
    final order = _order;
    if (order == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(context.tr('إلغاء أمر التشغيل', 'Cancel Work Order')),
        content: Text(
          order.isInProgress
              ? context.tr(
                  'سيتم رد جميع الخامات المصروفة إلى المخزون وإلغاء الأمر.',
                  'All net-issued materials will be returned to stock and the order cancelled.',
                )
              : context.tr(
                  'هل تريد إلغاء مسودة أمر التشغيل؟',
                  'Cancel this draft work order?',
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: Text(context.tr('تراجع', 'Back')),
          ),
          FilledButton(
            key: const Key('wo-cancel-confirm-button'),
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: Text(context.tr('تأكيد الإلغاء', 'Confirm Cancel')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _runAction(
      () => getIt<WorkOrderRepository>().cancelWorkOrder(
        orderId: order.id,
        merchantId: _merchantId!,
        branchId: _branchId!,
      ),
      context.tr('تم إلغاء أمر التشغيل', 'Work order cancelled'),
    );
  }

  Future<void> _exportJobCardPdf(WorkOrder order) async {
    try {
      final docs = getIt.isRegistered<BusinessDocumentService>()
          ? getIt<BusinessDocumentService>()
          : const BusinessDocumentService();
      final bytes = await docs.buildWorkOrderJobCardPdf(
        order: order,
        businessName: _businessName ?? 'Mini Business OS',
        branchName: _branchName,
      );
      final result = await widget.exportDestination.deliver(
        name: 'work_order_${order.orderNumber}.pdf',
        mimeType: 'application/pdf',
        bytes: bytes,
      );
      if (!mounted || result == ExportResult.cancelled) return;
      showAppSnackBar(
        context,
        result == ExportResult.saved
            ? context.tr('تم حفظ بطاقة التشغيل PDF', 'Job card PDF saved')
            : context.tr(
                'تم فتح المشاركة لبطاقة التشغيل',
                'Opened share sheet for job card',
              ),
        type: AppSnackBarType.success,
      );
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        context.tr(
          'تعذر تصدير بطاقة التشغيل: $e',
          'Failed to export job card: $e',
        ),
        type: AppSnackBarType.error,
      );
    }
  }

  AppTone _toneFor(WorkOrderStatus status) => switch (status) {
    WorkOrderStatus.draft => AppTone.neutral,
    WorkOrderStatus.inProgress => AppTone.info,
    WorkOrderStatus.completed => AppTone.success,
    WorkOrderStatus.cancelled => AppTone.danger,
  };

  @override
  Widget build(BuildContext context) {
    final order = _order;
    final semantic = AppSemanticColors.of(context);

    return Scaffold(
      appBar: AppBar(
        title: AppBarTitle(
          icon: AppIcons.products,
          title: order?.orderNumber ?? context.tr('أمر التشغيل', 'Work Order'),
          tone: AppTone.info,
        ),
        actions: [
          if (order != null)
            IconButton(
              key: const Key('wo-export-pdf-button'),
              icon: const Icon(AppIcons.print),
              tooltip: context.tr(
                'طباعة / تصدير بطاقة التشغيل PDF',
                'Export Job Card PDF',
              ),
              onPressed: () => _exportJobCardPdf(order),
            ),
          IconButton(
            icon: const Icon(AppIcons.refresh),
            onPressed: _load,
          ),
        ],
      ),
      body: _loading
          ? const LoadingView(items: 5)
          : _error != null
          ? ErrorStateView(message: _error!, onRetry: _load)
          : order == null
          ? EmptyStateView(
              icon: AppIcons.products,
              title: context.tr('أمر التشغيل غير موجود', 'Work order not found'),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: PageContainer(
                maxWidth: 960,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Header
                    AppCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  order.outputProductName ??
                                      order.outputProductId,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 17,
                                  ),
                                ),
                              ),
                              StatusPill(
                                key: const Key('wo-status-pill'),
                                label: order.status.localizedName(
                                  context.isEnglish,
                                ),
                                tone: _toneFor(order.status),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              StatusPill(
                                label: context.tr(
                                  'المخطط: ${order.plannedQuantity.toDisplayString()} ${order.outputUnitSymbol ?? ''}',
                                  'Planned: ${order.plannedQuantity.toDisplayString()} ${order.outputUnitSymbol ?? ''}',
                                ),
                                tone: AppTone.neutral,
                              ),
                              if (order.producedQuantity.isPositive)
                                StatusPill(
                                  label: context.tr(
                                    'المنتج: ${order.producedQuantity.toDisplayString()} ${order.outputUnitSymbol ?? ''}',
                                    'Produced: ${order.producedQuantity.toDisplayString()} ${order.outputUnitSymbol ?? ''}',
                                  ),
                                  tone: AppTone.success,
                                ),
                              if (order.scrapQuantity.isPositive)
                                StatusPill(
                                  label: context.tr(
                                    'الهالك: ${order.scrapQuantity.toDisplayString()} ${order.outputUnitSymbol ?? ''}',
                                    'Scrap: ${order.scrapQuantity.toDisplayString()} ${order.outputUnitSymbol ?? ''}',
                                  ),
                                  tone: AppTone.warning,
                                ),
                              if (order.batchCode != null)
                                StatusPill(
                                  label: context.tr(
                                    'تشغيلة: ${order.batchCode}',
                                    'Batch: ${order.batchCode}',
                                  ),
                                  tone: AppTone.info,
                                ),
                              if (order.expiryDate != null)
                                StatusPill(
                                  key: const Key('wo-expiry-pill'),
                                  label: context.tr(
                                    'صلاحية: ${order.expiryDate!.year}-${order.expiryDate!.month.toString().padLeft(2, '0')}-${order.expiryDate!.day.toString().padLeft(2, '0')}',
                                    'Expiry: ${order.expiryDate!.year}-${order.expiryDate!.month.toString().padLeft(2, '0')}-${order.expiryDate!.day.toString().padLeft(2, '0')}',
                                  ),
                                  tone: AppTone.warning,
                                ),
                            ],
                          ),
                          if (order.sourceWarehouseName != null ||
                              order.targetWarehouseName != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              '${order.sourceWarehouseName ?? '-'} → ${order.targetWarehouseName ?? '-'}',
                              style: TextStyle(
                                fontSize: 12,
                                color: semantic.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Materials Card
                    AppCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.tr('الخامات والمكونات', 'Materials'),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 10),
                          if (order.isOpen && order.hasShortages) ...[
                            Container(
                              width: double.infinity,
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: semantic.warningContainer,
                                borderRadius: BorderRadius.circular(AppRadius.md),
                              ),
                              child: Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        AppIcons.warning,
                                        size: 18,
                                        color: semantic.warning,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        context.tr(
                                          'يوجد عجز في ${order.materials.where((m) => m.shortageQuantity.isPositive).length} خامات',
                                          'Shortage in ${order.materials.where((m) => m.shortageQuantity.isPositive).length} material(s)',
                                        ),
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: semantic.warning,
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (_canCreatePurchase)
                                    OutlinedButton.icon(
                                      key: const Key('wo-order-shortages-button'),
                                      onPressed: _busy
                                          ? null
                                          : () => _orderShortages(order),
                                      icon: const Icon(
                                        AppIcons.purchases,
                                        size: 18,
                                      ),
                                      label: Text(
                                        context.tr(
                                          'شراء الخامات الناقصة',
                                          'Purchase Missing Materials',
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                          for (final m in order.materials) ...[
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    m.materialProductName ?? m.materialProductId,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Text(
                                  context.formatMoney(m.totalCost),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              context.tr(
                                'مخطط: ${m.plannedQuantity.toDisplayString()} ${m.unitSymbol ?? ''} • مصروف: ${m.issuedQuantity.toDisplayString()} • مرتجع: ${m.returnedQuantity.toDisplayString()} • متاح: ${m.availableStock?.toDisplayString() ?? '-'}',
                                'Plan: ${m.plannedQuantity.toDisplayString()} ${m.unitSymbol ?? ''} • Issued: ${m.issuedQuantity.toDisplayString()} • Returned: ${m.returnedQuantity.toDisplayString()} • Avail: ${m.availableStock?.toDisplayString() ?? '-'}',
                              ),
                              style: TextStyle(
                                fontSize: 12,
                                color: semantic.textSecondary,
                              ),
                            ),
                            const Divider(height: 16),
                          ],
                          if (_canManage && order.isDraft)
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                key: const Key('wo-start-issue-button'),
                                onPressed: _busy
                                    ? null
                                    : () => _runAction(
                                        () => getIt<WorkOrderRepository>()
                                            .startAndIssueMaterials(
                                              orderId: order.id,
                                              merchantId: _merchantId!,
                                              branchId: _branchId!,
                                            ),
                                        context.tr(
                                          'تم صرف الخامات وبدء التشغيل',
                                          'Materials issued and order started',
                                        ),
                                      ),
                                icon: const Icon(AppIcons.products),
                                label: Text(
                                  context.tr(
                                    'صرف الخامات وبدء التشغيل',
                                    'Issue Materials & Start',
                                  ),
                                ),
                              ),
                            ),
                          if (_canManage && order.isInProgress)
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  key: const Key('wo-issue-more-button'),
                                  onPressed: _busy
                                      ? null
                                      : () => _showMaterialAdjustDialog(
                                          isReturn: false,
                                        ),
                                  icon: const Icon(AppIcons.add, size: 18),
                                  label: Text(
                                    context.tr(
                                      'صرف خامات إضافية',
                                      'Issue More Material',
                                    ),
                                  ),
                                ),
                                OutlinedButton.icon(
                                  key: const Key('wo-return-material-button'),
                                  onPressed: _busy
                                      ? null
                                      : () => _showMaterialAdjustDialog(
                                          isReturn: true,
                                        ),
                                  icon: const Icon(AppIcons.undo, size: 18),
                                  label: Text(
                                    context.tr(
                                      'رد فائض خامات',
                                      'Return Excess Material',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Overhead Costs Card
                    AppCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                context.tr(
                                  'التكاليف الصناعية المباشرة',
                                  'Manufacturing Overhead Costs',
                                ),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                              if (_canManage && order.isOpen)
                                TextButton.icon(
                                  key: const Key('wo-add-cost-button'),
                                  onPressed: _busy ? null : _showAddCostDialog,
                                  icon: const Icon(AppIcons.add, size: 18),
                                  label: Text(
                                    context.tr('إضافة تكلفة', 'Add Cost'),
                                  ),
                                ),
                            ],
                          ),
                          if (order.costs.isEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                context.tr(
                                  'لا توجد تكاليف إضافية محمّلة على الأمر بعد',
                                  'No extra costs added yet',
                                ),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: semantic.textSecondary,
                                ),
                              ),
                            )
                          else
                            for (final c in order.costs)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                title: Text(c.description),
                                subtitle: Text(
                                  c.costType.localizedName(context.isEnglish),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      context.formatMoney(c.amount),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    if (_canManage && order.isOpen)
                                      IconButton(
                                        icon: const Icon(
                                          AppIcons.delete,
                                          size: 18,
                                        ),
                                        onPressed: _busy
                                            ? null
                                            : () => _runAction(
                                                () => getIt<
                                                        WorkOrderRepository>()
                                                    .removeCost(
                                                      orderId: order.id,
                                                      costId: c.id,
                                                      merchantId: _merchantId!,
                                                      branchId: _branchId!,
                                                    ),
                                                context.tr(
                                                  'تم حذف التكلفة',
                                                  'Cost removed',
                                                ),
                                              ),
                                      ),
                                  ],
                                ),
                              ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Cost Summary Card
                    AppCard(
                      key: const Key('wo-cost-summary-card'),
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.tr('ملخص التكلفة', 'Cost Summary'),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 8),
                          _row(
                            context.tr('تكلفة الخامات:', 'Materials cost:'),
                            context.formatMoney(order.materialCost),
                          ),
                          _row(
                            context.tr('التكاليف الصناعية:', 'Overhead cost:'),
                            context.formatMoney(order.overheadCost),
                          ),
                          const Divider(height: 14),
                          _row(
                            context.tr('إجمالي تكلفة الأمر:', 'Total cost:'),
                            context.formatMoney(order.totalCost),
                            bold: true,
                          ),
                          _row(
                            context.tr(
                              'التكلفة الفعلية للوحدة:',
                              'Actual unit cost:',
                            ),
                            context.formatMoney(order.unitCost),
                            bold: true,
                            color: semantic.success,
                          ),
                          if (_bomEstimate != null &&
                              _bomEstimate!.unitStandardCost.isPositive) ...[
                            _row(
                              context.tr(
                                'التكلفة المعيارية للوحدة:',
                                'Standard unit cost:',
                              ),
                              context.formatMoney(_bomEstimate!.unitStandardCost),
                            ),
                            if (order.unitCost.isPositive) ...[
                              () {
                                final diff =
                                    order.unitCost.minorUnits -
                                    _bomEstimate!.unitStandardCost.minorUnits;
                                final sign = diff > 0 ? '+' : '';
                                final money = Money(diff, currency: _currency);
                                return _row(
                                  context.tr(
                                    'انحراف تكلفة الوحدة:',
                                    'Unit cost variance:',
                                  ),
                                  '$sign${context.formatMoney(money)}',
                                  bold: true,
                                  color: diff > 0
                                      ? semantic.danger
                                      : semantic.success,
                                );
                              }(),
                            ],
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),

                    if (_canManage && order.isOpen)
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          if (order.isInProgress)
                            FilledButton.icon(
                              key: const Key('wo-complete-button'),
                              onPressed: _busy ? null : _showCompleteDialog,
                              icon: const Icon(AppIcons.doneAll),
                              label: Text(
                                context.tr(
                                  'إقفال الأمر واستلام الإنتاج',
                                  'Complete & Receive Output',
                                ),
                              ),
                            ),
                          OutlinedButton.icon(
                            key: const Key('wo-cancel-button'),
                            onPressed: _busy ? null : _confirmCancel,
                            icon: Icon(AppIcons.close, color: semantic.danger),
                            label: Text(
                              context.tr('إلغاء الأمر', 'Cancel Order'),
                              style: TextStyle(color: semantic.danger),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _row(
    String label,
    String value, {
    bool bold = false,
    Color? color,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label),
        Text(
          value,
          style: TextStyle(
            fontWeight: bold ? FontWeight.bold : FontWeight.w600,
            color: color,
          ),
        ),
      ],
    ),
  );
}

class _OwnedControllers extends StatefulWidget {
  const _OwnedControllers({required this.controllers, required this.child});

  final List<TextEditingController> controllers;
  final Widget child;

  @override
  State<_OwnedControllers> createState() => _OwnedControllersState();
}

class _OwnedControllersState extends State<_OwnedControllers> {
  @override
  void dispose() {
    for (final c in widget.controllers) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
