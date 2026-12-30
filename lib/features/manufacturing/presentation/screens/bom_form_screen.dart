import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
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
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../inventory/domain/repositories/inventory_repository.dart';
import '../../../products/domain/models/product.dart';
import '../../../products/domain/models/product_item_type.dart';
import '../../../products/domain/repositories/product_repository.dart';
import '../../domain/models/bill_of_material.dart';
import '../../domain/repositories/bom_repository.dart';
import '../../domain/services/bom_cost_calculator.dart';

class _BomMaterialDraft {
  _BomMaterialDraft({
    required this.id,
    this.product,
    String qty = '1',
    String wastePercent = '0',
    this.notes = '',
  }) : qtyController = TextEditingController(text: qty),
       wasteController = TextEditingController(text: wastePercent);

  final String id;
  Product? product;
  final TextEditingController qtyController;
  final TextEditingController wasteController;
  String notes;

  void dispose() {
    qtyController.dispose();
    wasteController.dispose();
  }
}

class BomFormScreen extends StatefulWidget {
  const BomFormScreen({
    super.key,
    this.bomId,
    this.createNewVersion = false,
  });

  final String? bomId;
  final bool createNewVersion;

  @override
  State<BomFormScreen> createState() => _BomFormScreenState();
}

class _BomFormScreenState extends State<BomFormScreen> {
  static const _uuid = Uuid();
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _outputQtyController = TextEditingController(text: '1');
  final _wastePercentController = TextEditingController(text: '0');
  final _overheadController = TextEditingController(text: '0');
  final _notesController = TextEditingController();
  final List<_BomMaterialDraft> _materials = [];

