import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/posting/posting_context.dart';
import '../../../../core/posting/posting_gateway.dart';
import '../../../commercial/domain/feature_access.dart';
import '../../../inventory/domain/services/roll_allocation.dart';
import '../../../parties/data/services/invoice_party_ledger.dart';
import '../../../parties/data/services/payment_allocator.dart';
import '../../../parties/domain/models/party_transaction.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/branch_parties.dart';
import '../../../../core/database/merchant_currency.dart';
import '../../../../core/database/money_account_ledger.dart';
import '../../../../core/database/invoice_price_revision.dart';
import '../../../../core/database/stock_quantity.dart';
import '../../../../core/database/warehouse_issue.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/currency.dart';
import '../../../../core/money/invoice_line_amounts.dart';
import '../../../../core/money/invoice_tax.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../domain/models/sale_invoice.dart';
import '../../domain/models/sale_item.dart';
import '../../domain/models/sale_payment.dart';
import '../../domain/repositories/sale_repository.dart';
import '../services/sale_posting_request.dart';

class SaleRepositoryImpl implements SaleRepository {
  final AppDatabase _db;
  static const _uuid = Uuid();

  final CheckoutAuthorization _authorization;

  /// When wired, a checkout is committed as one versioned posting bundle with
  /// its outbox record. The legacy path stays available for fixtures and for
  /// repositories that run without a posting gateway.
  final PostingGateway? _postingGateway;

  final CommercialScope? _rollScope;

  SaleRepositoryImpl(this._db, this._authorization, [
    this._postingGateway,
    this._rollScope,
  ]);

  @override
  Future<String> checkoutSale({
    required SaleInvoice sale,
    required List<SaleItem> items,
    required List<SalePayment> payments,
    String? approvalId,
  }) async {
    final sessionId = _authorization.captureSession();
    final checkoutItems = List<SaleItem>.unmodifiable(items);
    final checkoutPayments = List<SalePayment>.unmodifiable(payments);
    final gateway = _postingGateway;
    if (gateway != null) {
      // The checkout row names the cashier and device, so bind them to the
      // active session before the gateway resolves its own posting context.
      await _authorization.authorizeCheckout(
        merchantId: sale.merchantId,
        branchId: sale.branchId,
        sessionId: sessionId,
        cashierId: sale.cashierId,
        deviceId: sale.deviceId,
      );
      final (request: postingRequest, :taxQuote) = await SalePostingRequest(_db)
          .build(
            sale,
            checkoutItems,
            checkoutPayments,
            sessionId: sessionId,
            approvalId: approvalId,
          );
      final receipt = await gateway.post(postingRequest, (posting) async {
        final effects = await _checkout(
          sale,
          checkoutItems,
          checkoutPayments,
          posting: posting,
          sessionId: sessionId,
          taxQuote: taxQuote,
          approvalId: approvalId,
          emitLegacyOutbox: false,
        );
        return PostingCommit(effectiveAt: sale.createdAt, effects: effects);
      });
      return receipt.transactionId;
    }
    return _db.transaction(() async {
      final posting = await _authorization.authorizeCheckout(
        merchantId: sale.merchantId,
        branchId: sale.branchId,
        sessionId: sessionId,
        cashierId: sale.cashierId,
        deviceId: sale.deviceId,
      );
      final (request: postingRequest, :taxQuote) = await SalePostingRequest(_db)
          .build(
            sale,
            checkoutItems,
            checkoutPayments,
            sessionId: sessionId,
            approvalId: approvalId,
          );
      if (await _authorization.authorizeCheckoutRequest(
        postingRequest,
        posting,
      )) {
        _authorization.verifyCurrentSession(posting);
        return sale.id;
      }
      await _checkout(
        sale,
        checkoutItems,
        checkoutPayments,
        posting: posting,
        sessionId: sessionId,
        taxQuote: taxQuote,
        approvalId: approvalId,
        emitLegacyOutbox: true,
      );
      _authorization.verifyCurrentSession(posting);
      return sale.id;
    });
  }

