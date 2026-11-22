import '../../../../core/database/app_database.dart';
import '../../../../core/database/invoice_revision_snapshot.dart';
import '../../../../core/database/invoice_price_revision.dart';
import '../../../../core/database/purchase_cost_pool.dart';
import '../../../../core/database/purchase_stock_price_credit.dart';
import '../../../../core/quantity/stock_valuation.dart';
import '../../domain/models/backup_package.dart';
import 'backup_value_serializer.dart';

List<InvoiceRevisionEntry> readBackupInvoiceRevisions(BackupPackage package) {
  final data = package.data;
  final revisions = package.manifest.schemaVersion < 14
      ? const <Map<String, dynamic>>[]
      : data['invoiceRevisions'];
  if (revisions == null) {
    throw StateError('Invoice revision data is incomplete.');
  }
  final hasPriceCredits = package.manifest.schemaVersion >= 18;
  final hasCustomerBalanceCredits = package.manifest.schemaVersion >= 20;
  final credits = {
    if (hasPriceCredits)
      for (final entry in data['partyTransactions'] ?? const [])
        if (entry['id'] case final String id
            when id.startsWith('invoice-revision/'))
          id: entry,
  };
  final revaluations = {
    if (hasPriceCredits)
      for (final entry in data['stockMovements'] ?? const [])
        if (entry['movementType'] == purchasePriceRevaluationMovement ||
            entry['referenceType'] == 'invoice_price_revision')
          entry['id']: entry,
  };
  final refundPartyEntries = {
    for (final entry in data['partyTransactions'] ?? const [])
      if (entry['id'] case final String id
          when id.startsWith(invoicePriceRefundPrefix))
        id: entry,
  };
  final refundMovements = <String, List<Map<String, dynamic>>>{};
  for (final entry in data['moneyAccountMovements'] ?? const []) {
    if (entry['transactionId'] case final String id
        when id.startsWith(invoicePriceRefundPrefix)) {
      (refundMovements[id] ??= []).add(entry);
    }
  }
  final refundAllocations = <String, List<Map<String, dynamic>>>{};
  final paymentAllocations = data['paymentAllocations'] ?? const [];
  for (final entry in paymentAllocations) {
    if (entry['id'] case final String id) {
      final revisionId = invoicePriceRefundRevisionForAllocation(id);
      if (revisionId != null) {
        if (entry['installmentId'] != null &&
            package.manifest.schemaVersion < 24) {
          throw StateError(
            'Installment refund allocations require backup version 24.',
          );
        }
        (refundAllocations[revisionId] ??= []).add(entry);
      }
    }
  }
  if (revisions.isEmpty &&
      credits.isEmpty &&
      revaluations.isEmpty &&
      refundPartyEntries.isEmpty &&
      refundMovements.isEmpty &&
      refundAllocations.isEmpty) {
    return const [];
  }

  final sources = <(String, Object?), Map<String, dynamic>>{
    for (final row in data['sales'] ?? const []) ('sale', row['id']): row,
    for (final row in data['purchases'] ?? const [])
      ('purchase', row['id']): row,
  };
  final branches = {
    for (final row in data['branches'] ?? const [])
      row['id']: row['merchantId'],
  };
  final rows = revisions.map((row) {
    if (!hasCustomerBalanceCredits &&
        row['customerBalanceCreditAmount'] != null) {
      throw StateError('Customer balance credit requires backup version 20.');
    }
    if (package.manifest.schemaVersion < 21 && row['refundAmount'] != null) {
      throw StateError('Price refunds require backup version 21.');
    }
    if (package.manifest.schemaVersion < 22 &&
        row['supplierBalanceCreditAmount'] != null) {
      throw StateError('Supplier balance credit requires backup version 22.');
    }
    return InvoiceRevisionEntry.fromJson({
      ...row,
      if (!hasPriceCredits) ...{'creditAmount': null, 'taxCreditAmount': null},
    });
  }).toList()..sort((a, b) => a.revisionNumber.compareTo(b.revisionNumber));
  final heads = <(String, String), (InvoiceRevisionEntry, String?)>{};
  final revisionsByTransaction = {
    for (final row in rows) row.businessTransactionId: row,
  };
  final refundedByVoucher = <String, BigInt>{};
  final priceHeads = <(String, String), InvoiceRevisionSnapshot>{};
  final originalLines = <(String, Object?), List<Map<String, Object?>>>{};
  final customers = {
    for (final customer in data['customers'] ?? const [])
      customer['id']: customer,
  };
  final suppliers = {
    for (final supplier in data['suppliers'] ?? const [])
      supplier['id']: supplier,
  };
  final accounts = {
    for (final account in data['moneyAccounts'] ?? const [])
      account['id']: account,
  };
  final shifts = {
    for (final shift in data['cashShifts'] ?? const []) shift['id']: shift,
  };
  final merchants = {
    for (final merchant in data['merchants'] ?? const [])
      merchant['id']: merchant,
  };
  final salePayments = <Object?, List<Map<String, dynamic>>>{};
  if (hasCustomerBalanceCredits) {
    for (final payment in data['payments'] ?? const []) {
      (salePayments[payment['saleId']] ??= []).add(payment);
    }
  }
  final purchasePayments = <Object?, List<Map<String, dynamic>>>{};
  if (package.manifest.schemaVersion >= 22) {
    for (final payment in data['purchasePayments'] ?? const []) {
      (purchasePayments[payment['purchaseId']] ??= []).add(payment);
    }
  }
  for (final line in data['saleItems'] ?? const []) {
    (originalLines[('sale', line['saleId'])] ??= []).add(line);
  }
  for (final line in data['purchaseItems'] ?? const []) {
    (originalLines[('purchase', line['purchaseId'])] ??= []).add(line);
  }
  final receipts =
      <(Object?, Object?, Object?, Object?), List<Map<String, dynamic>>>{};
  final stockHistory =
      <(Object?, Object?, Object?), List<Map<String, dynamic>>>{};
  for (final row in data['stockMovements'] ?? const []) {
    final scope = (row['merchantId'], row['branchId'], row['productId']);
    (stockHistory[scope] ??= []).add(row);
    if (row['movementType'] == 'purchase' &&
        row['referenceType'] == 'purchase_invoice') {
      final key = (
        row['merchantId'],
        row['branchId'],
        row['referenceId'],
        row['productId'],
      );
      (receipts[key] ??= []).add(row);
    }
  }
  for (final row in rows) {
    final key = (row.invoiceKind, row.invoiceId);
    final source = sources[key];
    final prior = heads[key];
    final before = InvoiceRevisionSnapshot.decode(row.beforeSnapshot);
    final after = InvoiceRevisionSnapshot.decode(row.afterSnapshot);
    final stockIssueIds = after.purchaseStockIssueIds;
    final poolIds = after.purchasePoolMovementIds;
    final restockMovementId = after.purchaseRestockMovementId;
    if (before.purchaseStockIssueIds.isNotEmpty ||
        before.purchasePoolMovementIds.isNotEmpty ||
        before.purchaseRestockMovementId != null ||
        (poolIds.isNotEmpty &&
            (package.manifest.schemaVersion < 27 ||
                row.invoiceKind != 'purchase' ||
                row.creditAmount == null)) ||
        (restockMovementId != null && package.manifest.schemaVersion < 26) ||
        (stockIssueIds.isNotEmpty &&
            (package.manifest.schemaVersion < 25 ||
                row.invoiceKind != 'purchase' ||
                row.creditAmount == null))) {
      throw StateError('Invalid purchase stock correction evidence.');
    }
    final expectedNote = prior == null ? (source?['notes']) : prior.$2;
    if (row.merchantId != package.manifest.merchantId ||
        branches[row.branchId] != row.merchantId ||
        source == null ||
        source['merchantId'] != row.merchantId ||
        source['branchId'] != row.branchId ||
        source['status'] == 'cancelled' ||
        before.invoice['id'] != row.invoiceId ||
        before.invoice['merchantId'] != row.merchantId ||
        before.invoice['branchId'] != row.branchId ||
        row.revisionNumber != (prior?.$1.revisionNumber ?? 0) + 1 ||
        row.previousRevisionId != prior?.$1.id ||
        before.notes != expectedNote ||
        row.id.trim().isEmpty ||
        row.actorId.trim().isEmpty ||
        row.deviceId.trim().isEmpty ||
        row.reason.trim().isEmpty ||
        row.businessTransactionId != 'invoice-revision/${row.id}') {
      throw StateError('Invalid invoice revision history.');
    }
    if (row.creditAmount == null &&
        row.taxCreditAmount == null &&
        row.customerBalanceCreditAmount == null &&
        row.supplierBalanceCreditAmount == null &&
        row.refundAmount == null) {
      if (before.notes == after.notes ||
          before.encode(notes: after.notes) !=
              after.encode(notes: after.notes)) {
        throw StateError('Invalid invoice note revision.');
      }
    } else {
      final initialLines = originalLines[key] ?? const [];
      final changed = _validatePriceCredit(
        row,
        before,
        after,
        source,
        priceHeads[key],
        initialLines,
        credits.remove(row.businessTransactionId),
      );
      final settlements = [
        row.customerBalanceCreditAmount,
        row.supplierBalanceCreditAmount,
        row.refundAmount,
      ].nonNulls.toList();
      if (settlements.length > 1) {
        throw StateError(
          'A price revision can use only one excess settlement.',
        );
      }
      final excess = settlements.singleOrNull;
      if (excess != null) {
        final supplierCredit =
            row.supplierBalanceCreditAmount != null ||
            (row.invoiceKind == 'purchase' && row.refundAmount != null);
        _validateExcessSettlement(
          row,
          before,
          source,
          supplierCredit
              ? suppliers[source['supplierId']]
              : customers[source['customerId']],
          (supplierCredit
                  ? purchasePayments[row.invoiceId]
                  : salePayments[row.invoiceId]) ??
              const [],
          excess,
          supplierCredit: supplierCredit,
        );
      }
      if (row.refundAmount != null) {
        if (row.invoiceKind == 'purchase' &&
            package.manifest.schemaVersion < 23) {
          throw StateError('Purchase price refunds require backup version 23.');
        }
        final cashId = invoicePriceRefundId(row.id, 'cash');
        final bankId = invoicePriceRefundId(row.id, 'bank');
        final cash = refundPartyEntries.containsKey(cashId);
        final refundId = cash ? cashId : bankId;
        final counterEntry = refundPartyEntries.remove(refundId);
        final movement = refundMovements.remove(refundId)?.singleOrNull;
        _validatePriceRefund(
          row,
          source,
          counterEntry,
          movement,
          accounts[counterEntry?['moneyAccountId']],
          shifts[movement?['shiftId']],
          merchants[row.merchantId]?['currency'],
          cash: cash,
        );
        _validateRefundAllocations(
          row,
          source,
          refundAllocations.remove(row.id) ?? const [],
          merchants[row.merchantId]?['currency'],
          refundedByVoucher,
        );
      }
      if (row.invoiceKind == 'purchase') {
        if (package.manifest.schemaVersion < 19) {
          throw StateError(
            'Purchase price revisions require backup version 19.',
          );
        }
        final original = initialLines.singleWhere(
          (line) => line['id'] == changed['id'],
        );
        final receipt =
            receipts[(
                  row.merchantId,
                  row.branchId,
                  row.invoiceId,
                  original['productId'],
                )]
                ?.singleOrNull;
        var inventoryHistory =
            stockHistory[(
              row.merchantId,
              row.branchId,
              original['productId'],
            )] ??
            const [];
        if ((stockIssueIds.isNotEmpty || poolIds.isNotEmpty) &&
            package.manifest.schemaVersion >= 26) {
          inventoryHistory = inventoryHistory
              .takeWhile(
                (movement) => movement['id'] != row.businessTransactionId,
              )
              .toList();
        }
        if (restockMovementId != null) {
          inventoryHistory = _stockHistoryBeforeRestock(
            row,
            receipt: receipt,
            restockId: restockMovementId,
            history: inventoryHistory,
            sources: sources,
            lines: originalLines,
            revisionsByTransaction: revisionsByTransaction,
          );
        }
        _validatePurchaseStockCredit(
          row,
          original,
          receipt,
          revaluations.remove(row.businessTransactionId),
          inventoryCredit: poolIds.isEmpty
              ? null
              : _validatePurchaseCostPool(
                  row,
                  receipt: receipt,
                  history: inventoryHistory,
                  poolIds: poolIds,
                  saleIds: stockIssueIds,
                  previousNet:
                      (changed['lineNetAmount'] as int) +
                      row.creditAmount! -
                      row.taxCreditAmount!,
                  sources: sources,
                  lines: originalLines,
                  revisions: revisionsByTransaction,
                ),
          saleIssues: stockIssueIds.isEmpty || poolIds.isNotEmpty
              ? BigInt.zero
              : _validatePurchaseSaleIssues(
                  row,
                  receipt,
                  stockIssueIds.toSet(),
                  inventoryHistory,
                  sources,
                  originalLines,
                ),
        );
      }
      priceHeads[key] = after;
    }
    heads[key] = (row, after.notes);
  }
  if (credits.isNotEmpty ||
      revaluations.isNotEmpty ||
      refundPartyEntries.isNotEmpty ||
      refundMovements.isNotEmpty ||
      refundAllocations.isNotEmpty) {
    throw StateError(
      'A price credit, refund, or stock revaluation has no invoice revision.',
    );
  }
  if (refundedByVoucher.isNotEmpty) {
    _validateRefundVoucherBalances(
      paymentAllocations,
      data['partyTransactions'] ?? const [],
      refundedByVoucher,
    );
  }
  return rows;
}

