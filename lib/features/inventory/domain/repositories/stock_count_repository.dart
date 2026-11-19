import '../../../../core/quantity/quantity.dart';

enum StockCountStatus { counting, review, posted, cancelled }

class StockCount {
  const StockCount({
    required this.id,
    required this.branchId,
    required this.status,
    required this.blind,
    required this.createdAt,
    required this.items,
    this.reviewedByUserId,
  });

  final String id;
  final String branchId;
  final StockCountStatus status;
  final bool blind;
  final DateTime createdAt;
  final List<StockCountItem> items;
  final String? reviewedByUserId;
}

class StockCountItem {
  const StockCountItem({
    required this.productId,
    required this.productName,
    required this.snapshotQuantity,
    this.countedQuantity,
    this.adjustmentMovementId,
  });

  final String productId;
  final String productName;
  final Quantity snapshotQuantity;
  final Quantity? countedQuantity;
  final String? adjustmentMovementId;
}

abstract interface class StockCountRepository {
  Future<List<StockCount>> listCounts(String branchId);

  Future<StockCount> start({
    required String branchId,
    required Set<String> productIds,
    bool blind = false,
  });

  Future<StockCount> submit({
    required String countId,
    required Map<String, Quantity> quantities,
  });

  Future<StockCount> post(String countId);
  Future<StockCount> cancel(String countId);
}