  Future<Map<String, Object?>> _checkout(
    SaleInvoice sale,
    List<SaleItem> checkoutItems,
    List<SalePayment> checkoutPayments, {
    required PostingContext posting,
    required String sessionId,
    required InvoiceTaxQuote? taxQuote,
    required String? approvalId,
    required bool emitLegacyOutbox,
  }) async {
    final lineAmounts = taxQuote == null
        ? calculateInvoiceLineAmounts(
            lineSubtotals: checkoutItems
                .map((item) => item.totalPrice.minorUnits)
                .toList(),
            invoiceDiscount: sale.discountAmount.minorUnits,
            invoiceTax: sale.taxAmount.minorUnits,
          )
        : null;
    final customer = await BranchParties(_db)
        .customer(sale.merchantId, sale.branchId, sale.customerId);
    if (customer.isWalkIn) {
      final postedPayments = checkoutPayments.fold(
        BigInt.zero,
        (total, payment) => total + BigInt.from(payment.amount.minorUnits),
      );
      final linkedReturn =
          await (_db.select(_db.returns)..where(
                (row) =>
                    row.merchantId.equals(sale.merchantId) &
                    row.branchId.equals(sale.branchId) &
                    row.partyId.equals(customer.id) &
                    row.exchangeInvoiceId.equals(sale.id) &
                    row.returnType.equals('sale_return') &
                    row.refundMethod.equals('exchange'),
              ))
              .getSingleOrNull();
      final exchangeCredit = BigInt.from(linkedReturn?.totalAmount ?? 0);
      final total = BigInt.from(sale.totalAmount.minorUnits);
      if (!sale.remainingAmount.isZero ||
          BigInt.from(sale.paidAmount.minorUnits) + exchangeCredit < total ||
          postedPayments + exchangeCredit < total) {
        throw StateError(
          l10n(
            'العميل النقدي العام لا يقبل البيع الآجل',
            'Walk-in customer cannot purchase on credit',
          ),
        );
      }
    }
    // 1. Generate or verify invoice number
    final invoiceNum = sale.invoiceNumber.isNotEmpty
        ? sale.invoiceNumber
        : await generateNextInvoiceNumber(sale.merchantId, sale.branchId);

    // 2. Insert Sale header
    await _db
        .into(_db.sales)
        .insert(
          SalesCompanion.insert(
            id: sale.id,
            merchantId: sale.merchantId,
            branchId: sale.branchId,
            deviceId: Value(posting.deviceId),
            cashierId: Value(posting.actorId),
            invoiceNumber: invoiceNum,
            customerId: sale.customerId,
            subtotal: sale.subtotal.minorUnits,
            discountAmount: Value(sale.discountAmount.minorUnits),
            taxAmount: Value(sale.taxAmount.minorUnits),
            totalAmount: sale.totalAmount.minorUnits,
            paidAmount: Value(sale.paidAmount.minorUnits),
            remainingAmount: Value(sale.remainingAmount.minorUnits),
            paymentStatus: Value(sale.paymentStatus.name),
            status: Value(sale.status.name),
            notes: Value(sale.notes),
            createdAt: Value(sale.createdAt),
            updatedAt: Value(sale.updatedAt),
          ),
        );

    // 3. Process each line item: snapshot cost, insert item, update stock
    for (final (index, item) in checkoutItems.indexed) {
      final tax = taxQuote?.lines[index];
      // Query product and existing stock level to snapshot MWA cost
      final stock = await StockQuantity.load(
        _db,
        merchantId: sale.merchantId,
        branchId: sale.branchId,
        productId: item.productId,
      );
      await stock.requireCatalogConversion(
        _db,
        item.unitId,
        item.baseUnitMultiplier,
      );
      final baseQuantity = stock.product.trackStock
          ? stock.normalize(item.quantity, multiplier: item.baseUnitMultiplier)
          : item.quantity;
      await RollPosting(_db, _rollScope).cut(
        stock: stock,
        merchant: sale.merchantId,
        branch: sale.branchId,
        actor: posting.actorId,
        saleId: sale.id,
        itemId: item.id,
        selected: item.rollSelection,
        length: baseQuantity,
        netMinor: tax?.netAmount ??
            (item.totalPrice.minorUnits - lineAmounts![index].discountShare),
      );
      final stockRow = stock.level;
      final issue = stock.product.trackStock ? stock.issue(baseQuantity) : null;
      final valueDelta = issue?.valueDelta;

      final effectiveCost =
          (stockRow != null &&
              (stockRow.inventoryValue != null || stockRow.averageCost > 0))
          ? stockRow.averageCost
          : (item.costPriceSnapshot.minorUnits > 0
                ? item.costPriceSnapshot.minorUnits
                : stock.product.purchaseCost);

      // Insert SaleItem record
      await _db
          .into(_db.saleItems)
          .insert(
            SaleItemsCompanion.insert(
              id: item.id,
              saleId: sale.id,
              productId: item.productId,
              productName: item.productName,
              productBarcode: Value(item.productBarcode),
              unitId: item.unitId,
              unitName: item.unitName,
              quantityValue: item.quantity.rawValue,
              quantityScale: item.quantity.scale,
              baseUnitMultiplier: Value(item.baseUnitMultiplier),
              unitPrice: item.unitPrice.minorUnits,
              costPriceSnapshot: Value(effectiveCost),
              issuedInventoryValue: Value(
                valueDelta == null ? null : -valueDelta,
              ),
              discountAmount: Value(item.discountAmount.minorUnits),
              totalPrice: item.totalPrice.minorUnits,
              invoiceDiscountShare: Value(
                tax?.discountShare ?? lineAmounts![index].discountShare,
              ),
              lineTaxAmount: Value(
                tax?.taxAmount ?? lineAmounts?[index].taxAmount,
              ),
              taxMode: Value(tax?.rule.mode.name),
              taxRateBasisPoints: Value(tax?.rule.rateBasisPoints),
              unitNetPrice: Value(tax?.unitNetPrice),
              unitGrossPrice: Value(tax?.unitGrossPrice),
              lineNetAmount: Value(tax?.netAmount),
              createdAt: Value(sale.createdAt),
            ),
          );

      // Deduct inventory if product tracks stock
      if (issue != null) {
        final warehouseId = await issueWarehouseStock(_db, stock, issue.quantityRaw);
        final level = stockRow!;
        final scale = stock.onHand.scale;
        await (_db.update(
          _db.stockLevels,
        )..where((s) => s.id.equals(level.id))).write(
          StockLevelsCompanion(
            currentQuantityValue: Value(issue.quantityRaw),
            quantityScale: Value(scale),
            inventoryValue: Value(issue.inventoryValue),
            needsValuationReview: Value(issue.needsReview),
            averageCost: Value(issue.averageCost(scale) ?? level.averageCost),
            updatedAt: Value(sale.createdAt),
          ),
        );

        // Record immutable stock movement
        await _db
            .into(_db.stockMovements)
            .insert(
              StockMovementsCompanion.insert(
                id: _uuid.v4(),
                merchantId: sale.merchantId,
                branchId: sale.branchId,
                productId: item.productId,
                movementType: 'sale',
                warehouseId: Value(warehouseId),
                quantityValue:
                    issue.quantityRaw - BigInt.from(stock.onHand.rawValue),
                quantityScale: scale,
                costPrice: effectiveCost,
                inventoryValueDelta: Value(valueDelta),
                referenceType: const Value('sale_invoice'),
                referenceId: Value(sale.id),
                notes: Value(
                  l10n(
                    'فاتورة مبيعات #$invoiceNum',
                    'Sale invoice #$invoiceNum',
                  ),
                ),
                createdAt: Value(sale.createdAt),
                createdByUserId: Value(posting.actorId),
              ),
            );
      }
    }

    // 4. Process payments & update drawer (money accounts)
    if (checkoutPayments.any((p) => p.paymentMethod == PaymentMethod.cheque)) {
      throw ArgumentError(
        l10n(
          'لا يمكن تسجيل الشيك كتحصيل نقدي فوري؛ سجّله كشيك معلق حتى تحصيله',
          'A cheque cannot be recorded as an immediate cash collection; record it as a pending cheque until cleared',
        ),
      );
    }
    for (final payment in checkoutPayments) {
      if (payment.amount.isPositive) {
        await _db
            .into(_db.payments)
            .insert(
              PaymentsCompanion.insert(
                id: payment.id,
                merchantId: sale.merchantId,
                branchId: sale.branchId,
                saleId: sale.id,
                moneyAccountId: payment.moneyAccountId,
                amount: payment.amount.minorUnits,
                paymentMethod: payment.paymentMethod.name,
                referenceNumber: Value(payment.referenceNumber),
                notes: Value(payment.notes),
                createdAt: Value(sale.createdAt),
              ),
            );

        await MoneyAccountLedger(_db).post(
          merchantId: sale.merchantId,
          branchId: sale.branchId,
          accountId: payment.moneyAccountId,
          transactionId: sale.id,
          kind: 'sale',
          signedAmount: payment.amount.minorUnits,
          effectiveAt: sale.createdAt,
          currency: payment.amount.currency.code,
          actorId: posting.actorId,
          deviceId: posting.deviceId,
          sessionId: posting.sessionId,
        );
      }
    }

    // 5. Record the invoice and settlement, then carry its outstanding debt forward.
    if (!customer.isWalkIn) {
      await InvoicePartyLedger(_db).record(
        merchantId: sale.merchantId,
        branchId: sale.branchId,
        partyType: PartyType.customer,
        partyId: customer.id,
        invoiceId: sale.id,
        invoiceNumber: invoiceNum,
        total: sale.totalAmount,
        outstanding: sale.remainingAmount,
        issuedAt: sale.createdAt,
      );
    }
    if (sale.remainingAmount.isPositive) {
      final balance = MoneyAccountLedger.checkedMinorUnits(
        BigInt.from(customer.currentBalance) +
            BigInt.from(sale.remainingAmount.minorUnits),
      );
      await (_db.update(
        _db.customers,
      )..where((c) => c.id.equals(customer.id))).write(
        CustomersCompanion(
          currentBalance: Value(balance),
          updatedAt: Value(sale.createdAt),
        ),
      );
    }

    // 6. Append audit log entry
    await _db
        .into(_db.auditLogs)
        .insert(
          AuditLogsCompanion.insert(
            id: _uuid.v4(),
            merchantId: sale.merchantId,
            branchId: Value(sale.branchId),
            userId: Value(posting.actorId),
            action: 'sale_completed',
            entityType: 'sale',
            entityId: sale.id,
            detailsJson: Value(
              jsonEncode({
                'invoiceNumber': invoiceNum,
                'total': sale.totalAmount.minorUnits,
                'paid': sale.paidAmount.minorUnits,
                'remaining': sale.remainingAmount.minorUnits,
                'items': checkoutItems.length,
                'approvalId': ?approvalId,
              }),
            ),
            createdAt: Value(sale.createdAt),
          ),
        );

    if (emitLegacyOutbox) {
      // 7. Legacy fixtures keep the pre-bundle outbox record. Production
      // checkouts are emitted once by the posting gateway.
      await _db
          .into(_db.syncOutbox)
          .insert(
            SyncOutboxCompanion.insert(
              id: _uuid.v4(),
              merchantId: sale.merchantId,
              branchId: Value(sale.branchId),
              entityType: 'sale',
              entityId: sale.id,
              operation: 'insert',
              payload:
                  '{"id":"${sale.id}","invoiceNumber":"$invoiceNum","total":${sale.totalAmount.minorUnits},"paid":${sale.paidAmount.minorUnits},"remaining":${sale.remainingAmount.minorUnits},"customerId":"${sale.customerId}"}',
              createdAt: sale.createdAt,
            ),
          );
      return const {};
    }
    return _saleEffects(sale.id);
  }

