import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../domain/models/product.dart';
import '../../domain/repositories/product_repository.dart';
import 'products_state.dart';

class ProductsCubit extends Cubit<ProductsState> {
  final ProductRepository _productRepo;
  final String? merchantId;
  final String? branchId;

  ProductsCubit(this._productRepo, {this.merchantId, this.branchId}) : super(ProductsInitial());

  Future<void> loadProducts({String? categoryId, String? query}) async {
    emit(ProductsLoading());
    try {
      final categories = await _productRepo.getCategories(merchantId: merchantId, branchId: branchId);
      final units = await _productRepo.getUnits(merchantId: merchantId, branchId: branchId);
      final products = await _productRepo.getProducts(
        merchantId: merchantId,
        branchId: branchId,
        categoryId: categoryId,
        query: query,
      );
      final reviewProducts = await _productRepo.getProducts(
        merchantId: merchantId, branchId: branchId, query: query,
        categoryId: categoryId, reviewOnly: true,
      );

      emit(ProductsLoaded(
        products: products,
        reviewProducts: reviewProducts,
        categories: categories,
        units: units,
        selectedCategoryId: categoryId,
        searchQuery: query ?? '',
      ));
    } catch (e) {
      emit(ProductsError(e.toString()));
    }
  }

  Future<void> filterByCategory(String? categoryId) async {
    final currentState = state;
    if (currentState is ProductsLoaded) {
      await loadProducts(
        categoryId: categoryId,
        query: currentState.searchQuery,
      );
    } else {
      await loadProducts(categoryId: categoryId);
    }
  }

  Future<void> search(String query) async {
    final currentState = state;
    if (currentState is ProductsLoaded) {
      await loadProducts(
        categoryId: currentState.selectedCategoryId,
        query: query,
      );
    } else {
      await loadProducts(query: query);
    }
  }

  Future<void> saveProduct(
    Product product, {
    String? branchId,
    Quantity? initialStock,
    Money? initialCost,
  }) async {
    try {
      await _productRepo.saveProduct(
        product,
        branchId: branchId,
        initialStock: initialStock,
        initialCost: initialCost,
      );

      final currentState = state;
      final catId = currentState is ProductsLoaded ? currentState.selectedCategoryId : null;
      final q = currentState is ProductsLoaded ? currentState.searchQuery : null;
      await loadProducts(categoryId: catId, query: q);
    } catch (e) {
      emit(ProductsError(e.toString()));
      rethrow;
    }
  }
}
