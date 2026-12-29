import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/branch_parties.dart';
import '../../../../core/database/invoice_revision_snapshot.dart';
import '../../../../core/database/money_account_ledger.dart';
import '../../../../core/database/invoice_price_revision.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/money.dart';
import '../../../../core/posting/posting_context.dart';
import '../../../../core/quantity/stock_valuation.dart';
import '../../../auth/data/services/local_posting_authorizer.dart';
import '../../../parties/data/services/payment_allocator.dart';
import '../../../parties/domain/models/party_transaction.dart';
import '../../domain/models/invoice_price_correction.dart';
import '../../domain/models/invoice_revision.dart';
import '../../domain/models/return_enums.dart';
import 'purchase_price_revaluation.dart';
import 'return_posting.dart';
import 'invoice_price_refund.dart';
import 'source_return_pricing_loader.dart';

typedef _PricePlan = ({
  _PriceSource source,
  InvoiceRevisionEntry? head,
  InvoiceRevisionSnapshot before,
  InvoicePriceRevisionChange change,
  InvoicePriceCorrectionQuote quote,
  PurchasePriceRevaluation? revaluation,
  InvoicePriceRefund? refund,
  int issuedOutstanding,
});

typedef _PriceSource = ({
  String invoiceNumber,
  String partyId,
  int partyBalance,
  InvoiceRevisionSnapshot snapshot,
});

class InvoicePriceCorrections {
  InvoicePriceCorrections(this._db, this._authority)
    : _posting = ReturnPosting(_db, _authority);

  final AppDatabase _db;
  final LocalPostingAuthorizer _authority;
  final ReturnPosting _posting;

  Future<InvoicePriceCorrectionQuote> preview(
    InvoiceRevisionTarget target,
    String itemId,
    Money unitPrice, {
    bool creditCustomerBalance = false,
    bool creditSupplierBalance = false,
    String? refundAccountId,
  }) async {
    _validateSettlementChoice(
      target,
      creditCustomerBalance,
      creditSupplierBalance,
      refundAccountId,
    );
    final sessionId = _authority.captureSession();
    return _db.transaction(() async {
      final context = await _authorizePreview(target, sessionId);
      final plan = await _plan(
        target,
        itemId,
        unitPrice,
        context,
        creditCustomerBalance: creditCustomerBalance,
        creditSupplierBalance: creditSupplierBalance,
        refundAccountId: refundAccountId,
      );
      _authority.verifyCurrentSession(context);
      return plan.quote;
    });
  }