void _validateRefundAllocations(
  InvoiceRevisionEntry revision,
  Map<String, dynamic> source,
  List<Map<String, dynamic>> allocations,
  Object? currency,
  Map<String, BigInt> refundedByVoucher,
) {
  final date = revision.toJson()['createdAt'];
  final supplier = revision.invoiceKind == 'purchase';
  final releasedByInstallment = <(String, String?), BigInt>{};
  for (final entry in allocations) {
    final amount = entry['signedAmount'];
    final voucher = entry['paymentId'];
    final installment = entry['installmentId'];
    if (entry['merchantId'] != revision.merchantId ||
        entry['branchId'] != revision.branchId ||
        entry['partyType'] != (supplier ? 'supplier' : 'customer') ||
        entry['partyId'] != source[supplier ? 'supplierId' : 'customerId'] ||
        entry['invoiceId'] != revision.invoiceId ||
        (installment != null &&
            (installment is! String || installment.isEmpty)) ||
        entry['currency'] != currency ||
        entry['createdAt'] != date ||
        amount is! int ||
        amount == 0 ||
        voucher is! String ||
        voucher.isEmpty ||
        (amount < 0) != (entry['reversesAllocationId'] != null)) {
      throw StateError(
        'Refund allocation does not match the invoice and voucher.',
      );
    }
    releasedByInstallment.update(
      (voucher, installment as String?),
      (released) => released - BigInt.from(amount),
      ifAbsent: () => -BigInt.from(amount),
    );
  }
  final released = releasedByInstallment.values.fold(
    BigInt.zero,
    (sum, value) => sum + value,
  );
  if (releasedByInstallment.values.any((value) => value <= BigInt.zero) ||
      released > BigInt.from(revision.refundAmount!)) {
    throw StateError('Refund allocation exceeds the recorded payment refund.');
  }
  for (final entry in releasedByInstallment.entries) {
    refundedByVoucher.update(
      entry.key.$1,
      (total) => total + entry.value,
      ifAbsent: () => entry.value,
    );
  }
}

