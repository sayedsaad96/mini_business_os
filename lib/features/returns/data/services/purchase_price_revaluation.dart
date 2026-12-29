import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/invoice_price_revision.dart';
import '../../../../core/database/invoice_revision_snapshot.dart';
import '../../../../core/database/purchase_cost_pool.dart';
import '../../../../core/database/purchase_stock_price_credit.dart';
import '../../../../core/database/stock_quantity.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/stock_valuation.dart';
import '../../domain/models/invoice_revision.dart';

class PurchasePriceRevaluation {
  const PurchasePriceRevaluation({
    required this.level,
    required this.valueChange,
    required this.lastCost,
    required this.soldCostCredit,
    required this.stockIssueIds,
    required this.restockMovementId,
    this.poolMovementIds = const [],
    required this.preserveStock,
    required this.evidence,
  });

  final StockLevelEntry level;
  final StockValueChange valueChange;
  final int lastCost;
  final BigInt soldCostCredit;
  final List<String> stockIssueIds;
  final String? restockMovementId;
  final List<String> poolMovementIds;
  final bool preserveStock;
  final List<Object?> evidence;

  static Future<PurchasePriceRevaluation> prepare(
    AppDatabase db, {
    required InvoiceRevisionTarget target,
    required String itemId,
    required int originalNet,
    required int netCredit,
    required List<InvoiceRevisionEntry> priorCredits,
  }) async {
    final item =
        await (db.select(db.purchaseItems)..where(
              (row) =>
                  row.id.equals(itemId) &
                  row.purchaseId.equals(target.invoiceId),
            ))
            .getSingle();
    final sameProduct =
        await (db.select(db.purchaseItems)
              ..where(
                (row) =>
                    row.purchaseId.equals(target.invoiceId) &
                    row.productId.equals(item.productId),
              )
              ..limit(2))
            .get();
    final stock = await StockQuantity.load(
      db,
      merchantId: target.merchantId,
      branchId: target.branchId,
      productId: item.productId,
    );
    final level = stock.level;
    if (sameProduct.length != 1 ||
        !stock.product.trackStock ||
        level == null ||
        level.inventoryValue == null ||
        level.needsValuationReview ||
        level.quantityScale != stock.onHand.scale) {
      throw StateError(
        l10n(
          'تقييم مخزون هذا البند يحتاج مراجعة قبل تصحيح سعر الشراء',
          'Inventory valuation for this item needs review before correcting the purchase price',
        ),
      );
    }
    await stock.requireCatalogConversion(
      db,
      item.unitId,
      item.baseUnitMultiplier,
    );
    final received = stock.normalize(
      Quantity(item.quantityValue, scale: item.quantityScale),
      multiplier: item.baseUnitMultiplier,
    );
    // Document dates alone cannot tell whether a receipt preceded the last sale.
    final orderedMoves =
        await (db.select(db.stockMovements)
              ..where(
                (row) =>
                    row.merchantId.equals(target.merchantId) &
                    row.branchId.equals(target.branchId) &
                    row.productId.equals(item.productId),
              )
              ..orderBy([(row) => OrderingTerm.asc(row.rowId)]))
            .get();
    final moves = orderedMoves.toList()..sort((a, b) => a.id.compareTo(b.id));
    final receipt = moves
        .where(
          (row) =>
              row.movementType == 'purchase' &&
              row.referenceType == 'purchase_invoice' &&
              row.referenceId == target.invoiceId,
        )
        .singleOrNull;
    final receivedNet =
        item.lineNetAmount ?? item.totalCost - (item.invoiceDiscountShare ?? 0);
    final originalValue = StockValuation.fromMinorUnits(receivedNet);
    if (receipt == null ||
        receipt.quantityScale != received.scale ||
        receipt.quantityValue != BigInt.from(received.rawValue) ||
        receipt.inventoryValueDelta != originalValue) {
      throw StateError(
        l10n(
          'تعذّر مطابقة البند مع حركة الاستلام الأصلية',
          'Could not match this item with the original receiving movement',
        ),
      );
    }

    final priorById = {
      for (final revision in priorCredits)
        revision.businessTransactionId: revision,
    };
    final nextPurchaseIndex = orderedMoves.indexWhere(
      (move) => move.id != receipt.id && move.movementType == 'purchase',
    );
    final beforeRestock =
        orderedMoves.first.id == receipt.id && nextPurchaseIndex > 0
        ? orderedMoves.sublist(1, nextPurchaseIndex)
        : const <StockMovementEntry>[];
    final replacement = beforeRestock.any((move) => move.movementType == 'sale')
        ? orderedMoves[nextPurchaseIndex]
        : null;
    final restock =
        replacement != null &&
            purchaseStockWasDepleted(receipt, replacement, beforeRestock) &&
            await _verifyRestock(db, replacement)
        ? replacement
        : null;
    if (restock == null &&
        nextPurchaseIndex >= 0 &&
        (orderedMoves
                .skip(orderedMoves.indexOf(receipt) + 1)
                .any((move) => move.movementType == 'purchase') ||
            orderedMoves.any((move) => move.movementType == 'sale'))) {
      return _prepareCostPool(
        db,
        stock,
        level,
        receipt,
        orderedMoves,
        priorById,
        previousNet: originalNet,
        netCredit: netCredit,
      );
    }
    final replacementActivity = <String>{
      if (restock != null)
        for (final move in orderedMoves.skip(nextPurchaseIndex))
          if (move.movementType == 'purchase' || move.movementType == 'sale')
            move.id,
    };
    if (restock != null &&
        moves.any(
          (move) =>
              replacementActivity.contains(move.id) &&
              move.createdAt.isBefore(restock.createdAt),
        )) {
      throw StateError(
        l10n(
          'ترتيب حركات الدفعة الجديدة يحتاج مراجعة',
          'Movement order for the new stock batch needs review',
        ),
      );
    }
    final allSales = moves.where((move) => move.movementType == 'sale');
    final sales = {
      for (final move in allSales)
        if (!replacementActivity.contains(move.id)) move.id: move,
    };
    if (sales.isNotEmpty) {
      if (moves.any(
        (move) =>
            move.id != receipt.id &&
            !sales.containsKey(move.id) &&
            !replacementActivity.contains(move.id) &&
            move.movementType != purchasePriceRevaluationMovement,
      )) {
        throw StateError(
          l10n(
            'تعذّر فصل الكمية المباعة عن دفعات المخزون الأخرى',
            'Could not isolate the sold quantity from other stock batches',
          ),
        );
      }
      await _verifySales(db, target, receipt, allSales);
    }
    var quantity = receipt.quantityValue;
    var value = originalValue;
    var receiptValue = originalValue;
    for (final move in moves) {
      if (move.id == receipt.id) continue;
      final delta = move.inventoryValueDelta;
      if (move.quantityScale != received.scale || delta == null) {
        throw StateError(
          l10n(
            'حركة مخزون سابقة تحتاج مراجعة التقييم',
            'A prior stock movement needs valuation review',
          ),
        );
      }
      if (move.movementType == purchasePriceRevaluationMovement) {
        final revision = priorById[move.id];
        if (revision == null ||
            move.referenceType != 'invoice_price_revision' ||
            move.referenceId != revision.id ||
            move.createdAt != revision.createdAt ||
            move.quantityValue != BigInt.zero) {
          throw StateError(
            l10n(
              'حركة تقييم لاحقة تحتاج مراجعة قبل تصحيح سعر الشراء',
              'A subsequent valuation movement needs review before correcting the purchase price',
            ),
          );
        }
        final previousNet = revision.creditAmount! - revision.taxCreditAmount!;
        final issueIds = InvoiceRevisionSnapshot.decode(revision.afterSnapshot)
            .purchaseStockIssueIds;
        var previouslyIssued = BigInt.zero;
        for (final id in issueIds) {
          final issue = sales[id];
          if (issue == null || issue.createdAt.isAfter(revision.createdAt)) {
            throw StateError(
              l10n(
                'حركات البيع المرتبطة بالتصحيح السابق تحتاج مراجعة',
                'Sale movements linked to the previous correction need review',
              ),
            );
          }
          previouslyIssued -= issue.quantityValue;
        }
        if (delta !=
            -inventoryShareOfPurchaseCredit(
              netCredit: previousNet,
              received: receipt.quantityValue,
              issued: previouslyIssued,
            )) {
          throw StateError(
            l10n(
              'قيمة تصحيح المخزون السابق تحتاج مراجعة',
              'The previous inventory correction value needs review',
            ),
          );
        }
        receiptValue -= StockValuation.fromMinorUnits(previousNet);
      } else if (!sales.containsKey(move.id) &&
          !replacementActivity.contains(move.id) &&
          (!move.createdAt.isBefore(receipt.createdAt) ||
              move.quantityValue <= BigInt.zero ||
              delta.isNegative)) {
        throw StateError(
          l10n(
            'صدرت كمية من الصنف أو تغيّر مخزونه بعد الاستلام',
            'Stock for this item was issued or changed after receiving',
          ),
        );
      }
      quantity += move.quantityValue;
      value += delta;
    }
    final revisedReceiptValue =
        receiptValue - StockValuation.fromMinorUnits(netCredit);
    if (quantity != BigInt.from(stock.onHand.rawValue) ||
        value != level.inventoryValue ||
        receiptValue != StockValuation.fromMinorUnits(originalNet) ||
        revisedReceiptValue.isNegative) {
      throw StateError(
        l10n(
          'رصيد المخزون لا يطابق حركاته الموثقة',
          'Stock balance does not match its recorded movements',
        ),
      );
    }
    final lastCost = restock != null
        ? level.lastCost
        : StockValuation.unitCostMinor(
            revisedReceiptValue,
            receipt.quantityValue,
            received.scale,
          );
    final issued = sales.values.fold(
      BigInt.zero,
      (sum, sale) => sum - sale.quantityValue,
    );
    final inventoryCredit = inventoryShareOfPurchaseCredit(
      netCredit: netCredit,
      received: receipt.quantityValue,
      issued: issued,
    );
    final soldCostCredit =
        StockValuation.fromMinorUnits(netCredit) - inventoryCredit;
    final change = stock.valueChange(
      Quantity.zero(scale: received.scale),
      valueDelta: -inventoryCredit,
    );
    return PurchasePriceRevaluation(
      level: level,
      valueChange: change,
      lastCost: lastCost,
      soldCostCredit: soldCostCredit,
      stockIssueIds: sales.keys.toList(growable: false),
      restockMovementId: restock?.id,
      preserveStock: restock != null,
      evidence: [
        level.id,
        received.scale,
        quantity.toString(),
        value.toString(),
        receiptValue.toString(),
        level.averageCost,
        level.lastCost,
        [for (final move in moves) move.id],
        if (sales.isNotEmpty) ...[
          [
            for (final move in sales.values)
              [
                move.id,
                move.referenceId,
                move.quantityValue.toString(),
                move.inventoryValueDelta.toString(),
                move.createdAt.toIso8601String(),
              ],
          ],
          inventoryCredit.toString(),
          soldCostCredit.toString(),
        ],
        if (restock != null) ...[
          restock.id,
          [for (final move in beforeRestock) move.id],
        ],
      ],
    );
  }

