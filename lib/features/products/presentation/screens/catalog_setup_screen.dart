import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/app_snack_bar.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
import '../../../activation/domain/models/business_preset.dart';
import '../../../activation/domain/repositories/activation_repository.dart';
import '../../domain/models/category.dart';
import '../../domain/models/unit.dart';
import '../../domain/repositories/product_repository.dart';
import '../widgets/category_unit_dialogs.dart';

class CatalogSetupScreen extends StatefulWidget {
  const CatalogSetupScreen({super.key});

  @override
  State<CatalogSetupScreen> createState() => _CatalogSetupScreenState();
}

class _CatalogSetupScreenState extends State<CatalogSetupScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController = TabController(
    length: 2,
    vsync: this,
  )..addListener(_onTabChanged);

  String? _merchantId;
  String? _branchId;
  List<Category> _categories = const [];
  List<Unit> _units = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load(initialize: true);
  }

  @override
  void dispose() {
    _tabController
      ..removeListener(_onTabChanged)
      ..dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (mounted) setState(() {});
  }

  String _formatError(Object error) {
    if (error is StateError) return error.message;
    if (error is ArgumentError) {
      return error.message?.toString() ?? error.toString();
    }
    return error.toString();
  }

  Future<void> _load({bool initialize = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final activation = getIt<ActivationRepository>();
      final branch = await activation.getActiveBranch();
      if (branch == null) {
        if (!mounted) return;
        setState(() {
          _merchantId = null;
          _branchId = null;
          _categories = const [];
          _units = const [];
          _loading = false;
        });
        return;
      }
      final repo = getIt<ProductRepository>();
      // Catalog setup may be opened before the first product form.
      if (initialize) {
        final merchant = await activation.getActiveMerchant();
        if (merchant != null && merchant.id == branch.merchantId) {
          await repo.seedDefaultsIfEmpty(
            BusinessPreset.fromCode(merchant.businessPreset),
            merchantId: merchant.id,
            branchId: branch.id,
          );
        }
      }
      final categories = await repo.getCategories(
        merchantId: branch.merchantId,
        branchId: branch.id,
      );
      final units = await repo.getUnits(
        merchantId: branch.merchantId,
        branchId: branch.id,
      );
      if (!mounted) return;
      setState(() {
        _merchantId = branch.merchantId;
        _branchId = branch.id;
        _categories = categories;
        _units = units;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _formatError(e);
        _loading = false;
      });
    }
  }

  Future<void> _addCategory() async {
    if (_merchantId == null || _branchId == null) return;
    final result = await showCategoryEditorDialog(context);
    if (result == null || !mounted) return;
    try {
      await getIt<ProductRepository>().createCategory(
        result.name,
        description: result.description,
        merchantId: _merchantId,
        branchId: _branchId,
      );
      if (!mounted) return;
      showAppSnackBar(
        context,
        context.tr('تمت إضافة التصنيف بنجاح', 'Category added successfully'),
        type: AppSnackBarType.success,
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, _formatError(e), type: AppSnackBarType.error);
    }
  }

  Future<void> _editCategory(Category category) async {
    if (_merchantId == null || _branchId == null) return;
    final result = await showCategoryEditorDialog(context, initial: category);
    if (result == null || !mounted) return;
    try {
      await getIt<ProductRepository>().updateCategory(
        category.id,
        name: result.name,
        description: result.description,
        merchantId: _merchantId,
        branchId: _branchId,
      );
      if (!mounted) return;
      showAppSnackBar(
        context,
        context.tr('تم تعديل التصنيف بنجاح', 'Category updated successfully'),
        type: AppSnackBarType.success,
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, _formatError(e), type: AppSnackBarType.error);
    }
  }

  Future<void> _deleteCategory(Category category) async {
    if (_merchantId == null || _branchId == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.tr('حذف التصنيف؟', 'Delete category?')),
        content: Text(
          context.tr(
            'سيتم حذف التصنيف "${category.name}". الأصناف المرتبطة به ستبقى محفوظة بدون تصنيف.',
            'Category "${category.name}" will be deleted. Products assigned to it will remain saved without a category.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            key: const Key('confirm-delete-category-button'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(context.l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await getIt<ProductRepository>().deleteCategory(
        category.id,
        merchantId: _merchantId,
        branchId: _branchId,
      );
      if (!mounted) return;
      showAppSnackBar(
        context,
        context.tr('تم حذف التصنيف بنجاح', 'Category deleted successfully'),
        type: AppSnackBarType.success,
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, _formatError(e), type: AppSnackBarType.error);
    }
  }

  Future<void> _addUnit() async {
    if (_merchantId == null || _branchId == null) return;
    final result = await showUnitEditorDialog(context);
    if (result == null || !mounted) return;
    try {
      await getIt<ProductRepository>().createUnit(
        result.name,
        result.symbol,
        scale: result.scale,
        merchantId: _merchantId,
        branchId: _branchId,
      );
      if (!mounted) return;
      showAppSnackBar(
        context,
        context.tr('تمت إضافة الوحدة بنجاح', 'Unit added successfully'),
        type: AppSnackBarType.success,
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, _formatError(e), type: AppSnackBarType.error);
    }
  }

  Future<void> _editUnit(Unit unit) async {
    if (_merchantId == null || _branchId == null) return;
    final result = await showUnitEditorDialog(context, initial: unit);
    if (result == null || !mounted) return;
    try {
      await getIt<ProductRepository>().updateUnit(
        unit.id,
        name: result.name,
        symbol: result.symbol,
        scale: result.scale,
        merchantId: _merchantId,
        branchId: _branchId,
      );
      if (!mounted) return;
      showAppSnackBar(
        context,
        context.tr('تم تعديل الوحدة بنجاح', 'Unit updated successfully'),
        type: AppSnackBarType.success,
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, _formatError(e), type: AppSnackBarType.error);
    }
  }

  Future<void> _deleteUnit(Unit unit) async {
    if (_merchantId == null || _branchId == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.tr('حذف وحدة القياس؟', 'Delete unit?')),
        content: Text(
          context.tr(
            'هل أنت متأكد من حذف الوحدة "${unit.name}"؟ لا يمكن حذف الوحدات المستخدمة في أصناف أو فواتير.',
            'Are you sure you want to delete unit "${unit.name}"? Units used by products or invoices cannot be deleted.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            key: const Key('confirm-delete-unit-button'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(context.l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await getIt<ProductRepository>().deleteUnit(
        unit.id,
        merchantId: _merchantId,
        branchId: _branchId,
      );
      if (!mounted) return;
      showAppSnackBar(
        context,
        context.tr('تم حذف الوحدة بنجاح', 'Unit deleted successfully'),
        type: AppSnackBarType.success,
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, _formatError(e), type: AppSnackBarType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isCategoriesTab = _tabController.index == 0;
    return Scaffold(
      appBar: AppBar(
        title: AppBarTitle(
          icon: AppIcons.category,
          title: context.tr('التصنيفات والوحدات', 'Categories & Units'),
          tone: AppTone.success,
        ),
        actions: [
          IconButton(
            icon: const Icon(AppIcons.refresh),
            tooltip: context.tr('تحديث', 'Refresh'),
            onPressed: _load,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(
              key: const Key('catalog-tab-categories'),
              icon: const Icon(AppIcons.category),
              text: context.tr('التصنيفات', 'Categories'),
            ),
            Tab(
              key: const Key('catalog-tab-units'),
              icon: const Icon(AppIcons.straighten),
              text: context.tr('وحدات القياس', 'Units'),
            ),
          ],
        ),
      ),
      floatingActionButton: _merchantId == null || _branchId == null
          ? null
          : FloatingActionButton.extended(
              key: const Key('catalog-setup-add-fab'),
              onPressed: isCategoriesTab ? _addCategory : _addUnit,
              icon: const Icon(AppIcons.add),
              label: Text(
                isCategoriesTab
                    ? context.tr('إضافة تصنيف', 'Add Category')
                    : context.tr('إضافة وحدة', 'Add Unit'),
              ),
            ),
      body: _loading
          ? const LoadingView(items: 5)
          : _error != null
          ? ErrorStateView(message: _error!, onRetry: _load)
          : _merchantId == null || _branchId == null
          ? EmptyStateView(
              icon: AppIcons.branch,
              title: context.tr(
                'يجب تفعيل الفرع أولاً',
                'Please activate a branch first',
              ),
            )
          : PageContainer(
              maxWidth: 920,
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildCategoriesList(context),
                  _buildUnitsList(context),
                ],
              ),
            ),
    );
  }

  Widget _buildCategoriesList(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final (accent, container) = AppTone.success.resolveColors(context);
    if (_categories.isEmpty) {
      return EmptyStateView(
        icon: AppIcons.category,
        title: context.tr(
          'لا توجد تصنيفات مسجلة بعد',
          'No categories added yet',
        ),
        hint: context.tr(
          'أضف تصنيفات تناسب نشاطك لتنظيم الأصناف وسهولة البحث',
          'Add categories suited to your business to organize items',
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
      itemCount: _categories.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final category = _categories[index];
        return AppCard(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: container,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Icon(AppIcons.category, color: accent, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      category.name,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: semantic.textPrimary,
                      ),
                    ),
                    if (category.description != null &&
                        category.description!.trim().isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        category.description!,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: semantic.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                key: ValueKey('edit-category-${category.id}'),
                icon: const Icon(AppIcons.edit, size: 20),
                tooltip: context.l10n.edit,
                onPressed: () => _editCategory(category),
              ),
              IconButton(
                key: ValueKey('delete-category-${category.id}'),
                icon: Icon(
                  AppIcons.delete,
                  size: 20,
                  color: semantic.danger,
                ),
                tooltip: context.l10n.delete,
                onPressed: () => _deleteCategory(category),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildUnitsList(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    final (accent, container) = AppTone.info.resolveColors(context);
    if (_units.isEmpty) {
      return EmptyStateView(
        icon: AppIcons.straighten,
        title: context.tr(
          'لا توجد وحدات قياس مسجلة بعد',
          'No units added yet',
        ),
        hint: context.tr(
          'أضف وحدات قياس صحيحة أو كسرية لتعريف أصنافك',
          'Add whole or fractional units to define your products',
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
      itemCount: _units.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final unit = _units[index];
        return AppCard(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: container,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Icon(AppIcons.straighten, color: accent, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      unit.name,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: semantic.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        StatusPill(
                          label: unit.symbol,
                          tone: AppTone.neutral,
                        ),
                        StatusPill(
                          label: unit.isFractional
                              ? context.tr('كسرية', 'Fractional')
                              : context.tr('صحيحة', 'Whole'),
                          tone: unit.isFractional
                              ? AppTone.info
                              : AppTone.neutral,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                key: ValueKey('edit-unit-${unit.id}'),
                icon: const Icon(AppIcons.edit, size: 20),
                tooltip: context.l10n.edit,
                onPressed: () => _editUnit(unit),
              ),
              IconButton(
                key: ValueKey('delete-unit-${unit.id}'),
                icon: Icon(
                  AppIcons.delete,
                  size: 20,
                  color: semantic.danger,
                ),
                tooltip: context.l10n.delete,
                onPressed: () => _deleteUnit(unit),
              ),
            ],
          ),
        );
      },
    );
  }
}
