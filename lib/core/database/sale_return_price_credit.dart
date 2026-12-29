import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../l10n/app_locale_state.dart';

import '../quantity/stock_valuation.dart';
import 'app_database.dart';
import 'invoice_price_revision.dart';
import 'invoice_revision_snapshot.dart';
import 'purchase_cost_pool.dart';
import 'purchase_stock_price_credit.dart';

const saleReturnPriceCreditMovement = 'sale_return_price_revaluation';
const saleReturnPriceCreditReference = 'sale_return_item_price_credit';
const historicalReturnPriceCreditReference =
    'historical_sale_return_item_price_credit';
const historicalReturnPurchaseProofKey = 'subsequent_purchase_movement_ids';
const historicalReturnStockProofKey = 'subsequent_stock_movement_ids';

String saleReturnPriceCreditId(String returnItemId) =>
    '$saleReturnPriceCreditMovement/$returnItemId';

String historicalReturnPriceCreditTransactionId(String returnItemId) =>
    'historical-return-price-credit/$returnItemId';

String historicalReturnPriceCreditRequestHash(
  String returnId,
  String previewId,
  String reason,
) => sha256
    .convert(utf8.encode(jsonEncode([returnId, previewId, reason])))
    .toString();

bool matchesResaleableReturnMovement(
  StockMovementEntry move,
  ReturnEntry note,
  ReturnItemEntry item,
) {
  final scale = item.quantityScale;
  return note.returnType == 'sale_return' &&
      item.condition == 'resaleable' &&
      item.returnId == note.id &&
      item.sourceInvoiceItemId != null &&
      move.movementType == 'return' &&
      move.referenceType == 'return' &&
      move.referenceId == note.id &&
      move.merchantId == note.merchantId &&
      move.branchId == note.branchId &&
      move.productId == item.productId &&
      move.costPrice == item.unitCost &&
      move.inventoryValueDelta == item.allocatedInventoryValue &&
      move.quantityValue > BigInt.zero &&
      item.quantity > 0 &&
      item.baseUnitMultiplier > 0 &&
      scale != null &&
      scale > 0 &&
      move.quantityScale > 0 &&
      move.quantityValue * BigInt.from(scale) ==
          BigInt.from(item.quantity) *
              BigInt.from(item.baseUnitMultiplier) *
              BigInt.from(move.quantityScale);
}

({BigInt quantity, BigInt value})? historicalReturnStockBalance(
  Iterable<StockMovementEntry> history,
  int scale,
) {
  if (scale <= 0) return null;
  var quantity = BigInt.zero;
  var value = BigInt.zero;
  for (final move in history) {
    final delta = move.inventoryValueDelta;
    if (move.quantityScale != scale || delta == null) return null;
    quantity += move.quantityValue;
    value += delta;
    if (quantity.isNegative ||
        value.isNegative ||
        (quantity == BigInt.zero && value != BigInt.zero)) {
      return null;
    }
  }
  return (quantity: quantity, value: value);
}

bool historicalReturnStockIsVerified(
  Iterable<StockMovementEntry> history,
  StockLevelEntry level,
) {
  final balance = historicalReturnStockBalance(history, level.quantityScale);
  return balance != null &&
      balance.quantity == level.currentQuantityValue &&
      balance.value == level.inventoryValue &&
      level.averageCost ==
          StockValuation.unitCostMinor(
            balance.value,
            balance.quantity,
            level.quantityScale,
          );
}

String historicalStockProofKey(List<StockMovementEntry> movements) =>
    movements.every((move) => move.movementType == 'purchase')
    ? historicalReturnPurchaseProofKey
    : historicalReturnStockProofKey;