void _validateRefundVoucherBalances(
  List<Map<String, dynamic>> allocations,
  List<Map<String, dynamic>> transactions,
  Map<String, BigInt> refundedByVoucher,
) {
  final amountByVoucher = {
    for (final entry in transactions)
      if (refundedByVoucher.containsKey(entry['id']))
        entry['id']: entry['amount'],
  };
  final assignedByVoucher = <String, BigInt>{};
  for (final entry in allocations) {
    final voucher = entry['paymentId'];
    if (voucher is! String || !refundedByVoucher.containsKey(voucher)) continue;
    final signedAmount = entry['signedAmount'];
    if (signedAmount is! int) {
      throw StateError('Invalid amount on refunded voucher.');
    }
    final value = BigInt.from(signedAmount);
    assignedByVoucher.update(
      voucher,
      (sum) => sum + value,
      ifAbsent: () => value,
    );
  }
  for (final entry in refundedByVoucher.entries) {
    final assigned = assignedByVoucher[entry.key] ?? BigInt.zero;
    final amount = amountByVoucher[entry.key];
    if (amount is! int ||
        assigned.isNegative ||
        assigned + entry.value > BigInt.from(amount)) {
      throw StateError(
        'Refunded and assigned amounts exceed the original voucher.',
      );
    }
  }
}

