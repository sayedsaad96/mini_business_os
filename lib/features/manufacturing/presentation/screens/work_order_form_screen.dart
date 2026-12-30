import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/quantity_input.dart';
import '../../../../core/quantity/stock_valuation.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../../inventory/domain/models/warehouse.dart';
import '../../../inventory/domain/repositories/inventory_repository.dart';
import '../../../inventory/domain/repositories/warehouse_repository.dart';
import '../../../products/domain/models/product.dart';
import '../../../products/domain/repositories/product_repository.dart';
import '../../domain/models/bill_of_material.dart';
import '../../domain/models/work_order.dart';
import '../../domain/repositories/bom_repository.dart';
import '../../domain/repositories/work_order_repository.dart';

class _ManualMatDraft {
  _ManualMatDraft({this.product, String qty = '1'})
    : qtyController = TextEditingController(text: qty);
  Product? product;
  final TextEditingController qtyController;
  void dispose() => qtyController.dispose();
}

class WorkOrderFormScreen extends StatefulWidget {
  const WorkOrderFormScreen({super.key});

  @override
  State<WorkOrderFormScreen> createState() => _WorkOrderFormScreenState();
}

class _WorkOrderFormScreenState extends State<WorkOrderFormScreen> {
  final _plannedQtyController = TextEditingController(text: '1');
  final _batchController = TextEditingController();
  final _notesController = TextEditingController();
  final List<_ManualMatDraft> _manualMaterials = [];

  String? _merchantId;
  String? _branchId;
  List<BillOfMaterial> _boms = [];
  List<Product> _products = [];
  List<Warehouse> _warehouses = [];
  Map<String, Quantity> _stockByProduct = const {};

