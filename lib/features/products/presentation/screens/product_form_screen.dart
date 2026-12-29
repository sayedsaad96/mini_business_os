import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';
import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/quantity_input.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../activation/domain/models/business_preset.dart';
import '../../../settings/domain/repositories/settings_repository.dart';
import '../../domain/models/category.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../domain/models/product.dart';
import '../../domain/models/product_packaging_unit.dart';
import '../../domain/models/unit.dart';
import '../../domain/repositories/product_repository.dart';
import '../cubit/products_cubit.dart';

class ProductFormScreen extends StatefulWidget {
  final Product? productToEdit;

  const ProductFormScreen({super.key, this.productToEdit});

  @override
  State<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends State<ProductFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _barcodeController = TextEditingController();
  final _skuController = TextEditingController();
  final _sellingPriceController = TextEditingController();
  final _costPriceController = TextEditingController();
  final _minPriceController = TextEditingController();
  final _initialStockController = TextEditingController();

  // Secondary packaging unit controllers
  bool _hasPackagingUnit = false;
  final _packFactorController = TextEditingController(text: '12');
  final _packPriceController = TextEditingController();
  final _packBarcodeController = TextEditingController();
  Unit? _selectedPackUnit;

  List<Category> _categories = [];
  List<Unit> _units = [];
  Category? _selectedCategory;
  Unit? _selectedBaseUnit;
  bool _isLoadingMeta = true;
  bool _isSaving = false;
  bool _isTaxable = true;
  String? _merchantId;
  String? _branchId;
  late final ProductsCubit _productsCubit;

  @override
  void initState() {
    super.initState();
    _productsCubit = getIt<ProductsCubit>();
    _loadMetadata();
  }

