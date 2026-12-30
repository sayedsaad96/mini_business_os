import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../models/work_order.dart';

abstract class WorkOrderRepository {
  Future<List<WorkOrder>> getWorkOrders({
    required String merchantId,
    required String branchId,
    WorkOrderStatus? status,
  });

  Future<WorkOrder?> getWorkOrderById(
    String id, {
    required String merchantId,
    required String branchId,
  });

  Future<WorkOrder> createWorkOrder({
    required String merchantId,
    required String branchId,
    String? bomId,
    required String outputProductId,
    required String outputUnitId,
    required Quantity plannedQuantity,
    String? sourceWarehouseId,
    String? targetWarehouseId,
    String? batchCode,
    DateTime? expiryDate,
    String? notes,
    String? createdByUserId,
    List<WorkOrderMaterialDraft>? customMaterials,
  });

  Future<WorkOrder> startAndIssueMaterials({
    required String orderId,
    required String merchantId,
    required String branchId,
    Map<String, Quantity>? customIssueQuantities,
    String? warehouseId,
  });

  Future<WorkOrder> issueAdditionalMaterial({
    required String orderId,
    required String merchantId,
    required String branchId,
    required String materialProductId,
    required Quantity quantity,
    String? warehouseId,
  });

  Future<WorkOrder> returnMaterial({
    required String orderId,
    required String merchantId,
    required String branchId,
    required String materialProductId,
    required Quantity quantity,
    String? warehouseId,
  });

  Future<WorkOrder> addCost({
    required String orderId,
    required String merchantId,
    required String branchId,
    required WorkOrderCostType costType,
    required String description,
    required Money amount,
    String? moneyAccountId,
    String? expenseId,
    String? createdByUserId,
  });

  Future<WorkOrder> removeCost({
    required String orderId,
    required String costId,
    required String merchantId,
    required String branchId,
  });

  Future<WorkOrder> completeWorkOrder({
    required String orderId,
    required String merchantId,
    required String branchId,
    required Quantity producedQuantity,
    Quantity? scrapQuantity,
    String? targetWarehouseId,
    String? batchCode,
    DateTime? expiryDate,
    String? notes,
  });

  Future<WorkOrder> cancelWorkOrder({
    required String orderId,
    required String merchantId,
    required String branchId,
    String? reason,
  });
}