  /// Full local ledger rows for the bundle. Keeping the header, lines,
  /// payments, stock, cash and party effects together lets the server verify
  /// the same transaction identity the writer committed locally.
  Future<Map<String, Object?>> _saleEffects(String saleId) async {
    final sale = await (_db.select(
      _db.sales,
    )..where((row) => row.id.equals(saleId))).getSingleOrNull();
    if (sale == null) return const {};
    final items = await (_db.select(
      _db.saleItems,
    )..where((row) => row.saleId.equals(saleId))).get();
    final payments = await (_db.select(
      _db.payments,
    )..where((row) => row.saleId.equals(saleId))).get();
    final stock =
        await (_db.select(_db.stockMovements)..where(
              (row) =>
                  row.referenceId.equals(saleId) &
                  row.referenceType.equals('sale_invoice'),
            ))
            .get();
    final money =
        await (_db.select(_db.moneyAccountMovements)..where(
              (row) =>
                  row.transactionId.equals(saleId) & row.kind.equals('sale'),
            ))
            .get();
    final parties =
        await (_db.select(_db.partyTransactions)..where(
              (row) =>
                  row.referenceId.equals(saleId) &
                  row.partyType.equals('customer'),
            ))
            .get();
    return {
      'sale': sale.toJson(),
      'sale_items': [for (final row in items) row.toJson()],
      'payments': [for (final row in payments) row.toJson()],
      'stock_movements': [
        for (final row in stock)
          {
            ...row.toJson(),
            'quantityValue': row.quantityValue.toString(),
            'inventoryValueDelta': row.inventoryValueDelta?.toString(),
          },
      ],
      'money_account_movements': [for (final row in money) row.toJson()],
      'party_transactions': [for (final row in parties) row.toJson()],
    };
  }