void _validateExcessSettlement(
  InvoiceRevisionEntry row,
  InvoiceRevisionSnapshot before,
  Map<String, dynamic> source,
  Map<String, dynamic>? party,
  List<Map<String, dynamic>> payments,
  int amount, {
  required bool supplierCredit,
}) {
  final accountCredit = BigInt.from(amount);
  final credit = BigInt.from(row.creditAmount!);
  final issuedOutstanding = BigInt.from(source['remainingAmount'] as int);
  final issuedTotal = BigInt.from(source['totalAmount'] as int);
  final priorCredits =
      issuedTotal - BigInt.from(before.invoice['totalAmount'] as int);
  final remainingAtIssue = issuedOutstanding - priorCredits;
  final invoiceCredit = credit - accountCredit;
  if (row.invoiceKind != (supplierCredit ? 'purchase' : 'sale') ||
      accountCredit <= BigInt.zero ||
      accountCredit > credit ||
      invoiceCredit >
          (remainingAtIssue.isNegative ? BigInt.zero : remainingAtIssue) ||
      party == null ||
      party['merchantId'] != row.merchantId ||
      party['branchId'] != row.branchId ||
      (!supplierCredit &&
          (party['id'] == 'cust-general-cash' || party['isWalkIn'] != false))) {
    throw StateError('Invalid excess settlement on price revision.');
  }
  var paidAtIssue = BigInt.zero;
  for (final payment in payments) {
    final amount = payment['amount'];
    if (payment['merchantId'] != row.merchantId ||
        payment['branchId'] != row.branchId ||
        amount is! int ||
        amount <= 0) {
      throw StateError('Invalid source payment for price revision settlement.');
    }
    paidAtIssue += BigInt.from(amount);
  }
  if (issuedOutstanding.isNegative ||
      paidAtIssue != BigInt.from(source['paidAmount'] as int) ||
      paidAtIssue + issuedOutstanding != issuedTotal) {
    throw StateError(
      'Price revision settlement does not have verified original payments.',
    );
  }
}