  BillOfMaterial? _selectedBom;
  Product? _selectedOutput;
  Warehouse? _sourceWarehouse;
  Warehouse? _targetWarehouse;
  DateTime? _expiryDate;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _plannedQtyController.dispose();
    _batchController.dispose();
    _notesController.dispose();
    for (final m in _manualMaterials) {
      m.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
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

      final boms = await getIt<BomRepository>().getBoms(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      final products = (await getIt<ProductRepository>().getProducts(
        merchantId: merchant.id,
        branchId: branch.id,
      )).where((p) => p.isActive && p.trackStock).toList();
      final warehouses = getIt.isRegistered<WarehouseRepository>()
          ? await getIt<WarehouseRepository>().getWarehouses(
              merchantId: merchant.id,
              branchId: branch.id,
            )
          : const <Warehouse>[];
      final stockLevels = getIt.isRegistered<InventoryRepository>()
          ? await getIt<InventoryRepository>().getStockLevels(branch.id)
          : const [];
      final stockByProduct = <String, Quantity>{
        for (final s in stockLevels) s.productId: s.currentQuantity,
      };

      if (!mounted) return;
      setState(() {
        _boms = boms;
        _products = products;
        _warehouses = warehouses;
        _stockByProduct = stockByProduct;
        if (boms.isNotEmpty) {
          _selectedBom = boms.first;
          _selectedOutput = products
              .where((p) => p.id == boms.first.outputProductId)
              .firstOrNull;
        } else {
          _manualMaterials.add(_ManualMatDraft());
        }
        _sourceWarehouse = warehouses
            .where((w) => w.warehouseType == WarehouseType.rawMaterials)
            .firstOrNull;
        _targetWarehouse = warehouses
            .where((w) => w.warehouseType == WarehouseType.finishedGoods)
            .firstOrNull;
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

  Quantity? _parsePlannedQty() {
    final output = _selectedOutput;
    if (output == null) return null;
    try {
      final qty = parseQuantityInput(
        _plannedQtyController.text.trim(),
        scale: output.baseUnit.scale,
      );
      return qty.isPositive ? qty : null;
    } catch (_) {
      return null;
    }
  }

  List<({String name, String unit, Quantity required, Quantity available})>
  _previewBomRequirements() {
    final bom = _selectedBom;
    final planned = _parsePlannedQty();
    if (bom == null || planned == null) return const [];
    final out =
        <({String name, String unit, Quantity required, Quantity available})>[];
    for (final item in bom.items) {
      final eff = item.effectiveQuantity;
      var scaled = StockValuation.roundRatio(
        BigInt.from(eff.rawValue) *
            BigInt.from(planned.rawValue) *
            BigInt.from(bom.outputQuantity.scale),
        BigInt.from(bom.outputQuantity.rawValue) * BigInt.from(planned.scale),
      );
      if (scaled <= BigInt.zero) scaled = BigInt.one;
      final reqQty = Quantity(scaled.toInt(), scale: item.quantity.scale);
      final avail =
          _stockByProduct[item.materialProductId] ??
          Quantity.zero(scale: item.quantity.scale);
      out.add((
        name: item.materialProductName ?? item.materialProductId,
        unit: item.unitSymbol ?? '',
        required: reqQty,
        available: avail,
      ));
    }
    return out;
  }

  Future<void> _submit() async {
    if (_saving) return;
    final merchantId = _merchantId;
    final branchId = _branchId;
    final output = _selectedOutput;
    if (merchantId == null || branchId == null || output == null) {
      showAppSnackBar(
        context,
        context.tr('اختر المنتج التام أولاً', 'Please select output product'),
        type: AppSnackBarType.warning,
      );
      return;
    }
    final planned = _parsePlannedQty();
    if (planned == null) {
      showAppSnackBar(
        context,
        context.tr(
          'أدخل كمية إنتاج مخططة صالحة',
          'Enter a valid planned production quantity',
        ),
        type: AppSnackBarType.warning,
      );
      return;
    }

    List<WorkOrderMaterialDraft>? customMaterials;
    if (_selectedBom == null) {
      customMaterials = [];
      for (final m in _manualMaterials) {
        if (m.product == null) {
          showAppSnackBar(
            context,
            context.tr('اختر الخامة لكل صف', 'Select a material for each row'),
            type: AppSnackBarType.warning,
          );
          return;
        }
        try {
          final qty = parseQuantityInput(
            m.qtyController.text.trim(),
            scale: m.product!.baseUnit.scale,
          );
          if (!qty.isPositive) throw ArgumentError('Non-positive qty');
          customMaterials.add(
            WorkOrderMaterialDraft(
              materialProductId: m.product!.id,
              unitId: m.product!.baseUnit.id,
              plannedQuantity: qty,
              warehouseId: _sourceWarehouse?.id,
            ),
          );
        } on ArgumentError {
          showAppSnackBar(
            context,
            context.tr(
              'أدخل كمية صالحة للخامة ${m.product!.name}',
              'Enter a valid quantity for ${m.product!.name}',
            ),
            type: AppSnackBarType.warning,
          );
          return;
        }
      }
    }

    setState(() => _saving = true);
    try {
      final created = await getIt<WorkOrderRepository>().createWorkOrder(
        merchantId: merchantId,
        branchId: branchId,
        bomId: _selectedBom?.id,
        outputProductId: output.id,
        outputUnitId: output.baseUnit.id,
        plannedQuantity: planned,
        sourceWarehouseId: _sourceWarehouse?.id,
        targetWarehouseId: _targetWarehouse?.id,
        batchCode: _batchController.text.trim(),
        expiryDate: _expiryDate,
        notes: _notesController.text.trim(),
        createdByUserId: getIt<StaffAuthService>().activeSession?.userId,
        customMaterials: customMaterials,
      );
      if (!mounted) return;
      showAppSnackBar(
        context,
        context.tr('تم إنشاء أمر التشغيل كمسودة', 'Work order draft created'),
        type: AppSnackBarType.success,
      );
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        context.pop(created.id);
      } else {
        Navigator.of(context).pop(created.id);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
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

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final reqs = _previewBomRequirements();

    return Scaffold(
      appBar: AppBar(
        title: AppBarTitle(
          icon: AppIcons.products,
          title: context.tr('أمر تشغيل جديد', 'New Work Order'),
          tone: AppTone.info,
        ),
      ),
      body: _loading
          ? const LoadingView(items: 4)
          : _error != null
          ? ErrorStateView(message: _error!, onRetry: _load)
          : SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: PageContainer(
                maxWidth: 900,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_boms.isNotEmpty) ...[
                            DropdownButtonFormField<BillOfMaterial?>(
                              key: const Key('wo-bom-dropdown'),
                              initialValue: _selectedBom,
                              isExpanded: true,
                              decoration: InputDecoration(
                                labelText: context.tr(
                                  'الوصفة (BOM) — اختياري',
                                  'Recipe (BOM) — optional',
                                ),
                              ),
                              items: [
                                DropdownMenuItem<BillOfMaterial?>(
                                  value: null,
                                  child: Text(
                                    context.tr(
                                      'بدون وصفة (اختيار خامات يدوياً)',
                                      'No recipe (manual materials)',
                                    ),
                                  ),
                                ),
                                ..._boms.map(
                                  (b) => DropdownMenuItem<BillOfMaterial?>(
                                    value: b,
                                    child: Text(
                                      '${b.name} (v${b.version}) - ${b.outputProductName ?? ''}',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              ],
                              onChanged: (next) {
                                setState(() {
                                  _selectedBom = next;
                                  if (next != null) {
                                    _selectedOutput = _products
                                        .where(
                                          (p) => p.id == next.outputProductId,
                                        )
                                        .firstOrNull;
                                  } else if (_manualMaterials.isEmpty) {
                                    _manualMaterials.add(_ManualMatDraft());
                                  }
                                });
                              },
                            ),
                            const SizedBox(height: 12),
                          ],
                          DropdownButtonFormField<Product>(
                            key: ValueKey(
                              'wo-output-${_selectedOutput?.id ?? 'none'}',
                            ),
                            initialValue: _selectedOutput,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: context.tr(
                                'المنتج التام / نصف المصنّع *',
                                'Output Product *',
                              ),
                            ),
                            items: _products
                                .map(
                                  (p) => DropdownMenuItem(
                                    value: p,
                                    child: Text(
                                      '${p.name} (${p.baseUnit.symbol})',
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: _selectedBom != null
                                ? null
                                : (next) =>
                                      setState(() => _selectedOutput = next),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            key: const Key('wo-planned-qty-field'),
                            controller: _plannedQtyController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: context.tr(
                                'الكمية المخطط إنتاجها ${_selectedOutput != null ? "(${_selectedOutput!.baseUnit.symbol})" : ""}',
                                'Planned Production Qty ${_selectedOutput != null ? "(${_selectedOutput!.baseUnit.symbol})" : ""}',
                              ),
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                          if (_warehouses.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: DropdownButtonFormField<Warehouse?>(
                                    initialValue: _sourceWarehouse,
                                    isExpanded: true,
                                    decoration: InputDecoration(
                                      labelText: context.tr(
                                        'مخزن صرف الخامات',
                                        'Source Warehouse',
                                      ),
                                    ),
                                    items: [
                                      DropdownMenuItem<Warehouse?>(
                                        value: null,
                                        child: Text(
                                          context.tr('غير محدد', 'Unassigned'),
                                        ),
                                      ),
                                      ..._warehouses.map(
                                        (w) => DropdownMenuItem<Warehouse?>(
                                          value: w,
                                          child: Text(w.name),
                                        ),
                                      ),
                                    ],
                                    onChanged: (w) =>
                                        setState(() => _sourceWarehouse = w),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: DropdownButtonFormField<Warehouse?>(
                                    initialValue: _targetWarehouse,
                                    isExpanded: true,
                                    decoration: InputDecoration(
                                      labelText: context.tr(
                                        'مخزن استلام المنتج',
                                        'Target Warehouse',
                                      ),
                                    ),
                                    items: [
                                      DropdownMenuItem<Warehouse?>(
                                        value: null,
                                        child: Text(
                                          context.tr('غير محدد', 'Unassigned'),
                                        ),
                                      ),
                                      ..._warehouses.map(
                                        (w) => DropdownMenuItem<Warehouse?>(
                                          value: w,
                                          child: Text(w.name),
                                        ),
                                      ),
                                    ],
                                    onChanged: (w) =>
                                        setState(() => _targetWarehouse = w),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  key: const Key('wo-batch-field'),
                                  controller: _batchController,
                                  decoration: InputDecoration(
                                    labelText: context.tr(
                                      'رقم التشغيلة / Lot (اختياري)',
                                      'Batch / Lot # (optional)',
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                onPressed: () async {
                                  final picked = await showDatePicker(
                                    context: context,
                                    firstDate: DateTime(2020),
                                    lastDate: DateTime(2100),
                                    initialDate:
                                        _expiryDate ??
                                        DateTime.now().add(
                                          const Duration(days: 180),
                                        ),
                                  );
                                  if (picked != null && mounted) {
                                    setState(() => _expiryDate = picked);
                                  }
                                },
                                icon: const Icon(AppIcons.calendar, size: 18),
                                label: Text(
                                  _expiryDate == null
                                      ? context.tr('الصلاحية', 'Expiry')
                                      : '${_expiryDate!.year}-${_expiryDate!.month.toString().padLeft(2, '0')}-${_expiryDate!.day.toString().padLeft(2, '0')}',
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _notesController,
                            maxLines: 2,
                            decoration: InputDecoration(
                              labelText: context.tr(
                                'ملاحظات (اختياري)',
                                'Notes (optional)',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (_selectedBom != null)
                      AppCard(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              context.tr(
                                'الخامات المطلوبة وتوافر المخزون',
                                'Required Materials & Availability',
                              ),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 10),
                            for (final r in reqs)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${r.name}: ${r.required.toDisplayString()} ${r.unit}',
                                      ),
                                    ),
                                    StatusPill(
                                      label:
                                          r.available.rawValue >=
                                              r.required.rawValue
                                          ? context.tr(
                                              'متوفر (${r.available.toDisplayString()})',
                                              'Avail (${r.available.toDisplayString()})',
                                            )
                                          : context.tr(
                                              'عجز (${r.available.toDisplayString()})',
                                              'Short (${r.available.toDisplayString()})',
                                            ),
                                      tone:
                                          r.available.rawValue >=
                                              r.required.rawValue
                                          ? AppTone.success
                                          : AppTone.warning,
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      )
                    else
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
                                    'الخامات المطلوبة',
                                    'Required Materials',
                                  ),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: () => setState(
                                    () => _manualMaterials.add(
                                      _ManualMatDraft(),
                                    ),
                                  ),
                                  icon: const Icon(AppIcons.add, size: 18),
                                  label: Text(context.tr('إضافة', 'Add')),
                                ),
                              ],
                            ),
                            for (var i = 0; i < _manualMaterials.length; i++)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Row(
                                  children: [
                                    Expanded(
                                      flex: 2,
                                      child: DropdownButtonFormField<Product>(
                                        initialValue:
                                            _manualMaterials[i].product,
                                        isExpanded: true,
                                        decoration: InputDecoration(
                                          labelText: context.tr(
                                            'الخامة',
                                            'Material',
                                          ),
                                        ),
                                        items: _products
                                            .where(
                                              (p) => p.id != _selectedOutput?.id,
                                            )
                                            .map(
                                              (p) => DropdownMenuItem(
                                                value: p,
                                                child: Text(p.name),
                                              ),
                                            )
                                            .toList(),
                                        onChanged: (p) => setState(
                                          () => _manualMaterials[i].product = p,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: TextField(
                                        controller:
                                            _manualMaterials[i].qtyController,
                                        keyboardType:
                                            const TextInputType.numberWithOptions(
                                              decimal: true,
                                            ),
                                        decoration: InputDecoration(
                                          labelText: context.tr('الكمية', 'Qty'),
                                        ),
                                      ),
                                    ),
                                    if (_manualMaterials.length > 1)
                                      IconButton(
                                        icon: Icon(
                                          AppIcons.delete,
                                          color: semantic.danger,
                                        ),
                                        onPressed: () => setState(() {
                                          final d = _manualMaterials.removeAt(
                                            i,
                                          );
                                          d.dispose();
                                        }),
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      key: const Key('wo-create-button'),
                      onPressed: _saving ? null : _submit,
                      icon: const Icon(AppIcons.save),
                      label: Text(
                        _saving
                            ? context.tr('جاري الحفظ...', 'Saving...')
                            : context.tr(
                                'إنشاء أمر التشغيل (مسودة)',
                                'Create Work Order (Draft)',
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