  @override
  Future<List<SaleInvoice>> getSales({
    String? merchantId,
    String? branchId,
    DateTime? fromDate,
    DateTime? toDate,
    String? customerId,
    String? searchQuery,
  }) async {
    final query = _db.select(_db.sales).join([
      leftOuterJoin(
        _db.customers,
        _db.customers.id.equalsExp(_db.sales.customerId) &
            _db.customers.merchantId.equalsExp(_db.sales.merchantId),
      ),
    ]);

    if (merchantId != null) {
      query.where(_db.sales.merchantId.equals(merchantId));
    }
    if (branchId != null) {
      query.where(_db.sales.branchId.equals(branchId));
    }
    if (customerId != null) {
      query.where(_db.sales.customerId.equals(customerId));
    }
    if (fromDate != null) {
      query.where(_db.sales.createdAt.isBiggerOrEqualValue(fromDate));
    }
    if (toDate != null) {
      query.where(_db.sales.createdAt.isSmallerOrEqualValue(toDate));
    }
    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      final term = '%${searchQuery.trim().toLowerCase()}%';
      query.where(
        _db.sales.invoiceNumber.lower().like(term) |
            _db.customers.name.lower().like(term),
      );
    }

    query.orderBy([OrderingTerm.desc(_db.sales.createdAt)]);

