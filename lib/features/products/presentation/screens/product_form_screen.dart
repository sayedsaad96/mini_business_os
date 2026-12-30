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
import '../../../../core/money/currency.dart';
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
import '../../../../core/ui/state_views.dart';
import '../../domain/models/product.dart';
import '../../domain/models/product_item_type.dart';
import '../../domain/models/product_packaging_unit.dart';
import '../../domain/models/unit.dart';
import '../../domain/repositories/product_repository.dart';
import '../cubit/products_cubit.dart';
import '../widgets/category_unit_dialogs.dart';

class ProductFormScreen extends StatefulWidget {
  final Product? productToEdit;
  final String? productId;

  const ProductFormScreen({super.key, this.productToEdit, this.productId});

  @override
  State<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _PackagingDraft {
  _PackagingDraft({
    required this.id,
    this.unit,
    String factor = '12',
    String price = '',
    String barcode = '',
  }) : factorController = TextEditingController(text: factor),
       priceController = TextEditingController(text: price),
       barcodeController = TextEditingController(text: barcode);

  final String id;
  Unit? unit;
  final TextEditingController factorController;
  final TextEditingController priceController;
  final TextEditingController barcodeController;

  void dispose() {
    factorController.dispose();
    priceController.dispose();
    barcodeController.dispose();
  }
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
  final _reorderLevelController = TextEditingController();

  final List<_PackagingDraft> _packagingDrafts = [];

  List<Category> _categories = [];
  List<Unit> _units = [];
  Category? _selectedCategory;
  Unit? _selectedBaseUnit;
  Product? _editingProduct;
  bool _notFound = false;
  bool _isLoadingMeta = true;
  bool _isSaving = false;
  bool _trackStock = true;
  bool _isTaxable = true;
  bool _isActive = true;
  ProductItemType _itemType = ProductItemType.finishedGood;
  bool _isSellable = true;
  Currency _currency = Currency.egp;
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
      _currency = Currency.fromCode(merchant.currency);
      await productRepo.seedDefaultsIfEmpty(
        BusinessPreset.fromCode(merchant.businessPreset), merchantId: branch.merchantId, branchId: branch.id,
      );
    }

