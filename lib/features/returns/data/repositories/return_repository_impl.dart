import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/branch_parties.dart';
import '../../../../core/database/invoice_price_revision.dart';
import '../../../../core/database/invoice_revision_snapshot.dart';
import '../../../../core/database/sale_return_price_credit.dart';
import '../../../../core/database/money_account_ledger.dart';
import '../../../../core/database/stock_quantity.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/money.dart';
import '../../../../core/posting/posting_context.dart';
import '../../../../core/quantity/quantity.dart';
import '../../../../core/quantity/stock_valuation.dart';
import '../../../parties/data/services/payment_allocator.dart';
import '../../../parties/domain/models/party_transaction.dart';
import '../../../sales/data/services/sale_posting_request.dart';
import '../../../sales/domain/models/sale_invoice.dart';
import '../../../sales/domain/models/sale_item.dart';
import '../../../sales/domain/models/sale_payment.dart';
import '../../../sales/domain/repositories/sale_repository.dart';
import '../../domain/models/return_enums.dart';
import '../../domain/models/exchange_settlement.dart';
import '../../domain/models/return_item_record.dart';
import '../../domain/models/return_record.dart';
import '../../domain/models/source_return_pricing.dart';
import '../../domain/repositories/return_repository.dart';
import '../services/return_posting.dart';
import '../services/source_return_pricing_loader.dart';

import '../../../commercial/domain/feature_access.dart';
import '../../../inventory/domain/services/roll_allocation.dart';

class ReturnRepositoryImpl implements ReturnRepository {
  final CommercialScope? _rollScope;
  final AppDatabase _db;
  final SaleRepository _saleRepository;
  final ReturnPosting? _posting;
  static const _uuid = Uuid();

  ReturnRepositoryImpl(
    this._db,
    this._saleRepository,
    PostingAuthority authority,
  ) : _rollScope = null, _posting = ReturnPosting(_db, authority);

  ReturnRepositoryImpl.forTesting(this._db, this._saleRepository, [this._rollScope])
    : _posting = null;

  @override
  Future<Map<String, SourceReturnPricing>> loadSourcePricing({
    required String merchantId,
    required String branchId,
    required String invoiceId,
    required ReturnType type,
  }) => _db.transaction(() => SourceReturnPricingLoader(_db).load(
    merchantId: merchantId,
    branchId: branchId,
    invoiceId: invoiceId,
    type: type,
  ));

  @override
  Future<String> processSaleReturn({
    required ReturnRecord returnRecord,
    required List<ReturnItemRecord> items,
    String? sourceSaleId,
    String? approvalId,
  }) async {
    final lines = List<ReturnItemRecord>.unmodifiable(items);
    final sourceId = sourceSaleId ?? returnRecord.sourceInvoiceId;
    final sessionId = _posting?.captureSession();
    Future<void> write(PostingContext? posting) => _writeSaleReturn(
      returnRecord: returnRecord,
      items: lines,
      sourceSaleId: sourceId,
      posting: posting,
    );
    if (sessionId == null) {
      await write(null);
    } else {
      await _postReturn(
        returnRecord,
        lines,
        sourceId: sourceId,
        action: saleReturnAction,
        sessionId: sessionId,
        approvalId: approvalId,
        apply: write,
      );
    }
    return returnRecord.id;
  }

