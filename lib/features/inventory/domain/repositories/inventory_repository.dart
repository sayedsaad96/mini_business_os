import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../models/stock_level.dart';
import '../models/stock_movement.dart';

abstract class InventoryRepository {
  Future<List<StockLevel>> getStockLevels(String branchId, {String? query, String? categoryId});
  Future<StockLevel?> getStockLevel(String branchId, String productId);
  Future<List<StockMovement>> getMovements(String branchId, {String? productId, int limit = 50});
  Future<StockMovement> recordMovement(StockMovement movement, {bool enqueueLegacy = true});
  Future<StockMovement> adjustStock({
    required String branchId,
    required String productId,
    required Quantity actualQuantity,
    required String reason,
    required String userId,
  });
  Future<StockMovement> recordDamage({
    required String branchId,
    required String productId,
    required Quantity damagedQuantity,
    required String reason,
    required String userId,
  });
  Future<Money> getTotalInventoryValuation(String branchId);
}
