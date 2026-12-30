import 'package:equatable/equatable.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';

enum StockMovementType {
  opening('رصيد افتتاحي', 'Opening Balance'),
  purchase('توريد مشتريات', 'Purchase Receipt'),
  purchasePriceRevaluation('تعديل قيمة مخزون مشتريات', 'Purchase Cost Revaluation'),
  saleReturnPriceRevaluation('تسوية قيمة مرتجع بعد تصحيح سعر الشراء', 'Return Value Revaluation'),
  sale('صرف مبيعات', 'Sales Issue'),
  saleReturn('مرتجع مبيعات', 'Sales Return'),
  purchaseReturn('مرتجع مشتريات', 'Purchase Return'),
  damage('هالك / تالف', 'Damaged'),
  loss('عجز / مفقود', 'Loss / Shortage'),
  adjustmentIn('تسوية بالزيادة', 'Adjustment (+)'),
  adjustmentOut('تسوية بالعجز', 'Adjustment (-)'),
  productionIssue('صرف خامات', 'Material issue'),
  productionReturn('رد فائض خامات', 'Material Return'),
  productionReceipt('استلام إنتاج', 'Production receipt'),
  productionScrap('هالك إنتاج', 'Production Scrap'),
  transfer('تحويل بين الفروع', 'Branch Transfer');

  final String arabicName;
  final String englishName;
  const StockMovementType(this.arabicName, this.englishName);

  String localizedName(bool isEnglish) => isEnglish ? englishName : arabicName;

  bool get isIncrement =>
      this == opening ||
      this == purchase ||
      this == saleReturn ||
      this == productionReturn ||
      this == productionReceipt ||
      this == adjustmentIn;
  bool get isDecrement =>
      this == sale ||
      this == purchaseReturn ||
      this == damage ||
      this == loss ||
      this == productionIssue ||
      this == productionScrap ||
      this == adjustmentOut;
  bool get isValueRevaluation =>
      this == purchasePriceRevaluation || this == saleReturnPriceRevaluation;

  static StockMovementType fromString(String val) {
    switch (val) {
      case 'opening':
        return StockMovementType.opening;
      case 'purchase':
        return StockMovementType.purchase;
      case 'purchase_price_revaluation':
        return StockMovementType.purchasePriceRevaluation;
      case 'sale_return_price_revaluation':
        return StockMovementType.saleReturnPriceRevaluation;
      case 'sale':
        return StockMovementType.sale;
      case 'sale_return':
        return StockMovementType.saleReturn;
      case 'purchase_return':
        return StockMovementType.purchaseReturn;
      case 'damage':
        return StockMovementType.damage;
      case 'loss':
        return StockMovementType.loss;
      case 'adjustment_in':
        return StockMovementType.adjustmentIn;
      case 'adjustment_out':
        return StockMovementType.adjustmentOut;
      case 'production_issue':
        return StockMovementType.productionIssue;
      case 'production_return':
        return StockMovementType.productionReturn;
      case 'production_receipt':
        return StockMovementType.productionReceipt;
      case 'production_scrap':
        return StockMovementType.productionScrap;
      case 'transfer':
        return StockMovementType.transfer;
      default:
        return StockMovementType.adjustmentIn;
    }
  }

  String toDbString() {
    switch (this) {
      case StockMovementType.opening:
        return 'opening';
      case StockMovementType.purchase:
        return 'purchase';
      case StockMovementType.purchasePriceRevaluation:
        return 'purchase_price_revaluation';
      case StockMovementType.saleReturnPriceRevaluation:
        return 'sale_return_price_revaluation';
      case StockMovementType.sale:
        return 'sale';
      case StockMovementType.saleReturn:
        return 'sale_return';
      case StockMovementType.purchaseReturn:
        return 'purchase_return';
      case StockMovementType.damage:
        return 'damage';
      case StockMovementType.loss:
        return 'loss';
      case StockMovementType.adjustmentIn:
        return 'adjustment_in';
      case StockMovementType.adjustmentOut:
        return 'adjustment_out';
      case StockMovementType.productionIssue:
        return 'production_issue';
      case StockMovementType.productionReturn:
        return 'production_return';
      case StockMovementType.productionReceipt:
        return 'production_receipt';
      case StockMovementType.productionScrap:
        return 'production_scrap';
      case StockMovementType.transfer:
        return 'transfer';
    }
  }
}

class StockMovement extends Equatable {
  final String id;
  final String merchantId;
  final String branchId;
  final String productId;
  final String? productName;
  final StockMovementType movementType;
  final Quantity quantity;
  final Money costPrice;
  final Money? inventoryValueChange;
  final String? referenceType;
  final String? referenceId;
  final String? notes;
  final String? warehouseId;
  final DateTime createdAt;
  final String? createdByUserId;

  const StockMovement({
    required this.id,
    required this.merchantId,
    required this.branchId,
    required this.productId,
    this.productName,
    required this.movementType,
    required this.quantity,
    required this.costPrice,
    this.inventoryValueChange,
    this.referenceType,
    this.referenceId,
    this.notes,
    this.warehouseId,
    required this.createdAt,
    this.createdByUserId,
  });

  @override
  List<Object?> get props => [
        id,
        merchantId,
        branchId,
        productId,
        productName,
        movementType,
        quantity,
        costPrice,
        inventoryValueChange,
        referenceType,
        referenceId,
        notes,
        warehouseId,
        createdAt,
        createdByUserId,
      ];
}
