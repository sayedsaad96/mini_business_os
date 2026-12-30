import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/quantity/quantity_input.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
import '../../../activation/domain/models/business_preset.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../../auth/domain/models/app_capability.dart';
import '../../../auth/domain/services/staff_access_authorizer.dart';
import '../../../auth/domain/services/staff_auth_service.dart';
import '../../../products/domain/models/product.dart';
import '../../../products/domain/repositories/product_repository.dart';
import '../../../settings/domain/repositories/settings_repository.dart';
import '../../domain/models/warehouse.dart';
import '../../domain/repositories/warehouse_repository.dart';

class WarehousesScreen extends StatefulWidget {
  const WarehousesScreen({super.key});

  @override
  State<WarehousesScreen> createState() => _WarehousesScreenState();
}

class _WarehousesScreenState extends State<WarehousesScreen> {
  static const _uuid = Uuid();

  String? _merchantId;
  String? _branchId;
  List<Warehouse> _warehouses = [];
  List<WarehouseStockItem> _stockItems = [];
  List<WarehouseTransfer> _transfers = [];
  List<Product> _products = [];
  bool _loading = true;
  String? _error;

  bool get _canManage =>
      _branchId != null &&
      getIt<StaffAccessAuthorizer>().canAccess(
        AppCapability.manageInventory,
        branchId: _branchId,
      );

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

      var forManufacturing =
          merchant.businessPreset == BusinessPreset.factoryOperations.code;
      if (getIt.isRegistered<SettingsRepository>()) {
        try {
          final settings = await getIt<SettingsRepository>().getSettings(
            merchant.id,
            branchId: branch.id,
          );
          forManufacturing = forManufacturing || settings.manufacturingEnabled;
        } catch (_) {}
      }

      final whRepo = getIt<WarehouseRepository>();
      await whRepo.seedDefaultWarehousesIfEmpty(
        merchantId: merchant.id,
        branchId: branch.id,
        forManufacturing: forManufacturing,
      );

      final (warehouses, stock, transfers, products) = await (
        whRepo.getWarehouses(
          merchantId: merchant.id,
          branchId: branch.id,
          includeInactive: true,
        ),
        whRepo.getWarehouseStock(merchantId: merchant.id, branchId: branch.id),
        whRepo.getWarehouseTransfers(
          merchantId: merchant.id,
          branchId: branch.id,
        ),
        getIt<ProductRepository>().getProducts(
          merchantId: merchant.id,
          branchId: branch.id,
        ),
      ).wait;