  Future<InvoiceRevisionEntry> post(
    InvoicePriceCorrection correction, {
    String? approvalId,
  }) async {
    final sessionId = _authority.captureSession();
    final reason = correction.reason.trim();
    if (correction.id.trim().isEmpty ||
        reason.isEmpty ||
        reason.length > 300 ||
        correction.previewId.isEmpty) {
      throw ArgumentError(
        l10n(
          'أدخل سبب التصحيح وراجع مبلغ التخفيض قبل الحفظ',
          'Enter the correction reason and review the reduction amount before saving',
        ),
      );
    }
    final target = correction.target;
    final refundAccountId = correction.refundAccountId;
    _validateSettlementChoice(
      target,
      correction.creditCustomerBalance,
      correction.creditSupplierBalance,
      refundAccountId,
    );
    final purchase = target.kind == InvoiceKind.purchase;
    final kind = target.kind.name;
    final invoiceDescription = purchase
        ? l10n('فاتورة شراء', 'purchase invoice')
        : l10n('فاتورة بيع', 'sale invoice');
    final partyType = purchase ? PartyType.supplier : PartyType.customer;
    final direction = purchase
        ? TransactionDirection.debit
        : TransactionDirection.credit;
    final transactionId = 'invoice-revision/${correction.id}';
    return _db.transaction(() async {
      final previewContext = await _authorizePreview(target, sessionId);
      final existing =
          await (_history(target)..where(
                (row) => row.businessTransactionId.equals(transactionId),
              ))
              .getSingleOrNull();
      final plan = existing == null
          ? await _plan(
              target,
              correction.itemId,
              correction.unitPrice,
              previewContext,
              creditCustomerBalance: correction.creditCustomerBalance,
              creditSupplierBalance: correction.creditSupplierBalance,
              refundAccountId: refundAccountId,
            )
          : null;
      if (plan != null &&
          (plan.quote.previewId != correction.previewId ||
              plan.quote.previousRevisionId != correction.previousRevisionId)) {
        throw StateError(
          l10n(
            'تغيّرت الفاتورة أو دفعاتها. راجع مبلغ التخفيض مرة أخرى',
            'The invoice or its payments changed. Review the reduction amount again',
          ),
        );
      }
      final credit = plan?.change.credit ?? existing?.creditAmount;
      if (credit == null) {
        throw StateError(
          l10n(
            'رقم التصحيح مستخدم لعملية أخرى',
            'This correction ID is already used by another operation',
          ),
        );
      }
      final quotedAccountCredit = purchase
          ? plan?.quote.supplierBalanceCredit
          : plan?.quote.customerBalanceCredit;
      final storedAccountCredit = purchase
          ? existing?.supplierBalanceCreditAmount
          : existing?.customerBalanceCreditAmount;
      final accountCredit =
          quotedAccountCredit ??
          Money(
            storedAccountCredit ?? 0,
            currency: correction.unitPrice.currency,
          );
      final accountCreditMinor = accountCredit.isPositive
          ? accountCredit.minorUnits
          : null;
      final invoiceNumber = plan?.source.invoiceNumber ?? target.invoiceId;
      final refundAmount =
          plan?.quote.refundAmount ??
          Money(
            existing?.refundAmount ?? 0,
            currency: correction.unitPrice.currency,
          );
      final description = [
        l10n(
          'تخفيض سعر $invoiceDescription $invoiceNumber',
          'Price reduction on $invoiceDescription $invoiceNumber',
        ),
        if (plan != null && plan.quote.installmentAdjustments.isNotEmpty)
          l10n(
            'تعديل ${plan.quote.installmentAdjustments.length} من الأقساط المتبقية',
            'Adjusted ${plan.quote.installmentAdjustments.length} remaining installment(s)',
          ),
        if (plan?.quote.soldCostPriceCredit case final cost?
            when cost.isPositive)
          l10n(
            'تخفيض تكلفة البضاعة المباعة ${cost.formatted}',
            'COGS reduction ${cost.formatted}',
          ),
        if (accountCredit.isPositive)
          l10n(
            '${purchase ? 'رصيد على حساب المورد' : 'رصيد للعميل'} ${accountCredit.formatted}',
            '${purchase ? 'Supplier balance credit' : 'Customer balance credit'} ${accountCredit.formatted}',
          ),
        if (refundAmount.isPositive)
          l10n(
            '${purchase ? 'استرداد' : 'ردّ'} ${refundAmount.formatted} ${purchase ? 'إلى' : 'من'} ${plan?.refund?.account.name ?? refundAccountId}',
            '${purchase ? 'Refund received' : 'Refund paid'} ${refundAmount.formatted} ${purchase ? 'to' : 'from'} ${plan?.refund?.account.name ?? refundAccountId}',
          ),
      ].join(' · ');
      final request = PostingRequest(
        transactionId: transactionId,
        action: purchase ? purchasePriceCreditAction : salePriceCreditAction,
        payloadHash: ReturnPosting.hash([
          '$kind-price-credit-v1',
          target.merchantId,
          target.branchId,
          target.invoiceId,
          correction.itemId,
          correction.previousRevisionId,
          correction.previewId,
          correction.unitPrice.currency.code,
          correction.unitPrice.minorUnits,
          reason,
          if (correction.creditCustomerBalance) 'credit-customer-balance-v1',
          if (correction.creditSupplierBalance) 'credit-supplier-balance-v1',
          if (refundAccountId != null) ...[
            'refund-$kind-price-v1',
            refundAccountId,
          ],
        ]),
        approvalId: approvalId,
        merchantId: target.merchantId,
        branchId: target.branchId,
        sessionId: sessionId,
        returnTerms: ReturnApprovalTerms(
          documentRevision: correction.previewId,
          amountMinor: credit,
          currency: correction.unitPrice.currency.code,
          description: description,
        ),
      );
      InvoiceRevisionEntry? saved;
      await _posting.post(
        draft: request,
        accountIds: [?refundAccountId],
        apply: (context) async {
          if (plan == null) {
            throw StateError(
              l10n(
                'إيصال ترحيل التصحيح غير متاح',
                'Correction posting receipt is unavailable',
              ),
            );
          }
          final now = DateTime.now();
          final row = await _db
              .into(_db.invoiceRevisions)
              .insertReturning(
                InvoiceRevisionsCompanion.insert(
                  id: correction.id,
                  merchantId: context.merchantId,
                  branchId: context.branchId,
                  invoiceKind: kind,
                  invoiceId: target.invoiceId,
                  revisionNumber: (plan.head?.revisionNumber ?? 0) + 1,
                  previousRevisionId: Value(plan.head?.id),
                  beforeSnapshot: plan.before.encode(notes: plan.before.notes),
                  afterSnapshot: plan.change.after.encode(
                    notes: plan.before.notes,
                    purchaseStockIssueIds:
                        plan.revaluation?.stockIssueIds ?? const [],
                    purchaseRestockMovementId:
                        plan.revaluation?.restockMovementId,
                    purchasePoolMovementIds:
                        plan.revaluation?.poolMovementIds ?? const [],
                  ),
                  reason: reason,
                  actorId: context.actorId,
                  deviceId: context.deviceId,
                  approvalId: Value(approvalId),
                  creditAmount: Value(credit),
                  taxCreditAmount: Value(plan.change.taxCredit),
                  customerBalanceCreditAmount: Value(
                    purchase ? null : accountCreditMinor,
                  ),
                  supplierBalanceCreditAmount: Value(
                    purchase ? accountCreditMinor : null,
                  ),
                  refundAmount: Value(
                    refundAmount.isPositive ? refundAmount.minorUnits : null,
                  ),
                  createdAt: now,
                  businessTransactionId: transactionId,
                ),
              );
          final ledger = await _db
              .into(_db.partyTransactions)
              .insertReturning(
                PartyTransactionsCompanion.insert(
                  id: transactionId,
                  merchantId: context.merchantId,
                  branchId: context.branchId,
                  partyType: partyType.toDbString(),
                  partyId: plan.source.partyId,
                  transactionType: PartyTransactionType.adjustment.toDbString(),
                  direction: direction.toDbString(),
                  amount: credit,
                  referenceId: Value(row.id),
                  notes: Value(
                    l10n(
                      'تصحيح سعر $invoiceDescription ${plan.source.invoiceNumber}',
                      'Price correction on $invoiceDescription ${plan.source.invoiceNumber}',
                    ),
                  ),
                  createdAt: Value(now),
                ),
              );
          final balance = MoneyAccountLedger.checkedMinorUnits(
            BigInt.from(plan.source.partyBalance) -
                BigInt.from(credit - refundAmount.minorUnits),
          );
          if (purchase) {
            await (_db.update(
                  _db.suppliers,
                )..where((supplier) => supplier.id.equals(plan.source.partyId)))
                .write(
                  SuppliersCompanion(
                    currentBalance: Value(balance),
                    updatedAt: Value(now),
                  ),
                );
          } else {
            await (_db.update(
                  _db.customers,
                )..where((customer) => customer.id.equals(plan.source.partyId)))
                .write(
                  CustomersCompanion(
                    currentBalance: Value(balance),
                    updatedAt: Value(now),
                  ),
                );
          }
          final allocationChanges =
              accountCredit.isPositive || refundAmount.isPositive
              ? await PaymentAllocator(_db).releaseExcess(
                  (
                    merchantId: context.merchantId,
                    branchId: context.branchId,
                    partyType: partyType,
                    partyId: plan.source.partyId,
                  ),
                  target.invoiceId,
                  originalOutstanding: plan.issuedOutstanding,
                  effectiveAt: now,
                  refundRevisionId: refundAmount.isPositive ? row.id : null,
                )
              : const <PaymentAllocationEntry>[];
          if (allocationChanges.isNotEmpty) {
            final released = allocationChanges.fold(
              BigInt.zero,
              (sum, entry) => sum - BigInt.from(entry.signedAmount),
            );
            if (released >
                BigInt.from((accountCredit + refundAmount).minorUnits)) {
              throw StateError(
                l10n(
                  'التخصيصات المحررة تتجاوز فرق السعر المسدّد',
                  'Released allocations exceed the paid price difference',
                ),
              );
            }
          }
          final revaluation = await plan.revaluation?.post(_db, row, now);
          final refund = await plan.refund?.post(
            _db,
            context,
            row,
            partyId: plan.source.partyId,
            effectiveAt: now,
          );
          saved = row;
          return PostingCommit(
            effectiveAt: now,
            effects: {
              'invoice_revision': row.toJson(),
              'party_credit': ledger.toJson(),
              if (plan.quote.installmentAdjustments.isNotEmpty)
                'installment_adjustments': [
                  for (final adjustment in plan.quote.installmentAdjustments)
                    {
                      'installmentId': adjustment.installmentId,
                      'dueDate': adjustment.dueDate.toIso8601String(),
                      'previousOutstanding':
                          adjustment.previousOutstanding.minorUnits,
                      'remainingAfter': adjustment.remainingAfter.minorUnits,
                    },
                ],
              if (allocationChanges.isNotEmpty)
                'payment_allocations': [
                  for (final entry in allocationChanges) entry.toJson(),
                ],
              'stock_revaluation': ?revaluation,
              'refund': ?refund,
            },
          );
        },
      );
      return saved ?? existing!;
    });
  }