void _validatePriceRefund(
  InvoiceRevisionEntry row,
  Map<String, dynamic> source,
  Map<String, dynamic>? counterEntry,
  Map<String, dynamic>? movement,
  Map<String, dynamic>? account,
  Map<String, dynamic>? shift,
  Object? currency, {
  required bool cash,
}) {
  final date = row.toJson()['createdAt'];
  final supplier = row.invoiceKind == 'purchase';
  final amount = row.refundAmount!;
  if (counterEntry == null ||
      movement == null ||
      account == null ||
      currency == null ||
      counterEntry['merchantId'] != row.merchantId ||
      counterEntry['branchId'] != row.branchId ||
      counterEntry['partyType'] != (supplier ? 'supplier' : 'customer') ||
      counterEntry['partyId'] !=
          source[supplier ? 'supplierId' : 'customerId'] ||
      counterEntry['transactionType'] != 'adjustment' ||
      counterEntry['direction'] != (supplier ? 'credit' : 'debit') ||
      counterEntry['referenceId'] != row.id ||
      counterEntry['amount'] != amount ||
      counterEntry['createdAt'] != date ||
      account['merchantId'] != row.merchantId ||
      account['branchId'] != row.branchId ||
      movement['merchantId'] != row.merchantId ||
      movement['branchId'] != row.branchId ||
      movement['accountId'] != counterEntry['moneyAccountId'] ||
      movement['kind'] != (supplier ? 'supplier_refund' : 'customer_refund') ||
      movement['currency'] != currency ||
      movement['signedAmount'] != (supplier ? amount : -amount) ||
      movement['effectiveAt'] != date ||
      movement['actorId'] != row.actorId ||
      movement['deviceId'] != row.deviceId ||
      (cash
          ? shift == null ||
                shift['merchantId'] != row.merchantId ||
                shift['branchId'] != row.branchId ||
                shift['userId'] != row.actorId ||
                shift['deviceId'] != row.deviceId
          : movement['shiftId'] != null)) {
    throw StateError(
      'Price refund does not match its party adjustment, account, or shift.',
    );
  }
}