  Future<void> _loadMetadata() async {
    final productRepo = getIt<ProductRepository>();
    final activationRepo = getIt<ActivationRepository>();

    final branch = await activationRepo.getActiveBranch();
    if (branch == null) {
      if (mounted) setState(() => _isLoadingMeta = false);
      return;
    }
    _merchantId = branch.merchantId;
    _branchId = branch.id;

    final merchant = await activationRepo.getActiveMerchant();
    if (merchant != null && merchant.id == branch.merchantId) {
      await productRepo.seedDefaultsIfEmpty(
        BusinessPreset.fromCode(merchant.businessPreset), merchantId: branch.merchantId, branchId: branch.id,
      );
    }

    final cats = await productRepo.getCategories(merchantId: _merchantId, branchId: _branchId);
    final units = await productRepo.getUnits(merchantId: _merchantId, branchId: _branchId);
    var defaultTaxable = true;
    if (widget.productToEdit == null && getIt.isRegistered<SettingsRepository>()) {
      try {
        final settings = await getIt<SettingsRepository>().getSettings(
          _merchantId!,
          branchId: _branchId,
        );
        defaultTaxable = settings.defaultProductTaxable;
      } catch (_) {
        // Keep safe default when settings are not yet accessible.
      }
    }
    if (!mounted) return;

    setState(() {
      _categories = cats.where((c) => c.branchId == _branchId && c.merchantId == _merchantId).toList();
      _units = units.where((u) => u.branchId == _branchId && u.merchantId == _merchantId).toList();
      _isLoadingMeta = false;

      if (widget.productToEdit != null) {
        final p = widget.productToEdit!;
        _nameController.text = p.name;
        _barcodeController.text = p.barcode ?? '';
        _skuController.text = p.sku ?? '';
        _sellingPriceController.text = (p.defaultSellingPrice.minorUnits / 100).toStringAsFixed(2);
        _costPriceController.text = (p.purchaseCost.minorUnits / 100).toStringAsFixed(2);
        if (p.minSellingPrice != null) {
          _minPriceController.text = (p.minSellingPrice!.minorUnits / 100).toStringAsFixed(2);
        }
        _selectedCategory = _categories.where((c) => c.id == p.categoryId).firstOrNull;
        _selectedBaseUnit = _units.where((u) => u.id == p.baseUnit.id).firstOrNull;
        _isTaxable = p.isTaxable;

        if (p.packagingUnits.isNotEmpty) {
          _hasPackagingUnit = true;
          final pu = p.packagingUnits.first;
          _packFactorController.text = pu.conversionFactor.toString();
          if (pu.sellingPrice != null) {
            _packPriceController.text = (pu.sellingPrice!.minorUnits / 100).toStringAsFixed(2);
          }
          _packBarcodeController.text = pu.barcode ?? '';
          _selectedPackUnit = _units.where((u) => u.id == pu.unit.id).firstOrNull;
        }
      } else {
        _isTaxable = defaultTaxable;
        if (_categories.isNotEmpty) _selectedCategory = _categories.first;
        if (_units.isNotEmpty) {
          _selectedBaseUnit = _units.firstWhere(
            (u) => u.name == 'قطعة' || u.name == 'Piece',
            orElse: () => _units.first,
          );
          _selectedPackUnit = _units.firstWhere(
            (u) =>
                u.name == 'علبة' ||
                u.name == 'Box' ||
                u.name == 'دستة' ||
                u.name == 'Dozen',
            orElse: () => _units.last,
          );
        }
      }
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _barcodeController.dispose();
    _skuController.dispose();
    _sellingPriceController.dispose();
    _costPriceController.dispose();
    _minPriceController.dispose();
    _initialStockController.dispose();
    _packFactorController.dispose();
    _packPriceController.dispose();
    _packBarcodeController.dispose();
    _productsCubit.close();
    super.dispose();
  }

  void _generateBarcode() {
    final rand = DateTime.now().millisecondsSinceEpoch.toString();
    _barcodeController.text = rand.substring(rand.length - 12);
  }

  Future<void> _submit() async {
    if (_merchantId == null || _branchId == null) {
      showAppSnackBar(
        context,
        context.tr('يجب تفعيل الفرع أولاً', 'Please activate a branch first'),
        type: AppSnackBarType.warning,
      );
      return;
    }
    if (widget.productToEdit != null &&
        (widget.productToEdit!.merchantId != _merchantId || widget.productToEdit!.branchId != _branchId)) {
      showAppSnackBar(
        context,
        context.tr(
          'الصنف لا ينتمي إلى الفرع النشط',
          'Product does not belong to the active branch',
        ),
        type: AppSnackBarType.warning,
      );
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    if (_selectedBaseUnit == null) {
      showAppSnackBar(
        context,
        context.tr(
          'يرجى تحديد وحدة القياس الأساسية للصنف',
          'Please select a base unit for the product',
        ),
        type: AppSnackBarType.warning,
      );
      return;
    }
    if (_hasPackagingUnit && _selectedPackUnit == null) {
      showAppSnackBar(
        context,
        context.tr('يرجى تحديد وحدة العبوة', 'Please select a packaging unit'),
        type: AppSnackBarType.warning,
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final sellingPriceDouble = double.tryParse(_sellingPriceController.text.trim()) ?? 0.0;
      final costPriceDouble = double.tryParse(_costPriceController.text.trim()) ?? 0.0;
      final minPriceDouble = double.tryParse(_minPriceController.text.trim());

      final sellingPrice = Money((sellingPriceDouble * 100).round());
      final costPrice = Money((costPriceDouble * 100).round());
      final minSellingPrice = minPriceDouble != null ? Money((minPriceDouble * 100).round()) : null;

      final existing = widget.productToEdit;
      final pId = existing?.id ?? const Uuid().v4();
      final existingPackages = existing?.packagingUnits ?? const <ProductPackagingUnit>[];

      final packagingUnits = <ProductPackagingUnit>[];
      if (_hasPackagingUnit && _selectedPackUnit != null) {
        final factor = int.tryParse(_packFactorController.text.trim()) ?? 1;
        final packPriceDouble = double.tryParse(_packPriceController.text.trim());
        final packPrice = packPriceDouble != null ? Money((packPriceDouble * 100).round()) : null;

        packagingUnits.add(
          ProductPackagingUnit(
            id: existingPackages.firstOrNull?.id ?? const Uuid().v4(),
            productId: pId,
            unit: _selectedPackUnit!,
            conversionFactor: factor,
            barcode: _packBarcodeController.text.trim().isEmpty ? null : _packBarcodeController.text.trim(),
            sellingPrice: packPrice,
          ),
        );
      }
      packagingUnits.addAll(existingPackages.skip(1));

      final product = Product(
        id: pId,
        merchantId: _merchantId!,
        branchId: _branchId,
        name: _nameController.text.trim(),
        barcode: _barcodeController.text.trim().isEmpty ? null : _barcodeController.text.trim(),
        sku: _skuController.text.trim().isEmpty ? null : _skuController.text.trim(),
        categoryId: _selectedCategory?.id,
        categoryName: _selectedCategory?.name,
        baseUnit: _selectedBaseUnit!,
        packagingUnits: packagingUnits,
        defaultSellingPrice: sellingPrice,
        purchaseCost: costPrice,
        minSellingPrice: minSellingPrice,
        trackStock: existing?.trackStock ?? true,
        isTaxable: _isTaxable,
        isActive: existing?.isActive ?? true,
        createdAt: existing?.createdAt,
      );

      Quantity? initialStock;
      if (_initialStockController.text.trim().isNotEmpty) {
        initialStock = parseQuantityInput(_initialStockController.text, scale: _selectedBaseUnit!.scale);
        if (initialStock.isNegative) {
          throw ArgumentError(
            context.tr(
              'الكمية لا يمكن أن تكون سالبة',
              'Quantity cannot be negative',
            ),
          );
        }
      }

      await _productsCubit.saveProduct(
            product,
            branchId: _branchId,
            initialStock: initialStock,
            initialCost: costPrice,
          );

      if (mounted) {
        showAppSnackBar(
          context,
          context.tr(
            'تم حفظ الصنف بنجاح في قاعدة البيانات',
            'Product saved successfully',
          ),
          type: AppSnackBarType.success,
        );
        context.pop();
      }
    } catch (e) {
      if (mounted) {
        showAppSnackBar(
          context,
          context.tr('حدث خطأ أثناء الحفظ: $e', 'Failed to save product: $e'),
          type: AppSnackBarType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    return BlocProvider.value(
      value: _productsCubit,
      child: Scaffold(
        appBar: AppBar(
          title: AppBarTitle(
            icon: AppIcons.products,
            title: widget.productToEdit == null
                ? context.tr('إضافة صنف جديد', 'Add New Product')
                : context.tr('تعديل الصنف', 'Edit Product'),
            tone: AppTone.success,
          ),
        ),
        body: _isLoadingMeta
            ? const LoadingView(items: 6)
            : SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: PageContainer(
                  maxWidth: 800,
                  child: Form(
                    key: _formKey,
                    child: AppCard(
                      padding: const EdgeInsets.all(AppSpacing.xl),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildSectionTitle(
                            context.tr(
                              '1. البيانات الأساسية للصنف',
                              '1. Basic Product Details',
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _nameController,
                            decoration: InputDecoration(
                              labelText: context.tr(
                                'اسم الصنف (مطلوب) *',
                                'Product Name (required) *',
                              ),
                              hintText: context.tr(
                                'مثال: خيط أبيض 40/2 تركي أو قماش ستان كحلي',
                                'e.g., White cotton thread 40/2 or navy satin fabric',
                              ),
                              prefixIcon: const Icon(AppIcons.products),
                            ),
                            validator: (v) => (v == null || v.trim().isEmpty)
                                ? context.tr(
                                    'يرجى إدخال اسم الصنف',
                                    'Please enter the product name',
                                  )
                                : null,
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                flex: 2,
                                child: TextFormField(
                                  controller: _barcodeController,
                                  decoration: InputDecoration(
                                    labelText: context.tr('الباركود', 'Barcode'),
                                    hintText: context.tr(
                                      'امسح بالباركود أو اتركه فارغاً',
                                      'Scan barcode or leave blank',
                                    ),
                                    prefixIcon: const Icon(AppIcons.qrCode),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                onPressed: _generateBarcode,
                                icon: const Icon(AppIcons.autoAwesome, size: 18),
                                label: Text(
                                  context.tr('توليد تلقائي', 'Auto-generate'),
                                ),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<Category>(
                                  initialValue: _selectedCategory,
                                  isExpanded: true,
                                  decoration: InputDecoration(
                                    labelText: context.tr(
                                      'التصنيف / القسم',
                                      'Category / Section',
                                    ),
                                    prefixIcon: const Icon(AppIcons.category),
                                  ),
                                  items: _categories.map((c) {
                                    return DropdownMenuItem(value: c, child: Text(c.name));
                                  }).toList(),
                                  onChanged: (val) => setState(() => _selectedCategory = val),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: DropdownButtonFormField<Unit>(
                                  initialValue: _selectedBaseUnit,
                                  isExpanded: true,
                                  decoration: InputDecoration(
                                    labelText: context.tr(
                                      'وحدة القياس الأساسية *',
                                      'Base Unit *',
                                    ),
                                    prefixIcon: const Icon(AppIcons.straighten),
                                  ),
                                  items: _units.map((u) {
                                    final scaleDesc = u.scale > 1
                                        ? context.tr(' (كسرية)', ' (fractional)')
                                        : context.tr(' (صحيحة)', ' (whole)');
                                    return DropdownMenuItem(value: u, child: Text('${u.name}$scaleDesc'));
                                  }).toList(),
                                  onChanged: (val) => setState(() => _selectedBaseUnit = val),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 24),

                          _buildSectionTitle(
                            context.tr(
                              '2. التسعير والتكلفة (بالجنيه المصري)',
                              '2. Pricing & Cost (EGP)',
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: _sellingPriceController,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  style: const TextStyle(
                                    fontFeatures: AppTypography.tabularFigures,
                                  ),
                                  decoration: InputDecoration(
                                    labelText: context.tr(
                                      'سعر البيع الافتراضي *',
                                      'Default Selling Price *',
                                    ),
                                    hintText: '0.00',
                                    prefixIcon: const Icon(AppIcons.credit),
                                  ),
                                  validator: (v) => (v == null || v.trim().isEmpty)
                                      ? context.tr(
                                          'يرجى إدخال سعر البيع',
                                          'Please enter the selling price',
                                        )
                                      : null,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextFormField(
                                  controller: _costPriceController,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  style: const TextStyle(
                                    fontFeatures: AppTypography.tabularFigures,
                                  ),
                                  decoration: InputDecoration(
                                    labelText: context.tr(
                                      'سعر التكلفة والشراء *',
                                      'Purchase / Cost Price *',
                                    ),
                                    hintText: '0.00',
                                    prefixIcon: const Icon(AppIcons.cart),
                                  ),
                                  validator: (v) => (v == null || v.trim().isEmpty)
                                      ? context.tr(
                                          'يرجى إدخال التكلفة',
                                          'Please enter the cost price',
                                        )
                                      : null,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextFormField(
                                  controller: _minPriceController,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  style: const TextStyle(
                                    fontFeatures: AppTypography.tabularFigures,
                                  ),
                                  decoration: InputDecoration(
                                    labelText: context.tr(
                                      'أقل سعر بيع مسموح (اختياري)',
                                      'Minimum Selling Price (optional)',
                                    ),
                                    hintText: '0.00',
                                    prefixIcon: const Icon(AppIcons.price),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          SwitchListTile(
                            key: const Key('product-taxable-switch'),
                            contentPadding: EdgeInsets.zero,
                            title: Text(context.tr('خاضع للضريبة', 'Taxable')),
                            subtitle: Text(
                              context.tr(
                                'يُطبق معدل الضريبة الافتراضي على هذا الصنف في الفواتير الجديدة عند تفعيل الضرائب',
                                'Applies the default tax rate to this product on new invoices when taxes are enabled',
                              ),
                            ),
                            value: _isTaxable,
                            activeThumbColor: semantic.success,
                            onChanged: (val) => setState(() => _isTaxable = val),
                          ),
                          const SizedBox(height: 12),

                          if (widget.productToEdit == null) ...[
                            _buildSectionTitle(
                              context.tr(
                                '3. الرصيد الافتتاحي الأولي بالمخزن',
                                '3. Opening Stock Balance',
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _initialStockController,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: InputDecoration(
                                labelText: context.tr(
                                  'كمية الرصيد الافتتاحي (اختياري)',
                                  'Opening Stock Quantity (optional)',
                                ),
                                hintText: context.tr(
                                  'مثال: 100 أو 45.500',
                                  'e.g., 100 or 45.500',
                                ),
                                helperText: context.tr(
                                  'سيتم إنشاء حركة مخزون افتتاحية وتسجيل الرصيد بالفرع التشغيلي تلقائياً',
                                  'Automatically creates an opening stock movement in the active branch',
                                ),
                                prefixIcon: const Icon(AppIcons.inventory),
                                suffixText: _selectedBaseUnit?.name ?? '',
                              ),
                            ),
                            const SizedBox(height: 24),
                          ],

                          _buildSectionTitle(
                            context.tr(
                              '4. وحدات التعبئة الإضافية',
                              '4. Multi-Unit Packaging',
                            ),
                          ),
                          const SizedBox(height: 8),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              context.tr(
                                'إضافة وحدة بيع وتعبئة كبرى (كرتونة / علبة / دستة / ثوب)',
                                'Add larger packaging unit (carton / box / dozen / roll)',
                              ),
                            ),
                            subtitle: Text(
                              context.tr(
                                'تتيح بيع الصنف بوحدة كبرى مع التحويل التلقائي للوحدة الأساسية',
                                'Allows selling by larger unit with automatic conversion to the base unit',
                              ),
                            ),
                            value: _hasPackagingUnit,
                            activeThumbColor: semantic.success,
                            onChanged: (val) => setState(() => _hasPackagingUnit = val),
                          ),
                          if (_hasPackagingUnit) ...[
                            Container(
                              padding: const EdgeInsets.all(16),
                              margin: const EdgeInsets.only(top: 8),
                              decoration: BoxDecoration(
                                color: semantic.successContainer,
                                borderRadius: BorderRadius.circular(AppRadius.md),
                                border: Border.all(color: semantic.success.withValues(alpha: 0.3)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: DropdownButtonFormField<Unit>(
                                          initialValue: _selectedPackUnit,
                                          isExpanded: true,
                                          decoration: InputDecoration(
                                            labelText: context.tr(
                                              'وحدة التعبئة',
                                              'Packaging Unit',
                                            ),
                                          ),
                                          items: _units.map((u) {
                                            return DropdownMenuItem(value: u, child: Text(u.name));
                                          }).toList(),
                                          onChanged: (val) => setState(() => _selectedPackUnit = val),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: TextFormField(
                                          controller: _packFactorController,
                                          keyboardType: TextInputType.number,
                                          decoration: InputDecoration(
                                            labelText: context.tr(
                                              'معامل التحويل (تحتوي على)',
                                              'Conversion Factor (contains)',
                                            ),
                                            suffixText: _selectedBaseUnit?.name ?? '',
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: TextFormField(
                                          controller: _packPriceController,
                                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                          decoration: InputDecoration(
                                            labelText: context.tr(
                                              'سعر بيع الوحدة الكبرى (اختياري)',
                                              'Packaging Selling Price (optional)',
                                            ),
                                            hintText: context.tr('0.00 ج.م', '0.00 EGP'),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: TextFormField(
                                          controller: _packBarcodeController,
                                          decoration: InputDecoration(
                                            labelText: context.tr(
                                              'باركود الوحدة الكبرى (اختياري)',
                                              'Packaging Barcode (optional)',
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 32),

                          FilledButton.icon(
                            onPressed: _isSaving ? null : _submit,
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                            ),
                            icon: _isSaving
                                ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                                : const Icon(AppIcons.save),
                            label: Text(
                              context.tr('حفظ الصنف والبيانات', 'Save Product'),
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    final semantic = AppSemanticColors.of(context);
    return Text(
      title,
      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: semantic.textPrimary),
    );
  }
}
