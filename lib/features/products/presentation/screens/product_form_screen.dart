import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/quantity_input.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../activation/domain/models/business_preset.dart';
import '../../../settings/domain/repositories/settings_repository.dart';
import '../../domain/models/category.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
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
          _selectedBaseUnit = _units.firstWhere((u) => u.name == 'قطعة', orElse: () => _units.first);
          _selectedPackUnit = _units.firstWhere((u) => u.name == 'علبة' || u.name == 'دستة', orElse: () => _units.last);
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
      showAppSnackBar(context, 'يجب تفعيل الفرع أولاً', type: AppSnackBarType.warning);
      return;
    }
    if (widget.productToEdit != null &&
        (widget.productToEdit!.merchantId != _merchantId || widget.productToEdit!.branchId != _branchId)) {
      showAppSnackBar(context, 'الصنف لا ينتمي إلى الفرع النشط', type: AppSnackBarType.warning);
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    if (_selectedBaseUnit == null) {
      showAppSnackBar(
        context,
        'يرجى تحديد وحدة القياس الأساسية للصنف',
        type: AppSnackBarType.warning,
      );
      return;
    }
    if (_hasPackagingUnit && _selectedPackUnit == null) {
      showAppSnackBar(context, 'يرجى تحديد وحدة العبوة', type: AppSnackBarType.warning);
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
        if (initialStock.isNegative) throw ArgumentError('الكمية لا يمكن أن تكون سالبة');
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
          'تم حفظ الصنف بنجاح في قاعدة البيانات',
          type: AppSnackBarType.success,
        );
        context.pop();
      }
    } catch (e) {
      if (mounted) {
        showAppSnackBar(
          context,
          'حدث خطأ أثناء الحفظ: $e',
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
          title: Text(widget.productToEdit == null ? 'إضافة صنف جديد' : 'تعديل الصنف'),
        ),
      body: _isLoadingMeta
            ? const LoadingView(items: 6)
            : SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 800),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildSectionTitle('1. البيانات الأساسية للصنف'),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _nameController,
                            decoration: const InputDecoration(
                              labelText: 'اسم الصنف (مطلوب) *',
                              hintText: 'مثال: خيط أبيض 40/2 تركي أو قماش ستان كحلي',
                              prefixIcon: Icon(AppIcons.products),
                            ),
                            validator: (v) => (v == null || v.trim().isEmpty) ? 'يرجى إدخال اسم الصنف' : null,
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                flex: 2,
                                child: TextFormField(
                                  controller: _barcodeController,
                                  decoration: const InputDecoration(
                                    labelText: 'الباركود (Barcode)',
                                    hintText: 'امسح بالباركود أو اتركه فارغاً',
                                    prefixIcon: Icon(AppIcons.qrCode),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                onPressed: _generateBarcode,
                                icon: const Icon(AppIcons.autoAwesome, size: 18),
                                label: const Text('توليد تلقائي'),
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
                                  decoration: const InputDecoration(
                                    labelText: 'التصنيف / القسم',
                                    prefixIcon: Icon(AppIcons.category),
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
                                  decoration: const InputDecoration(
                                    labelText: 'وحدة القياس الأساسية *',
                                    prefixIcon: Icon(AppIcons.straighten),
                                  ),
                                  items: _units.map((u) {
                                    final scaleDesc = u.scale > 1 ? ' (كسرية)' : ' (صحيحة)';
                                    return DropdownMenuItem(value: u, child: Text('${u.name}$scaleDesc'));
                                  }).toList(),
                                  onChanged: (val) => setState(() => _selectedBaseUnit = val),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 24),

                          _buildSectionTitle('2. التسعير والتكلفة (بالجنيه المصري)'),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: _sellingPriceController,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  decoration: const InputDecoration(
                                    labelText: 'سعر البيع الافتراضي *',
                                    hintText: '0.00',
                                    prefixIcon: Icon(AppIcons.credit),
                                  ),
                                  validator: (v) => (v == null || v.trim().isEmpty) ? 'يرجى إدخال سعر البيع' : null,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextFormField(
                                  controller: _costPriceController,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  decoration: const InputDecoration(
                                    labelText: 'سعر التكلفة والشراء *',
                                    hintText: '0.00',
                                    prefixIcon: Icon(AppIcons.cart),
                                  ),
                                  validator: (v) => (v == null || v.trim().isEmpty) ? 'يرجى إدخال التكلفة' : null,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextFormField(
                                  controller: _minPriceController,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  decoration: const InputDecoration(
                                    labelText: 'أقل سعر بيع مسموح (اختياري)',
                                    hintText: '0.00',
                                    prefixIcon: Icon(AppIcons.price),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          SwitchListTile(
                            key: const Key('product-taxable-switch'),
                            contentPadding: EdgeInsets.zero,
                            title: const Text('خاضع للضريبة'),
                            subtitle: const Text(
                              'يُطبق معدل الضريبة الافتراضي على هذا الصنف في الفواتير الجديدة عند تفعيل الضرائب',
                            ),
                            value: _isTaxable,
                            activeThumbColor: semantic.success,
                            onChanged: (val) => setState(() => _isTaxable = val),
                          ),
                          const SizedBox(height: 12),

                          if (widget.productToEdit == null) ...[
                            _buildSectionTitle('3. الرصيد الافتتاحي الأولي بالمخزن'),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _initialStockController,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: InputDecoration(
                                labelText: 'كمية الرصيد الافتتاحي (اختياري)',
                                hintText: 'مثال: 100 أو 45.500',
                                helperText: 'سيتم إنشاء حركة مخزون افتتاحية وتسجيل الرصيد بالفرع التشغيلي تلقائياً',
                                prefixIcon: const Icon(AppIcons.inventory),
                                suffixText: _selectedBaseUnit?.name ?? '',
                              ),
                            ),
                            const SizedBox(height: 24),
                          ],

                          _buildSectionTitle('4. وحدات التعبئة الإضافية (Multi-Unit Packaging)'),
                          const SizedBox(height: 8),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('إضافة وحدة بيع وتعبئة كبرى (كرتونة / علبة / دستة / ثوب)'),
                            subtitle: const Text('تتيح بيع الصنف بوحدة كبرى مع التحويل التلقائي للوحدة الأساسية'),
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
                                          decoration: const InputDecoration(
                                            labelText: 'وحدة التعبئة',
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
                                            labelText: 'معامل التحويل (تحتوي على)',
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
                                          decoration: const InputDecoration(
                                            labelText: 'سعر بيع الوحدة الكبرى (اختياري)',
                                            hintText: '0.00 ج.م',
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: TextFormField(
                                          controller: _packBarcodeController,
                                          decoration: const InputDecoration(
                                            labelText: 'باركود الوحدة الكبرى (اختياري)',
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
                            label: const Text('حفظ الصنف والبيانات', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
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
