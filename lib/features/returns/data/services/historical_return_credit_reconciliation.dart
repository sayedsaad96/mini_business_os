import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/sale_return_price_credit.dart';
import '../../../../core/database/stock_quantity.dart';
import '../../../../core/money/currency.dart';
import '../../../../core/posting/posting_context.dart';
import '../../../../core/posting/posting_gateway.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../parties/data/services/payment_allocator.dart';
import 'return_posting.dart';

class HistoricalReturnCreditQuote {
  const HistoricalReturnCreditQuote(
    this.id,
    this.accountingUnits,
    this.currency,
  );

  final String id;
  final BigInt accountingUnits;
  final Currency currency;

  String get formattedAmount {
    final scale = BigInt.from(currency.scaleFactor * 100);
    final whole = accountingUnits ~/ scale;
    final fraction = (accountingUnits % scale).toString().padLeft(
      currency.decimalDigits + 2,
      '0',
    );
    return '$whole.$fraction ${currency.symbolArabic}';
  }
}

typedef _Reconciliation = ({
  HistoricalReturnCreditQuote quote,
  StockLevelEntry level,
  StockValueChange change,
  StockMovementEntry original,
  ReturnItemEntry item,
  List<StockMovementEntry> subsequentPurchases,
});

class HistoricalReturnCreditReconciliation {
  HistoricalReturnCreditReconciliation(
    this._db,
    this._gateway,
    this._authority,
  );

  final AppDatabase _db;
  final PostingGateway _gateway;
  final PostingAuthority _authority;

  Future<HistoricalReturnCreditQuote?> preview({
    required String merchantId,
    required String branchId,
    required String returnId,
    required String returnItemId,
  }) => _db.transaction(() async {
    final request = _request(merchantId, branchId, returnItemId, '');
    await _authority.resolve(request, request.sessionId!);
    return (await _prepare(
      merchantId,
      branchId,
      returnId,
      returnItemId,
    ))?.quote;
  });

  Future<void> post({
    required String merchantId,
    required String branchId,
    required String returnId,
    required String returnItemId,
    required String previewId,
    required String reason,
  }) => _db.transaction(() async {
    final explanation = reason.trim();
    if (explanation.isEmpty || previewId.isEmpty) {
      throw StateError('سبب التسوية ومعاينتها مطلوبان');
    }
    final request = _request(
      merchantId,
      branchId,
      returnItemId,
      historicalReturnPriceCreditRequestHash(returnId, previewId, explanation),
    );
    await _authority.resolve(request, request.sessionId!);
    final existing = await _existingOffset(returnItemId);
    if (existing != null) {
      if (existing.merchantId != merchantId ||
          existing.branchId != branchId ||
          existing.referenceType != historicalReturnPriceCreditReference ||
          !await _matchesAudit(request)) {
        throw StateError('تسوية تكلفة هذا البند مسجّلة بالفعل');
      }
      return;
    }
    await _gateway.post(request, (context) async {
      final plan = await _prepare(merchantId, branchId, returnId, returnItemId);
      if (plan == null || plan.quote.id != previewId) {
        throw StateError('تغيّر سجل المخزون. راجع معاينة التسوية مرة أخرى');
      }
      final now = DateTime.now();
      final level = plan.level;
      await (_db.update(
        _db.stockLevels,
      )..where((row) => row.id.equals(level.id))).write(
        StockLevelsCompanion(
          inventoryValue: Value(plan.change.inventoryValue),
          averageCost: Value(plan.change.averageCost(level.quantityScale)!),
          updatedAt: Value(now),
        ),
      );
      final movement = await _db
          .into(_db.stockMovements)
          .insertReturning(
            StockMovementsCompanion.insert(
              id: saleReturnPriceCreditId(returnItemId),
              merchantId: merchantId,
              branchId: branchId,
              productId: level.productId,
              movementType: saleReturnPriceCreditMovement,
              quantityValue: BigInt.zero,
              quantityScale: level.quantityScale,
              inventoryValueDelta: Value(-plan.quote.accountingUnits),
              costPrice: plan.item.unitCost,
              referenceType: const Value(historicalReturnPriceCreditReference),
              referenceId: Value(returnItemId),
              createdAt: Value(now),
              createdByUserId: Value(context.actorId),
              notes: Value(explanation),
            ),
          );
      return PostingCommit(
        effectiveAt: now,
        effects: {
          'return_id': returnId,
          'return_item_id': returnItemId,
          'original_stock_movement_id': plan.original.id,
          'preview_id': previewId,
          'stock_revaluation_id': movement.id,
          'inventory_credit': plan.quote.accountingUnits.toString(),
          'reason': explanation,
          if (plan.subsequentPurchases.isNotEmpty)
            historicalReturnPurchaseProofKey: [
              for (final move in plan.subsequentPurchases) move.id,
            ],
        },
      );
    });
  });

  PostingRequest _request(
    String merchantId,
    String branchId,
    String returnItemId,
    String payloadHash,
  ) => PostingRequest(
    transactionId: historicalReturnPriceCreditTransactionId(returnItemId),
    action: historicalReturnPriceCreditAction,
    payloadHash: payloadHash,
    merchantId: merchantId,
    branchId: branchId,
    sessionId: _authority.captureSession(),
  );

  Future<StockMovementEntry?> _existingOffset(String itemId) =>
      (_db.select(_db.stockMovements)
            ..where((row) => row.id.equals(saleReturnPriceCreditId(itemId))))
          .getSingleOrNull();