/// Verified receipts and value adjustments leave the returned units on hand.
List<StockMovementEntry>? stockMovementsAfterHistoricalReturn({
  required List<StockMovementEntry> history,
  required StockMovementEntry original,
  required DateTime returnedAt,
  required DateTime reconciledAt,
  required PurchaseItemEntry? Function(StockMovementEntry) purchaseLine,
  required bool Function(StockMovementEntry) isVerifiedReturn,
  required bool Function(StockMovementEntry) isVerifiedReturnCredit,
}) {
  final originalIndex = history.indexWhere((move) => move.id == original.id);
  if (originalIndex < 0 ||
      reconciledAt.isBefore(original.createdAt) ||
      reconciledAt.isBefore(returnedAt)) {
    return null;
  }
  final subsequent = history.sublist(originalIndex + 1);
  if (subsequent.isEmpty) return subsequent;

  final throughReturn = history.take(originalIndex + 1);
  final balance = historicalReturnStockBalance(
    throughReturn,
    original.quantityScale,
  );
  if (balance == null) return null;
  final receiptIds = {
    for (final move in throughReturn)
      if (move.movementType == 'purchase' && move.referenceId != null)
        move.referenceId!,
  };
  var quantity = balance.quantity;
  var value = balance.value;
  var previousDate = returnedAt.isAfter(original.createdAt)
      ? returnedAt
      : original.createdAt;
  for (final move in subsequent) {
    final delta = move.inventoryValueDelta;
    if (delta == null ||
        move.merchantId != original.merchantId ||
        move.branchId != original.branchId ||
        move.productId != original.productId ||
        move.quantityScale != original.quantityScale ||
        move.createdAt.isAfter(reconciledAt)) {
      return null;
    }
    if (move.movementType == saleReturnPriceCreditMovement) {
      // A native credit uses the return document's date, which can precede
      // the adjacent stock movement's database timestamp.
      if (move.quantityValue != BigInt.zero ||
          !delta.isNegative ||
          move.createdAt.isBefore(returnedAt) ||
          !isVerifiedReturnCredit(move)) {
        return null;
      }
      value += delta;
      if (value.isNegative) return null;
      continue;
    }
    if (move.createdAt.isBefore(previousDate) ||
        move.quantityValue <= BigInt.zero ||
        delta.isNegative) {
      return null;
    }
    if (move.movementType == 'purchase') {
      final invoiceId = move.referenceId;
      final line = purchaseLine(move);
      if (invoiceId == null ||
          !receiptIds.add(invoiceId) ||
          line == null ||
          !matchesPurchaseStockReceipt(move, line) ||
          line.previousAverageCost !=
              StockValuation.unitCostMinor(
                value,
                quantity,
                move.quantityScale,
              ) ||
          move.costPrice !=
              StockValuation.unitCostMinor(
                value + delta,
                quantity + move.quantityValue,
                move.quantityScale,
              )) {
        return null;
      }
    } else if (move.movementType != 'return' || !isVerifiedReturn(move)) {
      return null;
    }
    quantity += move.quantityValue;
    value += delta;
    previousDate = move.createdAt;
  }
  return subsequent;
}