  void _validateSettlementChoice(
    InvoiceRevisionTarget target,
    bool customerCredit,
    bool supplierCredit,
    String? refundAccountId,
  ) {
    if ((target.kind == InvoiceKind.purchase && customerCredit) ||
        (target.kind == InvoiceKind.sale && supplierCredit)) {
      throw ArgumentError(
        l10n(
          'طريقة تسوية فرق السعر لا تناسب نوع الفاتورة',
          'Price difference settlement method does not match the invoice type',
        ),
      );
    }
    if (refundAccountId != null &&
        (customerCredit || supplierCredit || refundAccountId.trim().isEmpty)) {
      throw ArgumentError(
        l10n(
          'اختر طريقة واحدة لتسوية فرق السعر وحدد حساب الرد',
          'Choose one method to settle the price difference and specify the refund account',
        ),
      );
    }
  }

  Future<PostingContext> _authorizePreview(
    InvoiceRevisionTarget target,
    String sessionId,
  ) {
    if (target.invoiceId.trim().isEmpty) {
      throw StateError(
        l10n('اختر فاتورة للتصحيح', 'Select an invoice to correct'),
      );
    }
    return _authority.authorizeInvoicePricePreview(
      merchantId: target.merchantId,
      branchId: target.branchId,
      sessionId: sessionId,
      purchase: target.kind == InvoiceKind.purchase,
    );
  }

