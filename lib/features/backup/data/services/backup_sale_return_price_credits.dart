import 'dart:convert';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/sale_return_price_credit.dart';
import '../../../../core/posting/posting_context.dart';
import '../../domain/models/backup_package.dart';
import 'backup_value_serializer.dart';

void validateBackupSaleReturnPriceCredits(
  BackupPackage package,
  List<InvoiceRevisionEntry> invoiceRevisions,
  List<ReturnItemEntry> returnLines,
) {
  final data = package.data;
  final movementRows = data['stockMovements'] ?? const [];
  final offsets = movementRows
      .where(
        (row) =>
            row['movementType'] == saleReturnPriceCreditMovement ||
            row['referenceType'] == saleReturnPriceCreditReference ||
            row['referenceType'] == historicalReturnPriceCreditReference,
      )
      .toList();
  final historicalAudits = <Object?, List<Map<String, dynamic>>>{};
  for (final row in data['auditLogs'] ?? const []) {
    if (row['entityType'] == postingBundleEntityType &&
        row['action'] == historicalReturnPriceCreditAction) {
      (historicalAudits[row['entityId']] ??= []).add(row);
    }
  }
  if (offsets.isEmpty && historicalAudits.isEmpty) return;
  if (package.manifest.schemaVersion < 28) {
    throw StateError(
      'Return price credit adjustments require backup version 28.',
    );
  }
  const serializer = BackupValueSerializer();
  final notes = {
    for (final raw in data['returns'] ?? const [])
      raw['id']: ReturnEntry.fromJson(raw),
  };
  final saleHeaders = {
    for (final raw in data['sales'] ?? const []) raw['id']: raw,
  };
  final purchaseHeaders = {
    for (final raw in data['purchases'] ?? const []) raw['id']: raw,
  };
  final saleLines = <(Object?, Object?), List<SaleItemEntry>>{};
  final purchaseLines = <(Object?, Object?), List<PurchaseItemEntry>>{};
  final affectedProducts = offsets.map((row) => row['productId']).toSet();
  for (final raw in data['saleItems'] ?? const []) {
    if (!affectedProducts.contains(raw['productId'])) continue;
    final line = SaleItemEntry.fromJson(raw, serializer: serializer);
    (saleLines[(line.saleId, line.productId)] ??= []).add(line);
  }
  for (final raw in data['purchaseItems'] ?? const []) {
    if (!affectedProducts.contains(raw['productId'])) continue;
    final line = PurchaseItemEntry.fromJson(raw, serializer: serializer);
    (purchaseLines[(line.purchaseId, line.productId)] ??= []).add(line);
  }
  final histories = <(String, String, String), List<StockMovementEntry>>{};
  for (final raw in movementRows) {
    if (!affectedProducts.contains(raw['productId'])) continue;
    final move = StockMovementEntry.fromJson(raw, serializer: serializer);
    (histories[(move.merchantId, move.branchId, move.productId)] ??= []).add(
      move,
    );
  }
  final byId = {
    for (final row in invoiceRevisions) row.businessTransactionId: row,
  };
  final positions = {
    for (final (index, row) in returnLines.indexed) row.id: index,
  };
  final usedReturnMovements = <String>{};
  final usedReturnItems = <String>{};
  for (final raw in offsets) {
    final offset = StockMovementEntry.fromJson(raw, serializer: serializer);
    final historical =
        offset.referenceType == historicalReturnPriceCreditReference;
    final position = positions[offset.referenceId];
    final returned = position == null ? null : returnLines[position];
    final note = notes[returned?.returnId];
    final value = returned?.allocatedInventoryValue;
    if (returned == null ||
        note == null ||
        value == null ||
        value <= BigInt.zero ||
        returned.condition != 'resaleable' ||
        note.returnType != 'sale_return' ||
        note.merchantId != offset.merchantId ||
        note.branchId != offset.branchId ||
        returned.productId != offset.productId ||
        (historical
            ? offset.createdAt.isBefore(note.createdAt)
            : note.createdAt != offset.createdAt) ||
        offset.costPrice != returned.unitCost ||
        offset.quantityValue != BigInt.zero ||
        offset.id != saleReturnPriceCreditId(returned.id) ||
        offset.movementType != saleReturnPriceCreditMovement ||
        (!historical &&
            offset.referenceType != saleReturnPriceCreditReference) ||
        (historical && package.manifest.schemaVersion < 29) ||
        !usedReturnItems.add(returned.id)) {
      throw _invalidCredit();
    }
    final stockHistory =
        histories[(offset.merchantId, offset.branchId, offset.productId)]!;
    final offsetIndex = stockHistory.indexWhere((move) => move.id == offset.id);
    final history = stockHistory.sublist(0, offsetIndex);
    final originalReturn = history
        .where(
          (move) =>
              matchesResaleableReturnMovement(move, note, returned) &&
              move.quantityScale == offset.quantityScale &&
              !usedReturnMovements.contains(move.id),
        )
        .firstOrNull;
    if (originalReturn == null) throw _invalidCredit();
    usedReturnMovements.add(originalReturn.id);

    bool matchesSource(Map<String, dynamic>? header, StockMovementEntry move) =>
        header != null &&
        header['status'] != 'cancelled' &&
        header['merchantId'] == move.merchantId &&
        header['branchId'] == move.branchId;
    final saleHeader = saleHeaders[note.sourceInvoiceId];
    final source = saleLines[(note.sourceInvoiceId, returned.productId)]
        ?.where((line) => line.id == returned.sourceInvoiceItemId)
        .singleOrNull;
    if (source == null ||
        source.issuedInventoryValue == null ||
        !matchesSource(saleHeader, offset)) {
      throw _invalidCredit();
    }
    final sold = soldPriceCreditForIssue(
      saleLine: source,
      history: history,
      returnedAt: note.createdAt,
      revisions: {for (final move in history) move.id: ?byId[move.id]},
      purchaseLine: (move) =>
          matchesSource(purchaseHeaders[move.referenceId], move)
          ? purchaseLines[(move.referenceId, move.productId)]?.singleOrNull
          : null,
      saleLineForMovement: (move) =>
          matchesSource(saleHeaders[move.referenceId], move)
          ? saleLines[(move.referenceId, move.productId)]?.singleOrNull
          : null,
    );
    var prior = BigInt.zero;
    for (final item in returnLines.take(position!)) {
      final earlier = notes[item.returnId];
      if (item.sourceInvoiceItemId == source.id &&
          item.condition == 'resaleable' &&
          earlier?.sourceInvoiceId == source.saleId &&
          earlier?.returnType == 'sale_return' &&
          earlier?.merchantId == note.merchantId &&
          earlier?.branchId == note.branchId) {
        final allocated = item.allocatedInventoryValue;
        if (allocated == null) throw _invalidCredit();
        prior += allocated;
      }
    }
    final expected = allocateReturnedPriceCredit(
      soldCredit: sold,
      issuedValue: source.issuedInventoryValue!,
      priorResaleableValue: prior,
      returnedValue: value,
    );
    if (expected <= BigInt.zero || offset.inventoryValueDelta != -expected) {
      throw _invalidCredit();
    }
    if (historical) {
      final balance = historicalReturnStockBalance(
        history,
        offset.quantityScale,
      );
      final others = returnLines.where(
        (line) =>
            line.returnId == note.id &&
            line.productId == returned.productId &&
            line.condition == 'resaleable',
      );
      final transactionId = historicalReturnPriceCreditTransactionId(
        returned.id,
      );
      final audit = historicalAudits.remove(transactionId)?.singleOrNull;
      final subsequent = purchasesAfterHistoricalReturn(
        history: history,
        original: originalReturn,
        returnedAt: note.createdAt,
        reconciledAt: offset.createdAt,
        purchaseLine: (move) => _historicalPurchaseLine(
          move,
          purchaseHeaders[move.referenceId],
          purchaseLines[(move.referenceId, move.productId)]?.singleOrNull,
          stockHistory.skip(offsetIndex + 1),
          offset.createdAt,
        ),
      );
      if (subsequent == null ||
          (subsequent.isNotEmpty && package.manifest.schemaVersion < 30) ||
          others.length != 1 ||
          balance == null ||
          balance.quantity <= BigInt.zero ||
          balance.value < expected ||
          !_matchesHistoricalAudit(
            audit,
            offset,
            note,
            originalReturn,
            subsequent,
          )) {
        throw _invalidCredit();
      }
    }
  }
  if (historicalAudits.isNotEmpty) throw _invalidCredit();
}