Future<BigInt> saleReturnPriceCredit({
  required AppDatabase db,
  required String merchantId,
  required String branchId,
  required String saleId,
  required String saleItemId,
  required String returnItemId,
  required String productId,
  required BigInt returnedValue,
  required DateTime returnedAt,
}) async {
  if (returnedValue == BigInt.zero) return BigInt.zero;
  final movement = db.stockMovements;
  final revision = db.invoiceRevisions;
  final scope =
      movement.merchantId.equals(merchantId) &
      movement.branchId.equals(branchId) &
      movement.productId.equals(productId);
  final credits =
      await (db.select(revision).join([
            innerJoin(
              movement,
              movement.id.equalsExp(revision.businessTransactionId),
            ),
          ])..where(
            scope &
                revision.merchantId.equals(merchantId) &
                revision.branchId.equals(branchId) &
                revision.invoiceKind.equals('purchase') &
                revision.creditAmount.isNotNull() &
                revision.taxCreditAmount.isNotNull() &
                movement.movementType.equals(purchasePriceRevaluationMovement),
          ))
          .get();
  if (credits.isEmpty) return BigInt.zero;
  final history =
      await (db.select(movement)
            ..where((_) => scope)
            ..orderBy([(row) => OrderingTerm.asc(row.rowId)]))
          .get();
  final sale = db.sales;
  final saleItem = db.saleItems;
  final sales = <String, List<SaleItemEntry>>{};
  final source = <SaleItemEntry>[];
  final saleRows =
      await (db.select(saleItem).join([
            innerJoin(sale, sale.id.equalsExp(saleItem.saleId)),
          ])..where(
            sale.merchantId.equals(merchantId) &
                sale.branchId.equals(branchId) &
                sale.status.isNotValue('cancelled') &
                saleItem.productId.equals(productId),
          ))
          .get();
  for (final row in saleRows) {
    final line = row.readTable(saleItem);
    if (line.id == saleItemId && line.saleId == saleId) source.add(line);
    if (line.createdAt != row.readTable(sale).createdAt) continue;
    (sales[line.saleId] ??= []).add(line);
  }
  final original = source.singleOrNull;
  if (original == null || original.issuedInventoryValue == null) {
    throw _creditNeedsReview();
  }
  final purchase = db.purchases;
  final purchaseItem = db.purchaseItems;
  final purchases = <String, List<PurchaseItemEntry>>{};
  final purchaseRows =
      await (db.select(purchaseItem).join([
            innerJoin(purchase, purchase.id.equalsExp(purchaseItem.purchaseId)),
          ])..where(
            purchase.merchantId.equals(merchantId) &
                purchase.branchId.equals(branchId) &
                purchase.status.isNotValue('cancelled') &
                purchaseItem.productId.equals(productId),
          ))
          .get();
  for (final row in purchaseRows) {
    final line = row.readTable(purchaseItem);
    if (line.createdAt != row.readTable(purchase).createdAt) continue;
    (purchases[line.purchaseId] ??= []).add(line);
  }
  final soldCredit = soldPriceCreditForIssue(
    saleLine: original,
    history: history,
    returnedAt: returnedAt,
    revisions: {
      for (final row in credits)
        row.readTable(movement).id: row.readTable(revision),
    },
    purchaseLine: (move) => purchases[move.referenceId]?.singleOrNull,
    saleLineForMovement: (move) => sales[move.referenceId]?.singleOrNull,
  );
  if (soldCredit == BigInt.zero) return BigInt.zero;
  final returned = db.returnItems;
  final note = db.returns;
  final position = returned.rowId;
  final currentPosition =
      await (db.selectOnly(returned)
            ..addColumns([position])
            ..where(returned.id.equals(returnItemId)))
          .map((row) => row.read(position)!)
          .getSingleOrNull();
  if (currentPosition == null) throw _creditNeedsReview();
  final rows =
      await (db.select(returned).join([
            innerJoin(note, note.id.equalsExp(returned.returnId)),
          ])..where(
            note.merchantId.equals(merchantId) &
                note.branchId.equals(branchId) &
                note.returnType.equals('sale_return') &
                note.sourceInvoiceId.equals(saleId) &
                position.isSmallerThanValue(currentPosition) &
                returned.sourceInvoiceItemId.equals(saleItemId) &
                returned.condition.equals('resaleable'),
          ))
          .get();
  var prior = BigInt.zero;
  for (final row in rows) {
    final value = row.readTable(returned).allocatedInventoryValue;
    if (value == null) throw _creditNeedsReview();
    prior += value;
  }
  return allocateReturnedPriceCredit(
    soldCredit: soldCredit,
    issuedValue: original.issuedInventoryValue!,
    priorResaleableValue: prior,
    returnedValue: returnedValue,
  );
}

/// The change between two cumulative allocations absorbs rounding only once.
BigInt allocateReturnedPriceCredit({
  required BigInt soldCredit,
  required BigInt issuedValue,
  required BigInt priorResaleableValue,
  required BigInt returnedValue,
}) {
  if (soldCredit == BigInt.zero) return BigInt.zero;
  final cumulative = priorResaleableValue + returnedValue;
  if (soldCredit.isNegative ||
      soldCredit > issuedValue ||
      priorResaleableValue.isNegative ||
      returnedValue.isNegative ||
      cumulative > issuedValue) {
    throw _creditNeedsReview();
  }
  return StockValuation.roundRatio(soldCredit * cumulative, issuedValue) -
      StockValuation.roundRatio(soldCredit * priorResaleableValue, issuedValue);
}