  static Future<PurchasePriceRevaluation> _prepareCostPool(
    AppDatabase db,
    StockQuantity stock,
    StockLevelEntry level,
    StockMovementEntry receipt,
    List<StockMovementEntry> movements,
    Map<String, InvoiceRevisionEntry> priorCredits, {
    required int previousNet,
    required int netCredit,
  }) async {
    final stockMoves = db.stockMovements;
    BaseSelectStatement references(String type) => db.selectOnly(stockMoves)
      ..addColumns([stockMoves.referenceId])
      ..where(
        stockMoves.merchantId.equals(receipt.merchantId) &
            stockMoves.branchId.equals(receipt.branchId) &
            stockMoves.productId.equals(receipt.productId) &
            stockMoves.movementType.equals(type),
      );
    final purchase = db.purchases;
    final purchaseItem = db.purchaseItems;
    final purchaseRows =
        await (db.select(purchaseItem).join([
              innerJoin(
                purchase,
                purchase.id.equalsExp(purchaseItem.purchaseId),
              ),
            ])..where(
              purchase.merchantId.equals(receipt.merchantId) &
                  purchase.branchId.equals(receipt.branchId) &
                  purchase.status.equals('received') &
                  purchase.createdAt.equalsExp(purchaseItem.createdAt) &
                  purchaseItem.productId.equals(receipt.productId) &
                  purchase.id.isInQuery(references('purchase')),
            ))
            .get();
    final sale = db.sales;
    final saleItem = db.saleItems;
    final saleRows =
        await (db.select(saleItem).join([
              innerJoin(sale, sale.id.equalsExp(saleItem.saleId)),
            ])..where(
              sale.merchantId.equals(receipt.merchantId) &
                  sale.branchId.equals(receipt.branchId) &
                  sale.status.equals('completed') &
                  sale.createdAt.equalsExp(saleItem.createdAt) &
                  saleItem.productId.equals(receipt.productId) &
                  sale.id.isInQuery(references('sale')),
            ))
            .get();
    final purchases = <String, List<PurchaseItemEntry>>{};
    for (final row in purchaseRows) {
      final line = row.readTable(purchaseItem);
      (purchases[line.purchaseId] ??= []).add(line);
    }
    final sales = <String, List<SaleItemEntry>>{};
    for (final row in saleRows) {
      final line = row.readTable(saleItem);
      (sales[line.saleId] ??= []).add(line);
    }
    final replay = replayPurchaseCostPool(
      receipt: receipt,
      history: movements.map(
        (move) => (
          movement: move,
          purchase: purchases[move.referenceId]?.singleOrNull,
          sale: sales[move.referenceId]?.singleOrNull,
          credit: priorCredits[move.id],
        ),
      ),
      previousNet: previousNet,
      netCredit: netCredit,
      asOf: DateTime.now(),
    );
    if (replay.quantity != level.currentQuantityValue ||
        replay.value != level.inventoryValue ||
        level.averageCost !=
            StockValuation.unitCostMinor(
              replay.value,
              replay.quantity,
              level.quantityScale,
            )) {
      throw StateError(
        l10n(
          'رصيد المخزون لا يطابق حركاته الموثقة',
          'Stock balance does not match its recorded movements',
        ),
      );
    }
    final updatesLastCost = replay.lastReceiptId == receipt.id;
    final lastCost = updatesLastCost
        ? StockValuation.unitCostMinor(
            StockValuation.fromMinorUnits(previousNet - netCredit),
            receipt.quantityValue,
            receipt.quantityScale,
          )
        : level.lastCost;
    final poolMovementIds = [for (final move in movements) move.id];
    return PurchasePriceRevaluation(
      level: level,
      valueChange: stock.valueChange(
        Quantity.zero(scale: level.quantityScale),
        valueDelta: -replay.inventoryCredit,
      ),
      lastCost: lastCost,
      soldCostCredit:
          StockValuation.fromMinorUnits(netCredit) - replay.inventoryCredit,
      stockIssueIds: replay.saleMovementIds,
      restockMovementId: null,
      poolMovementIds: poolMovementIds,
      preserveStock: !updatesLastCost && replay.inventoryCredit == BigInt.zero,
      evidence: [
        'moving-average',
        level.id,
        replay.quantity.toString(),
        replay.value.toString(),
        level.averageCost,
        level.lastCost,
        replay.inventoryCredit.toString(),
        poolMovementIds,
      ],
    );
  }

