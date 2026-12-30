import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';
import '../../../parties/data/services/invoice_party_ledger.dart';
import '../../../parties/data/services/payment_allocator.dart';
import '../../../parties/domain/models/party_transaction.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/branch_parties.dart';
import '../../../../core/database/invoice_price_revision.dart';
import '../../../../core/database/merchant_currency.dart';
import '../../../../core/database/money_account_ledger.dart';
import '../../../../core/database/posting_accounts.dart';
import '../../../../core/database/stock_quantity.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/currency.dart';
import '../../../../core/money/invoice_line_amounts.dart';
import '../../../../core/money/invoice_tax.dart';
import '../../../../core/money/money.dart';
import '../../../../core/posting/posting_context.dart';
import '../../../../core/posting/posting_gateway.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/stock_valuation.dart';
import '../../../sales/domain/models/sale_payment.dart';
import '../../domain/models/purchase_invoice.dart';
import '../../domain/models/purchase_item.dart';
import '../../domain/models/purchase_payment.dart';
import '../../domain/repositories/purchase_repository.dart';

class PurchaseRepositoryImpl implements PurchaseRepository {
  final AppDatabase _db;
  final PostingGateway? _postingGateway;
  static const _uuid = Uuid();

  final Future<void> Function(PurchaseInvoice, Iterable<String>)? onReceipt;

  PurchaseRepositoryImpl(this._db, PostingGateway postingGateway, {this.onReceipt})
      : _postingGateway = postingGateway;

  PurchaseRepositoryImpl.forTesting(this._db) : _postingGateway = null, onReceipt = null;

  @override
  Future<String> receivePurchase({
    required PurchaseInvoice purchase,
    required List<PurchaseItem> items,
    required List<PurchasePayment> payments,
  }) async {
    final purchaseItems = List<PurchaseItem>.unmodifiable(items);
    final purchasePayments = List<PurchasePayment>.unmodifiable(payments);
    final gateway = _postingGateway;
    if (gateway == null) {
      return _receive(purchase, purchaseItems, purchasePayments);
    }
    final payloadHash = sha256.convert(utf8.encode(jsonEncode([
      purchase.supplierId, purchase.supplierInvoiceNumber,
      purchase.subtotal.minorUnits, purchase.discountAmount.minorUnits,
      purchase.taxAmount.minorUnits, purchase.totalAmount.minorUnits,
      purchase.paidAmount.minorUnits, purchase.remainingAmount.minorUnits,
      purchase.paymentStatus.name, purchase.paymentTerms.name,
      purchase.dueDate?.toUtc().toIso8601String(), purchase.status.name, purchase.notes,
      purchase.createdAt.toUtc().toIso8601String(),
      purchase.updatedAt.toUtc().toIso8601String(),
      for (final item in purchaseItems) [
        item.id, item.productId, item.productName, item.unitId, item.unitName,
        item.quantity.rawValue, item.quantity.scale, item.baseUnitMultiplier,
        item.unitCost.minorUnits, item.discountAmount.minorUnits,
        item.totalCost.minorUnits, item.totalCost.currency.code,
        item.taxRule?.mode.name, item.taxRule?.rateBasisPoints,
      ],
      for (final payment in purchasePayments) [
        payment.id, payment.moneyAccountId, payment.amount.minorUnits,
        payment.amount.currency.code, payment.paymentMethod.name,
        payment.referenceNumber, payment.notes,
      ],
    ]))).toString();
    var posted = false;
    final receipt = await gateway.post(
      PostingRequest(
        transactionId: purchase.id,
        action: purchaseReceiveAction,
        payloadHash: payloadHash,
        merchantId: purchase.merchantId,
        branchId: purchase.branchId,
      ),
      (context) async {
        await PostingAccounts(_db).requireOpenDrawerShift(
          context,
          purchasePayments.where((payment) => payment.amount.isPositive)
              .map((payment) => payment.moneyAccountId),
        );
        final number = await context.allocateDocumentNumber(
          documentType: 'purchase_invoice', documentId: purchase.id,
        );
        await _receive(purchase.copyWith(invoiceNumber: number), purchaseItems,
          purchasePayments, context: context);
        posted = true;
        return _purchaseCommit(purchase);
      },
    );
    if (posted && purchase.status == PurchaseStatus.received && onReceipt != null) {
      try {
        await onReceipt!(purchase, purchaseItems.map((item) => item.productId).toSet());
      } catch (_) {
        // A missed notification cannot undo a committed stock receipt.
      }
    }
    return receipt.transactionId;
  }

