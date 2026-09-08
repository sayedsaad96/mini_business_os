import 'package:equatable/equatable.dart';
import '../../../../core/money/money.dart';
import 'unit.dart';

class ProductPackagingUnit extends Equatable {
  final String id;
  final String productId;
  final Unit unit;
  final int conversionFactor; // multiplier relative to base unit
  final String? barcode;
  final Money? sellingPrice; // optional override for packaging

  const ProductPackagingUnit({
    required this.id,
    required this.productId,
    required this.unit,
    required this.conversionFactor,
    this.barcode,
    this.sellingPrice,
  });

  /// Converts package count to base units count (e.g. 5 boxes * 12 = 60 pieces)
  int toBaseQuantityUnits(int packageCount) => packageCount * conversionFactor;

  @override
  List<Object?> get props => [id, productId, unit, conversionFactor, barcode, sellingPrice];
}