  Future<String> _writeSaleReturn({
    required ReturnRecord returnRecord,
    required List<ReturnItemRecord> items,
    String? sourceSaleId,
    PostingContext? posting,
  }) async {
    return await _db.transaction(() async {
      final effectiveSaleId = sourceSaleId ?? returnRecord.sourceInvoiceId;
      final (customer, source) = await _customerForReturn(
        returnRecord,
        effectiveSaleId,
      );
      if (posting == null) {
        await SourceReturnPricingLoader(_db).validate(returnRecord, items, effectiveSaleId);
      }
      // 1. Generate return number
      final returnNum = returnRecord.returnNumber.isNotEmpty
          ? returnRecord.returnNumber
          : await generateNextReturnNumber(
              returnRecord.merchantId,
              returnRecord.branchId,
            );

      // 2. Insert Return header
      await _db
          .into(_db.returns)
          .insert(
            ReturnsCompanion.insert(
              id: returnRecord.id,
              merchantId: returnRecord.merchantId,
              branchId: returnRecord.branchId,
              returnNumber: returnNum,
              returnType: 'sale_return',
              sourceInvoiceId: Value(effectiveSaleId),
              sourceInvoiceNumber: Value(returnRecord.sourceInvoiceNumber),
              partyId: Value(customer?.id),
              partyName: Value(returnRecord.partyName ?? customer?.name),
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
        final allocatedValue = await _allocateSaleReturn(
          returnRecord,
          item,
          effectiveSaleId,
        );
        await _db
            .into(_db.returnItems)
            .insert(
              ReturnItemsCompanion.insert(
                id: item.id,
                returnId: returnRecord.id,
                sourceInvoiceItemId: Value(item.sourceInvoiceItemId),
                quantityScale: Value(item.quantity.scale),
                allocatedInventoryValue: Value(allocatedValue),
                productId: item.productId,
                productName: item.productName,
                unitId: Value(item.unitId),
                unitName: Value(item.unitName),
                baseUnitMultiplier: Value(item.baseUnitMultiplier),
                quantity: item.quantity.rawValue,
                unitCost: item.unitCost.minorUnits,
                unitPrice: item.unitPrice.minorUnits,
                totalAmount: item.totalAmount.minorUnits,
                lineTaxAmount: Value(item.taxAmount?.minorUnits),
                condition: Value(item.condition.name),
              ),
            );

        final product = await StockQuantity.requireProduct(
          _db,
          merchantId: returnRecord.merchantId,
          branchId: returnRecord.branchId,
          productId: item.productId,
        );
        final trackedAtSale = item.sourceInvoiceItemId == null
            ? product.trackStock
            : await _wasTrackedAtSale(
                record: returnRecord,
                item: item,
                saleId: effectiveSaleId!,
              );
        if (!trackedAtSale) continue;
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
        if (item.sourceInvoiceItemId != null) {
          await RollPosting(_db, _rollScope).restorePiece(
            merchant: returnRecord.merchantId,
            branch: returnRecord.branchId,
            actor: posting?.actorId,
            product: item.productId,
            saleId: effectiveSaleId!,
            itemId: item.sourceInvoiceItemId!,
            returnItemId: item.id,
            length: quantity,
            damaged: item.condition != ReturnCondition.resaleable,
          );
        }
        final costCredit =
            item.condition == ReturnCondition.resaleable &&
                allocatedValue != null &&
                item.sourceInvoiceItemId != null
            ? await saleReturnPriceCredit(
                db: _db,
                merchantId: returnRecord.merchantId,
                branchId: returnRecord.branchId,
                saleId: effectiveSaleId!,
                saleItemId: item.sourceInvoiceItemId!,
                returnItemId: item.id,
                productId: item.productId,
                returnedValue: allocatedValue,
                returnedAt: returnRecord.createdAt,
              )
            : BigInt.zero;
        if (item.condition == ReturnCondition.resaleable) {
          final change = stock.valueChange(
            quantity,
            valueDelta: allocatedValue == null
                ? null
                : allocatedValue - costCredit,
          );
          await _writeStock(
            stock,
            change,
            returnRecord.merchantId,
            returnRecord.branchId,
            item.productId,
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
                inventoryValueDelta: Value(
                  item.condition == ReturnCondition.resaleable
                      ? allocatedValue
                      : BigInt.zero,
                ),
                referenceType: const Value('return'),
                referenceId: Value(returnRecord.id),
                createdByUserId: Value(posting?.actorId),
                notes: Value(
                  item.condition == ReturnCondition.resaleable
                      ? l10n(
                          'مرتجع مبيعات $returnNum - صنف سليم',
                          'Sales return $returnNum - good item',
                        )
                      : l10n(
                          'مرتجع مبيعات $returnNum - صنف تالف / هالك',
                          'Sales return $returnNum - damaged item',
                        ),
                ),
              ),
            );
        if (costCredit > BigInt.zero) {
          await _db
              .into(_db.stockMovements)
              .insert(
                StockMovementsCompanion.insert(
                  id: saleReturnPriceCreditId(item.id),
                  merchantId: returnRecord.merchantId,
                  branchId: returnRecord.branchId,
                  productId: item.productId,
                  movementType: saleReturnPriceCreditMovement,
                  quantityValue: BigInt.zero,
                  quantityScale: quantity.scale,
                  inventoryValueDelta: Value(-costCredit),
                  costPrice: item.unitCost.minorUnits,
                  referenceType: const Value(saleReturnPriceCreditReference),
                  referenceId: Value(item.id),
                  createdAt: Value(returnRecord.createdAt),
                  createdByUserId: Value(posting?.actorId),
                ),
              );
        }
      }

      // 4. Settle refund
      if (returnRecord.refundMethod == RefundMethod.cash ||
          returnRecord.refundMethod == RefundMethod.bank) {
        await _postRefund(
          returnRecord,
          supplierRefund: false,
          posting: posting,
        );
      } else if (returnRecord.refundMethod == RefundMethod.customerBalance &&
          !returnRecord.totalAmount.isZero) {
        if (customer == null || customer.isWalkIn) {
          throw StateError(
            l10n(
              'رد الرصيد يحتاج عميلًا مسجّلًا لهذا الفرع',
              'Balance refund requires a registered customer in this branch',
            ),
          );
        }
        await _requireCreditAmount(returnRecord);
        final balance = MoneyAccountLedger.checkedMinorUnits(
          BigInt.from(customer.currentBalance) -
              BigInt.from(returnRecord.totalAmount.minorUnits),
        );
        await (_db.update(
          _db.customers,
        )..where((c) => c.id.equals(customer.id))).write(
          CustomersCompanion(
            currentBalance: Value(balance),
            updatedAt: Value(DateTime.now()),
          ),
        );

        await _db
            .into(_db.partyTransactions)
            .insert(
              PartyTransactionsCompanion.insert(
                id: _uuid.v4(),
                merchantId: returnRecord.merchantId,
                branchId: returnRecord.branchId,
                partyId: customer.id,
                partyType: 'customer',
                transactionType: 'return',
                direction: 'credit',
                amount: returnRecord.totalAmount.minorUnits,
                referenceId: Value(returnRecord.id),
                notes: Value(
                  l10n('مرتجع مبيعات $returnNum', 'Sales return $returnNum'),
                ),
              ),
            );
      }

      if (source != null &&
          returnRecord.refundMethod == RefundMethod.customerBalance &&
          returnRecord.totalAmount.isPositive) {
        await PaymentAllocator(_db).releaseExcess(
          (
            merchantId: source.merchantId,
            branchId: source.branchId,
            partyType: PartyType.customer,
            partyId: source.customerId,
          ),
          source.id,
          originalOutstanding: source.remainingAmount,
        );
      }

      // 5. Update source sale status
      if (effectiveSaleId != null) {
        await (_db.update(_db.sales)..where(
              (s) =>
                  s.id.equals(effectiveSaleId) &
                  s.merchantId.equals(returnRecord.merchantId) &
                  s.branchId.equals(returnRecord.branchId),
            ))
            .write(
              SalesCompanion(
                status: const Value('partially_returned'),
                updatedAt: Value(DateTime.now()),
              ),
            );
      }

      // 6. Audit Log
      await _db
          .into(_db.auditLogs)
          .insert(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              merchantId: returnRecord.merchantId,
              branchId: Value(returnRecord.branchId),
              userId: Value(posting?.actorId),
              action: 'sale_return_created',
              entityType: 'return',
              entityId: returnRecord.id,
              detailsJson: Value(
                '{"returnNumber": "$returnNum", "total": ${returnRecord.totalAmount.minorUnits}}',
              ),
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
    String? approvalId,
  }) async {
    final lines = List<ReturnItemRecord>.unmodifiable(items);
    final sourceId = sourcePurchaseId ?? returnRecord.sourceInvoiceId;
    final sessionId = _posting?.captureSession();
    Future<void> write(PostingContext? posting) => _writePurchaseReturn(
      returnRecord: returnRecord,
      items: lines,
      sourcePurchaseId: sourceId,
      posting: posting,
    );
    if (sessionId == null) {
      await write(null);
    } else {
      await _postReturn(
        returnRecord,
        lines,
        sourceId: sourceId,
        action: purchaseReturnAction,
        sessionId: sessionId,
        approvalId: approvalId,
        apply: write,
      );
    }
    return returnRecord.id;
  }

  Future<String> _writePurchaseReturn({
    required ReturnRecord returnRecord,
    required List<ReturnItemRecord> items,
    String? sourcePurchaseId,
    PostingContext? posting,
  }) async {
    return await _db.transaction(() async {
      final effectivePurId = sourcePurchaseId ?? returnRecord.sourceInvoiceId;
      final (supplier, source) = await _supplierForReturn(
        returnRecord,
        effectivePurId,
      );
      if (posting == null) {
        await SourceReturnPricingLoader(_db).validate(returnRecord, items, effectivePurId);
      }
      // 1. Generate return number
      final returnNum = returnRecord.returnNumber.isNotEmpty
          ? returnRecord.returnNumber
          : await generateNextReturnNumber(
              returnRecord.merchantId,
              returnRecord.branchId,
            );

      // 2. Insert Return header
      await _db
          .into(_db.returns)
          .insert(
            ReturnsCompanion.insert(
              id: returnRecord.id,
              merchantId: returnRecord.merchantId,
              branchId: returnRecord.branchId,
              returnNumber: returnNum,
              returnType: 'purchase_return',
              sourceInvoiceId: Value(effectivePurId),
              sourceInvoiceNumber: Value(returnRecord.sourceInvoiceNumber),
              partyId: Value(supplier?.id),
              partyName: Value(returnRecord.partyName ?? supplier?.name),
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
                sourceInvoiceItemId: Value(item.sourceInvoiceItemId),
                quantityScale: Value(item.quantity.scale),
                productId: item.productId,
                productName: item.productName,
                unitId: Value(item.unitId),
                unitName: Value(item.unitName),
                baseUnitMultiplier: Value(item.baseUnitMultiplier),
                quantity: item.quantity.rawValue,
                unitCost: item.unitCost.minorUnits,
                unitPrice: item.unitPrice.minorUnits,
                totalAmount: item.totalAmount.minorUnits,
                lineTaxAmount: Value(item.taxAmount?.minorUnits),
                condition: Value(item.condition.name),
              ),
            );

        final product = await StockQuantity.requireProduct(
          _db,
          merchantId: returnRecord.merchantId,
          branchId: returnRecord.branchId,
          productId: item.productId,
        );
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
        final change = stock.issue(-quantity);
        await _writeStock(
          stock,
          change,
          returnRecord.merchantId,
          returnRecord.branchId,
          item.productId,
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
                inventoryValueDelta: Value(change.valueDelta),
                referenceType: const Value('return'),
                referenceId: Value(returnRecord.id),
                createdByUserId: Value(posting?.actorId),
                notes: Value(
                  l10n(
                    'مرتجع مشتريات للمورد $returnNum',
                    'Purchase return to supplier $returnNum',
                  ),
                ),
              ),
            );
      }

      // 4. Settle supplier refund
      if (returnRecord.refundMethod == RefundMethod.customerBalance &&
          !returnRecord.totalAmount.isZero) {
        if (supplier == null) {
          throw StateError(
            l10n(
              'رد الرصيد يحتاج موردًا مسجّلًا لهذا الفرع',
              'Balance refund requires a registered supplier in this branch',
            ),
          );
        }
        await _requireCreditAmount(returnRecord);
        final balance = MoneyAccountLedger.checkedMinorUnits(
          BigInt.from(supplier.currentBalance) -
              BigInt.from(returnRecord.totalAmount.minorUnits),
        );
        await (_db.update(
          _db.suppliers,
        )..where((s) => s.id.equals(supplier.id))).write(
          SuppliersCompanion(
            currentBalance: Value(balance),
            updatedAt: Value(DateTime.now()),
          ),
        );

        await _db
            .into(_db.partyTransactions)
            .insert(
              PartyTransactionsCompanion.insert(
                id: _uuid.v4(),
                merchantId: returnRecord.merchantId,
                branchId: returnRecord.branchId,
                partyId: supplier.id,
                partyType: 'supplier',
                transactionType: 'return',
                direction: 'debit',
                amount: returnRecord.totalAmount.minorUnits,
                referenceId: Value(returnRecord.id),
                notes: Value(
                  l10n(
                    'مرتجع مشتريات للمورد $returnNum',
                    'Purchase return to supplier $returnNum',
                  ),
                ),
              ),
            );
      } else if (returnRecord.refundMethod == RefundMethod.cash ||
          returnRecord.refundMethod == RefundMethod.bank) {
        await _postRefund(returnRecord, supplierRefund: true, posting: posting);
      }

      if (source != null &&
          returnRecord.refundMethod == RefundMethod.customerBalance &&
          returnRecord.totalAmount.isPositive) {
        await PaymentAllocator(_db).releaseExcess(
          (
            merchantId: source.merchantId,
            branchId: source.branchId,
            partyType: PartyType.supplier,
            partyId: source.supplierId,
          ),
          source.id,
          originalOutstanding: source.remainingAmount,
        );
      }

      // 5. Update source purchase status if linked
      if (effectivePurId != null) {
        await (_db.update(_db.purchases)..where(
              (p) =>
                  p.id.equals(effectivePurId) &
                  p.merchantId.equals(returnRecord.merchantId) &
                  p.branchId.equals(returnRecord.branchId),
            ))
            .write(
              PurchasesCompanion(
                status: const Value('partially_returned'),
                updatedAt: Value(DateTime.now()),
              ),
            );
      }

      // 6. Audit Log
      await _db
          .into(_db.auditLogs)
          .insert(
            AuditLogsCompanion.insert(
              id: _uuid.v4(),
              merchantId: returnRecord.merchantId,
              branchId: Value(returnRecord.branchId),
              userId: Value(posting?.actorId),
              action: 'purchase_return_created',
              entityType: 'return',
              entityId: returnRecord.id,
              detailsJson: Value(
                '{"returnNumber": "$returnNum", "total": ${returnRecord.totalAmount.minorUnits}}',
              ),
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
    String? approvalId,
    String? replacementApprovalId,
    Money? expectedNetDifference,
  }) async {
    final sessionId = _posting?.captureSession();
    final returned = List<ReturnItemRecord>.unmodifiable(returnItems);
    final replacements = List<SaleItem>.unmodifiable(newItems);
    final allocations = List<SalePayment>.unmodifiable(payments);
    if (returnRecord.merchantId != newSale.merchantId ||
        returnRecord.branchId != newSale.branchId ||
        (returnRecord.partyId != null &&
            returnRecord.partyId != newSale.customerId)) {
      throw StateError(
        l10n(
          'الاستبدال يحتاج فرعًا وعميلًا واحدًا للمستندين',
          'Exchange requires the same branch and customer on both documents',
        ),
      );
    }
    final linkedReturn = returnRecord.copyWith(
      partyId: newSale.customerId,
      refundMethod: RefundMethod.exchange,
      exchangeInvoiceId: newSale.id,
    );
    final settledSale = newSale.copyWith(
      paidAmount: newSale.totalAmount,
      remainingAmount: Money.zero(currency: newSale.totalAmount.currency),
      paymentStatus: PaymentStatus.paid,
    );
    return _db.transaction(() async {
      final settlement = await _quoteExchange(linkedReturn, settledSale);
      final accountId =
          linkedReturn.moneyAccountId ??
          allocations.singleOrNull?.moneyAccountId;
      final effects = <String, Object?>{
        'source_debt_applied': settlement.sourceDebtApplied.minorUnits,
        'replacement_credit': settlement.replacementCredit.minorUnits,
        'net_amount': settlement.netDifference.minorUnits,
        'currency': settlement.netDifference.currency.code,
        if (!settlement.netDifference.isZero) 'account_id': accountId,
        if (settlement.netDifference.isPositive)
          'payment_id': allocations.singleOrNull?.id,
      };
      Future<void> write(PostingContext? posting) async {
        _validateExchangeSettlement(
          settlement,
          settledSale,
          allocations,
          accountId,
          expectedNetDifference,
        );
        await _writeSaleReturn(
          returnRecord: linkedReturn,
          items: returned,
          posting: posting,
        );
        await _applyExchangeDebt(linkedReturn, settlement.sourceDebtApplied);

        // 2. Process checkout of new replacement sale
        await _saleRepository.checkoutSale(
          sale: settledSale,
          items: replacements,
          payments: allocations,
          approvalId: replacementApprovalId,
        );
        final difference = settlement.netDifference;
        if (difference.isNegative) {
          await MoneyAccountLedger(_db).post(
            merchantId: linkedReturn.merchantId,
            branchId: linkedReturn.branchId,
            accountId: accountId!,
            transactionId: linkedReturn.id,
            kind: 'customer_refund',
            signedAmount: difference.minorUnits,
            effectiveAt: linkedReturn.createdAt,
            currency: difference.currency.code,
            actorId: posting?.actorId,
            deviceId: posting?.deviceId,
            sessionId: posting?.sessionId,
          );
        }

        // 3. Log exchange audit
        await _db
            .into(_db.auditLogs)
            .insert(
              AuditLogsCompanion.insert(
                id: _uuid.v4(),
                merchantId: returnRecord.merchantId,
                branchId: Value(returnRecord.branchId),
                userId: Value(posting?.actorId),
                action: 'product_exchange_completed',
                entityType: 'exchange',
                entityId: newSale.id,
                detailsJson: Value(
                  jsonEncode({
                    'returnId': returnRecord.id,
                    'saleId': newSale.id,
                    'returnTotal': returnRecord.totalAmount.minorUnits,
                    'saleTotal': newSale.totalAmount.minorUnits,
                    ...effects,
                  }),
                ),
              ),
            );
      }

      if (sessionId == null) {
        await write(null);
      } else {
        final replacement = await SalePostingRequest(
          _db,
        ).build(settledSale, replacements, allocations, sessionId: sessionId);
        await _postReturn(
          linkedReturn,
          returned,
          sourceId: linkedReturn.sourceInvoiceId,
          action: saleExchangeAction,
          sessionId: sessionId,
          approvalId: approvalId,
          replacementHash: ReturnPosting.hash([
            replacement.request.payloadHash,
            expectedNetDifference?.minorUnits,
            expectedNetDifference?.currency.code,
          ]),
          exchangeEffects: effects,
          exchangeAccountId: settlement.netDifference.isZero ? null : accountId,
          apply: write,
        );
      }
      return newSale.id;
    });
  }

  Future<ExchangeSettlement> _quoteExchange(
    ReturnRecord record,
    SaleInvoice replacement,
  ) async {
    final (_, source) = await _customerForReturn(
      record,
      record.sourceInvoiceId,
    );
    var outstanding = 0;
    if (source != null) {
      final settlements = await PaymentAllocator(_db)
          .invoiceSettlements(PartyType.customer, [source.id]);
      outstanding =
          settlements[source.id]?.outstanding(source.remainingAmount) ??
          source.remainingAmount;
    }
    return ExchangeSettlement(
      returnTotal: record.totalAmount,
      replacementTotal: replacement.totalAmount,
      sourceOutstanding: Money(
        outstanding,
        currency: record.totalAmount.currency,
      ),
    );
  }

  void _validateExchangeSettlement(
    ExchangeSettlement settlement,
    SaleInvoice replacement,
    List<SalePayment> payments,
    String? accountId,
    Money? expectedNetDifference,
  ) {
    final difference = settlement.netDifference;
    if (expectedNetDifference != null && expectedNetDifference != difference) {
      throw StateError(
        l10n(
          'تغيّر صافي الاستبدال. أعد تحميل الفاتورة الأصلية.',
          'Net exchange amount changed. Reload the original invoice.',
        ),
      );
    }
    if (!difference.isZero && (accountId == null || accountId.isEmpty)) {
      throw StateError(
        l10n(
          'اختر حساب تسوية فرق الاستبدال',
          'Select an account to settle the exchange difference',
        ),
      );
    }
    if (!difference.isPositive) {
      if (payments.isNotEmpty) {
        throw StateError(
          l10n(
            'الاستبدال لا يتضمن دفعة واردة من العميل',
            'This exchange does not include an incoming customer payment',
          ),
        );
      }
      return;
    }
    final payment = payments.singleOrNull;
    if (payment == null ||
        payment.amount != difference ||
        payment.moneyAccountId != accountId ||
        payment.saleId != replacement.id ||
        payment.merchantId != replacement.merchantId ||
        payment.branchId != replacement.branchId) {
      throw StateError(
        l10n(
          'دفعة الاستبدال يجب أن تساوي صافي الفرق',
          'Exchange payment must equal the net difference',
        ),
      );
    }
  }

  Future<void> _applyExchangeDebt(ReturnRecord record, Money applied) async {
    if (!applied.isPositive) return;
    final customer = await BranchParties(_db).customer(
      record.merchantId,
      record.branchId,
      record.partyId!,
      activeOnly: false,
    );
    final balance = MoneyAccountLedger.checkedMinorUnits(
      BigInt.from(customer.currentBalance) - BigInt.from(applied.minorUnits),
    );
    await (_db.update(
      _db.customers,
    )..where((row) => row.id.equals(customer.id))).write(
      CustomersCompanion(
        currentBalance: Value(balance),
        updatedAt: Value(record.createdAt),
      ),
    );
    await _db
        .into(_db.partyTransactions)
        .insert(
          PartyTransactionsCompanion.insert(
            id: _uuid.v4(),
            merchantId: record.merchantId,
            branchId: record.branchId,
            partyType: 'customer',
            partyId: customer.id,
            transactionType: 'return',
            direction: 'credit',
            amount: applied.minorUnits,
            referenceId: Value(record.id),
            notes: Value(
              l10n(
                'تسوية دين الفاتورة الأصلية من رصيد الاستبدال',
                'Original invoice balance settled from exchange credit',
              ),
            ),
            createdAt: Value(record.createdAt),
          ),
        );
  }

  @override
  Future<void> cancelSaleInvoice({
    required String saleId,
    required String merchantId,
    required String branchId,
    required String reason,
    String? approvalId,
  }) async {
    final sessionId = _posting?.captureSession();
    await _db.transaction(() async {
      // 1. Fetch sale
      final sale =
          await (_db.select(_db.sales)..where(
                (s) =>
                    s.id.equals(saleId) &
                    s.merchantId.equals(merchantId) &
                    s.branchId.equals(branchId),
              ))
              .getSingleOrNull();
      if (sale == null) {
        throw StateError(
          l10n(
            'فاتورة المبيعات غير موجودة: $saleId',
            'Sale invoice not found: $saleId',
          ),
        );
      }
      if (sale.status != 'cancelled') {
        await _ensureCancellationAllowed(
          merchantId,
          branchId,
          saleId,
          sale.customerId,
          ReturnType.saleReturn,
        );
      }
      final payments =
          await (_db.select(_db.payments)
                ..where((row) => row.saleId.equals(saleId))
                ..orderBy([(row) => OrderingTerm.asc(row.id)]))
              .get();
      Future<void> write(PostingContext? posting) async {
        if (sale.status == 'cancelled') {
          throw StateError(
            l10n(
              'الفاتورة ملغاة بالفعل: ${sale.invoiceNumber}',
              'Invoice is already cancelled: ${sale.invoiceNumber}',
            ),
          );
        }
        final customer = await BranchParties(_db)
            .customer(merchantId, branchId, sale.customerId, activeOnly: false);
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

        await RollPosting(_db, _rollScope)
            .cancelSale(merchantId, branchId, posting?.actorId, saleId);
        await _reverseStockMovements(
          merchantId: merchantId,
          branchId: branchId,
          invoiceId: saleId,
          referenceTypes: const ['sale_invoice', 'sale'],
          cancellationType: 'sale_cancellation',
          notes: l10n(
            'إلغاء فاتورة مبيعات ${sale.invoiceNumber}: $reason',
            'Cancel sale invoice ${sale.invoiceNumber}: $reason',
          ),
          actorId: posting?.actorId,
        );

        // 4. Reverse cash/bank payments
        for (final payment in payments) {
          if (payment.amount > 0) {
            await MoneyAccountLedger(_db).post(
              merchantId: merchantId,
              branchId: branchId,
              accountId: payment.moneyAccountId,
              transactionId: saleId,
              kind: 'sale_cancellation',
              signedAmount: -payment.amount,
              effectiveAt: now,
              actorId: posting?.actorId,
              deviceId: posting?.deviceId,
              sessionId: posting?.sessionId,
            );
          }
        }

        // 5. Reverse customer debt if any remaining amount
        if (sale.remainingAmount > 0) {
          final balance = MoneyAccountLedger.checkedMinorUnits(
            BigInt.from(customer.currentBalance) -
                BigInt.from(sale.remainingAmount),
          );
          await (_db.update(
            _db.customers,
          )..where((c) => c.id.equals(customer.id))).write(
            CustomersCompanion(
              currentBalance: Value(balance),
              updatedAt: Value(now),
            ),
          );

          await _db
              .into(_db.partyTransactions)
              .insert(
                PartyTransactionsCompanion.insert(
                  id: _uuid.v4(),
                  merchantId: merchantId,
                  branchId: branchId,
                  partyId: customer.id,
                  partyType: 'customer',
                  transactionType: 'adjustment',
                  direction: 'credit',
                  amount: sale.remainingAmount,
                  referenceId: Value(saleId),
                  notes: Value(
                    l10n(
                      'إلغاء فاتورة مبيعات ${sale.invoiceNumber} - تسوية المتبقي',
                      'Cancel sale invoice ${sale.invoiceNumber} - remaining balance adjustment',
                    ),
                  ),
                ),
              );
        }

        // 6. Audit Log
        await _db
            .into(_db.auditLogs)
            .insert(
              AuditLogsCompanion.insert(
                id: _uuid.v4(),
                merchantId: merchantId,
                branchId: Value(branchId),
                userId: Value(posting?.actorId),
                action: 'sale_invoice_cancelled',
                entityType: 'sale',
                entityId: saleId,
                detailsJson: Value(
                  jsonEncode({
                    'invoiceNumber': sale.invoiceNumber,
                    'reason': reason,
                  }),
                ),
              ),
            );
      }

      if (sessionId == null) {
        await write(null);
      } else {
        await _postVoid(
          saleId,
          merchantId: merchantId,
          branchId: branchId,
          reason: reason,
          action: saleVoidAction,
          sessionId: sessionId,
          approvalId: approvalId,
          amount: sale.totalAmount,
          invoice: sale.toJson(),
          paymentSnapshots: [for (final payment in payments) payment.toJson()],
          accountIds: payments
              .where((payment) => payment.amount > 0)
              .map((payment) => payment.moneyAccountId),
          apply: write,
        );
      }
    });
  }

  @override
  Future<void> cancelPurchaseInvoice({
    required String purchaseId,
    required String merchantId,
    required String branchId,
    required String reason,
    String? approvalId,
  }) async {
    final sessionId = _posting?.captureSession();
    await _db.transaction(() async {
      // 1. Fetch purchase
      final purchase =
          await (_db.select(_db.purchases)..where(
                (p) =>
                    p.id.equals(purchaseId) &
                    p.merchantId.equals(merchantId) &
                    p.branchId.equals(branchId),
              ))
              .getSingleOrNull();
      if (purchase == null) {
        throw StateError(
          l10n(
            'فاتورة المشتريات غير موجودة: $purchaseId',
            'Purchase invoice not found: $purchaseId',
          ),
        );
      }
      if (purchase.status != 'cancelled') {
        await _ensureCancellationAllowed(
          merchantId,
          branchId,
          purchaseId,
          purchase.supplierId,
          ReturnType.purchaseReturn,
        );
      }
      final payments =
          await (_db.select(_db.purchasePayments)
                ..where((row) => row.purchaseId.equals(purchaseId))
                ..orderBy([(row) => OrderingTerm.asc(row.id)]))
              .get();
      Future<void> write(PostingContext? posting) async {
        if (purchase.status == 'cancelled') {
          throw StateError(
            l10n(
              'فاتورة المشتريات ملغاة بالفعل: ${purchase.invoiceNumber}',
              'Purchase invoice is already cancelled: ${purchase.invoiceNumber}',
            ),
          );
        }
        final supplier = await BranchParties(_db).supplier(
          merchantId,
          branchId,
          purchase.supplierId,
          activeOnly: false,
        );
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
          notes: l10n(
            'إلغاء فاتورة مشتريات ${purchase.invoiceNumber}: $reason',
            'Cancel purchase invoice ${purchase.invoiceNumber}: $reason',
          ),
          actorId: posting?.actorId,
        );

        // 4. Reverse payments
        for (final payment in payments) {
          if (payment.amount > 0) {
            await MoneyAccountLedger(_db).post(
              merchantId: merchantId,
              branchId: branchId,
              accountId: payment.moneyAccountId,
              transactionId: purchaseId,
              kind: 'purchase_cancellation',
              signedAmount: payment.amount,
              effectiveAt: now,
              actorId: posting?.actorId,
              deviceId: posting?.deviceId,
              sessionId: posting?.sessionId,
            );
          }
        }

        // 5. Reverse supplier payable debt if remaining amount exists
        if (purchase.remainingAmount > 0) {
          final balance = MoneyAccountLedger.checkedMinorUnits(
            BigInt.from(supplier.currentBalance) -
                BigInt.from(purchase.remainingAmount),
          );
          await (_db.update(
            _db.suppliers,
          )..where((s) => s.id.equals(supplier.id))).write(
            SuppliersCompanion(
              currentBalance: Value(balance),
              updatedAt: Value(now),
            ),
          );

          await _db
              .into(_db.partyTransactions)
              .insert(
                PartyTransactionsCompanion.insert(
                  id: _uuid.v4(),
                  merchantId: merchantId,
                  branchId: branchId,
                  partyId: supplier.id,
                  partyType: 'supplier',
                  transactionType: 'adjustment',
                  direction: 'debit',
                  amount: purchase.remainingAmount,
                  referenceId: Value(purchaseId),
                  notes: Value(
                    l10n(
                      'إلغاء فاتورة مشتريات ${purchase.invoiceNumber} - تسوية المتبقي',
                      'Cancel purchase invoice ${purchase.invoiceNumber} - remaining balance adjustment',
                    ),
                  ),
                ),
              );
        }

        // 6. Audit Log
        await _db
            .into(_db.auditLogs)
            .insert(
              AuditLogsCompanion.insert(
                id: _uuid.v4(),
                merchantId: merchantId,
                branchId: Value(branchId),
                userId: Value(posting?.actorId),
                action: 'purchase_invoice_cancelled',
                entityType: 'purchase',
                entityId: purchaseId,
                detailsJson: Value(
                  jsonEncode({
                    'invoiceNumber': purchase.invoiceNumber,
                    'reason': reason,
                  }),
                ),
              ),
            );
      }

      if (sessionId == null) {
        await write(null);
      } else {
        await _postVoid(
          purchaseId,
          merchantId: merchantId,
          branchId: branchId,
          reason: reason,
          action: purchaseVoidAction,
          sessionId: sessionId,
          approvalId: approvalId,
          amount: purchase.totalAmount,
          invoice: purchase.toJson(),
          paymentSnapshots: [for (final payment in payments) payment.toJson()],
          accountIds: payments
              .where((payment) => payment.amount > 0)
              .map((payment) => payment.moneyAccountId),
          apply: write,
        );
      }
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

  Future<(CustomerEntry?, SaleEntry?)> _customerForReturn(ReturnRecord record, String? saleId) async {
    final parties = BranchParties(_db);
    var partyId = record.partyId;
    SaleEntry? source;
    if (saleId != null) {
      final sale = await (_db.select(_db.sales)..where((row) =>
          row.id.equals(saleId) & row.merchantId.equals(record.merchantId) &
          row.branchId.equals(record.branchId))).getSingleOrNull();
      if (sale == null || sale.status == 'cancelled' ||
          (partyId != null && partyId != sale.customerId)) {
        throw StateError(
          l10n(
            'الفاتورة الأصلية أو عميلها غير متاح لهذا المرتجع',
            'Original invoice or customer is unavailable for this return',
          ),
        );
      }
      partyId = sale.customerId;
      source = sale;
    }
    if (partyId == null) {
      await parties.requireBranch(record.merchantId, record.branchId);
      return (null, source);
    }
    return (await parties.customer(record.merchantId, record.branchId, partyId, activeOnly: false), source);
  }

  Future<(SupplierEntry?, PurchaseEntry?)> _supplierForReturn(ReturnRecord record, String? purchaseId) async {
    final parties = BranchParties(_db);
    var partyId = record.partyId;
    PurchaseEntry? source;
    if (purchaseId != null) {
      final purchase = await (_db.select(_db.purchases)..where((row) =>
          row.id.equals(purchaseId) & row.merchantId.equals(record.merchantId) &
          row.branchId.equals(record.branchId))).getSingleOrNull();
      if (purchase == null || purchase.status == 'cancelled' ||
          (partyId != null && partyId != purchase.supplierId)) {
        throw StateError(
          l10n(
            'الفاتورة الأصلية أو موردها غير متاح لهذا المرتجع',
            'Original invoice or supplier is unavailable for this return',
          ),
        );
      }
      partyId = purchase.supplierId;
      source = purchase;
    }
    if (partyId == null) {
      await parties.requireBranch(record.merchantId, record.branchId);
      return (null, source);
    }
    return (await parties.supplier(record.merchantId, record.branchId, partyId, activeOnly: false), source);
  }

  Future<void> _postReturn(
    ReturnRecord record,
    List<ReturnItemRecord> items, {
    required String? sourceId,
    required String action,
    required String sessionId,
    required String? approvalId,
    String? replacementHash,
    Map<String, Object?>? exchangeEffects,
    String? exchangeAccountId,
    required Future<void> Function(PostingContext) apply,
  }) => _db.transaction(() async {
    final supplier = action == purchaseReturnAction;
    _validateReturnDraft(
      record,
      items,
      supplier: supplier,
      exchange: action == saleExchangeAction,
    );
    final source = supplier
        ? (await _supplierForReturn(record, sourceId)).$2?.toJson()
        : (await _customerForReturn(record, sourceId)).$2?.toJson();
    final previous = sourceId == null
        ? const <Object?>[]
        : await _posting!.sourceHistory(
            record.merchantId,
            record.branchId,
            sourceId,
            supplier: supplier,
          );
    final affectedProducts = items
        .where(
          (item) =>
              item.sourceInvoiceItemId != null &&
              item.condition == ReturnCondition.resaleable,
        )
        .map((item) => item.productId)
        .toSet();
    final costRevaluations =
        supplier || sourceId == null || affectedProducts.isEmpty
        ? const <StockMovementEntry>[]
        : await (_db.select(_db.stockMovements)
                ..where(
                  (move) =>
                      move.merchantId.equals(record.merchantId) &
                      move.branchId.equals(record.branchId) &
                      move.movementType.equals(
                        purchasePriceRevaluationMovement,
                      ) &
                      move.productId.isIn(affectedProducts),
                )
                ..orderBy([(move) => OrderingTerm.asc(move.id)]))
              .get();
    final paying =
        (record.refundMethod == RefundMethod.cash ||
            record.refundMethod == RefundMethod.bank) &&
        record.totalAmount.isPositive;
    final account = record.moneyAccountId;
    if (paying && (account == null || account.isEmpty)) {
      throw StateError(
        l10n(
          'اختر حساب رد المبلغ في هذا الفرع',
          'Select a refund account in this branch',
        ),
      );
    }
    final description = action == saleExchangeAction
        ? l10n('استبدال مبيعات', 'Sales Exchange')
        : record.returnType.displayName;
    final number = source?['invoiceNumber'] as String?;
    final target = number == null ? description : '$description $number';
    await _posting!.post(
      draft: PostingRequest(
        transactionId: 'return/${record.id}',
        action: action,
        payloadHash: ReturnPosting.returnHash(
          record,
          items,
          sourceId,
          replacementHash: replacementHash,
        ),
        merchantId: record.merchantId,
        branchId: record.branchId,
        sessionId: sessionId,
        approvalId: approvalId,
        returnTerms: ReturnApprovalTerms(
          documentRevision: ReturnPosting.hash([
            record.createdAt.microsecondsSinceEpoch,
            source,
            previous,
            exchangeEffects,
            if (costRevaluations.isNotEmpty)
              [
                for (final move in costRevaluations)
                  [move.id, move.inventoryValueDelta.toString()],
              ],
          ]),
          amountMinor: record.totalAmount.minorUnits,
          currency: record.totalAmount.currency.code,
          description: '$target · ${record.refundMethod.displayName}',
        ),
      ),
      accountIds: [
        if (paying) account!,
        ?exchangeAccountId,
      ],
      validateNewDraft: () => SourceReturnPricingLoader(_db).validate(record, items, sourceId),
      apply: (context) async {
        await apply(context);
        final row = await (_db.select(
          _db.returns,
        )..where((row) => row.id.equals(record.id))).getSingle();
        final adjustments = supplier
            ? const <StockMovementEntry>[]
            : await (_db.select(_db.stockMovements)
                    ..where(
                      (move) =>
                          move.merchantId.equals(record.merchantId) &
                          move.branchId.equals(record.branchId) &
                          move.movementType.equals(
                            saleReturnPriceCreditMovement,
                          ) &
                          move.id.isIn(
                            items.map(
                              (item) => saleReturnPriceCreditId(item.id),
                            ),
                          ),
                    )
                    ..orderBy([(move) => OrderingTerm.asc(move.id)]))
                  .get();
        return PostingCommit(
          effectiveAt: row.createdAt,
          effects: {
            'return': row.toJson(),
            'return_items': [
              for (final item in items)
                {
                  'id': item.id,
                  'product_id': item.productId,
                  'source_invoice_item_id': item.sourceInvoiceItemId,
                  'quantity': item.quantity.rawValue,
                  'quantity_scale': item.quantity.scale,
                  'amount': item.totalAmount.minorUnits,
                  if (item.taxAmount != null) 'tax_amount': item.taxAmount!.minorUnits,
                  'condition': item.condition.name,
                },
            ],
            if (adjustments.isNotEmpty)
              'returned_purchase_price_credits': [
                for (final move in adjustments)
                  {
                    ...move.toJson(),
                    'quantityValue': move.quantityValue.toString(),
                    'inventoryValueDelta': move.inventoryValueDelta.toString(),
                  },
              ],
            'replacement_sale_id': ?record.exchangeInvoiceId,
            'exchange_settlement': ?exchangeEffects,
          },
        );
      },
    );
  });

  void _validateReturnDraft(
    ReturnRecord record,
    List<ReturnItemRecord> items, {
    required bool supplier,
    required bool exchange,
  }) {
    final expectedType = supplier
        ? ReturnType.purchaseReturn
        : ReturnType.saleReturn;
    final currency = record.totalAmount.currency;
    if (record.returnType != expectedType ||
        items.isEmpty ||
        (record.refundMethod == RefundMethod.exchange) != exchange ||
        [
          record.totalAmount,
          record.subtotal,
          record.taxAmount,
        ].any((money) => money.isNegative || money.currency != currency) ||
        items.any(
          (item) =>
              item.returnId != record.id ||
              !item.quantity.isPositive ||
              item.quantity.scale <= 0 ||
              item.baseUnitMultiplier <= 0 ||
              [
                item.totalAmount,
                item.unitPrice,
                item.unitCost,
                ?item.taxAmount,
              ].any((money) => money.isNegative || money.currency != currency),
        )) {
      throw ArgumentError(
        l10n(
          'تفاصيل المرتجع غير صالحة للترحيل',
          'Return details are invalid for posting',
        ),
      );
    }
    final total = items.fold(
      BigInt.zero,
      (sum, item) => sum + BigInt.from(item.totalAmount.minorUnits),
    );
    if (total != BigInt.from(record.subtotal.minorUnits) ||
        total + BigInt.from(record.taxAmount.minorUnits) !=
            BigInt.from(record.totalAmount.minorUnits)) {
      throw StateError(
        l10n(
          'إجمالي المرتجع لا يطابق قيمة البنود',
          'Return total does not match the sum of item amounts',
        ),
      );
    }
    if (items.any((item) => item.taxAmount != null) &&
        items.fold(BigInt.zero, (sum, item) =>
            sum + BigInt.from(item.taxAmount?.minorUnits ?? 0)) !=
            BigInt.from(record.taxAmount.minorUnits)) {
      throw StateError(
        l10n(
          'ضريبة المرتجع لا تطابق مجموع ضريبة البنود',
          'Return tax does not match the sum of item taxes',
        ),
      );
    }
  }

  Future<void> _postVoid(
    String invoiceId, {
    required String merchantId,
    required String branchId,
    required String reason,
    required String action,
    required String sessionId,
    required String? approvalId,
    required int amount,
    required Map<String, dynamic> invoice,
    required List<Map<String, dynamic>> paymentSnapshots,
    required Iterable<String> accountIds,
    required Future<void> Function(PostingContext) apply,
  }) async {
    if (reason.trim().isEmpty || amount < 0) {
      throw ArgumentError(
        l10n(
          'يلزم تحديد سبب إلغاء الفاتورة والتحقق من مبلغها',
          'A cancellation reason and verified invoice amount are required',
        ),
      );
    }
    final currency = await PaymentAllocator(_db).currencyFor(merchantId);
    final writer = _posting!;
    final previous = await writer.sourceHistory(
      merchantId,
      branchId,
      invoiceId,
      supplier: action == purchaseVoidAction,
    );
    final refundTotal = paymentSnapshots.fold(
      BigInt.zero,
      (total, payment) =>
          total +
          BigInt.from((payment['amount'] as int).clamp(0, 9223372036854775807)),
    );
    final risk = refundTotal > BigInt.from(amount)
        ? MoneyAccountLedger.checkedMinorUnits(refundTotal)
        : amount;
    await writer.post(
      draft: PostingRequest(
        transactionId: '$action/$invoiceId',
        action: action,
        payloadHash: ReturnPosting.hash([
          action,
          merchantId,
          branchId,
          invoiceId,
          reason,
        ]),
        merchantId: merchantId,
        branchId: branchId,
        sessionId: sessionId,
        approvalId: approvalId,
        returnTerms: ReturnApprovalTerms(
          documentRevision: ReturnPosting.hash([
            invoice,
            paymentSnapshots,
            previous,
          ]),
          amountMinor: risk,
          currency: currency.code,
          description: l10n(
            'إلغاء فاتورة ${invoice['invoiceNumber']}',
            'Void invoice ${invoice['invoiceNumber']}',
          ),
        ),
      ),
      accountIds: accountIds,
      apply: (context) async {
        await apply(context);
        return PostingCommit(
          effects: {
            'invoice_id': invoiceId,
            'status': 'cancelled',
            'reason': reason,
            'payment_reversals': paymentSnapshots,
          },
        );
      },
    );
  }

  Future<void> _postRefund(
    ReturnRecord record, {
    required bool supplierRefund,
    PostingContext? posting,
  }) async {
    if (record.totalAmount.isZero) return;
    final accountId = record.moneyAccountId;
    if (accountId == null || record.totalAmount.isNegative) {
      throw ArgumentError(
        l10n(
          'أدخل مبلغ الرد الموجب واختر حسابًا من هذا الفرع',
          'Enter a positive refund amount and select an account in this branch',
        ),
      );
    }
    await MoneyAccountLedger(_db).post(
      merchantId: record.merchantId,
      branchId: record.branchId,
      accountId: accountId,
      transactionId: record.id,
      kind: supplierRefund ? 'supplier_refund' : 'customer_refund',
      signedAmount: record.totalAmount.minorUnits * (supplierRefund ? 1 : -1),
      currency: record.totalAmount.currency.code,
      effectiveAt: record.createdAt,
      actorId: posting?.actorId,
      deviceId: posting?.deviceId,
      sessionId: posting?.sessionId,
    );
  }

  Future<void> _requireCreditAmount(ReturnRecord record) async {
    if (record.totalAmount.isNegative ||
        record.totalAmount.currency != await PaymentAllocator(_db).currencyFor(record.merchantId)) {
      throw ArgumentError(
        l10n(
          'مبلغ رد الرصيد أو عملته غير مطابقان للنشاط',
          'Balance refund amount or currency does not match the business',
        ),
      );
    }
  }

  Future<void> _writeStock(
    StockQuantity stock,
    StockValueChange change,
    String merchantId,
    String branchId,
    String productId,
  ) async {
    final average = change.averageCost(stock.onHand.scale);
    if (stock.level != null) {
      await (_db.update(
        _db.stockLevels,
      )..where((s) => s.id.equals(stock.level!.id))).write(
        StockLevelsCompanion(
          currentQuantityValue: Value(change.quantityRaw),
          quantityScale: Value(stock.onHand.scale),
          inventoryValue: Value(change.inventoryValue),
          needsValuationReview: Value(change.needsReview),
          averageCost: average == null ? const Value.absent() : Value(average),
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
              currentQuantityValue: change.quantityRaw,
              quantityScale: Value(stock.onHand.scale),
              inventoryValue: Value(change.inventoryValue),
              needsValuationReview: Value(change.needsReview),
              averageCost: Value(average ?? 0),
              updatedAt: Value(DateTime.now()),
            ),
          );
    }
  }

  Future<BigInt?> _allocateSaleReturn(
    ReturnRecord record, ReturnItemRecord item, String? saleId,
  ) async {
    if (item.sourceInvoiceItemId == null) {
      if (saleId != null) {
        final exactLine = await (_db.select(_db.saleItems).join([
          innerJoin(_db.sales, _db.sales.id.equalsExp(_db.saleItems.saleId)),
        ])..where(_db.sales.id.equals(saleId) &
            _db.sales.merchantId.equals(record.merchantId) &
            _db.sales.branchId.equals(record.branchId) &
            _db.saleItems.productId.equals(item.productId) &
            _db.saleItems.issuedInventoryValue.isNotNull())..limit(1)).getSingleOrNull();
        if (exactLine != null) throw StateError('Source sale line is required');
      }
      return null;
    }
    if (saleId == null) throw StateError('Source sale is required');
    final sale = await (_db.select(_db.sales)..where((s) =>
        s.id.equals(saleId) & s.merchantId.equals(record.merchantId) &
        s.branchId.equals(record.branchId))).getSingleOrNull();
    if (sale == null || sale.status == 'cancelled') {
      throw StateError('Source sale is unavailable');
    }
    final line = await (_db.select(_db.saleItems)..where((s) =>
        s.id.equals(item.sourceInvoiceItemId!) & s.saleId.equals(saleId) &
        s.productId.equals(item.productId))).getSingleOrNull();
    if (line == null) throw StateError('Source sale line is unavailable');
    if (!item.quantity.isPositive || item.baseUnitMultiplier <= 0) {
      throw ArgumentError('Return quantity and multiplier must be positive');
    }
    final sold = BigInt.from(line.quantityValue) * BigInt.from(line.baseUnitMultiplier);
    final saleScale = BigInt.from(line.quantityScale);
    var numerator = BigInt.from(item.quantity.rawValue) * BigInt.from(item.baseUnitMultiplier);
    var denominator = BigInt.from(item.quantity.scale);
    var priorValue = BigInt.zero;
    var missingPriorValue = false;
    final rows = await (_db.select(_db.returnItems).join([
      innerJoin(_db.returns, _db.returns.id.equalsExp(_db.returnItems.returnId)),
    ])..where(_db.returnItems.sourceInvoiceItemId.equals(line.id) &
        _db.returns.sourceInvoiceId.equals(saleId) &
        _db.returns.returnType.equals('sale_return') &
        _db.returns.merchantId.equals(record.merchantId) &
        _db.returns.branchId.equals(record.branchId))).get();
    for (final row in rows) {
      final prior = row.readTable(_db.returnItems);
      if (prior.quantityScale == null || prior.quantityScale! <= 0) {
        throw StateError('Source return quantity scale is unavailable');
      }
      final scale = BigInt.from(prior.quantityScale!);
      numerator = numerator * scale + BigInt.from(prior.quantity) *
          BigInt.from(prior.baseUnitMultiplier) * denominator;
      denominator *= scale;
      final divisor = numerator.gcd(denominator);
      numerator ~/= divisor;
      denominator ~/= divisor;
      if (prior.allocatedInventoryValue == null) {
        missingPriorValue = true;
      } else {
        priorValue += prior.allocatedInventoryValue!;
      }
    }
    if (numerator * saleScale > sold * denominator) {
      throw StateError('Return quantity exceeds the source sale line');
    }
    if (line.issuedInventoryValue == null || missingPriorValue) return null;
    final allocation = StockValuation.roundRatio(
      line.issuedInventoryValue! * numerator * saleScale, sold * denominator,
    ) - priorValue;
    if (allocation.isNegative) throw StateError('Invalid prior return allocation');
    return allocation;
  }

  Future<bool> _wasTrackedAtSale({required ReturnRecord record,
      required ReturnItemRecord item, required String saleId}) async {
    final line = await (_db.select(_db.saleItems)..where((s) =>
        s.id.equals(item.sourceInvoiceItemId!))).getSingle();
    if (line.issuedInventoryValue != null) return true;
    final movement = await (_db.select(_db.stockMovements)..where((m) =>
        m.merchantId.equals(record.merchantId) & m.branchId.equals(record.branchId) &
        m.referenceId.equals(saleId) & m.referenceType.isIn(['sale_invoice', 'sale']) &
        m.productId.equals(item.productId))..limit(1)).getSingleOrNull();
    return movement != null;
  }

  Future<void> _ensureCancellationAllowed(
    String merchantId,
    String branchId,
    String invoiceId,
    String partyId,
    ReturnType returnType,
  ) async {
    final isSale = returnType == ReturnType.saleReturn;
    final linkedRevision = await (_db.select(_db.invoiceRevisions)
          ..where((row) =>
              row.merchantId.equals(merchantId) &
              row.branchId.equals(branchId) &
              row.invoiceKind.equals(isSale ? 'sale' : 'purchase') &
              row.invoiceId.equals(invoiceId))
          ..limit(1))
        .getSingleOrNull();
    if (linkedRevision != null) {
      throw StateError(
        l10n(
          'لا يمكن إلغاء فاتورة لها تصحيح مسجّل',
          'Cannot cancel an invoice that has a recorded correction',
        ),
      );
    }
    await _ensureNoPurchasePriceCredit(
      merchantId,
      branchId,
      invoiceId,
      isSale: isSale,
    );
    final linkedReturn =
        await (_db.select(_db.returns)
              ..where(
                (r) =>
                    r.merchantId.equals(merchantId) &
                    r.branchId.equals(branchId) &
                    (r.sourceInvoiceId.equals(invoiceId) |
                        (isSale
                            ? r.exchangeInvoiceId.equals(invoiceId)
                            : const Constant(false))) &
                    r.returnType.equals(returnType.toDbString()),
              )
              ..limit(1))
            .getSingleOrNull();
    if (linkedReturn != null) {
      throw StateError(
        l10n(
          'لا يمكن إلغاء فاتورة مرتبطة بمرتجع أو استبدال',
          'Cannot cancel an invoice linked to a return or exchange',
        ),
      );
    }
    final partyType = isSale ? 'customer' : 'supplier';
    final allocated =
        await (_db.select(_db.paymentAllocations)
              ..where(
                (row) =>
                    row.merchantId.equals(merchantId) &
                    row.branchId.equals(branchId) &
                    row.invoiceId.equals(invoiceId) &
                    row.partyType.equals(partyType) &
                    row.partyId.equals(partyId),
              )
              ..limit(1))
            .getSingleOrNull();
    final legacyVoucher =
        await (_db.select(_db.partyTransactions)
              ..where(
                (row) =>
                    row.merchantId.equals(merchantId) &
                    row.branchId.equals(branchId) &
                    row.referenceId.equals(invoiceId) &
                    row.partyType.equals(partyType) &
                    row.partyId.equals(partyId) &
                    row.transactionType.isIn(
                      isSale
                          ? ['payment_collection', 'paymentCollection']
                          : ['payment_settlement', 'paymentSettlement'],
                    ),
              )
              ..limit(1))
            .getSingleOrNull();
    if (allocated != null || legacyVoucher != null) {
      throw StateError(
        l10n(
          'الفاتورة لها دفعة لاحقة. استخدم المرتجع أو التصحيح المرتبط.',
          'This invoice has a subsequent payment. Use a linked return or correction.',
        ),
      );
    }
  }

  Future<void> _ensureNoPurchasePriceCredit(
    String merchantId,
    String branchId,
    String invoiceId, {
    required bool isSale,
  }) async {
    final kind = isSale ? 'sale' : 'purchase';
    final movements = _db.stockMovements;
    final issues =
        await (_db.selectOnly(movements)
              ..addColumns([movements.id])
              ..where(
                movements.merchantId.equals(merchantId) &
                    movements.branchId.equals(branchId) &
                    movements.movementType.equals(kind) &
                    movements.referenceType.equals('${kind}_invoice') &
                    movements.referenceId.equals(invoiceId),
              ))
            .map((row) => row.read(movements.id)!)
            .get();
    if (issues.isEmpty) return;
    final issueIds = issues.toSet();
    final revisions = _db.invoiceRevisions;
    final snapshots =
        await (_db.selectOnly(revisions)
              ..addColumns([revisions.afterSnapshot])
              ..where(
                revisions.merchantId.equals(merchantId) &
                    revisions.branchId.equals(branchId) &
                    revisions.invoiceKind.equals('purchase') &
                    revisions.creditAmount.isNotNull(),
              ))
            .map(
              (row) => InvoiceRevisionSnapshot.decode(
                row.read(revisions.afterSnapshot)!,
              ),
            )
            .get();
    if (snapshots.any(
      (snapshot) =>
          (isSale
                  ? snapshot.purchaseStockIssueIds
                  : snapshot.purchasePoolMovementIds)
              .any(issueIds.contains),
    )) {
      throw StateError(
        l10n(
          'الفاتورة مرتبطة بتصحيح سعر شراء. استخدم المرتجع المرتبط.',
          'This invoice is linked to a purchase price correction. Use a linked return.',
        ),
      );
    }
  }

  Future<void> _reverseStockMovements({
    required String merchantId,
    required String branchId,
    required String invoiceId,
    required List<String> referenceTypes,
    required String cancellationType,
    required String notes,
    String? actorId,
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
      final change = stock.valueChange(delta, valueDelta:
          movement.inventoryValueDelta == null ? null : -movement.inventoryValueDelta!);
      await _writeStock(stock, change, merchantId, branchId, movement.productId);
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
              inventoryValueDelta: Value(change.valueDelta),
              referenceType: Value(cancellationType),
              referenceId: Value(invoiceId),
              createdByUserId: Value(actorId),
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
      sourceInvoiceItemId: entry.sourceInvoiceItemId,
      taxAmount: entry.lineTaxAmount == null ? null : Money(entry.lineTaxAmount!),
      quantity: Quantity(entry.quantity, scale: entry.quantityScale ?? 1000),
      unitCost: Money(entry.unitCost),
      unitPrice: Money(entry.unitPrice),
      totalAmount: Money(entry.totalAmount),
      condition: ReturnCondition.fromString(entry.condition),
    );
  }
}
