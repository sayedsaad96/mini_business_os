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
  Future<List<Category>> getCategories({String? merchantId});
  Future<Category> createCategory(String name, {String? description, String? merchantId});
  Future<List<Unit>> getUnits({String? merchantId});
  Future<Unit> createUnit(String name, String symbol, {int scale = 1, String? merchantId});
  Future<void> seedDefaultsIfEmpty(BusinessPreset preset, {String? merchantId});
}