    final rows = await query.get();
    final currencies = await resolveMerchantCurrencies(
      _db,
      rows.map((row) => row.readTable(_db.sales).merchantId),
    );
    final settlements = await PaymentAllocator(_db).invoiceSettlements(
      PartyType.customer,
      rows.map((row) => row.readTable(_db.sales).id),
    );
    return rows.map((row) {
      final saleEntry = row.readTable(_db.sales);
      final customerEntry = row.readTableOrNull(_db.customers);
      return _mapSaleEntryToDomain(
        saleEntry,
        customerName: customerEntry?.name,
        customerIsWalkIn: customerEntry?.isWalkIn ?? true,
        settlement: settlements[saleEntry.id],
        currency: currencies[saleEntry.merchantId] ?? Currency.egp,
      );
    }).toList();
  }

  @override
  Future<SaleInvoice?> getSaleById(String saleId) async {
    final query = _db.select(_db.sales).join([
      leftOuterJoin(
        _db.customers,
        _db.customers.id.equalsExp(_db.sales.customerId) &
            _db.customers.merchantId.equalsExp(_db.sales.merchantId),
      ),
    ])..where(_db.sales.id.equals(saleId));

    final row = await query.getSingleOrNull();
    if (row == null) return null;

    final saleEntry = row.readTable(_db.sales);
    final customerEntry = row.readTableOrNull(_db.customers);
    final currency = await resolveMerchantCurrency(_db, saleEntry.merchantId);
    final settlements = await PaymentAllocator(_db)
        .invoiceSettlements(PartyType.customer, [saleId]);
    return _mapSaleEntryToDomain(
      saleEntry,
      customerName: customerEntry?.name,
      customerIsWalkIn: customerEntry?.isWalkIn ?? true,
      settlement: settlements[saleEntry.id],
      currency: currency,
    );
  }

  @override
  Future<List<SaleItem>> getSaleItems(String saleId) async {
    final sale = await (_db.select(
      _db.sales,
    )..where((row) => row.id.equals(saleId))).getSingleOrNull();
    if (sale == null) return [];
    final currency = await resolveMerchantCurrency(_db, sale.merchantId);
    final prices = await loadEffectiveSalePrices(_db, sale);
    return prices.items
        .map((entry) => _mapSaleItemEntryToDomain(entry, currency: currency))
        .toList();
  }

  @override
  Future<List<SalePayment>> getSalePayments(String saleId) async {
    final query = _db.select(_db.payments).join([
      leftOuterJoin(
        _db.moneyAccounts,
        _db.moneyAccounts.id.equalsExp(_db.payments.moneyAccountId),
      ),
    ])..where(_db.payments.saleId.equals(saleId));

    final rows = await query.get();
    final currencies = await resolveMerchantCurrencies(
      _db,
      rows.map((row) => row.readTable(_db.payments).merchantId),
    );
    return rows.map((row) {
      final paymentEntry = row.readTable(_db.payments);
      final accountEntry = row.readTableOrNull(_db.moneyAccounts);
      return _mapPaymentEntryToDomain(
        paymentEntry,
        moneyAccountName: accountEntry?.name,
        currency: currencies[paymentEntry.merchantId] ?? Currency.egp,
      );
    }).toList();
  }

  @override
  Future<String> generateNextInvoiceNumber(
    String merchantId,
    String branchId,
  ) async {
    final lastSale =
        await (_db.select(_db.sales)
              ..where(
                (s) =>
                    s.merchantId.equals(merchantId) &
                    s.branchId.equals(branchId),
              )
              ..orderBy([(s) => OrderingTerm.desc(s.createdAt)])
              ..limit(1))
            .getSingleOrNull();

    int nextSeq = 1;
    if (lastSale != null) {
      final match = RegExp(r'\d+').firstMatch(lastSale.invoiceNumber);
      if (match != null) {
        final parsed = int.tryParse(match.group(0)!);
        if (parsed != null) {
          nextSeq = parsed + 1;
        }
      }
    }
    return 'INV-${nextSeq.toString().padLeft(4, '0')}';
  }

  SaleInvoice _mapSaleEntryToDomain(
    SaleEntry entry, {
    String? customerName,
    required bool customerIsWalkIn,
    InvoiceSettlement? settlement,
    Currency currency = Currency.egp,
  }) {
    final active =
        entry.status == 'completed' || entry.status == 'partially_returned';
    final remaining = active
        ? settlement?.outstanding(entry.remainingAmount) ??
              entry.remainingAmount
        : 0;
    final paid = settlement?.paid(entry.paidAmount) ?? entry.paidAmount;
    final credit = MoneyAccountLedger.checkedMinorUnits(
      settlement?.priceCredit ?? BigInt.zero,
    );
    final taxCredit = MoneyAccountLedger.checkedMinorUnits(
      settlement?.taxCredit ?? BigInt.zero,
    );
    final balanceCredit = MoneyAccountLedger.checkedMinorUnits(
      settlement?.customerBalanceCredit ?? BigInt.zero,
    );
    return SaleInvoice(
      id: entry.id,
      merchantId: entry.merchantId,
      branchId: entry.branchId,
      deviceId: entry.deviceId,
      cashierId: entry.cashierId,
      invoiceNumber: entry.invoiceNumber,
      customerId: entry.customerId,
      customerName: customerName,
      customerIsWalkIn: customerIsWalkIn,
      subtotal: Money(entry.subtotal - credit + taxCredit, currency: currency),
      discountAmount: Money(entry.discountAmount, currency: currency),
      taxAmount: Money(entry.taxAmount - taxCredit, currency: currency),
      totalAmount: Money(entry.totalAmount - credit, currency: currency),
      paidAmount: Money(paid, currency: currency),
      remainingAmount: Money(remaining, currency: currency),
      customerBalanceCredit: Money(balanceCredit, currency: currency),
      priceRefundAmount: Money(
        MoneyAccountLedger.checkedMinorUnits(
          settlement?.priceRefund ?? BigInt.zero,
        ),
        currency: currency,
      ),
      paymentStatus: !active || settlement == null
          ? PaymentStatus.fromString(entry.paymentStatus)
          : remaining == 0
          ? PaymentStatus.paid
          : paid > 0
          ? PaymentStatus.partiallyPaid
          : PaymentStatus.unpaid,
      status: SaleStatus.values.firstWhere(
        (e) => e.name == entry.status,
        orElse: () => SaleStatus.completed,
      ),
      cancellationReason: entry.cancellationReason,
      cancelledAt: entry.cancelledAt,
      notes: entry.notes,
      createdAt: entry.createdAt,
      updatedAt: entry.updatedAt,
    );
  }

  SaleItem _mapSaleItemEntryToDomain(
    SaleItemEntry entry, {
    Currency currency = Currency.egp,
  }) {
    return SaleItem(
      id: entry.id,
      saleId: entry.saleId,
      productId: entry.productId,
      productName: entry.productName,
      productBarcode: entry.productBarcode,
      unitId: entry.unitId,
      unitName: entry.unitName,
      quantity: Quantity(entry.quantityValue, scale: entry.quantityScale),
      baseUnitMultiplier: entry.baseUnitMultiplier,
      unitPrice: Money(entry.unitPrice, currency: currency),
      costPriceSnapshot: Money(entry.costPriceSnapshot, currency: currency),
      discountAmount: Money(entry.discountAmount, currency: currency),
      totalPrice: Money(entry.totalPrice, currency: currency),
      invoiceDiscountShare: entry.invoiceDiscountShare == null
          ? null
          : Money(entry.invoiceDiscountShare!, currency: currency),
      lineTaxAmount: entry.lineTaxAmount == null
          ? null
          : Money(entry.lineTaxAmount!, currency: currency),
      taxRule: InvoiceTaxRule.fromStorage(
        entry.taxMode,
        entry.taxRateBasisPoints,
      ),
      lineNetAmount: entry.lineNetAmount == null
          ? null
          : Money(entry.lineNetAmount!, currency: currency),
      createdAt: entry.createdAt,
    );
  }

  @override
  Future<CustomerLastPrice?> getLastCustomerUnitPrice({
    required String merchantId,
    required String branchId,
    required String customerId,
    required String productId,
    required String unitId,
  }) async {
    final sales = _db.sales;
    final items = _db.saleItems;
    final row = await (_db.select(items).join([
          innerJoin(sales, sales.id.equalsExp(items.saleId)),
        ])
          ..where(
            sales.merchantId.equals(merchantId) &
                sales.branchId.equals(branchId) &
                sales.customerId.equals(customerId) &
                sales.status.equals('cancelled').not() &
                items.productId.equals(productId) &
                items.unitId.equals(unitId),
          )
          ..orderBy([OrderingTerm.desc(sales.createdAt)])
          ..limit(1))
        .getSingleOrNull();
    if (row == null) return null;
    final sale = row.readTable(sales);
    final item = row.readTable(items);
    final currency = await resolveMerchantCurrency(_db, sale.merchantId);
    return CustomerLastPrice(
      unitPrice: Money(item.unitPrice, currency: currency),
      soldAt: sale.createdAt,
      invoiceNumber: sale.invoiceNumber,
    );
  }

  SalePayment _mapPaymentEntryToDomain(
    PaymentEntry entry, {
    String? moneyAccountName,
    Currency currency = Currency.egp,
  }) {
    return SalePayment(
      id: entry.id,
      merchantId: entry.merchantId,
      branchId: entry.branchId,
      saleId: entry.saleId,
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
