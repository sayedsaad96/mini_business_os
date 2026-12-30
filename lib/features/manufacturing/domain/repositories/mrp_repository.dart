import '../models/mrp_plan.dart';

abstract class MrpRepository {
  Future<MrpPlanSummary> calculateRequirements({
    required String merchantId,
    required String branchId,
    String? warehouseId,
    List<MrpDemandTarget> simulatedTargets = const [],
    bool includeReorderAlerts = true,
  });

  Future<MrpPlanSummary> calculateForWorkOrder({
    required String orderId,
    required String merchantId,
    required String branchId,
  });
}