  Future<bool> _matchesAudit(PostingRequest request) async {
    final entry =
        await (_db.select(_db.auditLogs)..where(
              (row) =>
                  row.merchantId.equals(request.merchantId!) &
                  row.branchId.equals(request.branchId!) &
                  row.entityType.equals(postingBundleEntityType) &
                  row.action.equals(request.action) &
                  row.entityId.equals(request.transactionId),
            ))
            .getSingleOrNull();
    final details = entry?.detailsJson;
    if (details == null) return false;
    final payload = jsonDecode(details);
    return payload is Map && payload['request_hash'] == request.payloadHash;
  }

  Future<_Reconciliation?> _prepare(
    String merchantId,
    String branchId,
    String returnId,
    String returnItemId,
  ) async {
    final note = _db.returns;
    final item = _db.returnItems;
    final result =
        await (_db.select(item).join([
              innerJoin(note, note.id.equalsExp(item.returnId)),
            ])..where(
              note.id.equals(returnId) &
                  note.merchantId.equals(merchantId) &
                  note.branchId.equals(branchId) &
                  item.id.equals(returnItemId),
            ))
            .getSingleOrNull();
    if (result == null) throw StateError('بند المرتجع غير متاح في هذا الفرع');
    final header = result.readTable(note);
    final returned = result.readTable(item);
    final value = returned.allocatedInventoryValue;
    if (header.returnType != 'sale_return' ||
        header.sourceInvoiceId == null ||
        returned.sourceInvoiceItemId == null ||
        returned.condition != 'resaleable' ||
        value == null ||
        value <= BigInt.zero ||
        await _existingOffset(returnItemId) != null) {
      return null;
    }

    final amount = await saleReturnPriceCredit(
      db: _db,
      merchantId: merchantId,
      branchId: branchId,
      saleId: header.sourceInvoiceId!,
      saleItemId: returned.sourceInvoiceItemId!,
      returnItemId: returned.id,
      productId: returned.productId,
      returnedValue: value,
      returnedAt: header.createdAt,
    );
    if (amount == BigInt.zero) return null;
    final records =
        await (_db.select(item)..where(
              (row) =>
                  row.returnId.equals(returnId) &
                  row.productId.equals(returned.productId) &
                  row.condition.equals('resaleable'),
            ))
            .get();
    final moves =
        await (_db.select(_db.stockMovements)
              ..where(
                (row) =>
                    row.merchantId.equals(merchantId) &
                    row.branchId.equals(branchId) &
                    row.productId.equals(returned.productId),
              )
              ..orderBy([(row) => OrderingTerm.asc(row.rowId)]))
            .get();
    final original = moves
        .where((row) => matchesResaleableReturnMovement(row, header, returned))
        .singleOrNull;
    if (records.length != 1 || original == null) {
      throw StateError('ترتيب حركات المخزون بعد المرتجع يحتاج مراجعة');
    }
    final following = moves.skip(moves.indexOf(original) + 1);
    final purchaseLines = await _loadPurchaseLines(original, following);
    final subsequentPurchases = purchasesAfterHistoricalReturn(
      history: moves,
      original: original,
      returnedAt: header.createdAt,
      reconciledAt: DateTime.now(),
      purchaseLine: (move) => purchaseLines[move.referenceId]?.singleOrNull,
    );
    if (subsequentPurchases == null) {
      throw StateError('ترتيب حركات المخزون بعد المرتجع يحتاج مراجعة');
    }
    final stock = await StockQuantity.load(
      _db,
      merchantId: merchantId,
      branchId: branchId,
      productId: returned.productId,
    );
    final level = stock.level;
    if (level == null ||
        level.needsValuationReview ||
        level.inventoryValue == null ||
        level.quantityScale != stock.onHand.scale ||
        !historicalReturnStockIsVerified(moves, level)) {
      throw StateError('رصيد المخزون لا يطابق حركات المرتجع الموثّقة');
    }
    final currency = await PaymentAllocator(_db).currencyFor(merchantId);
    final hash = ReturnPosting.hash([
      returnId,
      returnItemId,
      header.sourceInvoiceId,
      returned.sourceInvoiceItemId,
      original.id,
      [for (final move in moves) move.id],
      level.id,
      level.currentQuantityValue.toString(),
      level.inventoryValue.toString(),
      amount.toString(),
      currency.code,
      if (subsequentPurchases.isNotEmpty)
        [
          for (final move in subsequentPurchases)
            [
              move.id,
              move.quantityValue.toString(),
              move.inventoryValueDelta.toString(),
            ],
        ],
    ]);
    return (
      quote: HistoricalReturnCreditQuote(hash, amount, currency),
      level: level,
      change: stock.valueChange(
        Quantity.zero(scale: level.quantityScale),
        valueDelta: -amount,
      ),
      original: original,
      item: returned,
      subsequentPurchases: subsequentPurchases,
    );
  }

  Future<Map<String, List<PurchaseItemEntry>>> _loadPurchaseLines(
    StockMovementEntry original,
    Iterable<StockMovementEntry> following,
  ) async {
    final receiptIds = following
        .where((move) => move.movementType == 'purchase')
        .map((move) => move.referenceId)
        .nonNulls
        .toSet();
    if (receiptIds.isEmpty) return {};
    final purchase = _db.purchases;
    final item = _db.purchaseItems;
    final rows =
        await (_db.select(item).join([
              innerJoin(purchase, purchase.id.equalsExp(item.purchaseId)),
            ])..where(
              purchase.id.isIn(receiptIds) &
                  purchase.merchantId.equals(original.merchantId) &
                  purchase.branchId.equals(original.branchId) &
                  purchase.status.equals('received') &
                  purchase.createdAt.equalsExp(item.createdAt) &
                  item.productId.equals(original.productId),
            ))
            .get();
    final result = <String, List<PurchaseItemEntry>>{};
    for (final row in rows) {
      final line = row.readTable(item);
      (result[line.purchaseId] ??= []).add(line);
    }
    return result;
  }
}