  Future<String> _receive(
    PurchaseInvoice purchase,
    List<PurchaseItem> purchaseItems,
    List<PurchasePayment> payments, {
    PostingContext? context,
  }) async {
    final taxQuote = calculateInvoiceTax(
      invoiceDiscount: purchase.discountAmount.minorUnits,
      lines: [for (final item in purchaseItems) InvoiceTaxLine(
        unitPrice: item.unitCost.minorUnits,
        quotedSubtotal: item.totalCost.minorUnits,
        rule: item.taxRule,
      )],
    );
    if (taxQuote != null) _validateTaxQuote(purchase, purchaseItems, taxQuote);
    final lineAmounts = taxQuote == null ? calculateInvoiceLineAmounts(
      lineSubtotals: purchaseItems
          .map((item) => item.totalCost.minorUnits)
          .toList(),
      invoiceDiscount: purchase.discountAmount.minorUnits,
      invoiceTax: purchase.taxAmount.minorUnits,
    ) : null;
    return _db.transaction(() async {
      final supplier = await BranchParties(_db).supplier(
        purchase.merchantId, purchase.branchId, purchase.supplierId,
      );
      // 1. Determine invoice number
      final invoiceNum = purchase.invoiceNumber.isNotEmpty
          ? purchase.invoiceNumber
          : await generateNextInvoiceNumber(purchase.merchantId, purchase.branchId);

      // 2. Insert Purchases header
      await _db.into(_db.purchases).insert(
            PurchasesCompanion.insert(
              id: purchase.id,
              merchantId: purchase.merchantId,
              branchId: purchase.branchId,
              invoiceNumber: invoiceNum,
              supplierInvoiceNumber: Value(purchase.supplierInvoiceNumber),
              supplierId: purchase.supplierId,
              subtotal: purchase.subtotal.minorUnits,
              discountAmount: Value(purchase.discountAmount.minorUnits),
              taxAmount: Value(purchase.taxAmount.minorUnits),
              totalAmount: purchase.totalAmount.minorUnits,
              paidAmount: Value(purchase.paidAmount.minorUnits),
              remainingAmount: Value(purchase.remainingAmount.minorUnits),
              paymentStatus: Value(purchase.paymentStatus.name),
              paymentTerms: Value(purchase.paymentTerms.name),
              dueDate: Value(purchase.dueDate),
              status: Value(purchase.status.name),
              notes: Value(purchase.notes),
              createdAt: Value(purchase.createdAt),
              updatedAt: Value(purchase.updatedAt),
            ),
          );

      // 3. Process line items: MWA recalculation, stock inflow, snapshot insertion
      for (final (index, item) in purchaseItems.indexed) {
        final tax = taxQuote?.lines[index];
        final discountShare = tax?.discountShare ?? lineAmounts![index].discountShare;
        final lineCost = Money(
          tax?.netAmount ?? (item.totalCost.minorUnits - discountShare),
          currency: item.totalCost.currency,
        );
        // Query existing stock level and product
        final stock = await StockQuantity.load(_db, merchantId: purchase.merchantId,
            branchId: purchase.branchId, productId: item.productId);
        await stock.requireCatalogConversion(_db, item.unitId, item.baseUnitMultiplier);
        final stockRow = stock.level;
        final baseQuantity = stock.normalize(item.quantity, multiplier: item.baseUnitMultiplier);
        if (!baseQuantity.isPositive) {
          throw ArgumentError(
            l10n(
              'كمية الشراء يجب أن تكون أكبر من صفر',
              'Purchase quantity must be greater than zero',
            ),
          );
        }
        final existingStock = stock.product.trackStock ? stock.onHand
            : Quantity.zero(scale: baseQuantity.scale);

        final existingAverageCost = (stockRow != null &&
                (stockRow.inventoryValue != null || stockRow.averageCost > 0))
            ? Money(stockRow.averageCost)
            : Money(stock.product.purchaseCost);

        final receiptValue = StockValuation.checkedInt64(
          StockValuation.fromMinorUnits(lineCost.minorUnits),
        );
        final change = stock.product.trackStock
            ? stock.valueChange(baseQuantity, valueDelta: receiptValue)
            : null;
        final scale = baseQuantity.scale;
        final unitLastCost = StockValuation.unitCostMinor(
          receiptValue, BigInt.from(baseQuantity.rawValue), scale,
        );
        final exactAverage = change?.averageCost(scale);
        final recalculatedMwa = exactAverage != null
            ? Money(exactAverage)
            : item.calculateMovingWeightedAverage(
                existingQuantity: existingStock,
                existingAverageCost: existingAverageCost,
                incomingBaseQuantity: baseQuantity,
                capitalizedCost: lineCost,
              );

        // Insert PurchaseItem entry
        await _db.into(_db.purchaseItems).insert(
              PurchaseItemsCompanion.insert(
                id: item.id,
                purchaseId: purchase.id,
                productId: item.productId,
                productName: item.productName,
                unitId: item.unitId,
                unitName: item.unitName,
                quantityValue: item.quantity.rawValue,
                quantityScale: item.quantity.scale,
                baseUnitMultiplier: Value(item.baseUnitMultiplier),
                unitCost: item.unitCost.minorUnits,
                discountAmount: Value(item.discountAmount.minorUnits),
                totalCost: item.totalCost.minorUnits,
                invoiceDiscountShare: Value(discountShare),
                lineTaxAmount: Value(tax?.taxAmount ?? lineAmounts?[index].taxAmount),
                taxMode: Value(tax?.rule.mode.name),
                taxRateBasisPoints: Value(tax?.rule.rateBasisPoints),
                unitNetPrice: Value(tax?.unitNetPrice),
                unitGrossPrice: Value(tax?.unitGrossPrice),
                lineNetAmount: Value(tax?.netAmount),
                previousAverageCost: Value(existingAverageCost.minorUnits),
                newAverageCost: Value(recalculatedMwa.minorUnits),
                createdAt: Value(purchase.createdAt),
              ),
            );

        // Inflow into inventory: update or create stock_levels
        if (change != null) {
          await _db.into(_db.stockLevels).insertOnConflictUpdate(
                StockLevelsCompanion.insert(
                  id: stockRow?.id ?? _uuid.v4(),
                  merchantId: purchase.merchantId,
                  branchId: purchase.branchId,
                  productId: item.productId,
                  currentQuantityValue: change.quantityRaw,
                  quantityScale: Value(scale),
                  averageCost: Value(recalculatedMwa.minorUnits),
                  lastCost: Value(unitLastCost),
                  inventoryValue: Value(change.inventoryValue),
                  needsValuationReview: Value(change.needsReview),
                  updatedAt: Value(purchase.createdAt),
                ),
              );
          await _db.into(_db.stockMovements).insert(
              StockMovementsCompanion.insert(
                id: _uuid.v4(),
                merchantId: purchase.merchantId,
                branchId: purchase.branchId,
                productId: item.productId,
                movementType: 'purchase',
                quantityValue: BigInt.from(baseQuantity.rawValue),
                quantityScale: scale,
                costPrice: recalculatedMwa.minorUnits,
                inventoryValueDelta: Value(change.valueDelta),
                referenceType: const Value('purchase_invoice'),
                referenceId: Value(purchase.id),
                createdByUserId: Value(context?.actorId),
                notes: Value(
                  l10n(
                    'فاتورة مشتريات #$invoiceNum',
                    'Purchase invoice #$invoiceNum',
                  ),
                ),
                createdAt: Value(purchase.createdAt),
              ),
            );
        }

        // Update product master purchase cost to latest MWA
        await (_db.update(_db.products)..where((p) => p.id.equals(item.productId))).write(
          ProductsCompanion(
            purchaseCost: Value(recalculatedMwa.minorUnits),
            updatedAt: Value(purchase.createdAt),
          ),
        );
      }

      // 4. Process payments: record payment & outflow from money account (drawer)
      for (final payment in payments) {
        if (payment.amount.isPositive) {
          await _db.into(_db.purchasePayments).insert(
                PurchasePaymentsCompanion.insert(
                  id: payment.id,
                  merchantId: purchase.merchantId,
                  branchId: purchase.branchId,
                  purchaseId: purchase.id,
                  moneyAccountId: payment.moneyAccountId,
                  amount: payment.amount.minorUnits,
                  paymentMethod: payment.paymentMethod.name,
                  referenceNumber: Value(payment.referenceNumber),
                  notes: Value(payment.notes),
                  createdAt: Value(purchase.createdAt),
                ),
              );

          await MoneyAccountLedger(_db).post(
            merchantId: purchase.merchantId,
            branchId: purchase.branchId,
            accountId: payment.moneyAccountId,
            transactionId: purchase.id,
            kind: 'purchase',
            signedAmount: -payment.amount.minorUnits,
            effectiveAt: purchase.createdAt,
            currency: payment.amount.currency.code,
            actorId: context?.actorId,
            deviceId: context?.deviceId,
            sessionId: context?.sessionId,
          );
        }
      }

      // 5. Record the invoice and settlement, then carry its outstanding payable forward.
      await InvoicePartyLedger(_db).record(merchantId: purchase.merchantId, branchId: purchase.branchId,
        partyType: PartyType.supplier, partyId: supplier.id, invoiceId: purchase.id, invoiceNumber: invoiceNum,
        total: purchase.totalAmount, outstanding: purchase.remainingAmount, issuedAt: purchase.createdAt);
      if (purchase.remainingAmount.isPositive) {
        final balance = MoneyAccountLedger.checkedMinorUnits(
          BigInt.from(supplier.currentBalance) + BigInt.from(purchase.remainingAmount.minorUnits),
        );
        await (_db.update(_db.suppliers)..where((s) => s.id.equals(supplier.id))).write(
          SuppliersCompanion(currentBalance: Value(balance), updatedAt: Value(purchase.createdAt)),
        );

      }

      // 6. Audit log entry
      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              merchantId: purchase.merchantId,
              branchId: Value(purchase.branchId),
              userId: Value(context?.actorId),
              action: 'purchase_completed',
              entityType: 'purchase',
              entityId: purchase.id,
              detailsJson: Value(
                '{"invoiceNumber":"$invoiceNum","total":${purchase.totalAmount.minorUnits},"paid":${purchase.paidAmount.minorUnits},"remaining":${purchase.remainingAmount.minorUnits},"items":${purchaseItems.length}}',
              ),
              createdAt: Value(purchase.createdAt),
            ),
          );

      return purchase.id;
    });
  }

  Future<PostingCommit> _purchaseCommit(PurchaseInvoice purchase) async {
    final invoice = await (_db.select(_db.purchases)
      ..where((row) => row.id.equals(purchase.id))).getSingle();
    final items = await (_db.select(_db.purchaseItems)
      ..where((row) => row.purchaseId.equals(purchase.id))).get();
    final payments = await (_db.select(_db.purchasePayments)
      ..where((row) => row.purchaseId.equals(purchase.id))).get();
    final stock = await (_db.select(_db.stockMovements)
      ..where((row) => row.merchantId.equals(purchase.merchantId) &
          row.branchId.equals(purchase.branchId) & row.referenceType.equals('purchase_invoice') &
          row.referenceId.equals(purchase.id))).get();
    final money = await (_db.select(_db.moneyAccountMovements)
      ..where((row) => row.merchantId.equals(purchase.merchantId) &
          row.branchId.equals(purchase.branchId) & row.transactionId.equals(purchase.id))).get();
    final party = await (_db.select(_db.partyTransactions)
      ..where((row) => row.merchantId.equals(purchase.merchantId) &
          row.branchId.equals(purchase.branchId) & row.partyId.equals(purchase.supplierId) &
          row.partyType.equals('supplier') & row.referenceId.equals(purchase.id))).get();
    return PostingCommit(
      effectiveAt: purchase.createdAt,
      effects: {
        'purchase': invoice.toJson(),
        'purchase_items': [for (final row in items) row.toJson()],
        'purchase_payments': [for (final row in payments) row.toJson()],
        'stock_movements': [for (final row in stock) {
          ...row.toJson(),
          'quantityValue': row.quantityValue.toString(),
          'inventoryValueDelta': row.inventoryValueDelta?.toString(),
        }],
        'money_account_movements': [for (final row in money) row.toJson()],
        'party_transactions': [for (final row in party) row.toJson()],
      },
    );
  }

  @override
  Future<List<PurchaseInvoice>> getPurchases({
    String? merchantId,
    String? branchId,
    String? supplierId,
    DateTime? fromDate,
    DateTime? toDate,
    String? searchQuery,
  }) async {
    final query = _db.select(_db.purchases).join([
      leftOuterJoin(_db.suppliers, _db.suppliers.id.equalsExp(_db.purchases.supplierId) &
          _db.suppliers.merchantId.equalsExp(_db.purchases.merchantId)),
    ]);

    if (merchantId != null) {
      query.where(_db.purchases.merchantId.equals(merchantId));
    }
    if (branchId != null) {
      query.where(_db.purchases.branchId.equals(branchId));
    }
    if (supplierId != null) {
      query.where(_db.purchases.supplierId.equals(supplierId));
    }
    if (fromDate != null) {
      query.where(_db.purchases.createdAt.isBiggerOrEqualValue(fromDate));
    }
    if (toDate != null) {
      query.where(_db.purchases.createdAt.isSmallerOrEqualValue(toDate));
    }
    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      final term = '%${searchQuery.trim().toLowerCase()}%';
      query.where(
        _db.purchases.invoiceNumber.lower().like(term) |
        _db.purchases.supplierInvoiceNumber.lower().like(term) |
        _db.suppliers.name.lower().like(term),
      );
    }

    query.orderBy([OrderingTerm.desc(_db.purchases.createdAt)]);

    final rows = await query.get();
    final currencies = await resolveMerchantCurrencies(
      _db,
      rows.map((row) => row.readTable(_db.purchases).merchantId),
    );
    final settlements = await PaymentAllocator(_db).invoiceSettlements(
      PartyType.supplier, rows.map((row) => row.readTable(_db.purchases).id),
    );
    return rows.map((row) {
      final purchaseEntry = row.readTable(_db.purchases);
      final supplierEntry = row.readTableOrNull(_db.suppliers);
      return _mapPurchaseEntryToDomain(purchaseEntry, supplierName: supplierEntry?.name,
        settlement: settlements[purchaseEntry.id],
        currency: currencies[purchaseEntry.merchantId] ?? Currency.egp);
    }).toList();
  }

  @override
  Future<PurchaseInvoice?> getPurchaseById(String purchaseId) async {
    final query = _db.select(_db.purchases).join([
      leftOuterJoin(_db.suppliers, _db.suppliers.id.equalsExp(_db.purchases.supplierId) &
          _db.suppliers.merchantId.equalsExp(_db.purchases.merchantId)),
    ])..where(_db.purchases.id.equals(purchaseId));

    final row = await query.getSingleOrNull();
    if (row == null) return null;

    final purchaseEntry = row.readTable(_db.purchases);
    final supplierEntry = row.readTableOrNull(_db.suppliers);
    final currency = await resolveMerchantCurrency(_db, purchaseEntry.merchantId);
    final settlements = await PaymentAllocator(_db).invoiceSettlements(PartyType.supplier, [purchaseId]);
    return _mapPurchaseEntryToDomain(purchaseEntry, supplierName: supplierEntry?.name,
      settlement: settlements[purchaseEntry.id],
      currency: currency);
  }

  @override
  Future<List<PurchaseItem>> getPurchaseItems(String purchaseId) async {
    final purchase = await (_db.select(_db.purchases)
      ..where((row) => row.id.equals(purchaseId))).getSingleOrNull();
    if (purchase == null) return [];
    final currency = await resolveMerchantCurrency(_db, purchase.merchantId);
    final effective = await loadEffectivePurchasePrices(_db, purchase);
    return effective.items
        .map((entry) => _mapPurchaseItemEntryToDomain(entry, currency: currency))
        .toList();
  }

  @override
  Future<List<PurchasePayment>> getPurchasePayments(String purchaseId) async {
    final query = _db.select(_db.purchasePayments).join([
      leftOuterJoin(_db.moneyAccounts, _db.moneyAccounts.id.equalsExp(_db.purchasePayments.moneyAccountId)),
    ])..where(_db.purchasePayments.purchaseId.equals(purchaseId));

    final rows = await query.get();
    final currencies = await resolveMerchantCurrencies(
      _db,
      rows.map((row) => row.readTable(_db.purchasePayments).merchantId),
    );
    return rows.map((row) {
      final paymentEntry = row.readTable(_db.purchasePayments);
      final accountEntry = row.readTableOrNull(_db.moneyAccounts);
      return _mapPurchasePaymentEntryToDomain(
        paymentEntry,
        moneyAccountName: accountEntry?.name,
        currency: currencies[paymentEntry.merchantId] ?? Currency.egp,
      );
    }).toList();
  }

  @override
  Future<String> generateNextInvoiceNumber(String merchantId, String branchId) async {
    final lastPurchase = await (_db.select(_db.purchases)
          ..where((s) => s.merchantId.equals(merchantId) & s.branchId.equals(branchId))
          ..orderBy([(s) => OrderingTerm.desc(s.createdAt)])
          ..limit(1))
        .getSingleOrNull();

    int nextSeq = 1;
    if (lastPurchase != null) {
      final match = RegExp(r'\d+').firstMatch(lastPurchase.invoiceNumber);
      if (match != null) {
        final parsed = int.tryParse(match.group(0)!);
        if (parsed != null) {
          nextSeq = parsed + 1;
        }
      }
    }
    return 'PUR-${nextSeq.toString().padLeft(4, '0')}';
  }

  PurchaseInvoice _mapPurchaseEntryToDomain(
    PurchaseEntry entry, {
    String? supplierName,
    InvoiceSettlement? settlement,
    Currency currency = Currency.egp,
  }) {
    final active = entry.status == 'received' || entry.status == 'partially_returned';
    final remaining = active ? settlement?.outstanding(entry.remainingAmount) ?? entry.remainingAmount : 0;
    final paid = settlement?.paid(entry.paidAmount) ?? entry.paidAmount;
    final returnedCredit = MoneyAccountLedger.checkedMinorUnits(
      settlement?.credited ?? BigInt.zero,
    );
    final credit = MoneyAccountLedger.checkedMinorUnits(settlement?.priceCredit ?? BigInt.zero);
    final taxCredit = MoneyAccountLedger.checkedMinorUnits(settlement?.taxCredit ?? BigInt.zero);
    final paymentStatus = switch (entry.paymentStatus) {
      'unpaid' => PurchasePaymentStatus.unpaid,
      'partially_paid' || 'partiallyPaid' => PurchasePaymentStatus.partiallyPaid,
      'settled_by_return' || 'settledByReturn' =>
        PurchasePaymentStatus.settledByReturn,
      _ => PurchasePaymentStatus.paid,
    };
    return PurchaseInvoice(
      id: entry.id,
      merchantId: entry.merchantId,
      branchId: entry.branchId,
      invoiceNumber: entry.invoiceNumber,
      supplierInvoiceNumber: entry.supplierInvoiceNumber,
      supplierId: entry.supplierId,
      supplierName: supplierName,
      subtotal: Money(entry.subtotal - credit + taxCredit, currency: currency),
      discountAmount: Money(entry.discountAmount, currency: currency),
      taxAmount: Money(entry.taxAmount - taxCredit, currency: currency),
      totalAmount: Money(entry.totalAmount - credit, currency: currency),
      paidAmount: Money(paid, currency: currency),
      remainingAmount: Money(remaining, currency: currency),
      returnedCreditAmount: Money(returnedCredit, currency: currency),
      supplierBalanceCredit: Money(MoneyAccountLedger.checkedMinorUnits(
        settlement?.supplierBalanceCredit ?? BigInt.zero,
      ), currency: currency),
      priceRefundAmount: Money(MoneyAccountLedger.checkedMinorUnits(
        settlement?.priceRefund ?? BigInt.zero,
      ), currency: currency),
      paymentStatus: !active || settlement == null
          ? paymentStatus
          : remaining == 0
          ? (returnedCredit > 0 && paid == 0
                ? PurchasePaymentStatus.settledByReturn
                : PurchasePaymentStatus.paid)
          : paid > 0
          ? PurchasePaymentStatus.partiallyPaid
          : PurchasePaymentStatus.unpaid,
      paymentTerms: PurchasePaymentTerms.values.firstWhere(
        (e) => e.name == entry.paymentTerms,
        orElse: () => PurchasePaymentTerms.immediate,
      ),
      dueDate: entry.dueDate,
      status: PurchaseStatus.values.firstWhere(
        (e) => e.name == entry.status,
        orElse: () => PurchaseStatus.received,
      ),
      cancellationReason: entry.cancellationReason,
      cancelledAt: entry.cancelledAt,
      notes: entry.notes,
      createdAt: entry.createdAt,
      updatedAt: entry.updatedAt,
    );
  }

  PurchaseItem _mapPurchaseItemEntryToDomain(
    PurchaseItemEntry entry, {
    Currency currency = Currency.egp,
  }) {
    return PurchaseItem(
      id: entry.id,
      purchaseId: entry.purchaseId,
      productId: entry.productId,
      productName: entry.productName,
      unitId: entry.unitId,
      unitName: entry.unitName,
      quantity: Quantity(entry.quantityValue, scale: entry.quantityScale),
      baseUnitMultiplier: entry.baseUnitMultiplier,
      unitCost: Money(entry.unitCost, currency: currency),
      discountAmount: Money(entry.discountAmount, currency: currency),
      totalCost: Money(entry.totalCost, currency: currency),
      invoiceDiscountShare: entry.invoiceDiscountShare == null
          ? null
          : Money(entry.invoiceDiscountShare!, currency: currency),
      lineTaxAmount: entry.lineTaxAmount == null
          ? null
          : Money(entry.lineTaxAmount!, currency: currency),
      taxRule: InvoiceTaxRule.fromStorage(entry.taxMode, entry.taxRateBasisPoints),
      lineNetAmount: entry.lineNetAmount == null ? null : Money(entry.lineNetAmount!, currency: currency),
      previousAverageCost: Money(entry.previousAverageCost, currency: currency),
      newAverageCost: Money(entry.newAverageCost, currency: currency),
      createdAt: entry.createdAt,
    );
  }

  void _validateTaxQuote(PurchaseInvoice invoice, List<PurchaseItem> items, InvoiceTaxQuote quote) {
    final currency = invoice.totalAmount.currency;
    if (!quote.matches(subtotal: invoice.subtotal.minorUnits,
        taxAmount: invoice.taxAmount.minorUnits, total: invoice.totalAmount.minorUnits) ||
        [invoice.subtotal, invoice.taxAmount, invoice.discountAmount].any((amount) => amount.currency != currency)) {
      throw StateError(
        l10n(
          'إجمالي الشراء أو ضريبته لا يطابق حساب البنود',
          'Purchase total or tax does not match line item calculations',
        ),
      );
    }
    for (final item in items) {
      if (!item.quantity.isPositive || item.quantity.scale <= 0 ||
          [item.unitCost, item.discountAmount, item.totalCost].any((amount) => amount.isNegative || amount.currency != currency)) {
        throw StateError(
          l10n(
            'مبالغ أو كمية بند الشراء غير صالحة',
            'Purchase line amount or quantity is invalid',
          ),
        );
      }
      final extended = BigInt.from(item.unitCost.minorUnits) *
          BigInt.from(item.quantity.rawValue) ~/ BigInt.from(item.quantity.scale);
      if (extended - BigInt.from(item.discountAmount.minorUnits) != BigInt.from(item.totalCost.minorUnits)) {
        throw StateError(
          l10n(
            'سعر بند الشراء لا يطابق الكمية والخصم',
            'Purchase line price does not match quantity and discount',
          ),
        );
      }
    }
  }

  PurchasePayment _mapPurchasePaymentEntryToDomain(
    PurchasePaymentEntry entry, {
    String? moneyAccountName,
    Currency currency = Currency.egp,
  }) {
    return PurchasePayment(
      id: entry.id,
      merchantId: entry.merchantId,
      branchId: entry.branchId,
      purchaseId: entry.purchaseId,
      moneyAccountId: entry.moneyAccountId,
      moneyAccountName: moneyAccountName,
      amount: Money(entry.amount, currency: currency),
      paymentMethod: PaymentMethod.values.firstWhere(
        (e) => e.name == entry.paymentMethod,
        orElse: () => PaymentMethod.cash,
      ),
      referenceNumber: entry.referenceNumber,
      notes: entry.notes,
      createdAt: entry.createdAt,
    );
  }
}
