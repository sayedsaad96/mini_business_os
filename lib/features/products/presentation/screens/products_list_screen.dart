import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/app_strings.dart';
import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/page_layout.dart';
import '../../../../core/ui/search_field.dart';
import '../../../../core/ui/section_header.dart';
import '../../../../core/ui/state_views.dart';
import '../../../../core/ui/status_pill.dart';
import '../../domain/models/product.dart';
import '../../domain/models/product_item_type.dart';
import '../cubit/products_cubit.dart';
import '../cubit/products_state.dart';

class ProductsListScreen extends StatelessWidget {
  const ProductsListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => getIt<ProductsCubit>()..loadProducts(),
      child: const _ProductsListView(),
    );
  }
}

class _ProductsListView extends StatefulWidget {
  const _ProductsListView();

  @override
  State<_ProductsListView> createState() => _ProductsListViewState();
}

class _ProductsListViewState extends State<_ProductsListView> {
  final _searchController = TextEditingController();
  bool _onlyInactive = false;
  ProductItemType? _selectedItemType;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openEditProduct(BuildContext context, Product product) async {
    await context.push('/products/${product.id}/edit');
    if (context.mounted) {
      context.read<ProductsCubit>().loadProducts();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: AppBarTitle(
          icon: AppIcons.products,
          title: context.tr('المنتجات والأصناف', 'Products & Items'),
          tone: AppTone.success,
        ),
        actions: [
          if (MediaQuery.sizeOf(context).width >= 600)
            TextButton.icon(
              key: const Key('products-catalog-setup-button'),
              icon: const Icon(AppIcons.category, size: 18),
              label: Text(
                context.tr('التصنيفات والوحدات', 'Categories & Units'),
              ),
              onPressed: () async {
                await context.push('/products/catalog-setup');
                if (context.mounted) {
                  context.read<ProductsCubit>().loadProducts();
                }
              },
            )
          else
            IconButton(
              key: const Key('products-catalog-setup-button'),
              icon: const Icon(AppIcons.category),
              tooltip: context.tr('التصنيفات والوحدات', 'Categories & Units'),
              onPressed: () async {
                await context.push('/products/catalog-setup');
                if (context.mounted) {
                  context.read<ProductsCubit>().loadProducts();
                }
              },
            ),
          IconButton(
            icon: const Icon(AppIcons.refresh),
            tooltip: context.tr('تحديث القائمة', 'Refresh list'),
            onPressed: () => context.read<ProductsCubit>().loadProducts(),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await context.push('/products/new');
          if (context.mounted) {
            context.read<ProductsCubit>().loadProducts();
          }
        },
        icon: const Icon(AppIcons.add),
        label: Text(context.tr('إضافة صنف جديد', 'Add New Product')),
      ),
      body: PageContainer(
        maxWidth: 1080,
        child: Column(
          children: [
            _buildSearchAndFilters(context),
            Expanded(
            child: BlocBuilder<ProductsCubit, ProductsState>(
              builder: (context, state) {
                Widget content;
                if (state is ProductsLoading) {
                  content = const KeyedSubtree(
                    key: ValueKey('loading'),
                    child: LoadingView(items: 6),
                  );
                } else if (state is ProductsError) {
                  content = KeyedSubtree(
                    key: const ValueKey('error'),
                    child: ErrorStateView(
                      message: state.message,
                      onRetry: () => context.read<ProductsCubit>().loadProducts(),
                    ),
                  );
                } else if (state is ProductsLoaded) {
                  final visibleProducts = state.products.where((p) {
                    if (_onlyInactive && p.isActive) return false;
                    if (_selectedItemType != null &&
                        p.itemType != _selectedItemType) {
                      return false;
                    }
                    return true;
                  }).toList();
                  if (visibleProducts.isEmpty && state.reviewProducts.isEmpty) {
                    final hasActiveFilter = state.selectedCategoryId != null ||
                        state.searchQuery.trim().isNotEmpty ||
                        _onlyInactive ||
                        _selectedItemType != null;
                    content = KeyedSubtree(
                      key: ValueKey(hasActiveFilter ? 'empty-filtered' : 'empty'),
                      child: _buildEmptyState(
                        context,
                        hasActiveFilter: hasActiveFilter,
                      ),
                    );
                  } else {
                    content = KeyedSubtree(
                      key: const ValueKey('content'),
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg,
                          AppSpacing.lg,
                          AppSpacing.lg,
                          88,
                        ),
                        itemCount: visibleProducts.length +
                            (state.reviewProducts.isEmpty ? 0 : state.reviewProducts.length + 1),
                        separatorBuilder: (context, index) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          if (index < visibleProducts.length) {
                            return StaggeredEntrance(
                              index: index,
                              child: _buildProductCard(
                                context,
                                visibleProducts[index],
                              ),
                            );
                          }
                          if (index == visibleProducts.length) {
                            return SectionHeader(
                              title: context.tr(
                                'أصناف تحتاج إلى مراجعة الفرع (للقراءة فقط)',
                                'Products needing branch review (read-only)',
                              ),
                            );
                          }
                          return StaggeredEntrance(
                            index: index,
                            child: _buildProductCard(
                              context,
                              state.reviewProducts[index - visibleProducts.length - 1],
                              isReadOnly: true,
                            ),
                          );
                        },
                      ),
                    );
                  }
                } else {
                  content = const SizedBox.shrink();
                }
                return AppSwitcher(child: content);
              },
            ),
          ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchAndFilters(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.sm),
      child: Column(
        children: [
          SearchField(
            controller: _searchController,
            hintText: context.tr(
              'ابحث بالاسم أو الباركود...',
              'Search by name or barcode...',
            ),
            onChanged: (val) => context.read<ProductsCubit>().search(val),
          ),
          const SizedBox(height: 10),
          BlocBuilder<ProductsCubit, ProductsState>(
            builder: (context, state) {
              if (state is! ProductsLoaded) {
                return const SizedBox.shrink();
              }
              final inactiveCount =
                  state.products.where((p) => !p.isActive).length;
              final showInactiveChip = inactiveCount > 0 || _onlyInactive;
              final presentItemTypes = state.products
                  .map((p) => p.itemType)
                  .toSet();
              final showItemTypeChips =
                  presentItemTypes.any((t) => t != ProductItemType.finishedGood) ||
                  _selectedItemType != null;
              if (state.categories.isEmpty &&
                  !showInactiveChip &&
                  !showItemTypeChips) {
                return const SizedBox.shrink();
              }

              final isAll =
                  state.selectedCategoryId == null &&
                  !_onlyInactive &&
                  _selectedItemType == null;

              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    FilterChip(
                      label: Text(context.tr('الكل', 'All')),
                      selected: isAll,
                      onSelected: (_) {
                        setState(() {
                          _onlyInactive = false;
                          _selectedItemType = null;
                        });
                        context.read<ProductsCubit>().filterByCategory(null);
                      },
                    ),
                    if (showItemTypeChips) ...[
                      for (final type in ProductItemType.values.where(
                        (t) =>
                            presentItemTypes.contains(t) ||
                            t == _selectedItemType,
                      )) ...[
                        const SizedBox(width: 8),
                        FilterChip(
                          key: Key('products-filter-type-${type.dbValue}'),
                          label: Text(type.localizedName(context.isEnglish)),
                          selected: _selectedItemType == type,
                          onSelected: (selected) => setState(
                            () => _selectedItemType = selected ? type : null,
                          ),
                        ),
                      ],
                    ],
                    if (showInactiveChip) ...[
                      const SizedBox(width: 8),
                      FilterChip(
                        key: const Key('products-filter-inactive'),
                        label: Text(
                          context.tr(
                            'الموقوفة ($inactiveCount)',
                            'Inactive ($inactiveCount)',
                          ),
                        ),
                        selected: _onlyInactive,
                        onSelected: (selected) =>
                            setState(() => _onlyInactive = selected),
                      ),
                    ],
                    const SizedBox(width: 8),
                    ...state.categories.map((c) {
                      final isSelected = state.selectedCategoryId == c.id;
                      return Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: FilterChip(
                          label: Text(c.name),
                          selected: isSelected,
                          onSelected: (_) =>
                              context.read<ProductsCubit>().filterByCategory(isSelected ? null : c.id),
                        ),
                      );
                    }),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildProductCard(
    BuildContext context,
    Product product, {
    bool isReadOnly = false,
  }) {
    final semantic = AppSemanticColors.of(context);
    final (accent, container) = AppTone.success.resolveColors(context);

    final card = AppCard(
      onTap: isReadOnly ? null : () => _openEditProduct(context, product),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: container,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Icon(AppIcons.products, color: accent, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15.5,
                        color: semantic.textPrimary,
                      ),
                    ),
                    if (product.categoryName != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        product.categoryName!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    context.formatMoney(product.defaultSellingPrice),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                      fontFeatures: AppTypography.tabularFigures,
                      color: semantic.success,
                    ),
                  ),
                  Text(
                    context.tr(
                      'التكلفة: ${context.formatMoney(product.purchaseCost)}',
                      'Cost: ${context.formatMoney(product.purchaseCost)}',
                    ),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontFeatures: AppTypography.tabularFigures,
                      color: semantic.textSecondary,
                    ),
                  ),
                ],
              ),
              if (!isReadOnly) ...[
                const SizedBox(width: 4),
                IconButton(
                  key: ValueKey('edit-product-${product.id}'),
                  icon: const Icon(AppIcons.edit, size: 20),
                  tooltip: context.tr('تعديل الصنف', 'Edit Product'),
                  onPressed: () => _openEditProduct(context, product),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: semantic.gridDivider),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (!product.isActive)
                StatusPill(
                  label: context.tr('موقوف', 'Inactive'),
                  tone: AppTone.warning,
                ),
              if (product.itemType != ProductItemType.finishedGood)
                StatusPill(
                  label: product.itemType.localizedName(context.isEnglish),
                  tone: AppTone.info,
                ),
              if (!product.isSellable)
                StatusPill(
                  label: context.tr('غير مخصص للبيع', 'Not for sale'),
                  tone: AppTone.neutral,
                ),
              if (!product.trackStock)
                StatusPill(
                  label: context.tr(
                    'خدمة بدون مخزون',
                    'Service (no stock)',
                  ),
                  tone: AppTone.info,
                ),
              StatusPill(
                label: context.tr(
                  'الوحدة: ${product.baseUnit.name}',
                  'Unit: ${product.baseUnit.name}',
                ),
                tone: AppTone.neutral,
              ),
              if (product.sku != null && product.sku!.isNotEmpty)
                StatusPill(
                  label: 'SKU: ${product.sku}',
                  icon: AppIcons.tag,
                  tone: AppTone.neutral,
                ),
              if (product.barcode != null)
                StatusPill(
                  label: product.barcode!,
                  icon: AppIcons.qrCode,
                  tone: AppTone.neutral,
                ),
              for (final pack in product.packagingUnits)
                StatusPill(
                  label: context.tr(
                    'عبوة: ${pack.unit.name} (${pack.conversionFactor})',
                    'Pack: ${pack.unit.name} (${pack.conversionFactor})',
                  ),
                  tone: AppTone.success,
                ),
            ],
          ),
        ],
      ),
    );
    return Opacity(
      opacity: product.isActive ? 1.0 : 0.72,
      child: card,
    );
  }

  Widget _buildEmptyState(BuildContext context, {bool hasActiveFilter = false}) {
    if (hasActiveFilter) {
      return EmptyStateView(
        icon: AppIcons.search,
        title: context.tr(
          'لا توجد أصناف مطابقة للفلتر أو البحث',
          'No matching products',
        ),
        hint: context.tr(
          'جرّب تغيير كلمة البحث أو إعادة ضبط الفلتر لعرض كل الأصناف',
          'Try a different search term or reset filters to view all products',
        ),
        action: OutlinedButton.icon(
          onPressed: () {
            _searchController.clear();
            setState(() {
              _onlyInactive = false;
              _selectedItemType = null;
            });
            final cubit = context.read<ProductsCubit>();
            cubit.search('');
            cubit.filterByCategory(null);
          },
          icon: const Icon(AppIcons.close),
          label: Text(context.tr('إعادة ضبط الفلتر', 'Reset Filters')),
        ),
      );
    }
    return EmptyStateView(
      icon: AppIcons.products,
      title: context.tr(
        'لا توجد أصناف مسجلة حتى الآن',
        'No products added yet',
      ),
      hint: context.tr(
        'اضغط على زر "إضافة صنف جديد" لبدء بناء كتالوج الأصناف',
        'Tap "Add New Product" to start building your catalog',
      ),
      action: FilledButton.icon(
        onPressed: () async {
          await context.push('/products/new');
          if (context.mounted) {
            context.read<ProductsCubit>().loadProducts();
          }
        },
        icon: const Icon(AppIcons.add),
        label: Text(context.tr('إضافة صنفك الأول', 'Add Your First Product')),
      ),
    );
  }
}
