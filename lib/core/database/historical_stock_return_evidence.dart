import 'dart:convert';

import '../posting/posting_context.dart';
import '../quantity/stock_valuation.dart';
import 'app_database.dart';
import 'purchase_stock_price_credit.dart';
import 'sale_return_price_credit.dart';

typedef HistoricalSaleReturn = ({
  ReturnEntry note,
  ReturnItemEntry item,
  SaleItemEntry sale,
});

/// Confirms a return's posted quantity and its share of the original issue value.
HistoricalSaleReturn? verifyHistoricalSaleReturn(
  StockMovementEntry movement,
  List<StockMovementEntry> history,
  List<HistoricalSaleReturn> returns,
) {
  final matches = returns.where(
    (row) => matchesResaleableReturnMovement(movement, row.note, row.item),
  );
  final match = matches.singleOrNull;
  if (match == null ||
      history
              .where(
                (move) => matchesResaleableReturnMovement(
                  move,
                  match.note,
                  match.item,
                ),
              )
              .length !=
          1) {
    return null;
  }
  final issue = history
      .takeWhile((move) => move.id != movement.id)
      .where((move) => matchesPurchaseStockSale(move, match.sale))
      .singleOrNull;
  final issuedValue = match.sale.issuedInventoryValue;
  final sold =
      BigInt.from(match.sale.quantityValue) *
      BigInt.from(match.sale.baseUnitMultiplier);
  if (issue == null ||
      issuedValue == null ||
      sold <= BigInt.zero ||
      match.sale.quantityScale <= 0 ||
      match.note.sourceInvoiceId != match.sale.saleId ||
      match.item.sourceInvoiceItemId != match.sale.id) {
    return null;
  }
  var numerator = BigInt.zero;
  var denominator = BigInt.one;
  var allocatedBefore = BigInt.zero;
  for (final row in returns) {
    if (row.item.sourceInvoiceItemId != match.sale.id) continue;
    final item = row.item;
    final scale = item.quantityScale;
    final allocated = item.allocatedInventoryValue;
    if (scale == null ||
        scale <= 0 ||
        allocated == null ||
        allocated.isNegative ||
        item.quantity <= 0 ||
        item.baseUnitMultiplier <= 0) {
      return null;
    }
    final raw =
        BigInt.from(item.quantity) * BigInt.from(item.baseUnitMultiplier);
    numerator = numerator * BigInt.from(scale) + raw * denominator;
    denominator *= BigInt.from(scale);
    final gcd = numerator.gcd(denominator);
    numerator ~/= gcd;
    denominator ~/= gcd;
    final scaled = numerator * BigInt.from(match.sale.quantityScale);
    if (scaled > sold * denominator ||
        StockValuation.roundRatio(issuedValue * scaled, sold * denominator) -
                allocatedBefore !=
            allocated) {
      return null;
    }
    if (item.id == match.item.id) return match;
    allocatedBefore += allocated;
  }
  return null;
}

bool historicalReturnAuditMatches({
  required Map<String, dynamic>? audit,
  required StockMovementEntry movement,
  required ReturnEntry note,
  required StockMovementEntry original,
  required List<StockMovementEntry> subsequent,
}) {
  final details = audit?['detailsJson'];
  final returnItemId = movement.referenceId;
  final adjustment = movement.inventoryValueDelta;
  final reason = movement.notes;
  if (details is! String ||
      audit?['merchantId'] != movement.merchantId ||
      audit?['branchId'] != movement.branchId ||
      movement.createdByUserId == null ||
      audit?['userId'] != movement.createdByUserId ||
      returnItemId == null ||
      adjustment == null ||
      reason == null ||
      reason.trim().isEmpty) {
    return false;
  }
  final Object? payload;
  try {
    payload = jsonDecode(details);
  } on FormatException {
    return false;
  }
  if (payload is! Map) return false;
  final effects = payload['effects'];
  if (effects is! Map || effects['preview_id'] is! String) return false;
  final hasPurchaseProof = effects.containsKey(
    historicalReturnPurchaseProofKey,
  );
  final hasStockProof = effects.containsKey(historicalReturnStockProofKey);
  if (subsequent.isEmpty) {
    if (hasPurchaseProof || hasStockProof) return false;
  } else {
    final recorded = effects[historicalStockProofKey(subsequent)];
    if ((hasPurchaseProof && hasStockProof) ||
        recorded is! List ||
        recorded.length != subsequent.length ||
        subsequent.indexed.any((entry) => recorded[entry.$1] != entry.$2.id)) {
      return false;
    }
  }
  final previewId = effects['preview_id'] as String;
  final date = payload['effective_at'];
  final effective = date is String ? DateTime.tryParse(date) : null;
  return effective != null &&
      effective.millisecondsSinceEpoch ~/ 1000 ==
          movement.createdAt.millisecondsSinceEpoch ~/ 1000 &&
      payload['transaction_id'] ==
          historicalReturnPriceCreditTransactionId(returnItemId) &&
      payload['action'] == historicalReturnPriceCreditAction &&
      payload['actor_id'] == movement.createdByUserId &&
      payload['merchant_id'] == movement.merchantId &&
      payload['branch_id'] == movement.branchId &&
      previewId.isNotEmpty &&
      payload['request_hash'] ==
          historicalReturnPriceCreditRequestHash(note.id, previewId, reason) &&
      effects['return_id'] == note.id &&
      effects['return_item_id'] == returnItemId &&
      effects['original_stock_movement_id'] == original.id &&
      effects['stock_revaluation_id'] == movement.id &&
      effects['inventory_credit'] == (-adjustment).toString() &&
      effects['reason'] == reason;
}
