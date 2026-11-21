import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import 'return_enums.dart';

class ReturnItemRecord {
  final String id;
  final String returnId;
  final String productId;
  final String? sourceInvoiceItemId;
  final String productName;
  final String? unitId;
  final String? unitName;
  final int baseUnitMultiplier;
  final Quantity quantity;
  final Money unitCost;
  final Money unitPrice;
  /// The amount credited before tax.
  final Money totalAmount;

  /// Null when the posted return only records tax at the invoice level.
  final Money? taxAmount;
  final ReturnCondition condition;

  const ReturnItemRecord({
    required this.id,
    required this.returnId,
    required this.productId,
    this.sourceInvoiceItemId,
    required this.productName,
    this.unitId,
    this.unitName,
    this.baseUnitMultiplier = 1,
    required this.quantity,
    required this.unitCost,
    required this.unitPrice,
    required this.totalAmount,
    this.taxAmount,
    this.condition = ReturnCondition.resaleable,
  });

  /// Base quantity in units for inventory calculation
  Quantity get baseQuantity {
    return Quantity(
      quantity.rawValue * baseUnitMultiplier,
      scale: quantity.scale,
    );
  }

  ReturnItemRecord copyWith({
    String? id,
    String? returnId,
    String? productId,
    String? sourceInvoiceItemId,
    String? productName,
    String? unitId,
    String? unitName,
    int? baseUnitMultiplier,
    Quantity? quantity,
    Money? unitCost,
    Money? unitPrice,
    Money? totalAmount,
    Money? taxAmount,
    ReturnCondition? condition,
  }) {
    return ReturnItemRecord(
      id: id ?? this.id,
      returnId: returnId ?? this.returnId,
      productId: productId ?? this.productId,
      sourceInvoiceItemId: sourceInvoiceItemId ?? this.sourceInvoiceItemId,
      productName: productName ?? this.productName,
      unitId: unitId ?? this.unitId,
      unitName: unitName ?? this.unitName,
      baseUnitMultiplier: baseUnitMultiplier ?? this.baseUnitMultiplier,
      quantity: quantity ?? this.quantity,
      unitCost: unitCost ?? this.unitCost,
      unitPrice: unitPrice ?? this.unitPrice,
      totalAmount: totalAmount ?? this.totalAmount,
      taxAmount: taxAmount ?? this.taxAmount,
      condition: condition ?? this.condition,
    );
  }
}