    final cats = await productRepo.getCategories(merchantId: _merchantId, branchId: _branchId);
    final units = await productRepo.getUnits(merchantId: _merchantId, branchId: _branchId);
    Product? editing = widget.productToEdit;
    if (editing == null && widget.productId != null) {
      editing = await productRepo.getProductById(
        widget.productId!,
        merchantId: _merchantId,
        branchId: _branchId,
      );
    }
    var defaultTaxable = true;
    if (editing == null && widget.productId == null && getIt.isRegistered<SettingsRepository>()) {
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
      for (final draft in _packagingDrafts) {
        draft.dispose();
      }
      _packagingDrafts.clear();

      if (widget.productId != null && editing == null) {
        _editingProduct = null;
        _notFound = true;
        return;
      }

      _editingProduct = editing;
      _notFound = false;

      if (editing != null) {
        _nameController.text = editing.name;
        _barcodeController.text = editing.barcode ?? '';
        _skuController.text = editing.sku ?? '';
        _sellingPriceController.text = (editing.defaultSellingPrice.minorUnits / 100).toStringAsFixed(2);
        _costPriceController.text = (editing.purchaseCost.minorUnits / 100).toStringAsFixed(2);
        if (editing.minSellingPrice != null) {
          _minPriceController.text = (editing.minSellingPrice!.minorUnits / 100).toStringAsFixed(2);
        }
        _selectedCategory = _categories.where((c) => c.id == editing!.categoryId).firstOrNull;
        _selectedBaseUnit = _units.where((u) => u.id == editing!.baseUnit.id).firstOrNull;
        _trackStock = editing.trackStock;
        _isTaxable = editing.isTaxable;
        _isActive = editing.isActive;
        _itemType = editing.itemType;
        _isSellable = editing.isSellable;
        _reorderLevelController.text =
            editing.reorderLevel?.toDisplayString() ?? '';

        for (final pu in editing.packagingUnits) {
          _packagingDrafts.add(
            _PackagingDraft(
              id: pu.id,
              unit: _units.where((u) => u.id == pu.unit.id).firstOrNull,
              factor: pu.conversionFactor.toString(),
              price: pu.sellingPrice != null
                  ? (pu.sellingPrice!.minorUnits / 100).toStringAsFixed(2)
                  : '',
              barcode: pu.barcode ?? '',
            ),
          );
        }
      } else {
        _trackStock = true;
        _isTaxable = defaultTaxable;
        _isActive = true;
        _itemType = ProductItemType.finishedGood;
        _isSellable = true;
        _reorderLevelController.clear();
        if (_categories.isNotEmpty) _selectedCategory = _categories.first;
        if (_units.isNotEmpty) {
          _selectedBaseUnit = _units.firstWhere(
            (u) => u.name == 'قطعة' || u.name == 'Piece',
            orElse: () => _units.first,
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
    _reorderLevelController.dispose();
    for (final draft in _packagingDrafts) {
      draft.dispose();
    }
    _productsCubit.close();
    super.dispose();
  }

  void _generateBarcode() {
    final rand = DateTime.now().millisecondsSinceEpoch.toString();
    _barcodeController.text = rand.substring(rand.length - 12);
  }

  String _formatError(Object error) {
    if (error is StateError) return error.message;
    if (error is ArgumentError) {
      return error.message?.toString() ?? error.toString();
    }
    return error.toString();
  }

  Future<void> _quickAddCategory() async {
    if (_merchantId == null || _branchId == null) return;
    final result = await showCategoryEditorDialog(context);
    if (result == null || !mounted) return;
    try {
      final repo = getIt<ProductRepository>();
      final created = await repo.createCategory(
        result.name,
        description: result.description,
        merchantId: _merchantId,
        branchId: _branchId,
      );
      final cats = await repo.getCategories(
        merchantId: _merchantId,
        branchId: _branchId,
      );
      if (!mounted) return;
      setState(() {
        _categories = cats
            .where((c) => c.branchId == _branchId && c.merchantId == _merchantId)
            .toList();
        _selectedCategory =
            _categories.where((c) => c.id == created.id).firstOrNull ?? created;
      });
      showAppSnackBar(
        context,
        context.tr('تمت إضافة التصنيف بنجاح', 'Category added successfully'),
        type: AppSnackBarType.success,
      );
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, _formatError(e), type: AppSnackBarType.error);
    }
  }

  Future<void> _quickAddUnit({_PackagingDraft? targetDraft}) async {
    if (_merchantId == null || _branchId == null) return;
    final result = await showUnitEditorDialog(context);
    if (result == null || !mounted) return;
    try {
      final repo = getIt<ProductRepository>();
      final created = await repo.createUnit(
        result.name,
        result.symbol,
        scale: result.scale,
        merchantId: _merchantId,
        branchId: _branchId,
      );
      final units = await repo.getUnits(
        merchantId: _merchantId,
        branchId: _branchId,
      );
      if (!mounted) return;
      setState(() {
        _units = units
            .where((u) => u.branchId == _branchId && u.merchantId == _merchantId)
            .toList();
        final match =
            _units.where((u) => u.id == created.id).firstOrNull ?? created;
        if (targetDraft != null) {
          targetDraft.unit = match;
        } else {
          _selectedBaseUnit = match;
        }
      });
      showAppSnackBar(
        context,
        context.tr('تمت إضافة الوحدة بنجاح', 'Unit added successfully'),
        type: AppSnackBarType.success,
      );
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, _formatError(e), type: AppSnackBarType.error);
    }
  }

  void _addPackagingDraft() {
    final usedIds = <String>{
      if (_selectedBaseUnit != null) _selectedBaseUnit!.id,
      for (final d in _packagingDrafts)
        if (d.unit != null) d.unit!.id,
    };
    final candidate =
        _units.where((u) => !usedIds.contains(u.id)).firstOrNull ??
        (_units.isNotEmpty ? _units.last : null);
    setState(() {
      _packagingDrafts.add(
        _PackagingDraft(
          id: const Uuid().v4(),
          unit: candidate,
        ),
      );
    });
  }

  void _removePackagingDraft(int index) {
    setState(() {
      final removed = _packagingDrafts.removeAt(index);
      removed.dispose();
    });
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
    final existing = _editingProduct;
    if (existing != null &&
        (existing.merchantId != _merchantId || existing.branchId != _branchId)) {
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

    final seenPackIds = <String>{};
    final packagingUnits = <ProductPackagingUnit>[];
    final pId = existing?.id ?? const Uuid().v4();

    for (final draft in _packagingDrafts) {
      final unit = draft.unit;
      if (unit == null) {
        showAppSnackBar(
          context,
          context.tr('يرجى تحديد وحدة العبوة', 'Please select a packaging unit'),
          type: AppSnackBarType.warning,
        );
        return;
      }
      if (unit.id == _selectedBaseUnit!.id) {
        showAppSnackBar(
          context,
          context.tr(
            'وحدة التعبئة يجب أن تختلف عن وحدة القياس الأساسية',
            'Packaging unit must differ from the base unit',
          ),
          type: AppSnackBarType.warning,
        );
        return;
      }
      if (!seenPackIds.add(unit.id)) {
        showAppSnackBar(
          context,
          context.tr(
            'لا يمكن تكرار نفس وحدة التعبئة لنفس الصنف',
            'Cannot duplicate the same packaging unit on one product',
          ),
          type: AppSnackBarType.warning,
        );
        return;
      }
      final factor = int.tryParse(draft.factorController.text.trim()) ?? 0;
      if (factor <= 0) {
        showAppSnackBar(
          context,
          context.tr(
            'معامل تحويل العبوة يجب أن يكون أكبر من صفر',
            'Packaging conversion factor must be greater than zero',
          ),
          type: AppSnackBarType.warning,
        );
        return;
      }
      final packPriceDouble = double.tryParse(draft.priceController.text.trim());
      final packPrice = packPriceDouble != null
          ? Money((packPriceDouble * 100).round())
          : null;
      final barcode = draft.barcodeController.text.trim();
      packagingUnits.add(
        ProductPackagingUnit(
          id: draft.id,
          productId: pId,
          unit: unit,
          conversionFactor: factor,
          barcode: barcode.isEmpty ? null : barcode,
          sellingPrice: packPrice,
        ),
      );
    }

    setState(() => _isSaving = true);

    try {
      final sellingPriceDouble = double.tryParse(_sellingPriceController.text.trim()) ?? 0.0;
      final costPriceDouble = double.tryParse(_costPriceController.text.trim()) ?? 0.0;
      final minPriceDouble = double.tryParse(_minPriceController.text.trim());

      final sellingPrice = Money((sellingPriceDouble * 100).round());
      final costPrice = Money((costPriceDouble * 100).round());
      final minSellingPrice = minPriceDouble != null ? Money((minPriceDouble * 100).round()) : null;

      Quantity? reorderLevel;
      final reorderText = _reorderLevelController.text.trim();
      if (reorderText.isNotEmpty) {
        try {
          final parsed = parseQuantityInput(
            reorderText,
            scale: _selectedBaseUnit!.scale,
          );
          if (parsed.isNegative) {
            throw ArgumentError('Negative reorder level');
          }
          reorderLevel = parsed;
        } on ArgumentError {
          setState(() => _isSaving = false);
          showAppSnackBar(
            context,
            context.tr(
              'أدخل قيمة صالحة لحد إعادة الطلب',
              'Enter a valid reorder level',
            ),
            type: AppSnackBarType.warning,
          );
          return;
        }
      }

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
        trackStock: _trackStock,
        isTaxable: _isTaxable,
        isActive: _isActive,
        itemType: _itemType,
        isSellable: _isSellable,
        reorderLevel: reorderLevel,
        createdAt: existing?.createdAt,
      );

      Quantity? initialStock;
      if (existing == null &&
          _trackStock &&
          _initialStockController.text.trim().isNotEmpty) {
        initialStock = parseQuantityInput(
          _initialStockController.text,
          scale: _selectedBaseUnit!.scale,
        );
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
          context.tr(
            'حدث خطأ أثناء الحفظ: ${_formatError(e)}',
            'Failed to save product: ${_formatError(e)}',
          ),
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
            title: _editingProduct == null && widget.productId == null
                ? context.tr('إضافة صنف جديد', 'Add New Product')
                : context.tr('تعديل الصنف', 'Edit Product'),
            tone: AppTone.success,
          ),
        ),
        body: _isLoadingMeta
            ? const LoadingView(items: 6)
            : _notFound
            ? EmptyStateView(
                icon: AppIcons.products,
                title: context.tr(
                  'الصنف غير موجود في هذا الفرع',
                  'Product not found in this branch',
                ),
              )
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
                                'مثال: اسم المنتج، المقاس أو النوع',
                                'e.g., Product name, size or variant',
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
                          TextFormField(
                            key: const Key('product-sku-field'),
                            controller: _skuController,
                            decoration: InputDecoration(
                              labelText: context.tr(
                                'كود الصنف / SKU (اختياري)',
                                'Item Code / SKU (optional)',
                              ),
                              prefixIcon: const Icon(AppIcons.tag),
                            ),
                          ),
                          const SizedBox(height: 16),
                          DropdownButtonFormField<ProductItemType>(
                            key: ValueKey('product-item-type-${_itemType.dbValue}'),
                            initialValue: _itemType,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: context.tr('نوع الصنف', 'Item Type'),
                              prefixIcon: const Icon(AppIcons.category),
                            ),
                            items: ProductItemType.values
                                .map(
                                  (type) => DropdownMenuItem(
                                    value: type,
                                    child: Text(
                                      type.localizedName(context.isEnglish),
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (next) {
                              if (next == null) return;
                              setState(() {
                                _itemType = next;
                                if (_editingProduct == null) {
                                  _isSellable = next.defaultSellable;
                                  if (next == ProductItemType.service) {
                                    _trackStock = false;
                                  }
                                }
                              });
                            },
                          ),
                          const SizedBox(height: 8),
                          SwitchListTile(
                            key: const Key('product-sellable-switch'),
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              context.tr(
                                'متاح للبيع في نقطة البيع (POS)',
                                'Available for sale in POS',
                              ),
                            ),
                            subtitle: Text(
                              context.tr(
                                'أوقف الخيار للمواد الخام ومواد التعبئة حتى لا تزحم شاشة البيع',
                                'Turn off for raw materials and packaging to keep POS clean',
                              ),
                            ),
                            value: _isSellable,
                            onChanged: (v) => setState(() => _isSellable = v),
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            key: const Key('product-reorder-level-field'),
                            controller: _reorderLevelController,
                            keyboardType:
                                const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                            decoration: InputDecoration(
                              labelText: context.tr(
                                'حد إعادة الطلب (اختياري)',
                                'Reorder Level (optional)',
                              ),
                              prefixIcon: const Icon(AppIcons.inventory),
                            ),
                          ),
                          const SizedBox(height: 16),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final categoryPicker = Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: DropdownButtonFormField<Category>(
                                      key: ValueKey(
                                        'category-dropdown-${_selectedCategory?.id ?? 'none'}',
                                      ),
                                      initialValue: _selectedCategory,
                                      isExpanded: true,
                                      decoration: InputDecoration(
                                        labelText: context.tr(
                                          'التصنيف / القسم',
                                          'Category / Section',
                                        ),
                                        prefixIcon: const Icon(
                                          AppIcons.category,
                                        ),
                                      ),
                                      items: _categories.map((c) {
                                        return DropdownMenuItem(
                                          value: c,
                                          child: Text(c.name),
                                        );
                                      }).toList(),
                                      onChanged: (val) => setState(
                                        () => _selectedCategory = val,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  IconButton.outlined(
                                    key: const Key(
                                      'product-quick-add-category',
                                    ),
                                    tooltip: context.tr(
                                      'إضافة تصنيف جديد',
                                      'Add new category',
                                    ),
                                    onPressed: _quickAddCategory,
                                    icon: const Icon(AppIcons.add),
                                  ),
                                ],
                              );
                              final baseUnitPicker = Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: DropdownButtonFormField<Unit>(
                                      key: ValueKey(
                                        'base-unit-dropdown-${_selectedBaseUnit?.id ?? 'none'}',
                                      ),
                                      initialValue: _selectedBaseUnit,
                                      isExpanded: true,
                                      decoration: InputDecoration(
                                        labelText: context.tr(
                                          'وحدة القياس الأساسية *',
                                          'Base Unit *',
                                        ),
                                        prefixIcon: const Icon(
                                          AppIcons.straighten,
                                        ),
                                      ),
                                      items: _units.map((u) {
                                        final scaleDesc = u.scale > 1
                                            ? context.tr(
                                                ' (كسرية)',
                                                ' (fractional)',
                                              )
                                            : context.tr(
                                                ' (صحيحة)',
                                                ' (whole)',
                                              );
                                        return DropdownMenuItem(
                                          value: u,
                                          child: Text('${u.name}$scaleDesc'),
                                        );
                                      }).toList(),
                                      onChanged: (val) => setState(
                                        () => _selectedBaseUnit = val,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  IconButton.outlined(
                                    key: const Key('product-quick-add-unit'),
                                    tooltip: context.tr(
                                      'إضافة وحدة قياس جديدة',
                                      'Add new unit',
                                    ),
                                    onPressed: () => _quickAddUnit(),
                                    icon: const Icon(AppIcons.add),
                                  ),
                                ],
                              );
                              if (constraints.maxWidth >= 560) {
                                return Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(child: categoryPicker),
                                    const SizedBox(width: 12),
                                    Expanded(child: baseUnitPicker),
                                  ],
                                );
                              }
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  categoryPicker,
                                  const SizedBox(height: 12),
                                  baseUnitPicker,
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 24),

