import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/branch_parties.dart';
import '../../../../core/database/invoice_revision_snapshot.dart';
import '../../../../core/database/money_account_ledger.dart';
import '../../../../core/database/sale_price_revision.dart';
import '../../../../core/money/money.dart';
import '../../../../core/posting/posting_context.dart';
import '../../../auth/data/services/local_posting_authorizer.dart';
import '../../../parties/data/services/payment_allocator.dart';
import '../../../parties/domain/models/party_transaction.dart';
import '../../domain/models/invoice_revision.dart';
import '../../domain/models/return_enums.dart';
import '../../domain/models/sale_price_correction.dart';
import 'return_posting.dart';
import 'source_return_pricing_loader.dart';

typedef _PricePlan = ({
  SaleEntry sale,
  CustomerEntry customer,
  InvoiceRevisionEntry? head,
  InvoiceRevisionSnapshot before,
  SalePriceRevisionChange change,
  SalePriceCorrectionQuote quote,
});

class SalePriceCorrections {
  SalePriceCorrections(this._db, this._authority)
    : _posting = ReturnPosting(_db, _authority);

  final AppDatabase _db;
  final LocalPostingAuthorizer _authority;
  final ReturnPosting _posting;

  Future<SalePriceCorrectionQuote> preview(
    InvoiceRevisionTarget target,
    String itemId,
    Money unitPrice,
  ) async {
    final sessionId = _authority.captureSession();
    return _db.transaction(() async {
      final context = await _authorizePreview(target, sessionId);
      final plan = await _plan(target, itemId, unitPrice);
      _authority.verifyCurrentSession(context);
      return plan.quote;
    });
  }

  Future<InvoiceRevisionEntry> post(
    SalePriceCorrection correction, {
    String? approvalId,
  }) async {
    final sessionId = _authority.captureSession();
    final reason = correction.reason.trim();
    if (correction.id.trim().isEmpty ||
        reason.isEmpty ||
        reason.length > 300 ||
        correction.previewId.isEmpty) {
      throw ArgumentError('أدخل سبب التصحيح وراجع مبلغ التخفيض قبل الحفظ');
    }
    final target = correction.target;
    final transactionId = 'invoice-revision/${correction.id}';
    return _db.transaction(() async {
      await _authorizePreview(target, sessionId);
      final existing =
          await (_history(target)..where(
                (row) => row.businessTransactionId.equals(transactionId),
              ))
              .getSingleOrNull();
      final plan = existing == null
          ? await _plan(target, correction.itemId, correction.unitPrice)
          : null;
      if (plan != null &&
          (plan.quote.previewId != correction.previewId ||
              plan.quote.previousRevisionId != correction.previousRevisionId)) {
        throw StateError(
          'تغيّرت الفاتورة أو دفعاتها. راجع مبلغ التخفيض مرة أخرى',
        );
      }
      final credit = plan?.change.credit ?? existing?.creditAmount;
      if (credit == null) throw StateError('رقم التصحيح مستخدم لعملية أخرى');
      final request = PostingRequest(
        transactionId: transactionId,
        action: salePriceCreditAction,
        payloadHash: ReturnPosting.hash([
          'sale-price-credit-v1',
          target.merchantId,
          target.branchId,
          target.invoiceId,
          correction.itemId,
          correction.previousRevisionId,
          correction.previewId,
          correction.unitPrice.currency.code,
          correction.unitPrice.minorUnits,
          reason,
        ]),
        approvalId: approvalId,
        merchantId: target.merchantId,
        branchId: target.branchId,
        sessionId: sessionId,
        returnTerms: ReturnApprovalTerms(
          documentRevision: correction.previewId,
          amountMinor: credit,
          currency: correction.unitPrice.currency.code,
          description:
              'تخفيض سعر فاتورة بيع ${plan?.sale.invoiceNumber ?? target.invoiceId}',
        ),
      );
      InvoiceRevisionEntry? saved;
      await _posting.post(
        draft: request,
        accountIds: const [],
        apply: (context) async {
          if (plan == null) throw StateError('إيصال ترحيل التصحيح غير متاح');
          final now = DateTime.now();
          final row = await _db
              .into(_db.invoiceRevisions)
              .insertReturning(
                InvoiceRevisionsCompanion.insert(
                  id: correction.id,
                  merchantId: context.merchantId,
                  branchId: context.branchId,
                  invoiceKind: InvoiceKind.sale.name,
                  invoiceId: target.invoiceId,
                  revisionNumber: (plan.head?.revisionNumber ?? 0) + 1,
                  previousRevisionId: Value(plan.head?.id),
                  beforeSnapshot: plan.before.encode(notes: plan.before.notes),
                  afterSnapshot: plan.change.after.encode(
                    notes: plan.before.notes,
                  ),
                  reason: reason,
                  actorId: context.actorId,
                  deviceId: context.deviceId,
                  approvalId: Value(approvalId),
                  creditAmount: Value(credit),
                  taxCreditAmount: Value(plan.change.taxCredit),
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
                  partyType: PartyType.customer.toDbString(),
                  partyId: plan.customer.id,
                  transactionType: PartyTransactionType.adjustment.toDbString(),
                  direction: TransactionDirection.credit.toDbString(),
                  amount: credit,
                  referenceId: Value(row.id),
                  notes: Value(
                    'تصحيح سعر فاتورة بيع ${plan.sale.invoiceNumber}',
                  ),
                  createdAt: Value(now),
                ),
              );
          final balance = MoneyAccountLedger.checkedMinorUnits(
            BigInt.from(plan.customer.currentBalance) - BigInt.from(credit),
          );
          await (_db.update(
            _db.customers,
          )..where((customer) => customer.id.equals(plan.customer.id))).write(
            CustomersCompanion(
              currentBalance: Value(balance),
              updatedAt: Value(now),
            ),
          );
          saved = row;
          return PostingCommit(
            effectiveAt: now,
            effects: {
              'invoice_revision': row.toJson(),
              'party_credit': ledger.toJson(),
            },
          );
        },
      );
      return saved ?? existing!;
    });
  }