  static Future<bool> _verifyRestock(
    AppDatabase db,
    StockMovementEntry move,
  ) async {
    final reference = move.referenceId;
    if (reference == null || move.createdAt.isAfter(DateTime.now())) {
      return false;
    }
    final purchase = db.purchases;
    final item = db.purchaseItems;
    final matches =
        await (db.select(item).join([
              innerJoin(purchase, purchase.id.equalsExp(item.purchaseId)),
            ])..where(
              purchase.id.equals(reference) &
                  purchase.merchantId.equals(move.merchantId) &
                  purchase.branchId.equals(move.branchId) &
                  purchase.status.equals('received') &
                  purchase.createdAt.equals(move.createdAt) &
                  item.productId.equals(move.productId),
            ))
            .get();
    final match = matches.singleOrNull;
    return match != null &&
        matchesEmptyStockRestock(move, match.readTable(item));
  }

  static Future<void> _verifySales(
    AppDatabase db,
    InvoiceRevisionTarget target,
    StockMovementEntry receipt,
    Iterable<StockMovementEntry> moves,
  ) async {
    final now = DateTime.now();
    final sale = db.sales;
    final item = db.saleItems;
    final issue = db.stockMovements;
    final saleIds = db.selectOnly(issue)
      ..addColumns([issue.referenceId])
      ..where(
        issue.merchantId.equals(target.merchantId) &
            issue.branchId.equals(target.branchId) &
            issue.productId.equals(receipt.productId) &
            issue.movementType.equals('sale') &
            issue.referenceType.equals('sale_invoice'),
      );
    final references = moves.map((move) => move.referenceId).nonNulls.toSet();
    final rows =
        await (db.select(item).join([
              innerJoin(sale, sale.id.equalsExp(item.saleId)),
            ])..where(
              sale.merchantId.equals(target.merchantId) &
                  sale.branchId.equals(target.branchId) &
                  sale.status.equals('completed') &
                  sale.id.isInQuery(saleIds) &
                  item.productId.equals(receipt.productId),
            ))
            .get();
    if (references.length != moves.length || rows.length != references.length) {
      throw StateError(
        l10n(
          'حركات البيع المرتبطة بالشراء تحتاج مراجعة',
          'Sale movements linked to this purchase need review',
        ),
      );
    }
    final lines = {for (final row in rows) row.readTable(sale).id: row};
    for (final move in moves) {
      final row = lines[move.referenceId];
      if (row == null ||
          move.createdAt.isBefore(receipt.createdAt) ||
          move.createdAt.isAfter(now) ||
          row.readTable(sale).createdAt != move.createdAt ||
          !matchesPurchaseStockSale(move, row.readTable(item))) {
        throw StateError(
          l10n(
            'حركة البيع لا تطابق كمية وتكلفة الفاتورة المرحلة',
            'Sale movement does not match the posted invoice quantity and cost',
          ),
        );
      }
    }
  }