  SimpleSelectStatement<$InvoiceRevisionsTable, InvoiceRevisionEntry> _history(
    InvoiceRevisionTarget target,
  ) => _db.select(_db.invoiceRevisions)
    ..where(
      (row) =>
          row.invoiceKind.equals(target.kind.name) &
          row.invoiceId.equals(target.invoiceId) &
          row.merchantId.equals(target.merchantId) &
          row.branchId.equals(target.branchId),
    );

  Future<_PricePlan> _plan(
    InvoiceRevisionTarget target,
    String itemId,
    Money unitPrice,
    PostingContext context, {
    required bool creditCustomerBalance,
    required bool creditSupplierBalance,
    String? refundAccountId,
  }) async {
    final purchase = target.kind == InvoiceKind.purchase;
    final type = purchase ? ReturnType.purchaseReturn : ReturnType.saleReturn;
    final partyType = purchase ? PartyType.supplier : PartyType.customer;
    final head =
        await (_history(target)
              ..orderBy([(row) => OrderingTerm.desc(row.revisionNumber)])
              ..limit(1))
            .getSingleOrNull();
    final source = await _loadSource(target, head);
    final linked =
        await (_db.select(_db.returns)
              ..where(
                (row) =>
                    row.merchantId.equals(target.merchantId) &
                    row.branchId.equals(target.branchId) &
                    row.returnType.equals(type.toDbString()) &
                    (row.sourceInvoiceId.equals(target.invoiceId) |
                        row.exchangeInvoiceId.equals(target.invoiceId)),
              )
              ..limit(1))
            .getSingleOrNull();
    if (linked != null) {
      throw StateError(
        l10n(
          'راجع المرتجعات المرتبطة قبل تصحيح سعر الفاتورة',
          'Review linked returns before correcting the invoice price',
        ),
      );
    }
    final allocator = PaymentAllocator(_db);
    final scope = (
      merchantId: target.merchantId,
      branchId: target.branchId,
      partyType: partyType,
      partyId: source.partyId,
    );
    final debt = await allocator.invoiceDebtForCorrection(
      scope,
      target.invoiceId,
    );
    if (unitPrice.currency != debt.outstanding.currency) {
      throw StateError(
        l10n(
          'لا يوجد متبقٍ مؤكد بنفس العملة لتخفيضه',
          'No confirmed remaining balance in the same currency to reduce',
        ),
      );
    }
    await SourceReturnPricingLoader(_db).load(
      merchantId: target.merchantId,
      branchId: target.branchId,
      invoiceId: target.invoiceId,
      type: type,
    );
    final before = source.snapshot;
    final change = lowerInvoiceLinePrice(
      before,
      itemId,
      unitPrice.minorUnits,
      purchase: purchase,
    );
    final credit = Money(change.credit, currency: unitPrice.currency);
    final debtCredit = credit > debt.outstanding ? debt.outstanding : credit;
    final schedule = await allocator.previewSchedulePriceCredit(
      scope,
      target.invoiceId,
      outstanding: debt.outstanding,
      reduction: debtCredit,
      issuedOutstanding: debt.issuedOutstanding,
    );
    final excess = (credit - debt.outstanding).clampAtZero();
    final zero = Money.zero(currency: unitPrice.currency);
    final balanceCredit = creditCustomerBalance || creditSupplierBalance
        ? excess
        : zero;
    List<Object?>? paymentEvidence;
    if (excess.isPositive) {
      if (!balanceCredit.isPositive && refundAccountId == null) {
        throw StateError(
          purchase
              ? l10n(
                  'التخفيض يتجاوز المتبقي. اختر إضافة الفرق إلى حساب المورد أو استرداده.',
                  'Reduction exceeds the remaining balance. Choose to credit the supplier account or refund it.',
                )
              : l10n(
                  'التخفيض يتجاوز المتبقي. اختر إضافة الفرق إلى حساب العميل أو ردّه.',
                  'Reduction exceeds the remaining balance. Choose to credit the customer account or refund it.',
                ),
        );
      }
      final payments = await _verifyIssuedPayments(
        target,
        issuedPaid: debt.issuedPaid,
        issuedOutstanding: debt.issuedOutstanding,
        issuedTotal: debt.issuedTotal,
      );
      paymentEvidence = [
        payments,
        await _posting.sourceHistory(
          target.merchantId,
          target.branchId,
          target.invoiceId,
          supplier: purchase,
        ),
      ];
    }
    InvoicePriceRefund? refund;
    if (refundAccountId != null) {
      if (!excess.isPositive) {
        throw StateError(
          l10n(
            'التخفيض يغطيه المتبقي. اختر تسوية المبلغ المتبقي فقط.',
            'The remaining balance covers the reduction. Choose remaining balance settlement only.',
          ),
        );
      }
      refund = await InvoicePriceRefund.prepare(
        _db,
        context,
        invoiceId: target.invoiceId,
        partyId: source.partyId,
        partyType: partyType,
        accountId: refundAccountId,
        amount: excess,
      );
    }
    final revaluation = purchase
        ? await PurchasePriceRevaluation.prepare(
            _db,
            target: target,
            itemId: itemId,
            originalNet: change.originalNet,
            netCredit: change.netCredit,
            priorCredits: await (_history(
              target,
            )..where((row) => row.creditAmount.isNotNull())).get(),
          )
        : null;
    final soldCostCredit = revaluation == null
        ? null
        : Money(
            StockValuation.toMinorUnits(revaluation.soldCostCredit),
            currency: unitPrice.currency,
          );
    final netCredit = Money(change.netCredit, currency: unitPrice.currency);
    final quote = InvoicePriceCorrectionQuote(
      previousRevisionId: head?.id,
      previewId: ReturnPosting.hash([
        '${target.kind.name}-price-preview-v1',
        target.merchantId,
        target.branchId,
        target.invoiceId,
        itemId,
        head?.id,
        unitPrice.currency.code,
        unitPrice.minorUnits,
        debt.outstanding.minorUnits,
        before.encode(notes: before.notes),
        change.netCredit,
        change.taxCredit,
        if (revaluation != null) revaluation.evidence,
        if (schedule != null) ...[
          'scheduled-price-credit-v1',
          schedule.evidence,
        ],
        if (creditCustomerBalance) ...[
          'credit-customer-balance-v1',
          balanceCredit.minorUnits,
          paymentEvidence,
        ],
        if (creditSupplierBalance) ...[
          'credit-supplier-balance-v1',
          balanceCredit.minorUnits,
          paymentEvidence,
        ],
        if (refund != null) ...[
          'refund-${target.kind.name}-price-v1',
          refund.evidence,
          excess.minorUnits,
          paymentEvidence,
        ],
      ]),
      originalUnitPrice: Money(
        change.originalUnitPrice,
        currency: unitPrice.currency,
      ),
      newUnitPrice: unitPrice,
      netCredit: netCredit,
      taxCredit: Money(change.taxCredit, currency: unitPrice.currency),
      creditAmount: credit,
      remainingAfter: debt.outstanding - debtCredit,
      customerBalanceCredit: purchase ? zero : balanceCredit,
      supplierBalanceCredit: purchase ? balanceCredit : zero,
      refundAmount: refund?.amount ?? zero,
      refundAccountName: refund?.account.name,
      inventoryPriceCredit: soldCostCredit == null
          ? null
          : netCredit - soldCostCredit,
      soldCostPriceCredit: soldCostCredit,
      installmentAdjustments: List.unmodifiable(
        schedule?.adjustments ?? const [],
      ),
    );
    return (
      source: source,
      head: head,
      before: before,
      change: change,
      quote: quote,
      revaluation: revaluation,
      refund: refund,
      issuedOutstanding: debt.issuedOutstanding,
    );
  }