  Future<PostingContext> _authorizePreview(
    InvoiceRevisionTarget target,
    String sessionId,
  ) {
    if (target.kind != InvoiceKind.sale || target.invoiceId.trim().isEmpty) {
      throw StateError('اختر فاتورة بيع للتصحيح');
    }
    return _authority.authorizeSalePricePreview(
      merchantId: target.merchantId,
      branchId: target.branchId,
      sessionId: sessionId,
    );
  }

  SimpleSelectStatement<$InvoiceRevisionsTable, InvoiceRevisionEntry> _history(
    InvoiceRevisionTarget target,
  ) => _db.select(_db.invoiceRevisions)
    ..where(
      (row) =>
          row.invoiceKind.equals('sale') &
          row.invoiceId.equals(target.invoiceId) &
          row.merchantId.equals(target.merchantId) &
          row.branchId.equals(target.branchId),
    );

  Future<_PricePlan> _plan(
    InvoiceRevisionTarget target,
    String itemId,
    Money unitPrice,
  ) async {
    final sale =
        await (_db.select(_db.sales)..where(
              (row) =>
                  row.id.equals(target.invoiceId) &
                  row.merchantId.equals(target.merchantId) &
                  row.branchId.equals(target.branchId) &
                  row.status.equals('completed'),
            ))
            .getSingleOrNull();
    if (sale == null) throw StateError('فاتورة البيع غير متاحة للتصحيح المالي');
    final customer = await BranchParties(_db)
        .customer(sale.merchantId, sale.branchId, sale.customerId);
    if (customer.isWalkIn) {
      throw StateError('تصحيح السعر الآجل يحتاج عميلًا مسجّلًا');
    }
    final linked =
        await (_db.select(_db.returns)
              ..where(
                (row) =>
                    row.merchantId.equals(sale.merchantId) &
                    row.branchId.equals(sale.branchId) &
                    row.returnType.equals('sale_return') &
                    (row.sourceInvoiceId.equals(sale.id) |
                        row.exchangeInvoiceId.equals(sale.id)),
              )
              ..limit(1))
            .getSingleOrNull();
    if (linked != null) {
      throw StateError('راجع المرتجعات المرتبطة قبل تصحيح سعر الفاتورة');
    }
    final schedule =
        await (_db.select(_db.paymentSchedules)
              ..where(
                (row) =>
                    row.merchantId.equals(sale.merchantId) &
                    row.branchId.equals(sale.branchId) &
                    row.partyType.equals('customer') &
                    row.invoiceId.equals(sale.id),
              )
              ..limit(1))
            .getSingleOrNull();
    if (schedule != null) {
      throw StateError(
        'فاتورة الأقساط تحتاج مراجعة جدول السداد قبل تصحيح السعر',
      );
    }

    final allocator = PaymentAllocator(_db);
    final targets = await allocator.targets((
      merchantId: sale.merchantId,
      branchId: sale.branchId,
      partyType: PartyType.customer,
      partyId: customer.id,
    ));
    final debt = targets
        .where((target) => target.invoiceId == sale.id)
        .singleOrNull;
    if (debt == null ||
        debt.needsReview ||
        unitPrice.currency != debt.outstanding.currency) {
      throw StateError('لا يوجد متبقٍ مؤكد بنفس العملة لتخفيضه');
    }
    await SourceReturnPricingLoader(_db).load(
      merchantId: sale.merchantId,
      branchId: sale.branchId,
      invoiceId: sale.id,
      type: ReturnType.saleReturn,
    );
    final head =
        await (_history(target)
              ..orderBy([(row) => OrderingTerm.desc(row.revisionNumber)])
              ..limit(1))
            .getSingleOrNull();
    final effective = await loadEffectiveSalePrices(_db, sale);
    final notes = head == null
        ? sale.notes
        : InvoiceRevisionSnapshot.decode(head.afterSnapshot).notes;
    final before = snapshotSale(effective.sale, effective.items, notes: notes);
    final change = lowerSaleLinePrice(before, itemId, unitPrice.minorUnits);
    final credit = Money(change.credit, currency: unitPrice.currency);
    if (credit > debt.outstanding) {
      throw StateError('التخفيض يتجاوز المبلغ المتبقي على الفاتورة');
    }
    final quote = SalePriceCorrectionQuote(
      previousRevisionId: head?.id,
      previewId: ReturnPosting.hash([
        'sale-price-preview-v1',
        sale.merchantId,
        sale.branchId,
        sale.id,
        itemId,
        head?.id,
        unitPrice.currency.code,
        unitPrice.minorUnits,
        debt.outstanding.minorUnits,
        before.encode(notes: notes),
        change.netCredit,
        change.taxCredit,
      ]),
      originalUnitPrice: Money(
        change.originalUnitPrice,
        currency: unitPrice.currency,
      ),
      newUnitPrice: unitPrice,
      netCredit: Money(change.netCredit, currency: unitPrice.currency),
      taxCredit: Money(change.taxCredit, currency: unitPrice.currency),
      creditAmount: credit,
      remainingAfter: debt.outstanding - credit,
    );
    return (
      sale: sale,
      customer: customer,
      head: head,
      before: before,
      change: change,
      quote: quote,
    );
  }
}
