import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/di/injection.dart';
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
            icon: const Icon(Icons.refresh),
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
        backgroundColor: AppTheme.emeraldAction,
        icon: const Icon(Icons.add, color: Colors.white),
        label: const Text('إضافة صنف جديد', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
      ),
      body: Directionality(
        textDirection: TextDirection.rtl,
        child: Column(
          children: [
            _buildSearchAndFilters(context),
            Expanded(
              child: BlocBuilder<ProductsCubit, ProductsState>(
                builder: (context, state) {
                  if (state is ProductsLoading) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  if (state is ProductsError) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.error_outline, size: 48, color: AppTheme.roseDanger),
                          const SizedBox(height: 12),
                          Text(state.message, style: const TextStyle(color: AppTheme.slateSecondary)),
                          const SizedBox(height: 12),
                          ElevatedButton(
                            onPressed: () => context.read<ProductsCubit>().loadProducts(),
                            child: const Text('إعادة المحاولة'),
                          ),
                        ],
                      ),
                    );
                  }

                  if (state is ProductsLoaded) {
                    if (state.products.isEmpty && state.reviewProducts.isEmpty) {
                      return _buildEmptyState(context);
                    }

                    return ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: state.products.length + (state.reviewProducts.isEmpty ? 0 : state.reviewProducts.length + 1),
                      separatorBuilder: (context, index) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        if (index < state.products.length) {
                          return _buildProductCard(context, state.products[index]);
                        }
                        if (index == state.products.length) {
                          return const Text('أصناف تحتاج إلى مراجعة الفرع (للقراءة فقط)',
                              style: TextStyle(fontWeight: FontWeight.bold));
                        }
                        return _buildProductCard(context, state.reviewProducts[index - state.products.length - 1]);
                      },
                    );
                  }

                  return const SizedBox.shrink();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchAndFilters(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      color: Colors.white,
      child: Column(
        children: [
          TextField(
            controller: _searchController,
            decoration: InputDecoration(
              hintText: 'ابحث بالاسم أو الباركود...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _searchController.clear();
                        context.read<ProductsCubit>().search('');
                      },
                    )
                  : null,
            ),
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
                          onSelected: (_) => context.read<ProductsCubit>().filterByCategory(isSelected ? null : c.id),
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
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.emeraldLight,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.inventory_2_rounded, color: AppTheme.emeraldAction, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppTheme.slatePrimary),
                      ),
                      if (product.categoryName != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          product.categoryName!,
                          style: const TextStyle(fontSize: 12, color: AppTheme.slateSecondary),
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
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppTheme.emeraldAction),
                    ),
                    Text(
                      'التكلفة: ${product.purchaseCost.formatArabic()}',
                      style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            const Divider(height: 1, color: Color(0xFFF1F5F9)),
            const SizedBox(height: 8),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'الوحدة: ${product.baseUnit.name}',
                    style: const TextStyle(fontSize: 11, color: AppTheme.slatePrimary),
                  ),
                ),
                if (product.barcode != null) ...[
                  const SizedBox(width: 8),
                  Row(
                    children: [
                      const Icon(Icons.qr_code, size: 14, color: AppTheme.slateSecondary),
                      const SizedBox(width: 4),
                      Text(
                        product.barcode!,
                        style: const TextStyle(fontSize: 11, color: AppTheme.slateSecondary),
                      ),
                    ],
                  ),
                ],
                const Spacer(),
                if (product.packagingUnits.isNotEmpty) ...[
                  Text(
                    'عبوة: ${product.packagingUnits.first.unit.name} (${product.packagingUnits.first.conversionFactor})',
                    style: const TextStyle(fontSize: 11, color: AppTheme.emeraldAction, fontWeight: FontWeight.bold),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.inbox_rounded, size: 64, color: AppTheme.slateSecondary),
          const SizedBox(height: 12),
          const Text(
            'لا توجد أصناف مسجلة حتى الآن',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppTheme.slatePrimary),
          ),
          const SizedBox(height: 6),
          const Text(
            'اضغط على زر "إضافة صنف جديد" لبدء بناء كتالوج الأصناف',
            style: TextStyle(color: AppTheme.slateSecondary, fontSize: 13),
          ),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            onPressed: () async {
              await context.push('/products/new');
              if (context.mounted) {
                context.read<ProductsCubit>().loadProducts();
              }
            },
            icon: const Icon(Icons.add),
            label: const Text('إضافة صنفك الأول'),
          ),
        ],
      ),
    );
  }
}
