import '../l10n/app_locale_state.dart';
import '../quantity/stock_valuation.dart';
import 'app_database.dart';
import 'invoice_price_revision.dart';
import 'invoice_revision_snapshot.dart';
import 'purchase_stock_price_credit.dart';

typedef PurchaseCostPoolEntry = ({
  StockMovementEntry movement,
  PurchaseItemEntry? purchase,
  SaleItemEntry? sale,
  InvoiceRevisionEntry? credit,
});

typedef PurchaseCostPoolCredit = ({
  BigInt quantity,
  BigInt value,
  BigInt inventoryCredit,
  String lastReceiptId,
  List<String> saleMovementIds,
  Map<String, BigInt> revisedIssueCosts,
});

PurchaseCostPoolCredit replayPurchaseCostPool({
  required StockMovementEntry receipt,
  required Iterable<PurchaseCostPoolEntry> history,
  required int previousNet,
  required int netCredit,
  required DateTime asOf,
}) {
  var quantity = BigInt.zero;
  var actual = BigInt.zero;
  var previous = BigInt.zero;
  var revised = BigInt.zero;
  var postedNetCredits = BigInt.zero;
  final previousReceiptValue = StockValuation.fromMinorUnits(previousNet);
  final creditValue = StockValuation.fromMinorUnits(netCredit);
  final revisedReceiptValue = previousReceiptValue - creditValue;
  if (revisedReceiptValue.isNegative) throw _poolNeedsReview();

  final documentIds = <(String, String?)>{};
  final priorMovementIds = <String>[];
  final targetSaleQuantities = <String, BigInt>{};
  final saleMovementIds = <String>[];
  final revisedIssueCosts = <String, BigInt>{};
  DateTime? previousStockDate;
  String? lastReceiptId;
  var foundTarget = false;
  var hasWeightedCredit = false;
  for (final entry in history) {
    final move = entry.movement;
    final movementIndex = priorMovementIds.length;
    priorMovementIds.add(move.id);
    final delta = move.inventoryValueDelta;
    if (delta == null ||
        move.quantityScale != receipt.quantityScale ||
        move.quantityScale <= 0 ||
        move.merchantId != receipt.merchantId ||
        move.branchId != receipt.branchId ||
        move.productId != receipt.productId ||
        move.createdAt.isAfter(asOf)) {
      throw _poolNeedsReview();
    }

    if (move.movementType == purchasePriceRevaluationMovement) {
      final row = entry.credit;
      if (!foundTarget ||
          row == null ||
          row.invoiceKind != 'purchase' ||
          row.invoiceId != receipt.referenceId ||
          row.merchantId != receipt.merchantId ||
          row.branchId != receipt.branchId ||
          row.creditAmount == null ||
          row.taxCreditAmount == null ||
          row.businessTransactionId != move.id ||
          row.createdAt != move.createdAt ||
          move.referenceType != 'invoice_price_revision' ||
          move.referenceId != row.id ||
          move.quantityValue != BigInt.zero) {
        throw _poolNeedsReview();
      }
      final net = row.creditAmount! - row.taxCreditAmount!;
      final credit = StockValuation.fromMinorUnits(net);
      if (credit.isNegative || delta > BigInt.zero || delta < -credit) {
        throw _poolNeedsReview();
      }
      final proof = InvoiceRevisionSnapshot.decode(row.afterSnapshot);
      final weightedIds = proof.purchasePoolMovementIds;
      if (weightedIds.isEmpty) {
        if (hasWeightedCredit ||
            delta !=
                -_legacyInventoryCredit(
                  proof.purchaseStockIssueIds,
                  targetSaleQuantities,
                  receipt.quantityValue,
                  net,
                )) {
          throw _poolNeedsReview();
        }
      } else {
        if (weightedIds.length != movementIndex ||
            weightedIds.indexed.any(
              (entry) => entry.$2 != priorMovementIds[entry.$1],
            )) {
          throw _poolNeedsReview();
        }
        hasWeightedCredit |= net > 0;
      }
      postedNetCredits += credit;
      actual += delta;
      if (actual.isNegative ||
          (quantity == BigInt.zero && actual != BigInt.zero)) {
        throw _poolNeedsReview();
      }
      continue;
    }

    if ((previousStockDate != null &&
            move.createdAt.isBefore(previousStockDate)) ||
        !documentIds.add((move.movementType, move.referenceId))) {
      throw _poolNeedsReview();
    }
    previousStockDate = move.createdAt;
    final average = StockValuation.unitCostMinor(
      actual,
      quantity,
      move.quantityScale,
    );
    if (move.movementType == 'purchase') {
      final line = entry.purchase;
      if (line == null ||
          !matchesPurchaseStockReceipt(move, line) ||
          (lastReceiptId != null && line.previousAverageCost != average)) {
        throw _poolNeedsReview();
      }
      quantity += move.quantityValue;
      actual += delta;
      if (move.costPrice !=
          StockValuation.unitCostMinor(actual, quantity, move.quantityScale)) {
        throw _poolNeedsReview();
      }
      final isTarget = move.id == receipt.id;
      previous += isTarget ? previousReceiptValue : delta;
      revised += isTarget ? revisedReceiptValue : delta;
      foundTarget |= isTarget;
      lastReceiptId = move.id;
    } else if (move.movementType == 'sale') {
      final line = entry.sale;
      final issued = -move.quantityValue;
      if (line == null ||
          !matchesPurchaseStockSale(move, line) ||
          issued > quantity ||
          move.costPrice != average) {
        throw _poolNeedsReview();
      }
      StockIssue use(BigInt carryingValue) => StockValuation.applyIssue(
        onHandRaw: quantity,
        carryingValue: carryingValue,
        issuedRaw: issued,
      );
      final actualIssue = use(actual);
      if (actualIssue.issueCost != -delta) throw _poolNeedsReview();
      actual = actualIssue.remainingValue;
      previous = use(previous).remainingValue;
      final revisedIssue = use(revised);
      revised = revisedIssue.remainingValue;
      revisedIssueCosts[move.id] = revisedIssue.issueCost;
      quantity = actualIssue.remainingRaw;
      saleMovementIds.add(move.id);
      if (foundTarget) targetSaleQuantities[move.id] = issued;
    } else {
      throw _poolNeedsReview();
    }
  }

  // Reconcile verified legacy rounding against the posted value on the first replay.
  final canReconcileLegacyRounding =
      !hasWeightedCredit && postedNetCredits > BigInt.zero;
  final inventoryCredit = creditValue == BigInt.zero
      ? BigInt.zero
      : actual - revised;
  if (!foundTarget ||
      lastReceiptId == null ||
      (!canReconcileLegacyRounding && actual != previous) ||
      receipt.inventoryValueDelta != previousReceiptValue + postedNetCredits ||
      inventoryCredit.isNegative ||
      inventoryCredit > creditValue) {
    throw _poolNeedsReview();
  }
  return (
    quantity: quantity,
    value: actual,
    inventoryCredit: inventoryCredit,
    lastReceiptId: lastReceiptId,
    saleMovementIds: saleMovementIds,
    revisedIssueCosts: revisedIssueCosts,
  );
}

BigInt _legacyInventoryCredit(
  List<String> proofIds,
  Map<String, BigInt> issueQuantities,
  BigInt received,
  int netCredit,
) {
  var issued = BigInt.zero;
  for (final id in proofIds) {
    final quantity = issueQuantities[id];
    if (quantity == null) throw _poolNeedsReview();
    issued += quantity;
  }
  if (issued > received) throw _poolNeedsReview();
  return inventoryShareOfPurchaseCredit(
    netCredit: netCredit,
    received: received,
    issued: issued,
  );
}

StateError _poolNeedsReview() => StateError(
  l10n(
    'تعذّر التحقق من ترتيب أو تكلفة حركات البيع والاستلام من دفعات المخزون الأخرى',
    'Could not verify the order or cost of sales and receipts from other stock batches',
  ),
);