      if (!mounted) return;
      setState(() {
        _warehouses = warehouses;
        _stockItems = stock;
        _transfers = transfers;
        _products = products.where((p) => p.isActive && p.trackStock).toList();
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

  Future<void> _showWarehouseDialog({Warehouse? existing}) async {
    final merchantId = _merchantId;
    final branchId = _branchId;
    if (merchantId == null || branchId == null) return;

    final nameController = TextEditingController(text: existing?.name ?? '');
    final codeController = TextEditingController(text: existing?.code ?? '');
    var selectedType = existing?.warehouseType ?? WarehouseType.general;
    var isDefault = existing?.isDefault ?? false;
    var isActive = existing?.isActive ?? true;
    String? dialogError;

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => _OwnedControllers(
        controllers: [nameController, codeController],
        child: StatefulBuilder(
          builder: (dialogCtx, setDialogState) => AlertDialog(
            title: Text(
              existing == null
                  ? context.tr('إضافة مخزن جديد', 'Add Warehouse')
                  : context.tr('تعديل بيانات المخزن', 'Edit Warehouse'),
            ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  key: const Key('warehouse-name-field'),
                  controller: nameController,
                  decoration: InputDecoration(
                    labelText: context.tr('اسم المخزن *', 'Warehouse Name *'),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: codeController,
                  decoration: InputDecoration(
                    labelText: context.tr('كود المخزن (اختياري)', 'Code (optional)'),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<WarehouseType>(
                  key: const Key('warehouse-type-dropdown'),
                  initialValue: selectedType,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.tr('نوع المخزن', 'Warehouse Type'),
                  ),
                  items: WarehouseType.values
                      .map(
                        (type) => DropdownMenuItem(
                          value: type,
                          child: Text(type.localizedName(context.isEnglish)),
                        ),
                      )
                      .toList(),
                  onChanged: (next) {
                    if (next != null) {
                      setDialogState(() => selectedType = next);
                    }
                  },
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  key: const Key('warehouse-default-switch'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.tr('المخزن الافتراضي', 'Default Warehouse')),
                  value: isDefault,
                  onChanged: (v) => setDialogState(() => isDefault = v),
                ),
                if (existing != null)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(context.tr('نشط', 'Active')),
                    value: isActive,
                    onChanged: (v) => setDialogState(() => isActive = v),
                  ),
                if (dialogError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    dialogError!,
                    style: TextStyle(
                      color: AppSemanticColors.of(dialogCtx).danger,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx, false),
              child: Text(context.tr('إلغاء', 'Cancel')),
            ),
            FilledButton(
              key: const Key('warehouse-save-button'),
              onPressed: () async {
                try {
                  await getIt<WarehouseRepository>().saveWarehouse(
                    Warehouse(
                      id: existing?.id ?? _uuid.v4(),
                      merchantId: merchantId,
                      branchId: branchId,
                      name: nameController.text.trim(),
                      code: codeController.text.trim().isEmpty
                          ? null
                          : codeController.text.trim(),
                      warehouseType: selectedType,
                      isDefault: isDefault,
                      isActive: isActive,
                    ),
                  );
                  if (dialogCtx.mounted) Navigator.pop(dialogCtx, true);
                } catch (e) {
                  setDialogState(() => dialogError = e.toString());
                }
              },
              child: Text(context.tr('حفظ', 'Save')),
            ),
          ],
        ),
      ),
      ),
    );

    if (saved == true && mounted) {
      showAppSnackBar(
        context,
        context.tr('تم حفظ المخزن بنجاح', 'Warehouse saved successfully'),
        type: AppSnackBarType.success,
      );
      await _load();
    }
  }

  Future<void> _showTransferDialog() async {
    final merchantId = _merchantId;
    final branchId = _branchId;
    if (merchantId == null || branchId == null) return;
    final activeWarehouses = _warehouses.where((w) => w.isActive).toList();
    if (activeWarehouses.length < 2) {
      showAppSnackBar(
        context,
        context.tr(
          'أضف مخزنين نشطين على الأقل لإجراء تحويل داخلي',
          'Add at least two active warehouses to transfer stock',
        ),
        type: AppSnackBarType.warning,
      );
      return;
    }
    if (_products.isEmpty) {
      showAppSnackBar(
        context,
        context.tr(
          'لا توجد أصناف مخزنية متاحة للتحويل',
          'No stock-tracked products available to transfer',
        ),
        type: AppSnackBarType.warning,
      );
      return;
    }

    var fromWarehouse = activeWarehouses.first;
    var toWarehouse = activeWarehouses[1];
    var product = _products.first;
    final qtyController = TextEditingController(text: '1');
    final notesController = TextEditingController();
    String? dialogError;

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => _OwnedControllers(
        controllers: [qtyController, notesController],
        child: StatefulBuilder(
          builder: (dialogCtx, setDialogState) => AlertDialog(
            title: Text(
              context.tr('تحويل بين المخازن', 'Transfer Between Warehouses'),
            ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<Warehouse>(
                  initialValue: fromWarehouse,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.tr('من مخزن', 'From Warehouse'),
                  ),
                  items: activeWarehouses
                      .map((w) => DropdownMenuItem(value: w, child: Text(w.name)))
                      .toList(),
                  onChanged: (next) {
                    if (next != null) setDialogState(() => fromWarehouse = next);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<Warehouse>(
                  initialValue: toWarehouse,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.tr('إلى مخزن', 'To Warehouse'),
                  ),
                  items: activeWarehouses
                      .map((w) => DropdownMenuItem(value: w, child: Text(w.name)))
                      .toList(),
                  onChanged: (next) {
                    if (next != null) setDialogState(() => toWarehouse = next);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<Product>(
                  initialValue: product,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.tr('الصنف', 'Product'),
                  ),
                  items: _products
                      .map((p) => DropdownMenuItem(value: p, child: Text(p.name)))
                      .toList(),
                  onChanged: (next) {
                    if (next != null) setDialogState(() => product = next);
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
                      'الكمية (${product.baseUnit.symbol})',
                      'Quantity (${product.baseUnit.symbol})',
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: notesController,
                  decoration: InputDecoration(
                    labelText: context.tr('ملاحظات (اختياري)', 'Notes (optional)'),
                  ),
                ),
                if (dialogError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    dialogError!,
                    style: TextStyle(
                      color: AppSemanticColors.of(dialogCtx).danger,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx, false),
              child: Text(context.tr('إلغاء', 'Cancel')),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  final qty = parseQuantityInput(
                    qtyController.text,
                    scale: product.baseUnit.scale,
                  );
                  await getIt<WarehouseRepository>().transferBetweenWarehouses(
                    merchantId: merchantId,
                    branchId: branchId,
                    fromWarehouseId: fromWarehouse.id,
                    toWarehouseId: toWarehouse.id,
                    productId: product.id,
                    quantity: qty,
                    notes: notesController.text.trim(),
                    createdByUserId:
                        getIt<StaffAuthService>().activeSession?.userId,
                  );
                  if (dialogCtx.mounted) Navigator.pop(dialogCtx, true);
                } catch (e) {
                  setDialogState(() => dialogError = e.toString());
                }
              },
              child: Text(context.tr('تحويل', 'Transfer')),
            ),
          ],
        ),
      ),
      ),
    );

    if (saved == true && mounted) {
      showAppSnackBar(
        context,
        context.tr('تم التحويل بين المخازن بنجاح', 'Warehouse transfer completed'),
        type: AppSnackBarType.success,
      );
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: AppBarTitle(
            icon: AppIcons.inventory,
            title: context.tr('المخازن والتحويلات', 'Warehouses & Transfers'),
            tone: AppTone.info,
          ),
          actions: [
            IconButton(
              icon: const Icon(AppIcons.refresh),
              tooltip: context.tr('تحديث', 'Refresh'),
              onPressed: _load,
            ),
          ],
          bottom: TabBar(
            tabs: [
              Tab(
                text: context.tr('المخازن والأرصدة', 'Warehouses & Stock'),
              ),
              Tab(
                text: context.tr('التحويلات الداخلية', 'Internal Transfers'),
              ),
            ],
          ),
        ),
        floatingActionButton: _canManage
            ? FloatingActionButton.extended(
                key: const Key('warehouses-add-fab'),
                onPressed: () => _showWarehouseDialog(),
                icon: const Icon(AppIcons.add),
                label: Text(context.tr('إضافة مخزن', 'Add Warehouse')),
              )
            : null,
        body: PageContainer(
          maxWidth: 1080,
          child: _loading
              ? const LoadingView(items: 4)
              : _error != null
              ? ErrorStateView(message: _error!, onRetry: _load)
              : TabBarView(
                  children: [
                    _buildWarehousesTab(context),
                    _buildTransfersTab(context),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildWarehousesTab(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    if (_warehouses.isEmpty) {
      return EmptyStateView(
        icon: AppIcons.inventory,
        title: context.tr('لا توجد مخازن مسجلة', 'No warehouses yet'),
        hint: context.tr(
          'أضف مخزناً لتوزيع الأرصدة بين الخامات والمنتج التام والهالك',
          'Add warehouses to separate raw materials, finished goods, and scrap',
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        88,
      ),
      itemCount: _warehouses.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final wh = _warehouses[index];
        final items = _stockItems
            .where((s) => s.warehouseId == wh.id)
            .toList();
        return AppCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          wh.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            StatusPill(
                              label: wh.warehouseType.localizedName(
                                context.isEnglish,
                              ),
                              tone: AppTone.info,
                            ),
                            if (wh.isDefault)
                              StatusPill(
                                label: context.tr('افتراضي', 'Default'),
                                tone: AppTone.success,
                              ),
                            if (!wh.isActive)
                              StatusPill(
                                label: context.tr('موقوف', 'Inactive'),
                                tone: AppTone.warning,
                              ),
                            if (wh.code != null)
                              StatusPill(
                                label: wh.code!,
                                tone: AppTone.neutral,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (_canManage)
                    IconButton(
                      icon: const Icon(AppIcons.edit),
                      tooltip: context.tr('تعديل', 'Edit'),
                      onPressed: () => _showWarehouseDialog(existing: wh),
                    ),
                ],
              ),
              if (items.isNotEmpty) ...[
                const Divider(height: 16),
                for (final item in items)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(child: Text(item.productName)),
                        Text(
                          '${item.currentQuantity.toDisplayString()} ${item.unitSymbol}',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: item.currentQuantity.isNegative
                                ? semantic.danger
                                : semantic.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
              ] else ...[
                const SizedBox(height: 8),
                Text(
                  context.tr(
                    'لا توجد أرصدة مسجلة بهذا المخزن بعد',
                    'No stock balances recorded in this warehouse yet',
                  ),
                  style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildTransfersTab(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    return Column(
      children: [
        if (_canManage)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg,
              0,
            ),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const Key('warehouse-transfer-button'),
                onPressed: _showTransferDialog,
                icon: const Icon(AppIcons.exchange),
                label: Text(
                  context.tr(
                    'تحويل جديد بين المخازن',
                    'New Warehouse Transfer',
                  ),
                ),
              ),
            ),
          ),
        Expanded(
          child: _transfers.isEmpty
              ? EmptyStateView(
                  icon: AppIcons.exchange,
                  title: context.tr(
                    'لا توجد تحويلات داخلية بعد',
                    'No internal transfers yet',
                  ),
                  hint: context.tr(
                    'استخدم التحويل الداخلي لنقل الخامات أو المنتج التام بين مخازن الفرع',
                    'Transfer raw materials or finished goods between branch warehouses',
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.md,
                    AppSpacing.lg,
                    88,
                  ),
                  itemCount: _transfers.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final transfer = _transfers[index];
                    return AppCard(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                transfer.productName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                '${transfer.quantity.toDisplayString()} ${transfer.unitSymbol}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: semantic.info,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${transfer.transferNumber} • ${transfer.fromWarehouseName} → ${transfer.toWarehouseName}',
                            style: TextStyle(
                              fontSize: 12,
                              color: semantic.textSecondary,
                            ),
                          ),
                          if (transfer.notes != null &&
                              transfer.notes!.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                transfer.notes!,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: semantic.textSecondary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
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
