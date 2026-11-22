import '../quantity/stock_valuation.dart';
import 'app_database.dart';

BigInt inventoryShareOfPurchaseCredit({
  required int netCredit,
  required BigInt received,
  required BigInt issued,
}) {
  final value = StockValuation.fromMinorUnits(netCredit);
  if (issued == BigInt.zero) return value;
  return StockValuation.applyIssue(
    onHandRaw: received,
    carryingValue: value,
    issuedRaw: issued,
  ).remainingValue;
}

bool matchesPurchaseStockSale(StockMovementEntry move, SaleItemEntry line) {
  final quantity =
      BigInt.from(line.quantityValue) * BigInt.from(line.baseUnitMultiplier);
  final delta = move.inventoryValueDelta;
  return move.movementType == 'sale' &&
      move.referenceType == 'sale_invoice' &&
      move.referenceId == line.saleId &&
      move.productId == line.productId &&
      move.quantityValue.isNegative &&
      -move.quantityValue * BigInt.from(line.quantityScale) ==
          quantity * BigInt.from(move.quantityScale) &&
      delta != null &&
      delta <= BigInt.zero &&
      line.issuedInventoryValue == -delta &&
      line.costPriceSnapshot == move.costPrice;
}

bool matchesPurchaseStockReceipt(
  StockMovementEntry move,
  PurchaseItemEntry line,
) {
  final quantity =
      BigInt.from(line.quantityValue) * BigInt.from(line.baseUnitMultiplier);
  final value = StockValuation.fromMinorUnits(
    line.lineNetAmount ?? line.totalCost - (line.invoiceDiscountShare ?? 0),
  );
  return move.movementType == 'purchase' &&
      move.referenceType == 'purchase_invoice' &&
      move.referenceId == line.purchaseId &&
      move.productId == line.productId &&
      move.createdAt == line.createdAt &&
      move.quantityValue > BigInt.zero &&
      move.quantityScale > 0 &&
      line.quantityScale > 0 &&
      quantity > BigInt.zero &&
      move.quantityValue * BigInt.from(line.quantityScale) ==
          quantity * BigInt.from(move.quantityScale) &&
      value >= BigInt.zero &&
      move.inventoryValueDelta == value &&
      move.costPrice == line.newAverageCost;
}

bool matchesEmptyStockRestock(
  StockMovementEntry move,
  PurchaseItemEntry line,
) =>
    matchesPurchaseStockReceipt(move, line) &&
    line.previousAverageCost == 0 &&
    move.costPrice ==
        StockValuation.unitCostMinor(
          move.inventoryValueDelta!,
          move.quantityValue,
          move.quantityScale,
        );

bool purchaseStockWasDepleted(
  StockMovementEntry receipt,
  StockMovementEntry restock,
  Iterable<StockMovementEntry> intervening,
) {
  var quantity = receipt.quantityValue;
  final receiptValue = receipt.inventoryValueDelta;
  if (receiptValue == null || !restock.createdAt.isAfter(receipt.createdAt)) {
    return false;
  }
  var value = receiptValue;
  for (final move in intervening) {
    final delta = move.inventoryValueDelta;
    if (delta == null ||
        move.quantityScale != receipt.quantityScale ||
        move.createdAt.isBefore(receipt.createdAt) ||
        !move.createdAt.isBefore(restock.createdAt)) {
      return false;
    }
    quantity += move.quantityValue;
    value += delta;
    if (quantity.isNegative ||
        value.isNegative ||
        (quantity == BigInt.zero && value != BigInt.zero)) {
      return false;
    }
  }
  return quantity == BigInt.zero && value == BigInt.zero;
}