Map<String, Object?> _validatePriceCredit(
  InvoiceRevisionEntry row,
  InvoiceRevisionSnapshot before,
  InvoiceRevisionSnapshot after,
  Map<String, dynamic> source,
  InvoiceRevisionSnapshot? previous,
  List<Map<String, Object?>> originalLines,
  Map<String, dynamic>? ledger,
) {
  final purchase = row.invoiceKind == 'purchase';
  final priceKey = purchase ? 'unitCost' : 'unitPrice';
  final expectedHeader = previous?.invoice ?? source;
  final expectedLines = {
    for (final line in previous?.lines ?? originalLines) line['id']: line,
  };
  if (before.notes != after.notes ||
      [
        'subtotal',
        'discountAmount',
        'taxAmount',
        'totalAmount',
      ].any((field) => before.invoice[field] != expectedHeader[field]) ||
      before.lines.length != expectedLines.length ||
      before.lines.any((line) => !_sameLine(line, expectedLines[line['id']])) ||
      ledger == null ||
      ledger['merchantId'] != row.merchantId ||
      ledger['branchId'] != row.branchId ||
      ledger['partyType'] != (purchase ? 'supplier' : 'customer') ||
      ledger['partyId'] != source[purchase ? 'supplierId' : 'customerId'] ||
      ledger['transactionType'] != 'adjustment' ||
      ledger['direction'] != (purchase ? 'debit' : 'credit') ||
      ledger['referenceId'] != row.id ||
      ledger['amount'] != row.creditAmount ||
      ledger['createdAt'] != row.toJson()['createdAt'] ||
      ledger['moneyAccountId'] != null) {
    throw StateError(
      'Price revision does not match its source or ledger credit.',
    );
  }
  final prices = {for (final line in before.lines) line['id']: line[priceKey]};
  final changed = after.lines
      .where((line) => line[priceKey] != prices[line['id']])
      .singleOrNull;
  if (changed == null ||
      changed['id'] is! String ||
      changed[priceKey] is! int) {
    throw StateError('Price revision must lower a single posted line.');
  }
  final expected = lowerInvoiceLinePrice(
    before,
    changed['id'] as String,
    changed[priceKey] as int,
    purchase: purchase,
  );
  if (expected.credit != row.creditAmount ||
      expected.taxCredit != row.taxCreditAmount ||
      expected.after.encode(notes: before.notes) !=
          after.encode(notes: after.notes)) {
    throw StateError('Price revision amounts do not reconcile.');
  }
  return changed;
}

void _validatePurchaseStockCredit(
  InvoiceRevisionEntry row,
  Map<String, Object?> original,
  Map<String, dynamic>? receipt,
  Map<String, dynamic>? movement, {
  required BigInt saleIssues,
  required BigInt? inventoryCredit,
}) {
  final netCredit = row.creditAmount! - row.taxCreditAmount!;
  final receiptCost =
      (original['lineNetAmount'] as int?) ??
      (original['totalCost'] as int) -
          ((original['invoiceDiscountShare'] as int?) ?? 0);
  final receiptQuantity = BigInt.tryParse('${receipt?['quantityValue']}');
  final invoiceQuantity =
      BigInt.from(original['quantityValue'] as int) *
      BigInt.from(original['baseUnitMultiplier'] as int);
  if (receipt == null ||
      receiptQuantity == null ||
      receiptQuantity <= BigInt.zero ||
      saleIssues > receiptQuantity ||
      receiptQuantity * BigInt.from(original['quantityScale'] as int) !=
          invoiceQuantity * BigInt.from(receipt['quantityScale'] as int) ||
      BigInt.tryParse('${receipt['inventoryValueDelta']}') !=
          StockValuation.fromMinorUnits(receiptCost) ||
      movement == null ||
      movement['movementType'] != purchasePriceRevaluationMovement ||
      movement['referenceType'] != 'invoice_price_revision' ||
      movement['referenceId'] != row.id ||
      movement['merchantId'] != row.merchantId ||
      movement['branchId'] != row.branchId ||
      movement['productId'] != original['productId'] ||
      movement['createdByUserId'] != row.actorId ||
      movement['createdAt'] != row.toJson()['createdAt'] ||
      movement['quantityScale'] != receipt['quantityScale'] ||
      BigInt.tryParse('${movement['quantityValue']}') != BigInt.zero ||
      BigInt.tryParse('${movement['inventoryValueDelta']}') !=
          -(inventoryCredit ??
              inventoryShareOfPurchaseCredit(
                netCredit: netCredit,
                received: receiptQuantity,
                issued: saleIssues,
              ))) {
    throw StateError(
      'Purchase price revision does not match its stock revaluation.',
    );
  }
}

