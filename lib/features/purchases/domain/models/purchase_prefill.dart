import 'package:equatable/equatable.dart';

import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';

class PurchasePrefillLine extends Equatable {
  const PurchasePrefillLine({
    required this.productId,
    required this.quantity,
    this.unitCost,
  });

  final String productId;
  final Quantity quantity;
  final Money? unitCost;

  @override
  List<Object?> get props => [productId, quantity, unitCost];
}

class PurchasePrefillRequest extends Equatable {
  const PurchasePrefillRequest({
    this.supplierId,
    this.notes,
    this.lines = const [],
  });

  final String? supplierId;
  final String? notes;
  final List<PurchasePrefillLine> lines;

  bool get isEmpty => lines.isEmpty;

  @override
  List<Object?> get props => [supplierId, notes, lines];
}
