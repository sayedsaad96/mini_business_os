import '../../../../core/quantity/quantity.dart';
import '../models/warehouse.dart';

abstract class WarehouseRepository {
  Future<List<Warehouse>> getWarehouses({
    required String merchantId,
    required String branchId,
    bool includeInactive = false,
  });

  Future<void> seedDefaultWarehousesIfEmpty({
    required String merchantId,
    required String branchId,
    bool forManufacturing = false,
  });

  Future<Warehouse> saveWarehouse(Warehouse warehouse);

  Future<List<WarehouseStockItem>> getWarehouseStock({
    required String merchantId,
    required String branchId,
    String? warehouseId,
    String? productId,
  });

  Future<void> adjustWarehouseStock({
    required String merchantId,
    required String branchId,
    required String warehouseId,
    required String productId,
    required Quantity delta,
    bool allowNegative = false,
  });

  Future<WarehouseTransfer> transferBetweenWarehouses({
    required String merchantId,
    required String branchId,
    required String fromWarehouseId,
    required String toWarehouseId,
    required String productId,
    required Quantity quantity,
    String? notes,
    String? createdByUserId,
  });

  Future<List<WarehouseTransfer>> getWarehouseTransfers({
    required String merchantId,
    required String branchId,
    int limit = 50,
  });
}