BigInt _validatePurchaseCostPool(
  InvoiceRevisionEntry row, {
  required Map<String, dynamic>? receipt,
  required List<Map<String, dynamic>> history,
  required List<String> poolIds,
  required List<String> saleIds,
  required int previousNet,
  required Map<(String, Object?), Map<String, dynamic>> sources,
  required Map<(String, Object?), List<Map<String, Object?>>> lines,
  required Map<String, InvoiceRevisionEntry> revisions,
}) {
  if (receipt == null ||
      history.length != poolIds.length ||
      history.indexed.any((entry) => entry.$2['id'] != poolIds[entry.$1])) {
    throw StateError(
      'Purchase cost pool does not match its ordered stock history.',
    );
  }
  const serializer = BackupValueSerializer();
  final replay = replayPurchaseCostPool(
    receipt: StockMovementEntry.fromJson(receipt, serializer: serializer),
    history: history.map((raw) {
      final move = StockMovementEntry.fromJson(raw, serializer: serializer);
      final key = (move.movementType, move.referenceId);
      Map<String, Object?>? line;
      if (move.movementType == 'sale' || move.movementType == 'purchase') {
        final source = sources[key];
        if (source == null ||
            source['merchantId'] != row.merchantId ||
            source['branchId'] != row.branchId ||
            source['status'] == 'cancelled' ||
            source['createdAt'] != raw['createdAt']) {
          throw StateError(
            'Purchase cost pool movement has an invalid source document.',
          );
        }
        line = lines[key]
            ?.where((entry) => entry['productId'] == move.productId)
            .singleOrNull;
        if (line?['createdAt'] != raw['createdAt']) {
          throw StateError(
            'Purchase cost pool movement has an invalid source line.',
          );
        }
      }
      final credit = revisions[move.id];
      return (
        movement: move,
        purchase: line != null && move.movementType == 'purchase'
            ? PurchaseItemEntry.fromJson(line, serializer: serializer)
            : null,
        sale: line != null && move.movementType == 'sale'
            ? SaleItemEntry.fromJson(line, serializer: serializer)
            : null,
        credit: credit != null && credit.revisionNumber < row.revisionNumber
            ? credit
            : null,
      );
    }),
    previousNet: previousNet,
    netCredit: row.creditAmount! - row.taxCreditAmount!,
    asOf: row.createdAt,
  );
  if (saleIds.length != replay.saleMovementIds.length ||
      saleIds.indexed.any(
        (entry) => entry.$2 != replay.saleMovementIds[entry.$1],
      )) {
    throw StateError('Purchase cost pool has inconsistent sale references.');
  }
  return replay.inventoryCredit;
}

