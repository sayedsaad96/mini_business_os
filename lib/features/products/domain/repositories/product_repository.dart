import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../activation/domain/models/business_preset.dart';
import '../models/category.dart';
import '../models/product.dart';
import '../models/product_packaging_unit.dart';
import '../models/unit.dart';

abstract class ProductRepository {
  Future<List<Product>> getProducts({
    String? query,
    String? categoryId,
    String? merchantId,
    String? branchId,
    bool reviewOnly = false,
  });
  Future<Product?> getProductById(
    String id, {
    String? merchantId,
    String? branchId,
  });
  Future<Product?> getProductByBarcode(
    String barcode, {
    String? merchantId,
    String? branchId,
  });
  Future<Product> saveProduct(
    Product product, {
    String? branchId,
    Quantity? initialStock,
    Money? initialCost,
  });
  Future<List<Category>> getCategories({String? merchantId, String? branchId});
  Future<Category> createCategory(
    String name, {
    String? description,
    String? merchantId,
    String? branchId,
  });
  Future<Category> updateCategory(
    String id, {
    required String name,
    String? description,
    String? merchantId,
    String? branchId,
  });
  Future<void> deleteCategory(
    String id, {
    String? merchantId,
    String? branchId,
  });
  Future<List<Unit>> getUnits({String? merchantId, String? branchId});
  Future<Unit> createUnit(
    String name,
    String symbol, {
    int scale = 1,
    String? merchantId,
    String? branchId,
  });
  Future<Unit> updateUnit(
    String id, {
    required String name,
    required String symbol,
    int? scale,
    String? merchantId,
    String? branchId,
  });
  Future<void> deleteUnit(
    String id, {
    String? merchantId,
    String? branchId,
  });
  Future<void> seedDefaultsIfEmpty(
    BusinessPreset preset, {
    String? merchantId,
    String? branchId,
  });
}

/// Bounded catalog access for the point of sale.
abstract class PagedProductRepository {
  Future<ProductCatalogPage> getCatalogPage({
    required String merchantId,
    required String branchId,
    String? afterId,
    String? categoryId,
    String query = '',
    int limit = 50,
  });
  Future<ProductScanMatch?> findScanMatch(
    String code, {
    required String merchantId,
    required String branchId,
  });
}

class ProductCatalogPage {
  const ProductCatalogPage(this.products, this.nextCursor);
  final List<Product> products;
  final String? nextCursor;
}

class ProductScanMatch {
  const ProductScanMatch(this.product, this.packaging);
  final Product product;
  final ProductPackagingUnit? packaging;
}
