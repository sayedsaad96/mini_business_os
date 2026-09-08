import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../activation/domain/models/business_preset.dart';
import '../models/category.dart';
import '../models/product.dart';
import '../models/unit.dart';

abstract class ProductRepository {
  Future<List<Product>> getProducts({String? query, String? categoryId});
  Future<Product?> getProductById(String id);
  Future<Product?> getProductByBarcode(String barcode);
  Future<Product> saveProduct(
    Product product, {
    String? branchId,
    Quantity? initialStock,
    Money? initialCost,
  });
  Future<List<Category>> getCategories();
  Future<Category> createCategory(String name, {String? description});
  Future<List<Unit>> getUnits();
  Future<Unit> createUnit(String name, String symbol, {int scale = 1});
  Future<void> seedDefaultsIfEmpty(BusinessPreset preset);
}