List<Map<String, dynamic>> _stockHistoryBeforeRestock(
  InvoiceRevisionEntry row, {
  required Map<String, dynamic>? receipt,
  required String restockId,
  required List<Map<String, dynamic>> history,
  required Map<(String, Object?), Map<String, dynamic>> sources,
  required Map<(String, Object?), List<Map<String, Object?>>> lines,
  required Map<String, InvoiceRevisionEntry> revisionsByTransaction,
}) {
  const serializer = BackupValueSerializer();
  final restockIndex = history.indexWhere(
    (movement) => movement['id'] == restockId,
  );
  if (receipt == null ||
      restockIndex <= 1 ||
      history.first['id'] != receipt['id']) {
    throw StateError(
      'Purchase stock correction is missing its replacement receipt.',
    );
  }
  final replacement = StockMovementEntry.fromJson(
    history[restockIndex],
    serializer: serializer,
  );
  final source = sources[('purchase', replacement.referenceId)];
  final line = lines[('purchase', replacement.referenceId)]
      ?.where((item) => item['productId'] == replacement.productId)
      .singleOrNull;
  if (source == null ||
      line == null ||
      replacement.referenceId == row.invoiceId ||
      source['merchantId'] != row.merchantId ||
      source['branchId'] != row.branchId ||
      source['createdAt'] != history[restockIndex]['createdAt'] ||
      replacement.createdAt.isAfter(row.createdAt) ||
      !matchesEmptyStockRestock(
        replacement,
        PurchaseItemEntry.fromJson(line, serializer: serializer),
      )) {
    throw StateError(
      'Purchase stock correction has an invalid replacement receipt.',
    );
  }

  bool isPriorPriceCredit(Map<String, dynamic> movement) {
    final prior = revisionsByTransaction[movement['id']];
    return movement['movementType'] == purchasePriceRevaluationMovement &&
        prior != null &&
        prior.invoiceKind == 'purchase' &&
        prior.invoiceId == row.invoiceId &&
        prior.merchantId == row.merchantId &&
        prior.branchId == row.branchId &&
        prior.revisionNumber < row.revisionNumber;
  }

  final originalHistory = history.sublist(0, restockIndex);
  final originalChanges = originalHistory.skip(1);
  final restockedAt = history[restockIndex]['createdAt'] as int;
  if (originalChanges.any(
        (movement) =>
            movement['movementType'] != 'sale' && !isPriorPriceCredit(movement),
      ) ||
      !purchaseStockWasDepleted(
        StockMovementEntry.fromJson(receipt, serializer: serializer),
        replacement,
        originalChanges.map(
          (movement) =>
              StockMovementEntry.fromJson(movement, serializer: serializer),
        ),
      ) ||
      history
          .skip(restockIndex)
          .any(
            (movement) => isPriorPriceCredit(movement)
                ? false
                : (movement['movementType'] != 'purchase' &&
                        movement['movementType'] != 'sale') ||
                    (movement['createdAt'] as int) < restockedAt,
          )) {
    throw StateError(
      'The original purchase stock was not verified as depleted.',
    );
  }
  return originalHistory;
}

BigInt _validatePurchaseSaleIssues(
  InvoiceRevisionEntry row,
  Map<String, dynamic>? receipt,
  Set<String> issueIds,
  List<Map<String, dynamic>> history,
  Map<(String, Object?), Map<String, dynamic>> sources,
  Map<(String, Object?), List<Map<String, Object?>>> lines,
) {
  const serializer = BackupValueSerializer();
  final receiptAt = receipt?['createdAt'] as int?;
  final postedAt = row.toJson()['createdAt'] as int;
  var issued = BigInt.zero;
  final references = <String>{};
  for (final raw in history) {
    final id = raw['id'] as String;
    if (id == receipt?['id'] ||
        raw['movementType'] == purchasePriceRevaluationMovement) {
      continue;
    }
    final createdAt = raw['createdAt'] as int;
    if (!issueIds.remove(id)) {
      if (createdAt < postedAt) {
        throw StateError(
          'Purchase stock correction omits an earlier movement.',
        );
      }
      continue;
    }
    final move = StockMovementEntry.fromJson(raw, serializer: serializer);
    final reference = move.referenceId;
    final sale = sources[('sale', reference)];
    final line = lines[('sale', reference)]
        ?.where((item) => item['productId'] == move.productId)
        .singleOrNull;
    if (reference == null ||
        !references.add(reference) ||
        receiptAt == null ||
        createdAt < receiptAt ||
        createdAt > postedAt ||
        move.quantityScale != receipt!['quantityScale'] ||
        sale == null ||
        sale['status'] == 'cancelled' ||
        sale['merchantId'] != row.merchantId ||
        sale['branchId'] != row.branchId ||
        sale['createdAt'] != createdAt ||
        line == null ||
        !matchesPurchaseStockSale(
          move,
          SaleItemEntry.fromJson(line, serializer: serializer),
        )) {
      throw StateError('Purchase stock correction does not match its sale.');
    }
    issued -= move.quantityValue;
  }
  if (issueIds.isNotEmpty) {
    throw StateError('Purchase stock correction is missing linked sales.');
  }
  return issued;
}

bool _sameLine(Map<String, Object?> a, Map<String, Object?>? b) =>
    b != null &&
    a.length == b.length &&
    a.entries.every(
      (entry) => b.containsKey(entry.key) && b[entry.key] == entry.value,
    );
