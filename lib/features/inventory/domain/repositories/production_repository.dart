import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';

/// One batch. All quantities refer to the selected products' base units.
class ProductionOrder {
  ProductionOrder({
    required this.id,
    required this.merchantId,
    required this.branchId,
    required this.outputProductId,
    required this.outputQuantity,
    required Map<String, Quantity> materials,
  }) : materials = Map.unmodifiable(materials);

  final String id;
  final String merchantId;
  final String branchId;
  final String outputProductId;
  final Quantity outputQuantity;
  final Map<String, Quantity> materials;
}

class ProductionQuote {
  const ProductionQuote({
    required this.totalCost,
    required this.unitCost,
    required this.revision,
    required this.sessionId,
  });

  final Money totalCost;
  final Money unitCost;
  final String revision;
  final String sessionId;
}

abstract interface class ProductionRepository {
  Future<ProductionQuote> preview(ProductionOrder order);

  /// Posts all issues and the receipt together. Reuse the order ID on retry.
  Future<void> complete(ProductionOrder order, ProductionQuote quote);
}
