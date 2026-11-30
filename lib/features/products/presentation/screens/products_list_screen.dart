import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/design/app_colors.dart';
import '../../../../core/design/app_icons.dart';
import '../../../../core/design/app_tone.dart';
import '../../../../core/design/design_tokens.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/motion/motion.dart';
import '../../../../core/ui/app_card.dart';
import '../../../../core/ui/loading_view.dart';
import '../../../../core/ui/search_field.dart';
import '../../../../core/ui/section_header.dart';
import '../../../../core/ui/state_views.dart';
import '../../domain/models/product.dart';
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

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('المنتجات والأصناف (Products)'),
        actions: [
          IconButton(
            icon: const Icon(AppIcons.refresh),
            tooltip: 'تحديث القائمة',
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
        label: const Text('إضافة صنف جديد'),
      ),
      body: Column(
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
                  if (state.products.isEmpty && state.reviewProducts.isEmpty) {
                    content = KeyedSubtree(
                      key: const ValueKey('empty'),
                      child: _buildEmptyState(context),
                    );
                  } else {
                    content = KeyedSubtree(
                      key: const ValueKey('content'),
                      child: ListView.separated(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        itemCount: state.products.length +
                            (state.reviewProducts.isEmpty ? 0 : state.reviewProducts.length + 1),
                        separatorBuilder: (context, index) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          if (index < state.products.length) {
                            return StaggeredEntrance(
                              index: index,
                              child: _buildProductCard(context, state.products[index]),
                            );
                          }
                          if (index == state.products.length) {
                            return const SectionHeader(
                              title: 'أصناف تحتاج إلى مراجعة الفرع (للقراءة فقط)',
                            );
                          }
                          return StaggeredEntrance(
                            index: index,
                            child: _buildProductCard(
                              context,
                              state.reviewProducts[index - state.products.length - 1],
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
    );
  }

  Widget _buildSearchAndFilters(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.sm),
      child: Column(
        children: [
          SearchField(
            controller: _searchController,
            hintText: 'ابحث بالاسم أو الباركود...',
            onChanged: (val) => context.read<ProductsCubit>().search(val),
          ),
          const SizedBox(height: 10),
          BlocBuilder<ProductsCubit, ProductsState>(
            builder: (context, state) {
              if (state is! ProductsLoaded || state.categories.isEmpty) {
                return const SizedBox.shrink();
              }

              final isAll = state.selectedCategoryId == null;

              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    FilterChip(
                      label: const Text('الكل'),
                      selected: isAll,
                      onSelected: (_) => context.read<ProductsCubit>().filterByCategory(null),
                    ),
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

  Widget _buildProductCard(BuildContext context, Product product) {
    final semantic = AppSemanticColors.of(context);
    final (accent, container) = AppTone.success.resolveColors(context);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: container,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Icon(AppIcons.products, color: accent, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: semantic.textPrimary,
                      ),
                    ),
                    if (product.categoryName != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        product.categoryName!,
                        style: TextStyle(fontSize: 12, color: semantic.textSecondary),
                      ),
                    ],
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    product.defaultSellingPrice.formatArabic(),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: semantic.success,
                    ),
                  ),
                  Text(
                    'التكلفة: ${product.purchaseCost.formatArabic()}',
                    style: TextStyle(fontSize: 11, color: semantic.textSecondary),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: semantic.gridDivider),
          const SizedBox(height: 8),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: semantic.innerTile,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'الوحدة: ${product.baseUnit.name}',
                  style: TextStyle(fontSize: 11, color: semantic.textPrimary),
                ),
              ),
              if (product.barcode != null) ...[
                const SizedBox(width: 8),
                Row(
                  children: [
                    Icon(AppIcons.qrCode, size: 14, color: semantic.textSecondary),
                    const SizedBox(width: 4),
                    Text(
                      product.barcode!,
                      style: TextStyle(fontSize: 11, color: semantic.textSecondary),
                    ),
                  ],
                ),
              ],
              const Spacer(),
              if (product.packagingUnits.isNotEmpty) ...[
                Flexible(
                  child: Text(
                    'عبوة: ${product.packagingUnits.first.unit.name} (${product.packagingUnits.first.conversionFactor})',
                    style: TextStyle(
                      fontSize: 11,
                      color: semantic.success,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return EmptyStateView(
      icon: AppIcons.products,
      title: 'لا توجد أصناف مسجلة حتى الآن',
      hint: 'اضغط على زر "إضافة صنف جديد" لبدء بناء كتالوج الأصناف',
      action: FilledButton.icon(
        onPressed: () async {
          await context.push('/products/new');
          if (context.mounted) {
            context.read<ProductsCubit>().loadProducts();
          }
        },
        icon: const Icon(AppIcons.add),
        label: const Text('إضافة صنفك الأول'),
      ),
    );
  }
}
