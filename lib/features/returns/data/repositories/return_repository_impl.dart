import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/stock_quantity.dart';
import '../../../../core/money/money.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../sales/domain/models/sale_invoice.dart';
import '../../../sales/domain/models/sale_item.dart';
import '../../../sales/domain/models/sale_payment.dart';
import '../../../sales/domain/repositories/sale_repository.dart';
import '../../domain/models/return_enums.dart';
import '../../domain/models/return_item_record.dart';
import '../../domain/models/return_record.dart';
import '../../domain/repositories/return_repository.dart';

class ReturnRepositoryImpl implements ReturnRepository {
  final AppDatabase _db;
  final SaleRepository _saleRepository;
  static const _uuid = Uuid();

  ReturnRepositoryImpl(this._db, this._saleRepository);

  @override
  Future<String> processSaleReturn({
    required ReturnRecord returnRecord,
    required List<ReturnItemRecord> items,
    String? sourceSaleId,
  }) async {
    return await _db.transaction(() async {
      // 1. Generate return number
      final returnNum = returnRecord.returnNumber.isNotEmpty
          ? returnRecord.returnNumber
          : await generateNextReturnNumber(returnRecord.merchantId, returnRecord.branchId);

      // 2. Insert Return header
      await _db.into(_db.returns).insert(
            ReturnsCompanion.insert(
              id: returnRecord.id,
              merchantId: returnRecord.merchantId,
              branchId: returnRecord.branchId,
              returnNumber: returnNum,
              returnType: 'sale_return',
              sourceInvoiceId: Value(sourceSaleId ?? returnRecord.sourceInvoiceId),
              sourceInvoiceNumber: Value(returnRecord.sourceInvoiceNumber),
              partyId: Value(returnRecord.partyId),
              partyName: Value(returnRecord.partyName),
              subtotal: returnRecord.subtotal.minorUnits,
              taxAmount: Value(returnRecord.taxAmount.minorUnits),
              totalAmount: returnRecord.totalAmount.minorUnits,
              refundMethod: returnRecord.refundMethod.toDbString(),
              moneyAccountId: Value(returnRecord.moneyAccountId),
              condition: Value(returnRecord.condition.name),
              notes: Value(returnRecord.notes),
              exchangeInvoiceId: Value(returnRecord.exchangeInvoiceId),
              createdAt: Value(returnRecord.createdAt),
            ),
          );

      // 3. Process each returned item
      for (final item in items) {
        await _db
            .into(_db.returnItems)
            .insert(
              ReturnItemsCompanion.insert(
                id: item.id,
                returnId: returnRecord.id,
                productId: item.productId,
                productName: item.productName,
                unitId: Value(item.unitId),
                unitName: Value(item.unitName),
                baseUnitMultiplier: Value(item.baseUnitMultiplier),
                quantity: item.quantity.rawValue,
                unitCost: item.unitCost.minorUnits,
                unitPrice: item.unitPrice.minorUnits,
                totalAmount: item.totalAmount.minorUnits,
                condition: Value(item.condition.name),
              ),
            );

        final product = await (_db.select(_db.products)..where((p) =>
          p.id.equals(item.productId) & p.merchantId.equals(returnRecord.merchantId))).getSingleOrNull();
        if (product == null) throw StateError('الصنف غير موجود في النشاط');
        if (!product.trackStock) continue;
        final stock = await StockQuantity.load(
          _db,
          merchantId: returnRecord.merchantId,
          branchId: returnRecord.branchId,
          productId: item.productId,
        );
        if (!item.quantity.isPositive || item.baseUnitMultiplier <= 0) {
          throw ArgumentError(
            'Return quantity and multiplier must be positive',
          );
        }
        final quantity = stock.normalize(
          item.quantity,
          multiplier: item.baseUnitMultiplier,
        );
        if (item.condition == ReturnCondition.resaleable) {
          await _writeStock(
            stock,
            quantity,
            returnRecord.merchantId,
            returnRecord.branchId,
            item.productId,
            item.unitCost.minorUnits,
          );
        }
        await _db
            .into(_db.stockMovements)
            .insert(
              StockMovementsCompanion.insert(
                id: _uuid.v4(),
                merchantId: returnRecord.merchantId,
                branchId: returnRecord.branchId,
                productId: item.productId,
                movementType: item.condition == ReturnCondition.resaleable
                    ? 'return'
                    : 'damaged',
                quantityValue: BigInt.from(quantity.rawValue),
                quantityScale: quantity.scale,
                costPrice: item.unitCost.minorUnits,
                referenceType: const Value('return'),
                referenceId: Value(returnRecord.id),
                notes: Value(
                  item.condition == ReturnCondition.resaleable
                      ? 'مرتجع مبيعات $returnNum - صنف سليم'
                      : 'مرتجع مبيعات $returnNum - صنف تالف / هالك',
                ),
              ),
            );
      }

      // 4. Settle refund
      if (returnRecord.refundMethod == RefundMethod.cash && returnRecord.moneyAccountId != null) {
        final acc = await (_db.select(_db.moneyAccounts)..where((a) => a.id.equals(returnRecord.moneyAccountId!))).getSingleOrNull();
        if (acc != null) {
          await (_db.update(_db.moneyAccounts)..where((a) => a.id.equals(acc.id))).write(
            MoneyAccountsCompanion(
              currentBalance: Value(acc.currentBalance - returnRecord.totalAmount.minorUnits),
              updatedAt: Value(DateTime.now()),
            ),
          );
        }
      } else if (returnRecord.refundMethod == RefundMethod.customerBalance && returnRecord.partyId != null) {
        final cust = await (_db.select(_db.customers)..where((c) => c.id.equals(returnRecord.partyId!))).getSingleOrNull();
        if (cust != null) {
          await (_db.update(_db.customers)..where((c) => c.id.equals(cust.id))).write(
            CustomersCompanion(
              currentBalance: Value(cust.currentBalance - returnRecord.totalAmount.minorUnits),
              updatedAt: Value(DateTime.now()),
            ),
          );

          await _db.into(_db.partyTransactions).insert(
                PartyTransactionsCompanion.insert(
                  id: _uuid.v4(),
                  merchantId: returnRecord.merchantId,
                  branchId: returnRecord.branchId,
                  partyId: cust.id,
                  partyType: 'customer',
                  transactionType: 'return',
                  direction: 'credit',
                  amount: returnRecord.totalAmount.minorUnits,
                  referenceId: Value(returnRecord.id),
                  notes: Value('مرتجع مبيعات $returnNum'),
                ),
              );
        }
      } else if (returnRecord.refundMethod == RefundMethod.bank && returnRecord.moneyAccountId != null) {
        final acc = await (_db.select(_db.moneyAccounts)..where((a) => a.id.equals(returnRecord.moneyAccountId!))).getSingleOrNull();
        if (acc != null) {
          await (_db.update(_db.moneyAccounts)..where((a) => a.id.equals(acc.id))).write(
            MoneyAccountsCompanion(
              currentBalance: Value(acc.currentBalance - returnRecord.totalAmount.minorUnits),
              updatedAt: Value(DateTime.now()),
            ),
          );
        }
      }

      // 5. Update source sale status
      final effectiveSaleId = sourceSaleId ?? returnRecord.sourceInvoiceId;
      if (effectiveSaleId != null) {
        await (_db.update(_db.sales)..where((s) => s.id.equals(effectiveSaleId))).write(
          SalesCompanion(
            status: const Value('partially_returned'),
            updatedAt: Value(DateTime.now()),
          ),
        );
      }

      // 6. Audit Log
      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              merchantId: returnRecord.merchantId,
              branchId: Value(returnRecord.branchId),
              action: 'sale_return_created',
              entityType: 'return',
              entityId: returnRecord.id,
              detailsJson: Value('{"returnNumber": "$returnNum", "total": ${returnRecord.totalAmount.minorUnits}}'),
            ),
          );

      return returnRecord.id;
    });
  }

  @override
  Future<String> processPurchaseReturn({
    required ReturnRecord returnRecord,
    required List<ReturnItemRecord> items,
    String? sourcePurchaseId,
  }) async {
    return await _db.transaction(() async {
      // 1. Generate return number
      final returnNum = returnRecord.returnNumber.isNotEmpty
          ? returnRecord.returnNumber
          : await generateNextReturnNumber(returnRecord.merchantId, returnRecord.branchId);

      // 2. Insert Return header
      await _db.into(_db.returns).insert(
            ReturnsCompanion.insert(
              id: returnRecord.id,
              merchantId: returnRecord.merchantId,
              branchId: returnRecord.branchId,
              returnNumber: returnNum,
              returnType: 'purchase_return',
              sourceInvoiceId: Value(sourcePurchaseId ?? returnRecord.sourceInvoiceId),
              sourceInvoiceNumber: Value(returnRecord.sourceInvoiceNumber),
              partyId: Value(returnRecord.partyId),
              partyName: Value(returnRecord.partyName),
              subtotal: returnRecord.subtotal.minorUnits,
              taxAmount: Value(returnRecord.taxAmount.minorUnits),
              totalAmount: returnRecord.totalAmount.minorUnits,
              refundMethod: returnRecord.refundMethod.toDbString(),
              moneyAccountId: Value(returnRecord.moneyAccountId),
              condition: Value(returnRecord.condition.name),
              notes: Value(returnRecord.notes),
              exchangeInvoiceId: Value(returnRecord.exchangeInvoiceId),
              createdAt: Value(returnRecord.createdAt),
            ),
          );

      // 3. Process each returned item - deduct inventory
      for (final item in items) {
        await _db
            .into(_db.returnItems)
            .insert(
              ReturnItemsCompanion.insert(
                id: item.id,
                returnId: returnRecord.id,
                productId: item.productId,
                productName: item.productName,
                unitId: Value(item.unitId),
                unitName: Value(item.unitName),
                baseUnitMultiplier: Value(item.baseUnitMultiplier),
                quantity: item.quantity.rawValue,
                unitCost: item.unitCost.minorUnits,
                unitPrice: item.unitPrice.minorUnits,
                totalAmount: item.totalAmount.minorUnits,
                condition: Value(item.condition.name),
              ),
            );

        final product = await (_db.select(_db.products)..where((p) =>
          p.id.equals(item.productId) & p.merchantId.equals(returnRecord.merchantId))).getSingleOrNull();
        if (product == null) throw StateError('الصنف غير موجود في النشاط');
        if (!product.trackStock) continue;
        final stock = await StockQuantity.load(
          _db,
          merchantId: returnRecord.merchantId,
          branchId: returnRecord.branchId,
          productId: item.productId,
        );
        if (!item.quantity.isPositive || item.baseUnitMultiplier <= 0) {
          throw ArgumentError(
            'Return quantity and multiplier must be positive',
          );
        }
        final quantity = -stock.normalize(
          item.quantity,
          multiplier: item.baseUnitMultiplier,
        );
        await _writeStock(
          stock,
          quantity,
          returnRecord.merchantId,
          returnRecord.branchId,
          item.productId,
          item.unitCost.minorUnits,
        );
        await _db
            .into(_db.stockMovements)
            .insert(
              StockMovementsCompanion.insert(
                id: _uuid.v4(),
                merchantId: returnRecord.merchantId,
                branchId: returnRecord.branchId,
                productId: item.productId,
                movementType: 'purchase_return',
                quantityValue: BigInt.from(quantity.rawValue),
                quantityScale: quantity.scale,
                costPrice: item.unitCost.minorUnits,
                referenceType: const Value('return'),
                referenceId: Value(returnRecord.id),
                notes: Value('مرتجع مشتريات للمورد $returnNum'),
              ),
            );
      }

      // 4. Settle supplier refund
      if (returnRecord.refundMethod == RefundMethod.customerBalance && returnRecord.partyId != null) {
        // Deduct from supplier payable balance
        final supp = await (_db.select(_db.suppliers)..where((s) => s.id.equals(returnRecord.partyId!))).getSingleOrNull();
        if (supp != null) {
          await (_db.update(_db.suppliers)..where((s) => s.id.equals(supp.id))).write(
            SuppliersCompanion(
              currentBalance: Value(supp.currentBalance - returnRecord.totalAmount.minorUnits),
              updatedAt: Value(DateTime.now()),
            ),
          );

          await _db.into(_db.partyTransactions).insert(
                PartyTransactionsCompanion.insert(
                  id: _uuid.v4(),
                  merchantId: returnRecord.merchantId,
                  branchId: returnRecord.branchId,
                  partyId: supp.id,
                  partyType: 'supplier',
                  transactionType: 'return',
                  direction: 'debit',
                  amount: returnRecord.totalAmount.minorUnits,
                  referenceId: Value(returnRecord.id),
                  notes: Value('مرتجع مشتريات للمورد $returnNum'),
                ),
              );
        }
      } else if ((returnRecord.refundMethod == RefundMethod.cash || returnRecord.refundMethod == RefundMethod.bank) &&
          returnRecord.moneyAccountId != null) {
        // Supplier refunded cash/bank directly to store account
        final acc = await (_db.select(_db.moneyAccounts)..where((a) => a.id.equals(returnRecord.moneyAccountId!))).getSingleOrNull();
        if (acc != null) {
          await (_db.update(_db.moneyAccounts)..where((a) => a.id.equals(acc.id))).write(
            MoneyAccountsCompanion(
              currentBalance: Value(acc.currentBalance + returnRecord.totalAmount.minorUnits),
              updatedAt: Value(DateTime.now()),
            ),
          );
        }
      }

      // 5. Update source purchase status if linked
      final effectivePurId = sourcePurchaseId ?? returnRecord.sourceInvoiceId;
      if (effectivePurId != null) {
        await (_db.update(_db.purchases)..where((p) => p.id.equals(effectivePurId))).write(
          PurchasesCompanion(
            status: const Value('partially_returned'),
            updatedAt: Value(DateTime.now()),
          ),
        );
      }

      // 6. Audit Log
      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              merchantId: returnRecord.merchantId,
              branchId: Value(returnRecord.branchId),
              action: 'purchase_return_created',
              entityType: 'return',
              entityId: returnRecord.id,
              detailsJson: Value('{"returnNumber": "$returnNum", "total": ${returnRecord.totalAmount.minorUnits}}'),
            ),
          );

      return returnRecord.id;
    });
  }

  @override
  Future<String> processExchange({
    required ReturnRecord returnRecord,
    required List<ReturnItemRecord> returnItems,
    required SaleInvoice newSale,
    required List<SaleItem> newItems,
    required List<SalePayment> payments,
  }) async {
    return await _db.transaction(() async {
      // 1. Process return with exchange link
      final linkedReturn = returnRecord.copyWith(
        refundMethod: RefundMethod.exchange,
        exchangeInvoiceId: newSale.id,
      );
      await processSaleReturn(
        returnRecord: linkedReturn,
        items: returnItems,
      );

      // 2. Process checkout of new replacement sale
      await _saleRepository.checkoutSale(
        sale: newSale,
        items: newItems,
        payments: payments,
      );

      // 3. Log exchange audit
      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              merchantId: returnRecord.merchantId,
              branchId: Value(returnRecord.branchId),
              action: 'product_exchange_completed',
              entityType: 'exchange',
              entityId: newSale.id,
              detailsJson: Value(
                '{"returnId": "${returnRecord.id}", "saleId": "${newSale.id}", "returnTotal": ${returnRecord.totalAmount.minorUnits}, "saleTotal": ${newSale.totalAmount.minorUnits}}',
              ),
            ),
          );

      return newSale.id;
    });
  }

  @override
  Future<void> cancelSaleInvoice({
    required String saleId,
    required String merchantId,
    required String branchId,
    required String reason,
  }) async {
    await _db.transaction(() async {
      // 1. Fetch sale
      final sale = await (_db.select(
        _db.sales,
      )..where((s) => s.id.equals(saleId) &
          s.merchantId.equals(merchantId) &
          s.branchId.equals(branchId))).getSingleOrNull();
      if (sale == null) {
        throw StateError('فاتورة المبيعات غير موجودة: $saleId');
      }
      if (sale.status == 'cancelled') {
        throw StateError('الفاتورة ملغاة بالفعل: ${sale.invoiceNumber}');
      }
      await _ensureNoLinkedReturn(merchantId, branchId, saleId, ReturnType.saleReturn);

      final now = DateTime.now();

      // 2. Mark sale cancelled
      await (_db.update(_db.sales)..where((s) => s.id.equals(saleId))).write(
        SalesCompanion(
          status: const Value('cancelled'),
          cancellationReason: Value(reason),
          cancelledAt: Value(now),
          updatedAt: Value(now),
        ),
      );

      await _reverseStockMovements(
        merchantId: merchantId,
        branchId: branchId,
        invoiceId: saleId,
        referenceTypes: const ['sale_invoice', 'sale'],
        cancellationType: 'sale_cancellation',
        notes: 'إلغاء فاتورة مبيعات ${sale.invoiceNumber}: $reason',
      );

      // 4. Reverse cash/bank payments
      final payments = await (_db.select(_db.payments)..where((p) => p.saleId.equals(saleId))).get();
      for (final payment in payments) {
        if (payment.moneyAccountId.isNotEmpty) {
          final acc = await (_db.select(_db.moneyAccounts)..where((a) => a.id.equals(payment.moneyAccountId))).getSingleOrNull();
          if (acc != null) {
            await (_db.update(_db.moneyAccounts)..where((a) => a.id.equals(acc.id))).write(
              MoneyAccountsCompanion(
                currentBalance: Value(acc.currentBalance - payment.amount),
                updatedAt: Value(now),
              ),
            );
          }
        }
      }

      // 5. Reverse customer debt if any remaining amount
      if (sale.remainingAmount > 0) {
        final cust = await (_db.select(_db.customers)..where((c) => c.id.equals(sale.customerId))).getSingleOrNull();
        if (cust != null) {
          await (_db.update(_db.customers)..where((c) => c.id.equals(cust.id))).write(
            CustomersCompanion(
              currentBalance: Value(cust.currentBalance - sale.remainingAmount),
              updatedAt: Value(now),
            ),
          );

          await _db.into(_db.partyTransactions).insert(
                PartyTransactionsCompanion.insert(
                  id: _uuid.v4(),
                  merchantId: merchantId,
                  branchId: branchId,
                  partyId: cust.id,
                  partyType: 'customer',
                  transactionType: 'adjustment',
                  direction: 'credit',
                  amount: sale.remainingAmount,
                  referenceId: Value(saleId),
                  notes: Value('إلغاء فاتورة مبيعات ${sale.invoiceNumber} - تسوية المتبقي'),
                ),
              );
        }
      }

      // 6. Audit Log
      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              merchantId: merchantId,
              branchId: Value(branchId),
              action: 'sale_invoice_cancelled',
              entityType: 'sale',
              entityId: saleId,
              detailsJson: Value('{"invoiceNumber": "${sale.invoiceNumber}", "reason": "$reason"}'),
            ),
          );
    });
  }

  @override
  Future<void> cancelPurchaseInvoice({
    required String purchaseId,
    required String merchantId,
    required String branchId,
    required String reason,
  }) async {
    await _db.transaction(() async {
      // 1. Fetch purchase
      final purchase = await (_db.select(
        _db.purchases,
      )..where((p) => p.id.equals(purchaseId) &
          p.merchantId.equals(merchantId) &
          p.branchId.equals(branchId))).getSingleOrNull();
      if (purchase == null) {
        throw StateError('فاتورة المشتريات غير موجودة: $purchaseId');
      }
      if (purchase.status == 'cancelled') {
        throw StateError(
          'فاتورة المشتريات ملغاة بالفعل: ${purchase.invoiceNumber}',
        );
      }
      await _ensureNoLinkedReturn(merchantId, branchId, purchaseId, ReturnType.purchaseReturn);

      final now = DateTime.now();

      // 2. Mark purchase cancelled
      await (_db.update(
        _db.purchases,
      )..where((p) => p.id.equals(purchaseId))).write(
        PurchasesCompanion(
          status: const Value('cancelled'),
          cancellationReason: Value(reason),
          cancelledAt: Value(now),
          updatedAt: Value(now),
        ),
      );

      await _reverseStockMovements(
        merchantId: merchantId,
        branchId: branchId,
        invoiceId: purchaseId,
        referenceTypes: const ['purchase_invoice', 'purchase'],
        cancellationType: 'purchase_cancellation',
        notes: 'إلغاء فاتورة مشتريات ${purchase.invoiceNumber}: $reason',
      );

      // 4. Reverse payments
      final payments = await (_db.select(_db.purchasePayments)..where((p) => p.purchaseId.equals(purchaseId))).get();
      for (final payment in payments) {
        final acc = await (_db.select(_db.moneyAccounts)..where((a) => a.id.equals(payment.moneyAccountId))).getSingleOrNull();
        if (acc != null) {
          await (_db.update(_db.moneyAccounts)..where((a) => a.id.equals(acc.id))).write(
            MoneyAccountsCompanion(
              currentBalance: Value(acc.currentBalance + payment.amount),
              updatedAt: Value(now),
            ),
          );
        }
      }

      // 5. Reverse supplier payable debt if remaining amount exists
      if (purchase.remainingAmount > 0) {
        final supp = await (_db.select(_db.suppliers)..where((s) => s.id.equals(purchase.supplierId))).getSingleOrNull();
        if (supp != null) {
          await (_db.update(_db.suppliers)..where((s) => s.id.equals(supp.id))).write(
            SuppliersCompanion(
              currentBalance: Value(supp.currentBalance - purchase.remainingAmount),
              updatedAt: Value(now),
            ),
          );

          await _db.into(_db.partyTransactions).insert(
                PartyTransactionsCompanion.insert(
                  id: _uuid.v4(),
                  merchantId: merchantId,
                  branchId: branchId,
                  partyId: supp.id,
                  partyType: 'supplier',
                  transactionType: 'adjustment',
                  direction: 'debit',
                  amount: purchase.remainingAmount,
                  referenceId: Value(purchaseId),
                  notes: Value('إلغاء فاتورة مشتريات ${purchase.invoiceNumber} - تسوية المتبقي'),
                ),
              );
        }
      }

      // 6. Audit Log
      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              merchantId: merchantId,
              branchId: Value(branchId),
              action: 'purchase_invoice_cancelled',
              entityType: 'purchase',
              entityId: purchaseId,
              detailsJson: Value('{"invoiceNumber": "${purchase.invoiceNumber}", "reason": "$reason"}'),
            ),
          );
    });
  }

  @override
  Future<List<ReturnRecord>> getReturns({
    required String merchantId,
    String? branchId,
    ReturnType? returnType,
    DateTime? fromDate,
    DateTime? toDate,
  }) async {
    final query = _db.select(_db.returns)..where((r) => r.merchantId.equals(merchantId));

    if (branchId != null) {
      query.where((r) => r.branchId.equals(branchId));
    }
    if (returnType != null) {
      query.where((r) => r.returnType.equals(returnType.toDbString()));
    }
    if (fromDate != null) {
      query.where((r) => r.createdAt.isBiggerOrEqualValue(fromDate));
    }
    if (toDate != null) {
      query.where((r) => r.createdAt.isSmallerOrEqualValue(toDate));
    }

    query.orderBy([(r) => OrderingTerm.desc(r.createdAt)]);

    final entries = await query.get();
    return entries.map((e) => _mapReturnEntryToDomain(e)).toList();
  }

  @override
  Future<ReturnRecord?> getReturnDetails(String returnId) async {
    final entry = await (_db.select(_db.returns)..where((r) => r.id.equals(returnId))).getSingleOrNull();
    if (entry == null) return null;

    final items = await (_db.select(_db.returnItems)..where((ri) => ri.returnId.equals(returnId))).get();

    return _mapReturnEntryToDomain(
      entry,
      items: items.map((i) => _mapReturnItemEntryToDomain(i)).toList(),
    );
  }

  @override
  Future<String> generateNextReturnNumber(String merchantId, String branchId) async {
    final lastReturn = await (_db.select(_db.returns)
          ..where((r) => r.merchantId.equals(merchantId) & r.branchId.equals(branchId))
          ..orderBy([(r) => OrderingTerm.desc(r.createdAt)])
          ..limit(1))
        .getSingleOrNull();

    int nextSeq = 1;
    if (lastReturn != null) {
      final match = RegExp(r'\d+').firstMatch(lastReturn.returnNumber);
      if (match != null) {
        final parsed = int.tryParse(match.group(0)!);
        if (parsed != null) {
          nextSeq = parsed + 1;
        }
      }
    }
    return 'RET-${nextSeq.toString().padLeft(4, '0')}';
  }

  Future<void> _writeStock(
    StockQuantity stock,
    Quantity delta,
    String merchantId,
    String branchId,
    String productId,
    int cost,
  ) async {
    final next = stock.apply(delta);
    if (stock.level != null) {
      await (_db.update(
        _db.stockLevels,
      )..where((s) => s.id.equals(stock.level!.id))).write(
        StockLevelsCompanion(
          currentQuantityValue: Value(next),
          quantityScale: Value(stock.onHand.scale),
          updatedAt: Value(DateTime.now()),
        ),
      );
    } else {
      await _db
          .into(_db.stockLevels)
          .insert(
            StockLevelsCompanion.insert(
              id: _uuid.v4(),
              merchantId: merchantId,
              branchId: branchId,
              productId: productId,
              currentQuantityValue: next,
              quantityScale: Value(stock.onHand.scale),
              averageCost: Value(cost),
              lastCost: Value(cost),
              updatedAt: Value(DateTime.now()),
            ),
          );
    }
  }

  Future<void> _ensureNoLinkedReturn(
    String merchantId, String branchId, String invoiceId, ReturnType returnType,
  ) async {
    final linkedReturn = await (_db.select(_db.returns)
          ..where((r) => r.merchantId.equals(merchantId) &
              r.branchId.equals(branchId) &
              r.sourceInvoiceId.equals(invoiceId) &
              r.returnType.equals(returnType.toDbString()))
          ..limit(1))
        .getSingleOrNull();
    if (linkedReturn != null) {
      throw StateError('لا يمكن إلغاء فاتورة لها مرتجع مسجل');
    }
  }

  Future<void> _reverseStockMovements({
    required String merchantId,
    required String branchId,
    required String invoiceId,
    required List<String> referenceTypes,
    required String cancellationType,
    required String notes,
  }) async {
    final movements =
        await (_db.select(_db.stockMovements)..where(
              (m) =>
                  m.merchantId.equals(merchantId) &
                  m.branchId.equals(branchId) &
                  m.referenceId.equals(invoiceId) &
                  m.referenceType.isIn(referenceTypes),
            ))
            .get();
    for (final movement in movements) {
      final stock = await StockQuantity.load(
        _db,
        merchantId: merchantId,
        branchId: branchId,
        productId: movement.productId,
      );
      final delta = -stock.normalize(
        Quantity(movement.quantityValue.toInt(), scale: movement.quantityScale),
      );
      await _writeStock(
        stock,
        delta,
        merchantId,
        branchId,
        movement.productId,
        movement.costPrice,
      );
      await _db
          .into(_db.stockMovements)
          .insert(
            StockMovementsCompanion.insert(
              id: _uuid.v4(),
              merchantId: merchantId,
              branchId: branchId,
              productId: movement.productId,
              movementType: 'adjustment',
              quantityValue: BigInt.from(delta.rawValue),
              quantityScale: delta.scale,
              costPrice: movement.costPrice,
              referenceType: Value(cancellationType),
              referenceId: Value(invoiceId),
              notes: Value(notes),
            ),
          );
    }
  }

  ReturnRecord _mapReturnEntryToDomain(ReturnEntry entry, {List<ReturnItemRecord>? items}) {
    return ReturnRecord(
      id: entry.id,
      merchantId: entry.merchantId,
      branchId: entry.branchId,
      returnNumber: entry.returnNumber,
      returnType: ReturnType.fromString(entry.returnType),
      sourceInvoiceId: entry.sourceInvoiceId,
      sourceInvoiceNumber: entry.sourceInvoiceNumber,
      partyId: entry.partyId,
      partyName: entry.partyName,
      subtotal: Money(entry.subtotal),
      taxAmount: Money(entry.taxAmount),
      totalAmount: Money(entry.totalAmount),
      refundMethod: RefundMethod.fromString(entry.refundMethod),
      moneyAccountId: entry.moneyAccountId,
      condition: ReturnCondition.fromString(entry.condition),
      notes: entry.notes,
      exchangeInvoiceId: entry.exchangeInvoiceId,
      createdAt: entry.createdAt,
      items: items ?? [],
    );
  }

  ReturnItemRecord _mapReturnItemEntryToDomain(ReturnItemEntry entry) {
    return ReturnItemRecord(
      id: entry.id,
      returnId: entry.returnId,
      productId: entry.productId,
      productName: entry.productName,
      unitId: entry.unitId,
      unitName: entry.unitName,
      baseUnitMultiplier: entry.baseUnitMultiplier,
      quantity: Quantity(entry.quantity, scale: 1000),
      unitCost: Money(entry.unitCost),
      unitPrice: Money(entry.unitPrice),
      totalAmount: Money(entry.totalAmount),
      condition: ReturnCondition.fromString(entry.condition),
    );
  }
}
