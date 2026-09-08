import 'package:equatable/equatable.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';

class StockLevel extends Equatable {
  final String id;
  final String merchantId;
  final String branchId;
  final String productId;
  final Quantity currentQuantity;
  final Money averageCost;
  final Money lastCost;
  final DateTime updatedAt;

  const StockLevel({
    required this.id,
    required this.merchantId,
    required this.branchId,
    required this.productId,
    required this.currentQuantity,
    required this.averageCost,
    required this.lastCost,
    required this.updatedAt,
  });

  /// Computes the total inventory valuation deterministically using integer arithmetic
  Money get totalValuation {
    if (currentQuantity.rawValue <= 0) {
      return const Money(0);
    }
    final totalMinor = (currentQuantity.rawValue * averageCost.minorUnits) ~/ currentQuantity.scale;
    return Money(totalMinor);
  }

  @override
  List<Object?> get props => [
        id,
        merchantId,
        branchId,
        productId,
        currentQuantity,
        averageCost,
        lastCost,
        updatedAt,
      ];
}