  Future<List<Map<String, Object?>>> _verifyIssuedPayments(
    InvoiceRevisionTarget target, {
    required int issuedPaid,
    required int issuedOutstanding,
    required int issuedTotal,
  }) async {
    final payments = switch (target.kind) {
      InvoiceKind.sale => [
        for (final row
            in await (_db.select(_db.payments)
                  ..where((row) => row.saleId.equals(target.invoiceId))
                  ..orderBy([(row) => OrderingTerm.asc(row.id)]))
                .get())
          row.toJson(),
      ],
      InvoiceKind.purchase => [
        for (final row
            in await (_db.select(_db.purchasePayments)
                  ..where((row) => row.purchaseId.equals(target.invoiceId))
                  ..orderBy([(row) => OrderingTerm.asc(row.id)]))
                .get())
          row.toJson(),
      ],
    };
    var paid = BigInt.zero;
    for (final payment in payments) {
      final amount = payment['amount'];
      if (payment['merchantId'] != target.merchantId ||
          payment['branchId'] != target.branchId ||
          amount is! int ||
          amount <= 0) {
        throw StateError(
          l10n(
            'حركات دفع الفاتورة تحتاج مراجعة قبل إضافة الرصيد',
            'Invoice payment movements need review before adding credit',
          ),
        );
      }
      paid += BigInt.from(amount);
    }
    if (paid != BigInt.from(issuedPaid) ||
        paid + BigInt.from(issuedOutstanding) != BigInt.from(issuedTotal)) {
      throw StateError(
        l10n(
          'المدفوعات عند إصدار الفاتورة لا تطابق المبلغ المسجّل',
          'Payments recorded when the invoice was issued do not match the stored amount',
        ),
      );
    }
    return payments;
  }

