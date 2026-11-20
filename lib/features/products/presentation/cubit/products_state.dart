import 'package:equatable/equatable.dart';
import '../../domain/models/category.dart';
import '../../domain/models/product.dart';
import '../../domain/models/unit.dart';

abstract class ProductsState extends Equatable {
  const ProductsState();

  @override
  List<Object?> get props => [];
}

class ProductsInitial extends ProductsState {}

class ProductsLoading extends ProductsState {}

class ProductsLoaded extends ProductsState {
  final List<Product> products;
  final List<Product> reviewProducts;
  final List<Category> categories;
  final List<Unit> units;
  final String? selectedCategoryId;
  final String searchQuery;

  const ProductsLoaded({
    required this.products,
    this.reviewProducts = const [],
    required this.categories,
    required this.units,
    this.selectedCategoryId,
    this.searchQuery = '',
  });

  ProductsLoaded copyWith({
    List<Product>? products,
    List<Product>? reviewProducts,
    List<Category>? categories,
    List<Unit>? units,
    String? selectedCategoryId,
    bool clearCategory = false,
    String? searchQuery,
  }) {
    return ProductsLoaded(
      products: products ?? this.products,
      reviewProducts: reviewProducts ?? this.reviewProducts,
      categories: categories ?? this.categories,
      units: units ?? this.units,
      selectedCategoryId: clearCategory ? null : (selectedCategoryId ?? this.selectedCategoryId),
      searchQuery: searchQuery ?? this.searchQuery,
    );
  }

  @override
  List<Object?> get props => [products, reviewProducts, categories, units, selectedCategoryId, searchQuery];
}

class ProductsError extends ProductsState {
  final String message;

  const ProductsError(this.message);

  @override
  List<Object?> get props => [message];
}
