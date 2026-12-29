import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/historical_stock_return_evidence.dart';
import '../../../../core/database/sale_return_price_credit.dart';
import '../../../../core/database/stock_quantity.dart';
import '../../../../core/l10n/app_locale_state.dart';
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

  String localizedAmount(bool isEnglish) {
    final scale = BigInt.from(currency.scaleFactor * 100);
    final whole = accountingUnits ~/ scale;
    final fraction = (accountingUnits % scale).toString().padLeft(
      currency.decimalDigits + 2,
      '0',
    );
    return '$whole.$fraction ${currency.localizedSymbol(isEnglish)}';
  }

  String get formattedAmount => localizedAmount(AppLocaleState.isEnglish);
}

typedef _Reconciliation = ({
  HistoricalReturnCreditQuote quote,
  StockLevelEntry level,
  StockValueChange change,
  StockMovementEntry original,
  ReturnItemEntry item,
  List<StockMovementEntry> subsequentMovements,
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
      throw StateError(
        l10n(
          'سبب التسوية ومعاينتها مطلوبان',
          'Reconciliation reason and preview are required',
        ),
      );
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
        throw StateError(
          l10n(
            'تسوية تكلفة هذا البند مسجّلة بالفعل',
            'Cost reconciliation for this item is already recorded',
          ),
        );
      }
      return;
    }
    await _gateway.post(request, (context) async {
      final plan = await _prepare(merchantId, branchId, returnId, returnItemId);
      if (plan == null || plan.quote.id != previewId) {
        throw StateError(
          l10n(
            'تغيّر سجل المخزون. راجع معاينة التسوية مرة أخرى',
            'Inventory history changed. Review the reconciliation preview again',
          ),
        );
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
          if (plan.subsequentMovements.isNotEmpty)
            historicalStockProofKey(plan.subsequentMovements): [
              for (final move in plan.subsequentMovements) move.id,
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
    if (result == null) {
      throw StateError(
        l10n(
          'بند المرتجع غير متاح في هذا الفرع',
          'Return item is not available in this branch',
        ),
      );
    }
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
      throw StateError(
        l10n(
          'ترتيب حركات المخزون بعد المرتجع يحتاج مراجعة',
          'Inventory movement order after the return needs review',
        ),
      );
    }
    final following = moves.skip(moves.indexOf(original) + 1);
    final purchaseLines = await _loadPurchaseLines(original, following);
    final verified = await _verifyFollowingReturns(original, moves, following);
    final subsequent = stockMovementsAfterHistoricalReturn(
      history: moves,
      original: original,
      returnedAt: header.createdAt,
      reconciledAt: DateTime.now(),
      purchaseLine: (move) => purchaseLines[move.referenceId]?.singleOrNull,
      isVerifiedReturn: (move) => verified.returns.contains(move.id),
      isVerifiedReturnCredit: (move) => verified.credits.contains(move.id),
    );
    if (subsequent == null) {
      throw StateError(
        l10n(
          'ترتيب حركات المخزون بعد المرتجع يحتاج مراجعة',
          'Inventory movement order after the return needs review',
        ),
      );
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
      throw StateError(
        l10n(
          'رصيد المخزون لا يطابق حركات المرتجع الموثّقة',
          'Stock balance does not match the recorded return movements',
        ),
      );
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
      if (subsequent.isNotEmpty)
        [
          for (final move in subsequent)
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
      subsequentMovements: subsequent,
    );
  }

  Future<({Set<String> returns, Set<String> credits})> _verifyFollowingReturns(
    StockMovementEntry original,
    List<StockMovementEntry> moves,
    Iterable<StockMovementEntry> following,
  ) async {
    final returns = <String>{};
    final credits = <String>{};
    final adjustments = following.where(
      (move) => move.movementType == saleReturnPriceCreditMovement,
    );
    final notes = following
        .where((move) => move.movementType == 'return')
        .map((move) => move.referenceId)
        .toSet();
    if (notes.isEmpty && adjustments.isEmpty) {
      return (returns: returns, credits: credits);
    }
    final item = _db.returnItems;
    final note = _db.returns;
    final saleLine = _db.saleItems;
    final sale = _db.sales;
    final rows =
        await (_db.select(item).join([
                innerJoin(note, note.id.equalsExp(item.returnId)),
                innerJoin(
                  saleLine,
                  saleLine.id.equalsExp(item.sourceInvoiceItemId),
                ),
                innerJoin(sale, sale.id.equalsExp(saleLine.saleId)),
              ])
              ..where(
                note.returnType.equals('sale_return') &
                    note.merchantId.equals(original.merchantId) &
                    note.branchId.equals(original.branchId) &
                    item.productId.equals(original.productId) &
                    saleLine.productId.equalsExp(item.productId) &
                    sale.id.equalsExp(note.sourceInvoiceId) &
                    sale.merchantId.equalsExp(note.merchantId) &
                    sale.branchId.equalsExp(note.branchId) &
                    sale.status.isNotValue('cancelled'),
              )
              ..orderBy([OrderingTerm.asc(item.rowId)]))
            .get();
    final documents = [
      for (final row in rows)
        (
          note: row.readTable(note),
          item: row.readTable(item),
          sale: row.readTable(saleLine),
        ),
    ];
    final adjustmentItems = adjustments.map((move) => move.referenceId).toSet();
    notes.addAll(
      documents
          .where((row) => adjustmentItems.contains(row.item.id))
          .map((row) => row.note.id),
    );
    final sourceMoves = <String, StockMovementEntry>{};
    final verifiedDocuments = <String, HistoricalSaleReturn>{};
    for (final move in moves) {
      if (move.movementType != 'return' || !notes.contains(move.referenceId)) {
        continue;
      }
      final verified = verifyHistoricalSaleReturn(move, moves, documents);
      if (verified != null) {
        returns.add(move.id);
        sourceMoves[verified.item.id] = move;
        verifiedDocuments[verified.item.id] = verified;
      }
    }
    for (final offset in adjustments) {
      final source = sourceMoves[offset.referenceId];
      final document = verifiedDocuments[offset.referenceId];
      if (source == null ||
          document == null ||
          !await _verifyReturnOffset(offset, source, document, moves)) {
        continue;
      }
      credits.add(offset.id);
    }
    return (returns: returns, credits: credits);
  }

  Future<bool> _verifyReturnOffset(
    StockMovementEntry offset,
    StockMovementEntry source,
    HistoricalSaleReturn document,
    List<StockMovementEntry> moves,
  ) async {
    final from = moves.indexOf(source);
    final to = moves.indexOf(offset);
    final delta = offset.inventoryValueDelta;
    if (from >= to ||
        offset.id != saleReturnPriceCreditId(document.item.id) ||
        offset.costPrice != document.item.unitCost ||
        offset.quantityValue != BigInt.zero ||
        offset.quantityScale != source.quantityScale ||
        delta == null ||
        !delta.isNegative) {
      return false;
    }
    if (offset.referenceType == saleReturnPriceCreditReference) {
      if (to != from + 1 ||
          offset.createdAt != document.note.createdAt ||
          offset.createdByUserId != source.createdByUserId) {
        return false;
      }
    } else if (offset.referenceType == historicalReturnPriceCreditReference) {
      final audit =
          await (_db.select(_db.auditLogs)..where(
                (row) =>
                    row.merchantId.equals(offset.merchantId) &
                    row.branchId.equals(offset.branchId) &
                    row.entityType.equals(postingBundleEntityType) &
                    row.action.equals(historicalReturnPriceCreditAction) &
                    row.entityId.equals(
                      historicalReturnPriceCreditTransactionId(
                        document.item.id,
                      ),
                    ),
              ))
              .getSingleOrNull();
      if (offset.createdAt.isBefore(source.createdAt) ||
          offset.createdAt.isBefore(document.note.createdAt) ||
          !historicalReturnAuditMatches(
            audit: audit?.toJson(),
            movement: offset,
            note: document.note,
            original: source,
            subsequent: moves.sublist(from + 1, to),
          )) {
        return false;
      }
    } else {
      return false;
    }
    final expected = await saleReturnPriceCredit(
      db: _db,
      merchantId: offset.merchantId,
      branchId: offset.branchId,
      saleId: document.sale.saleId,
      saleItemId: document.sale.id,
      returnItemId: document.item.id,
      productId: document.item.productId,
      returnedValue: document.item.allocatedInventoryValue!,
      returnedAt: document.note.createdAt,
    );
    return expected == -delta;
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