  Future<_PriceSource> _loadSource(
    InvoiceRevisionTarget target,
    InvoiceRevisionEntry? head,
  ) async {
    String? currentNotes(String? original) => head == null
        ? original
        : InvoiceRevisionSnapshot.decode(head.afterSnapshot).notes;
    final parties = BranchParties(_db);
    switch (target.kind) {
      case InvoiceKind.sale:
        final sale =
            await (_db.select(_db.sales)..where(
                  (row) =>
                      row.id.equals(target.invoiceId) &
                      row.merchantId.equals(target.merchantId) &
                      row.branchId.equals(target.branchId) &
                      row.status.equals('completed'),
                ))
                .getSingleOrNull();
        if (sale == null) {
          throw StateError(
            l10n(
              'فاتورة البيع غير متاحة للتصحيح المالي',
              'Sale invoice is not available for financial correction',
            ),
          );
        }
        final customer = await parties.customer(
          sale.merchantId,
          sale.branchId,
          sale.customerId,
        );
        if (customer.isWalkIn) {
          throw StateError(
            l10n(
              'تصحيح السعر الآجل يحتاج عميلًا مسجّلًا',
              'Credit price correction requires a registered customer',
            ),
          );
        }
        final effective = await loadEffectiveSalePrices(_db, sale);
        return (
          invoiceNumber: sale.invoiceNumber,
          partyId: customer.id,
          partyBalance: customer.currentBalance,
          snapshot: snapshotSale(
            effective.sale,
            effective.items,
            notes: currentNotes(sale.notes),
          ),
        );
      case InvoiceKind.purchase:
        final purchase =
            await (_db.select(_db.purchases)..where(
                  (row) =>
                      row.id.equals(target.invoiceId) &
                      row.merchantId.equals(target.merchantId) &
                      row.branchId.equals(target.branchId) &
                      row.status.equals('received'),
                ))
                .getSingleOrNull();
        if (purchase == null) {
          throw StateError(
            l10n(
              'فاتورة الشراء غير متاحة للتصحيح المالي',
              'Purchase invoice is not available for financial correction',
            ),
          );
        }
        final supplier = await parties.supplier(
          purchase.merchantId,
          purchase.branchId,
          purchase.supplierId,
        );
        final effective = await loadEffectivePurchasePrices(_db, purchase);
        return (
          invoiceNumber: purchase.invoiceNumber,
          partyId: supplier.id,
          partyBalance: supplier.currentBalance,
          snapshot: snapshotPurchase(
            effective.purchase,
            effective.items,
            notes: currentNotes(purchase.notes),
          ),
        );
    }
  }
}