  Future<Map<String, Object?>> post(
    AppDatabase db,
    InvoiceRevisionEntry revision,
    DateTime effectiveAt,
  ) async {
    final average = preserveStock
        ? level.averageCost
        : valueChange.averageCost(level.quantityScale)!;
    if (!preserveStock) {
      await (db.update(
        db.stockLevels,
      )..where((row) => row.id.equals(level.id))).write(
        StockLevelsCompanion(
          inventoryValue: Value(valueChange.inventoryValue),
          averageCost: Value(average),
          lastCost: Value(lastCost),
          updatedAt: Value(effectiveAt),
        ),
      );
      await (db.update(
        db.products,
      )..where((row) => row.id.equals(level.productId))).write(
        ProductsCompanion(
          purchaseCost: Value(
            valueChange.quantityRaw == BigInt.zero ? lastCost : average,
          ),
          updatedAt: Value(effectiveAt),
        ),
      );
    }
    final move = await db
        .into(db.stockMovements)
        .insertReturning(
          StockMovementsCompanion.insert(
            id: revision.businessTransactionId,
            merchantId: revision.merchantId,
            branchId: revision.branchId,
            productId: level.productId,
            movementType: purchasePriceRevaluationMovement,
            quantityValue: BigInt.zero,
            quantityScale: level.quantityScale,
            inventoryValueDelta: Value(valueChange.valueDelta),
            costPrice: average,
            referenceType: const Value('invoice_price_revision'),
            referenceId: Value(revision.id),
            createdAt: Value(effectiveAt),
            createdByUserId: Value(revision.actorId),
            notes: Value(revision.reason),
          ),
        );
    return {
      ...move.toJson(),
      'quantityValue': move.quantityValue.toString(),
      'inventoryValueDelta': move.inventoryValueDelta?.toString(),
      'inventoryValue': valueChange.inventoryValue?.toString(),
      'lastCost': lastCost,
      if (stockIssueIds.isNotEmpty) 'soldCostCredit': soldCostCredit.toString(),
    };
  }
}