                          _buildSectionTitle(
                            context.tr(
                              '2. التسعير والتكلفة (${_currency.localizedSymbol(context.isEnglish)})',
                              '2. Pricing & Cost (${_currency.localizedSymbol(context.isEnglish)})',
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
                          SwitchListTile(
                            key: const Key('product-track-stock-switch'),
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              context.tr(
                                'تتبع المخزون لهذا الصنف',
                                'Track inventory for this item',
                              ),
                            ),
                            subtitle: Text(
                              context.tr(
                                'عطّل هذا الخيار للخدمات مثل التركيب أو الصيانة أو التوصيل بدون رصيد مخزني',
                                'Turn off for services like installation, maintenance, or delivery without stock',
                              ),
                            ),
                            value: _trackStock,
                            activeThumbColor: semantic.success,
                            onChanged: (val) => setState(() => _trackStock = val),
                          ),
                          if (_editingProduct != null)
                            SwitchListTile(
                              key: const Key('product-active-switch'),
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                context.tr(
                                  'الصنف نشط ومتاح للبيع',
                                  'Product is active and available for sale',
                                ),
                              ),
                              subtitle: Text(
                                context.tr(
                                  'عند إيقاف الصنف يختفي من نقطة البيع مع الاحتفاظ بسجلاته وفواتيره السابقة',
                                  'Inactive products are hidden from POS while preserving past records and invoices',
                                ),
                              ),
                              value: _isActive,
                              activeThumbColor: semantic.success,
                              onChanged: (val) => setState(() => _isActive = val),
                            ),
                          const SizedBox(height: 12),