/// Resolves the part of posted purchase credits attributable to one exact sale issue.
BigInt soldPriceCreditForIssue({
  required SaleItemEntry saleLine,
  required List<StockMovementEntry> history,
  required DateTime returnedAt,
  required Map<String, InvoiceRevisionEntry> revisions,
  required PurchaseItemEntry? Function(StockMovementEntry) purchaseLine,
  required SaleItemEntry? Function(StockMovementEntry) saleLineForMovement,
}) {
  final issues = history.where(
    (move) => matchesPurchaseStockSale(move, saleLine),
  );
  final matching = issues.singleOrNull;
  final movements = {for (final move in history) move.id: move};
  final linked = <String>{};
  for (final revision in revisions.values) {
    if (InvoiceRevisionSnapshot.decode(revision.afterSnapshot)
        .purchaseStockIssueIds
        .any((id) => movements[id]?.referenceId == saleLine.saleId)) {
      linked.add(revision.invoiceId);
    }
  }
  if (linked.isEmpty) return BigInt.zero;
  if (matching == null) throw _creditNeedsReview();

  final creditedByPurchase = <String, Map<String, BigInt>>{};
  for (final (index, movement) in history.indexed) {
    final revision = revisions[movement.id];
    if (revision == null || !linked.contains(revision.invoiceId)) continue;
    final net = revision.creditAmount! - revision.taxCreditAmount!;
    final delta = movement.inventoryValueDelta;
    if (delta == null ||
        delta > BigInt.zero ||
        revision.createdAt.isAfter(returnedAt) ||
        movement.movementType != purchasePriceRevaluationMovement ||
        movement.referenceType != 'invoice_price_revision' ||
        movement.referenceId != revision.id ||
        movement.quantityValue != BigInt.zero ||
        revision.createdAt != movement.createdAt ||
        net < 0 ||
        delta < -StockValuation.fromMinorUnits(net)) {
      throw _creditNeedsReview();
    }
    final sold = StockValuation.fromMinorUnits(net) + delta;
    final proof = InvoiceRevisionSnapshot.decode(revision.afterSnapshot);
    final before = history.take(index).toList();
    final source = before
        .where(
          (move) =>
              move.movementType == 'purchase' &&
              move.referenceType == 'purchase_invoice' &&
              move.referenceId == revision.invoiceId,
        )
        .singleOrNull;
    if (source == null || source.quantityValue <= BigInt.zero) {
      throw _creditNeedsReview();
    }
    final cumulative = creditedByPurchase.putIfAbsent(
      revision.invoiceId,
      () => {},
    );
    final beforeById = {for (final move in before) move.id: move};
    final shares = <String, BigInt>{};
    if (proof.purchasePoolMovementIds.isEmpty) {
      var quantity = BigInt.zero;
      var previous = BigInt.zero;
      for (final id in proof.purchaseStockIssueIds) {
        final issue = beforeById[id];
        final line = issue == null ? null : saleLineForMovement(issue);
        if (issue == null ||
            line == null ||
            !matchesPurchaseStockSale(issue, line) ||
            issue.quantityScale != source.quantityScale) {
          throw _creditNeedsReview();
        }
        quantity -= issue.quantityValue;
        if (quantity > source.quantityValue) throw _creditNeedsReview();
        final allocated = StockValuation.roundRatio(
          StockValuation.fromMinorUnits(net) * quantity,
          source.quantityValue,
        );
        shares[id] = allocated - previous;
        previous = allocated;
      }
    } else {
      final ids = proof.purchasePoolMovementIds;
      if (ids.length != before.length ||
          before.indexed.any((entry) => entry.$2.id != ids[entry.$1])) {
        throw _creditNeedsReview();
      }
      final line = proof.lines
          .where((line) => line['productId'] == source.productId)
          .singleOrNull;
      final lineNet = line?['lineNetAmount'];
      if (lineNet is! int) throw _creditNeedsReview();
      final replay = replayPurchaseCostPool(
        receipt: source,
        history: before.map(
          (move) => (
            movement: move,
            purchase: purchaseLine(move),
            sale: saleLineForMovement(move),
            credit: revisions[move.id],
          ),
        ),
        previousNet: lineNet + net,
        netCredit: net,
        asOf: revision.createdAt,
      );
      if (replay.inventoryCredit != -delta) throw _creditNeedsReview();
      if (net == 0) continue;
      for (final entry in replay.revisedIssueCosts.entries) {
        final original = beforeById[entry.key]!.inventoryValueDelta!;
        shares[entry.key] =
            -original - entry.value - (cumulative[entry.key] ?? BigInt.zero);
      }
    }
    if (shares.values.fold(BigInt.zero, (sum, value) => sum + value) != sold) {
      throw _creditNeedsReview();
    }
    for (final entry in shares.entries) {
      final total = (cumulative[entry.key] ?? BigInt.zero) + entry.value;
      if (total.isNegative ||
          total > -beforeById[entry.key]!.inventoryValueDelta!) {
        throw _creditNeedsReview();
      }
      cumulative[entry.key] = total;
    }
  }
  final total = creditedByPurchase.values.fold(
    BigInt.zero,
    (sum, values) => sum + (values[matching.id] ?? BigInt.zero),
  );
  if (total > saleLine.issuedInventoryValue!) throw _creditNeedsReview();
  return total;
}

StateError _creditNeedsReview() => StateError(
  l10n(
    'تعذّر مطابقة تخفيض تكلفة البضاعة المرتجعة مع تصحيح سعر الشراء',
    'Could not reconcile returned goods cost reduction with the purchase price correction',
  ),
);
