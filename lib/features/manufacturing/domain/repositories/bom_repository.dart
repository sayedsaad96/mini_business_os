import '../models/bill_of_material.dart';

abstract class BomRepository {
  Future<List<BillOfMaterial>> getBoms({
    required String merchantId,
    required String branchId,
    String? outputProductId,
    bool includeInactive = false,
  });

  Future<BillOfMaterial?> getBomById(
    String id, {
    required String merchantId,
    required String branchId,
  });

  Future<BillOfMaterial> saveBom(
    BillOfMaterial bom, {
    bool createNewVersion = false,
  });

  Future<void> archiveBom(
    String id, {
    required String merchantId,
    required String branchId,
  });

  Future<BomCostEstimate> estimateBomCost(
    String bomId, {
    required String merchantId,
    required String branchId,
  });
}
