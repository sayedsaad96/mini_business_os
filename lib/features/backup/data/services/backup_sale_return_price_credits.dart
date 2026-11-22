import '../../../../core/database/app_database.dart';
import '../../../../core/database/sale_return_price_credit.dart';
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
            row['referenceType'] == saleReturnPriceCreditReference,
      )
      .toList();
  if (offsets.isEmpty) return;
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
        note.createdAt != offset.createdAt ||
        offset.costPrice != returned.unitCost ||
        offset.quantityValue != BigInt.zero ||
        offset.id != saleReturnPriceCreditId(returned.id) ||
        offset.movementType != saleReturnPriceCreditMovement ||
        offset.referenceType != saleReturnPriceCreditReference ||
        !usedReturnItems.add(returned.id)) {
      throw _invalidCredit();
    }
    final history =
        histories[(offset.merchantId, offset.branchId, offset.productId)]!
            .takeWhile((move) => move.id != offset.id)
            .toList();
    final originalReturn = history
        .where(
          (move) =>
              move.movementType == 'return' &&
              move.referenceType == 'return' &&
              move.referenceId == note.id &&
              move.inventoryValueDelta == value &&
              move.costPrice == returned.unitCost &&
              move.quantityValue > BigInt.zero &&
              move.quantityScale == offset.quantityScale &&
              returned.quantityScale != null &&
              move.quantityValue * BigInt.from(returned.quantityScale!) ==
                  BigInt.from(returned.quantity) *
                      BigInt.from(returned.baseUnitMultiplier) *
                      BigInt.from(move.quantityScale) &&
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
  }
}

StateError _invalidCredit() =>
    StateError('Invalid returned purchase price credit.');