                          if (_editingProduct == null && _trackStock) ...[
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
                          const SizedBox(height: 4),
                          Text(
                            context.tr(
                              'تتيح بيع الصنف بوحدات كبرى (كرتونة / علبة / دستة / ثوب) مع التحويل التلقائي للوحدة الأساسية',
                              'Allows selling by larger units (carton / box / dozen / roll) with automatic conversion to the base unit',
                            ),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: semantic.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          for (var i = 0; i < _packagingDrafts.length; i++) ...[
                            _buildPackagingCard(i, _packagingDrafts[i]),
                            const SizedBox(height: 10),
                          ],
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: OutlinedButton.icon(
                              key: const Key('product-add-packaging-button'),
                              onPressed: _units.isEmpty ? null : _addPackagingDraft,
                              icon: const Icon(AppIcons.add),
                              label: Text(
                                context.tr(
                                  'إضافة وحدة تعبئة',
                                  'Add Packaging Unit',
                                ),
                              ),
                            ),
                          ),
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

  Widget _buildPackagingCard(int index, _PackagingDraft draft) {
    final semantic = AppSemanticColors.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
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
                child: Text(
                  context.tr(
                    'وحدة تعبئة ${index + 1}',
                    'Packaging Unit ${index + 1}',
                  ),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: semantic.textPrimary,
                  ),
                ),
              ),
              IconButton(
                key: ValueKey('remove-packaging-$index'),
                icon: Icon(AppIcons.delete, color: semantic.danger, size: 20),
                tooltip: context.tr(
                  'حذف وحدة التعبئة',
                  'Remove packaging unit',
                ),
                onPressed: () => _removePackagingDraft(index),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              final packUnitPicker = Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: DropdownButtonFormField<Unit>(
                      key: ValueKey(
                        'pack-unit-dropdown-$index-${draft.unit?.id ?? 'none'}',
                      ),
                      initialValue: draft.unit,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: context.tr('وحدة التعبئة', 'Packaging Unit'),
                      ),
                      items: _units.map((u) {
                        return DropdownMenuItem(value: u, child: Text(u.name));
                      }).toList(),
                      onChanged: (val) => setState(() => draft.unit = val),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.outlined(
                    key: ValueKey('product-quick-add-pack-unit-$index'),
                    tooltip: context.tr(
                      'إضافة وحدة تعبئة جديدة',
                      'Add new packaging unit',
                    ),
                    onPressed: () => _quickAddUnit(targetDraft: draft),
                    icon: const Icon(AppIcons.add),
                  ),
                ],
              );
              final factorField = TextFormField(
                key: ValueKey('pack-factor-field-$index'),
                controller: draft.factorController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: context.tr(
                    'معامل التحويل (تحتوي على)',
                    'Conversion Factor (contains)',
                  ),
                  suffixText: _selectedBaseUnit?.name ?? '',
                ),
                validator: (v) {
                  final parsed = int.tryParse(v?.trim() ?? '');
                  if (parsed == null || parsed <= 0) {
                    return context.tr(
                      'أدخل عدداً صحيحاً أكبر من صفر',
                      'Enter a whole number greater than zero',
                    );
                  }
                  return null;
                },
              );
              if (constraints.maxWidth >= 520) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: packUnitPicker),
                    const SizedBox(width: 12),
                    Expanded(child: factorField),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  packUnitPicker,
                  const SizedBox(height: 12),
                  factorField,
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final priceField = TextFormField(
                key: ValueKey('pack-price-field-$index'),
                controller: draft.priceController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: context.tr(
                    'سعر بيع الوحدة الكبرى (اختياري)',
                    'Packaging Selling Price (optional)',
                  ),
                  hintText: '0.00 ${_currency.localizedSymbol(context.isEnglish)}',
                ),
              );
              final barcodeField = TextFormField(
                key: ValueKey('pack-barcode-field-$index'),
                controller: draft.barcodeController,
                decoration: InputDecoration(
                  labelText: context.tr(
                    'باركود الوحدة الكبرى (اختياري)',
                    'Packaging Barcode (optional)',
                  ),
                ),
              );
              if (constraints.maxWidth >= 520) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: priceField),
                    const SizedBox(width: 12),
                    Expanded(child: barcodeField),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  priceField,
                  const SizedBox(height: 12),
                  barcodeField,
                ],
              );
            },
          ),
        ],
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
