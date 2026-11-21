import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/invoice_price_revision.dart';
import '../../../../core/database/stock_quantity.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/stock_valuation.dart';
import '../../domain/models/invoice_revision.dart';

class PurchasePriceRevaluation {
  const PurchasePriceRevaluation({
    required this.level,
    required this.valueChange,
    required this.lastCost,
    required this.evidence,
  });

  final StockLevelEntry level;
  final StockValueChange valueChange;
  final int lastCost;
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
        'تقييم مخزون هذا البند يحتاج مراجعة قبل تصحيح سعر الشراء',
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
    final moves =
        await (db.select(db.stockMovements)
              ..where(
                (row) =>
                    row.merchantId.equals(target.merchantId) &
                    row.branchId.equals(target.branchId) &
                    row.productId.equals(item.productId),
              )
              ..orderBy([(row) => OrderingTerm.asc(row.id)]))
            .get();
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
      throw StateError('تعذّر مطابقة البند مع حركة الاستلام الأصلية');
    }

    final priorById = {
      for (final revision in priorCredits)
        revision.businessTransactionId: revision,
    };
    var quantity = receipt.quantityValue;
    var value = originalValue;
    var receiptValue = originalValue;
    for (final move in moves) {
      if (move.id == receipt.id) continue;
      final delta = move.inventoryValueDelta;
      if (move.quantityScale != received.scale || delta == null) {
        throw StateError('حركة مخزون سابقة تحتاج مراجعة التقييم');
      }
      if (move.movementType == purchasePriceRevaluationMovement) {
        final revision = priorById[move.id];
        if (revision == null ||
            move.referenceType != 'invoice_price_revision' ||
            move.referenceId != revision.id ||
            move.createdAt != revision.createdAt ||
            move.quantityValue != BigInt.zero ||
            delta !=
                -StockValuation.fromMinorUnits(
                  revision.creditAmount! - revision.taxCreditAmount!,
                )) {
          throw StateError(
            'حركة تقييم لاحقة تحتاج مراجعة قبل تصحيح سعر الشراء',
          );
        }
        receiptValue += delta;
      } else if (!move.createdAt.isBefore(receipt.createdAt) ||
          move.quantityValue <= BigInt.zero ||
          delta.isNegative) {
        throw StateError('صدرت كمية من الصنف أو تغيّر مخزونه بعد الاستلام');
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
      throw StateError('رصيد المخزون لا يطابق حركاته الموثقة');
    }
    final lastCost = StockValuation.unitCostMinor(
      revisedReceiptValue,
      receipt.quantityValue,
      received.scale,
    );
    final change = stock.valueChange(
      Quantity.zero(scale: received.scale),
      valueDelta: revisedReceiptValue - receiptValue,
    );
    return PurchasePriceRevaluation(
      level: level,
      valueChange: change,
      lastCost: lastCost,
      evidence: [
        level.id,
        received.scale,
        quantity.toString(),
        value.toString(),
        receiptValue.toString(),
        level.averageCost,
        level.lastCost,
        [for (final move in moves) move.id],
      ],
    );
  }

  Future<Map<String, Object?>> post(
    AppDatabase db,
    InvoiceRevisionEntry revision,
    DateTime effectiveAt,
  ) async {
    final average = valueChange.averageCost(level.quantityScale)!;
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
        purchaseCost: Value(average),
        updatedAt: Value(effectiveAt),
      ),
    );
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
    };
  }
}