  String? _merchantId;
  String? _branchId;
  Currency _currency = Currency.egp;
  List<Product> _products = [];
  Map<String, Money> _liveCosts = const {};
  Product? _outputProduct;
  BillOfMaterial? _existing;
  bool _loading = true;
  bool _saving = false;
  bool _notFound = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _outputQtyController.dispose();
    _wastePercentController.dispose();
    _overheadController.dispose();
    _notesController.dispose();
    for (final draft in _materials) {
      draft.dispose();
    }
    super.dispose();
  }

  Money _unitCostOf(Product product) =>
      _liveCosts[product.id] ?? product.purchaseCost;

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
      _currency = Currency.fromCode(merchant.currency);

      final loadedProducts = (await getIt<ProductRepository>().getProducts(
        merchantId: merchant.id,
        branchId: branch.id,
      )).where((p) => p.isActive && p.trackStock).toList();

      final liveCosts = <String, Money>{};
      if (getIt.isRegistered<InventoryRepository>()) {
        final stockLevels = await getIt<InventoryRepository>().getStockLevels(
          branch.id,
        );
        for (final level in stockLevels) {
          if (level.averageCost.isPositive) {
            liveCosts[level.productId] = Money(
              level.averageCost.minorUnits,
              currency: _currency,
            );
          }
        }
      }

      BillOfMaterial? existing;
      if (widget.bomId != null) {
        existing = await getIt<BomRepository>().getBomById(
          widget.bomId!,
          merchantId: merchant.id,
          branchId: branch.id,
        );
        if (existing == null) {
          if (!mounted) return;
          setState(() {
            _loading = false;
            _notFound = true;
          });
          return;
        }
      }

      if (!mounted) return;
      _products = loadedProducts;
      _liveCosts = liveCosts;
      _existing = existing;

      if (existing != null) {
        _outputProduct = _products
            .where((p) => p.id == existing!.outputProductId)
            .firstOrNull;
        _nameController.text = existing.name;
        _outputQtyController.text = existing.outputQuantity.toDisplayString();
        _wastePercentController.text = (existing.expectedWasteBps / 100)
            .toString();
        _overheadController.text = (existing.standardOverhead.minorUnits / 100)
            .toStringAsFixed(2);
        _notesController.text = existing.notes ?? '';
        for (final item in existing.items) {
          final mat = _products
              .where((p) => p.id == item.materialProductId)
              .firstOrNull;
          _materials.add(
            _BomMaterialDraft(
              id: item.id,
              product: mat,
              qty: item.quantity.toDisplayString(),
              wastePercent: (item.wasteAllowanceBps / 100).toString(),
              notes: item.notes ?? '',
            ),
          );
        }
      } else {
        _materials.add(_BomMaterialDraft(id: _uuid.v4()));
      }

      setState(() => _loading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  BomCostEstimate? _buildLiveEstimate() {
    final output = _outputProduct;
    if (output == null) return null;

    Quantity outputQty;
    try {
      outputQty = parseQuantityInput(
        _outputQtyController.text.trim(),
        scale: output.baseUnit.scale,
      );
      if (!outputQty.isPositive) return null;
    } catch (_) {
      return null;
    }

    final wastePercent =
        double.tryParse(_wastePercentController.text.trim()) ?? 0;
    final wasteBps = (wastePercent * 100).round().clamp(0, 10000);
    final overhead =
        parseOptionalNonNegativeMoney(
          _overheadController.text,
          currency: _currency,
        ) ??
        Money.zero(currency: _currency);

    final items = <BomItem>[];
    for (final draft in _materials) {
      final mat = draft.product;
      if (mat == null) continue;
      try {
        final qty = parseQuantityInput(
          draft.qtyController.text.trim(),
          scale: mat.baseUnit.scale,
        );
        if (!qty.isPositive) continue;
        final matWastePct = double.tryParse(draft.wasteController.text.trim()) ?? 0;
        items.add(
          BomItem(
            id: draft.id,
            bomId: _existing?.id ?? '',
            materialProductId: mat.id,
            materialProductName: mat.name,
            unitId: mat.baseUnit.id,
            unitSymbol: mat.baseUnit.symbol,
            quantity: qty,
            wasteAllowanceBps: (matWastePct * 100).round().clamp(0, 10000),
            materialUnitCost: _unitCostOf(mat),
          ),
        );
      } catch (_) {}
    }

    final preview = BillOfMaterial(
      id: _existing?.id ?? 'preview',
      merchantId: _merchantId ?? '',
      branchId: _branchId ?? '',
      outputProductId: output.id,
      outputUnitId: output.baseUnit.id,
      outputQuantity: outputQty,
      name: _nameController.text.trim(),
      expectedWasteBps: wasteBps,
      standardOverhead: overhead,
      items: items,
      outputSellingPrice: output.defaultSellingPrice,
    );
    return BomCostCalculator.estimate(preview, currency: _currency);
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    final merchantId = _merchantId;
    final branchId = _branchId;
    final output = _outputProduct;
    if (merchantId == null || branchId == null || output == null) {
      showAppSnackBar(
        context,
        context.tr('اختر المنتج التام أولاً', 'Please select output product'),
        type: AppSnackBarType.warning,
      );
      return;
    }

    final Quantity outputQty;
    try {
      outputQty = parseQuantityInput(
        _outputQtyController.text.trim(),
        scale: output.baseUnit.scale,
      );
      if (!outputQty.isPositive) {
        throw ArgumentError('Non-positive output quantity');
      }
    } on ArgumentError {
      showAppSnackBar(
        context,
        context.tr(
          'أدخل كمية إنتاج صالحة أكبر من صفر',
          'Enter a valid output quantity greater than zero',
        ),
        type: AppSnackBarType.warning,
      );
      return;
    }

    final wastePercent = double.tryParse(_wastePercentController.text.trim());
    if (wastePercent == null || wastePercent < 0 || wastePercent > 100) {
      showAppSnackBar(
        context,
        context.tr(
          'نسبة الهالك يجب أن تكون بين 0 و 100',
          'Waste percentage must be between 0 and 100',
        ),
        type: AppSnackBarType.warning,
      );
      return;
    }

    final Money overhead;
    try {
      overhead =
          parseOptionalNonNegativeMoney(
            _overheadController.text,
            currency: _currency,
          ) ??
          Money.zero(currency: _currency);
    } on ArgumentError {
      showAppSnackBar(
        context,
        context.tr(
          'أدخل مصاريف صناعية صالحة',
          'Enter a valid standard overhead amount',
        ),
        type: AppSnackBarType.warning,
      );
      return;
    }

    final items = <BomItem>[];
    for (final draft in _materials) {
      final mat = draft.product;
      if (mat == null) {
        showAppSnackBar(
          context,
          context.tr('اختر الخامة لكل صف', 'Select a material for every row'),
          type: AppSnackBarType.warning,
        );
        return;
      }
      final Quantity qty;
      try {
        qty = parseQuantityInput(
          draft.qtyController.text.trim(),
          scale: mat.baseUnit.scale,
        );
        if (!qty.isPositive) throw ArgumentError('Non-positive qty');
      } on ArgumentError {
        showAppSnackBar(
          context,
          context.tr(
            'أدخل كمية صالحة للخامة ${mat.name}',
            'Enter a valid quantity for ${mat.name}',
          ),
          type: AppSnackBarType.warning,
        );
        return;
      }
      final matWastePct =
          double.tryParse(draft.wasteController.text.trim()) ?? 0;
      if (matWastePct < 0 || matWastePct > 100) {
        showAppSnackBar(
          context,
          context.tr(
            'نسبة هالك الخامة يجب أن تكون بين 0 و 100',
            'Material waste percentage must be between 0 and 100',
          ),
          type: AppSnackBarType.warning,
        );
        return;
      }
      items.add(
        BomItem(
          id: draft.id,
          bomId: _existing?.id ?? '',
          materialProductId: mat.id,
          unitId: mat.baseUnit.id,
          quantity: qty,
          wasteAllowanceBps: (matWastePct * 100).round(),
          notes: draft.notes.isEmpty ? null : draft.notes,
        ),
      );
    }

    setState(() => _saving = true);
    try {
      await getIt<BomRepository>().saveBom(
        BillOfMaterial(
          id: _existing?.id ?? _uuid.v4(),
          merchantId: merchantId,
          branchId: branchId,
          outputProductId: output.id,
          outputUnitId: output.baseUnit.id,
          outputQuantity: outputQty,
          version: _existing?.version ?? 1,
          name: _nameController.text.trim(),
          expectedWasteBps: (wastePercent * 100).round(),
          standardOverhead: overhead,
          isActive: true,
          notes: _notesController.text.trim().isEmpty
              ? null
              : _notesController.text.trim(),
          items: items,
        ),
        createNewVersion: widget.createNewVersion,
      );
      if (!mounted) return;
      showAppSnackBar(
        context,
        context.tr('تم حفظ الوصفة بنجاح', 'Recipe saved successfully'),
        type: AppSnackBarType.success,
      );
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        context.pop(true);
      } else {
        Navigator.of(context).pop(true);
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
    final currencySymbol = _currency.localizedSymbol(context.isEnglish);
    final estimate = _buildLiveEstimate();
    final outputCandidates = _products
        .where((p) => p.itemType != ProductItemType.rawMaterial)
        .toList();
    final dropdownOutputs = outputCandidates.isNotEmpty
        ? outputCandidates
        : _products;
    if (_outputProduct != null &&
        !dropdownOutputs.any((p) => p.id == _outputProduct!.id)) {
      dropdownOutputs.add(_outputProduct!);
    }

    return Scaffold(
      appBar: AppBar(
        title: AppBarTitle(
          icon: AppIcons.calculate,
          title: widget.createNewVersion
              ? context.tr('إصدار جديد من الوصفة', 'New Recipe Version')
              : widget.bomId != null
              ? context.tr('تعديل الوصفة', 'Edit Recipe')
              : context.tr('وصفة تصنيع جديدة', 'New Recipe (BOM)'),
          tone: AppTone.info,
        ),
      ),
      body: _loading
          ? const LoadingView(items: 5)
          : _notFound
          ? EmptyStateView(
              icon: AppIcons.calculate,
              title: context.tr('الوصفة غير موجودة', 'Recipe not found'),
            )
          : _error != null
          ? ErrorStateView(message: _error!, onRetry: _load)
          : Form(
              key: _formKey,
              child: SingleChildScrollView(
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
                            Text(
                              context.tr(
                                '1. المنتج التام وبيانات الوصفة',
                                '1. Output Product & Recipe Details',
                              ),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 12),
                            DropdownButtonFormField<Product>(
                              key: const Key('bom-output-product-dropdown'),
                              initialValue: _outputProduct,
                              isExpanded: true,
                              decoration: InputDecoration(
                                labelText: context.tr(
                                  'المنتج التام / نصف المصنّع *',
                                  'Finished / Semi-Finished Product *',
                                ),
                              ),
                              items: dropdownOutputs
                                  .map(
                                    (p) => DropdownMenuItem(
                                      value: p,
                                      child: Text(
                                        '${p.name} (${p.baseUnit.symbol})',
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (next) {
                                if (next == null) return;
                                setState(() {
                                  _outputProduct = next;
                                  if (_existing == null &&
                                      _nameController.text.trim().isEmpty) {
                                    _nameController.text = context.tr(
                                      'وصفة ${next.name}',
                                      '${next.name} Recipe',
                                    );
                                  }
                                });
                              },
                              validator: (v) => v == null
                                  ? context.tr('مطلوب', 'Required')
                                  : null,
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              key: const Key('bom-name-field'),
                              controller: _nameController,
                              decoration: InputDecoration(
                                labelText: context.tr(
                                  'اسم الوصفة *',
                                  'Recipe Name *',
                                ),
                              ),
                              validator: (v) => v == null || v.trim().isEmpty
                                  ? context.tr('مطلوب', 'Required')
                                  : null,
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    key: const Key('bom-output-qty-field'),
                                    controller: _outputQtyController,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    decoration: InputDecoration(
                                      labelText: context.tr(
                                        'كمية الدفعة المنتجة',
                                        'Batch Yield Qty',
                                      ),
                                    ),
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextFormField(
                                    key: const Key('bom-waste-field'),
                                    controller: _wastePercentController,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    decoration: InputDecoration(
                                      labelText: context.tr(
                                        'الهالك المتوقع (%)',
                                        'Expected Waste (%)',
                                      ),
                                    ),
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              key: const Key('bom-overhead-field'),
                              controller: _overheadController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: InputDecoration(
                                labelText: context.tr(
                                  'المصاريف الصناعية التقديرية ($currencySymbol)',
                                  'Standard Overhead ($currencySymbol)',
                                ),
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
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
                                    '2. الخامات والمكونات',
                                    '2. Raw Materials & Components',
                                  ),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                  ),
                                ),
                                TextButton.icon(
                                  key: const Key('bom-add-material-button'),
                                  onPressed: () => setState(
                                    () => _materials.add(
                                      _BomMaterialDraft(id: _uuid.v4()),
                                    ),
                                  ),
                                  icon: const Icon(AppIcons.add, size: 18),
                                  label: Text(
                                    context.tr('إضافة مكوّن', 'Add Material'),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            for (var i = 0; i < _materials.length; i++) ...[
                              _buildMaterialRow(i),
                              if (i < _materials.length - 1)
                                const Divider(height: 20),
                            ],
                          ],
                        ),
                      ),
                      if (estimate != null) ...[
                        const SizedBox(height: 14),
                        AppCard(
                          key: const Key('bom-cost-summary-card'),
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                context.tr(
                                  '3. ملخص التكلفة المعيارية التقديرية',
                                  '3. Estimated Standard Cost Summary',
                                ),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 10),
                              _summaryRow(
                                context.tr('تكلفة الخامات:', 'Materials cost:'),
                                context.formatMoney(estimate.materialsCost),
                              ),
                              _summaryRow(
                                context.tr('تكلفة الهالك:', 'Waste cost:'),
                                context.formatMoney(estimate.wasteCost),
                              ),
                              _summaryRow(
                                context.tr(
                                  'المصاريف الصناعية:',
                                  'Standard overhead:',
                                ),
                                context.formatMoney(estimate.overheadCost),
                              ),
                              const Divider(height: 16),
                              _summaryRow(
                                context.tr(
                                  'إجمالي تكلفة الدفعة:',
                                  'Total batch cost:',
                                ),
                                context.formatMoney(estimate.totalBatchCost),
                                bold: true,
                              ),
                              _summaryRow(
                                context.tr(
                                  'تكلفة الوحدة المعيارية:',
                                  'Unit standard cost:',
                                ),
                                context.formatMoney(estimate.unitStandardCost),
                                bold: true,
                                valueColor: semantic.info,
                              ),
                              if (estimate.outputSellingPrice != null)
                                _summaryRow(
                                  context.tr(
                                    'سعر البيع الافتراضي:',
                                    'Default selling price:',
                                  ),
                                  context.formatMoney(
                                    estimate.outputSellingPrice!,
                                  ),
                                ),
                              if (estimate.estimatedUnitMargin != null)
                                _summaryRow(
                                  context.tr(
                                    'الهامش التقديري للوحدة:',
                                    'Estimated unit margin:',
                                  ),
                                  estimate.estimatedMarginPercent == null
                                      ? context.formatMoney(
                                          estimate.estimatedUnitMargin!,
                                        )
                                      : '${context.formatMoney(estimate.estimatedUnitMargin!)} (${estimate.estimatedMarginPercent!.toStringAsFixed(1)}%)',
                                  bold: true,
                                  valueColor:
                                      estimate.estimatedUnitMargin!.isNegative
                                      ? semantic.danger
                                      : semantic.success,
                                ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        key: const Key('bom-save-button'),
                        onPressed: _saving ? null : _save,
                        icon: const Icon(AppIcons.save),
                        label: Text(
                          _saving
                              ? context.tr('جاري الحفظ...', 'Saving...')
                              : context.tr('حفظ الوصفة', 'Save Recipe'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildMaterialRow(int index) {
    final draft = _materials[index];
    final available = _products
        .where((p) => p.id != _outputProduct?.id)
        .toList();
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<Product>(
                key: Key('bom-material-dropdown-$index'),
                initialValue: available.any((p) => p.id == draft.product?.id)
                    ? draft.product
                    : null,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: context.tr('الخامة / المكوّن', 'Material'),
                ),
                items: available
                    .map(
                      (p) => DropdownMenuItem(
                        value: p,
                        child: Text(
                          '${p.name} (${p.baseUnit.symbol} • ${context.formatMoney(_unitCostOf(p))})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (next) => setState(() => draft.product = next),
              ),
            ),
            if (_materials.length > 1)
              IconButton(
                key: Key('bom-remove-material-$index'),
                icon: const Icon(AppIcons.delete),
                tooltip: context.tr('حذف', 'Remove'),
                onPressed: () {
                  setState(() {
                    final removed = _materials.removeAt(index);
                    removed.dispose();
                  });
                },
              ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                key: Key('bom-material-qty-$index'),
                controller: draft.qtyController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: draft.product == null
                      ? context.tr('الكمية', 'Quantity')
                      : context.tr(
                          'الكمية (${draft.product!.baseUnit.symbol})',
                          'Quantity (${draft.product!.baseUnit.symbol})',
                        ),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextFormField(
                key: Key('bom-material-waste-$index'),
                controller: draft.wasteController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: context.tr('هالك البند (%)', 'Line Waste (%)'),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _summaryRow(
    String label,
    String value, {
    bool bold = false,
    Color? valueColor,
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
            color: valueColor,
          ),
        ),
      ],
    ),
  );
}