PurchaseItemEntry? _historicalPurchaseLine(
  StockMovementEntry receipt,
  Map<String, dynamic>? header,
  PurchaseItemEntry? line,
  Iterable<StockMovementEntry> afterReconciliation,
  DateTime reconciledAt,
) {
  if (header == null ||
      line == null ||
      header['merchantId'] != receipt.merchantId ||
      header['branchId'] != receipt.branchId ||
      header['createdAt'] != receipt.toJson()['createdAt']) {
    return null;
  }
  final status = header['status'];
  if (status == 'received' || status == 'partially_returned') return line;
  final receiptValue = receipt.inventoryValueDelta;
  if (status == 'cancelled' &&
      receiptValue != null &&
      afterReconciliation.any(
        (move) =>
            move.movementType == 'adjustment' &&
            move.referenceType == 'purchase_cancellation' &&
            move.referenceId == receipt.referenceId &&
            move.quantityScale == receipt.quantityScale &&
            move.quantityValue == -receipt.quantityValue &&
            move.inventoryValueDelta == -receiptValue &&
            !move.createdAt.isBefore(reconciledAt),
      )) {
    return line;
  }
  return null;
}

bool _matchesHistoricalAudit(
  Map<String, dynamic>? audit,
  StockMovementEntry movement,
  ReturnEntry note,
  StockMovementEntry original,
  List<StockMovementEntry> subsequent,
) {
  final details = audit?['detailsJson'];
  if (details is! String ||
      audit?['merchantId'] != movement.merchantId ||
      audit?['branchId'] != movement.branchId ||
      movement.createdByUserId == null ||
      audit?['userId'] != movement.createdByUserId ||
      (movement.notes?.trim().isEmpty ?? true)) {
    return false;
  }
  final payload = jsonDecode(details);
  if (payload is! Map) return false;
  final effects = payload['effects'];
  if (effects is! Map || effects['preview_id'] is! String) return false;
  final recorded = effects[historicalReturnPurchaseProofKey];
  if (subsequent.isEmpty
      ? effects.containsKey(historicalReturnPurchaseProofKey)
      : (recorded is! List ||
            recorded.length != subsequent.length ||
            subsequent.indexed.any(
              (entry) => recorded[entry.$1] != entry.$2.id,
            ))) {
    return false;
  }
  final previewId = effects['preview_id'] as String;
  final date = payload['effective_at'];
  final effective = date is String ? DateTime.tryParse(date) : null;
  return effective != null &&
      effective.millisecondsSinceEpoch ~/ 1000 ==
          movement.createdAt.millisecondsSinceEpoch ~/ 1000 &&
      payload['transaction_id'] ==
          historicalReturnPriceCreditTransactionId(movement.referenceId!) &&
      payload['action'] == historicalReturnPriceCreditAction &&
      payload['actor_id'] == movement.createdByUserId &&
      payload['merchant_id'] == movement.merchantId &&
      payload['branch_id'] == movement.branchId &&
      previewId.isNotEmpty &&
      payload['request_hash'] ==
          historicalReturnPriceCreditRequestHash(
            note.id,
            previewId,
            movement.notes!,
          ) &&
      effects['return_id'] == note.id &&
      effects['return_item_id'] == movement.referenceId &&
      effects['original_stock_movement_id'] == original.id &&
      effects['stock_revaluation_id'] == movement.id &&
      effects['inventory_credit'] ==
          (-movement.inventoryValueDelta!).toString() &&
      effects['reason'] == movement.notes;
}

StateError _invalidCredit() =>
    StateError('Invalid returned purchase price credit.');
