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
