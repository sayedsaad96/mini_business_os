import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/branch_parties.dart';
import '../../../../core/database/invoice_price_revision.dart';
import '../../../../core/database/money_account_ledger.dart';
import '../../../../core/l10n/app_locale_state.dart';
import '../../../../core/money/currency.dart';
import '../../../../core/money/money.dart';
import '../../../../core/time/business_time_zone.dart';
import '../../domain/models/party_transaction.dart';
import '../../domain/models/payment_allocation.dart';
import '../../domain/models/payment_cheque.dart';

typedef PaymentScope = ({
  String merchantId,
  String branchId,
  PartyType partyType,
  String partyId,
});

typedef OutstandingInstallment = ({DateTime dueDate, int minorUnits});

class InvoiceSettlement {
  final BigInt allocated;
  final BigInt credited;
  final BigInt priceCredit;
  final BigInt taxCredit;
  final BigInt customerBalanceCredit;
  final BigInt supplierBalanceCredit;
  final BigInt priceRefund;

  InvoiceSettlement({
    required this.allocated,
    required this.credited,
    BigInt? priceCredit,
    BigInt? taxCredit,
    BigInt? customerBalanceCredit,
    BigInt? supplierBalanceCredit,
    BigInt? priceRefund,
  }) : priceCredit = priceCredit ?? BigInt.zero,
       taxCredit = taxCredit ?? BigInt.zero,
       customerBalanceCredit = customerBalanceCredit ?? BigInt.zero,
       supplierBalanceCredit = supplierBalanceCredit ?? BigInt.zero,
       priceRefund = priceRefund ?? BigInt.zero;

  int outstanding(int original) {
    final remaining = BigInt.from(original) - allocated - credited;
    return remaining.isNegative
        ? 0
        : MoneyAccountLedger.checkedMinorUnits(remaining);
  }

  int paid(int original) =>
      MoneyAccountLedger.checkedMinorUnits(BigInt.from(original) + allocated);
}

class PaymentAllocator {
  PaymentAllocator(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();
  static const _chequeReversalPrefix = 'cheque-reversal/';

  static String newChequeReversalId() => '$_chequeReversalPrefix${_uuid.v4()}';

  String _scheduledChequeCompensationId(
    String reversalPaymentId,
    String scheduleId,
    String allocationId,
  ) => '$reversalPaymentId/$scheduleId/$allocationId';

  Future<Currency> currencyFor(String merchantId) async =>
      await findCurrency(merchantId) ??
      (throw StateError(l10n('عملة النشاط غير متاحة للتخصيص', 'Business currency is not available for allocation')));

  Future<Currency?> findCurrency(String merchantId) async {
    final merchant = await (_db.select(
      _db.merchants,
    )..where((m) => m.id.equals(merchantId))).getSingleOrNull();
    return switch (merchant?.currency) {
      'EGP' => Currency.egp,
      'USD' => Currency.usd,
      'SAR' => Currency.sar,
      null => null,
      _ => throw StateError(l10n('عملة النشاط غير متاحة للتخصيص', 'Business currency is not available for allocation')),
    };
  }

  Future<void> _requireParty(PaymentScope scope) async {
    final parties = BranchParties(_db);
    if (scope.partyType == PartyType.customer) {
      final customer = await parties.customer(
        scope.merchantId,
        scope.branchId,
        scope.partyId,
      );
      if (customer.isWalkIn) {
        throw StateError(l10n('العميل النقدي العام لا يقبل تخصيص دفعات', 'Walk-in cash customer does not accept payment allocations'));
      }
    } else {
      await parties.supplier(scope.merchantId, scope.branchId, scope.partyId);
    }
  }

  Future<List<PaymentTarget>> targets(PaymentScope scope) =>
      _db.transaction(() async {
        await _requireParty(scope);
        final currency = await currencyFor(scope.merchantId);
        final targets = await _targets(scope, currency, includeReview: true);
        if (!targets.any((target) => target.installmentId != null)) {
          return targets;
        }
        final zone = await _branchTimeZone(scope);
        return [
          for (final target in targets)
            if (target.installmentId == null)
              target
            else
              PaymentTarget(
                invoiceId: target.invoiceId,
                invoiceNumber: target.invoiceNumber,
                installmentId: target.installmentId,
                dueDate: BusinessTimeZone.localTime(target.dueDate, zone),
                outstanding: target.outstanding,
                needsReview: target.needsReview,
                isReopenedBalance: target.isReopenedBalance,
              ),
        ];
      });

  Future<String> _branchTimeZone(PaymentScope scope) async {
    final branch = await (_db.select(_db.branches)..where(
      (row) => row.id.equals(scope.branchId) & row.merchantId.equals(scope.merchantId),
    )).getSingle();
    return branch.businessTimeZone;
  }

  /// Projects dated customer debt without the fallback date used for payment ordering.
  Future<Map<String, List<OutstandingInstallment>>>
  customerInstallmentsForAging({
    required String merchantId,
    required String? branchId,
    required Currency currency,
  }) async {
    const kind = _InvoiceKind(PartyType.customer);
    final rows = await _db
        .customSelect(
          '''
      SELECT s.id AS invoice_id, s.customer_id, s.remaining_amount,
        item.id AS item_id, item.schedule_id, item.due_date, item.amount,
        a.signed_amount
      FROM payment_schedules schedule
      JOIN payment_schedule_items item ON item.schedule_id = schedule.id
      JOIN sales s ON s.id = schedule.invoice_id AND s.merchant_id = schedule.merchant_id
        AND s.branch_id = schedule.branch_id AND s.customer_id = schedule.party_id
      JOIN customers c ON c.id = s.customer_id AND c.merchant_id = s.merchant_id
        AND c.branch_id = s.branch_id AND c.current_balance > 0 AND c.is_walk_in = 0
      LEFT JOIN payment_allocations a ON a.installment_id = item.id
        AND a.invoice_id = s.id AND a.merchant_id = s.merchant_id AND a.branch_id = s.branch_id
        AND a.party_type = schedule.party_type AND a.party_id = s.customer_id
        AND a.currency = schedule.currency
      WHERE schedule.merchant_id = ? AND schedule.party_type = 'customer'
        AND schedule.currency = ? AND s.remaining_amount > 0
        AND s.status IN ('${kind.openStatus}', 'partially_returned')
        AND c.id <> 'cust-general-cash'
        ${branchId == null ? '' : 'AND schedule.branch_id = ?'}
        AND NOT EXISTS (
          SELECT 1 FROM party_transactions p
          WHERE p.merchant_id = s.merchant_id AND p.branch_id = s.branch_id
            AND p.party_id = s.customer_id AND p.party_type = 'customer'
            AND p.transaction_type IN (?, ?) AND p.direction = 'credit'
            AND p.amount > 0 AND p.payment_request_hash IS NULL
            AND p.created_at >= s.created_at
        )
      ORDER BY item.due_date, item.id
      ''',
          variables: [
            Variable(merchantId),
            Variable(currency.code),
            if (branchId != null) Variable(branchId),
            ...kind.voucherNames.map(Variable.new),
          ],
          readsFrom: {
            _db.paymentSchedules,
            _db.paymentScheduleItems,
            _db.sales,
            _db.customers,
            _db.paymentAllocations,
            _db.partyTransactions,
          },
        )
        .get();
    final invoices =
        <
          String,
          ({
            String customerId,
            int issuedDebt,
            List<PaymentScheduleItemEntry> installments,
          })
        >{};
    final allocated = <String, BigInt>{};
    final listed = <String>{};
    for (final row in rows) {
      final invoice = invoices.putIfAbsent(
        row.read<String>('invoice_id'),
        () => (
          customerId: row.read<String>('customer_id'),
          issuedDebt: row.read<int>('remaining_amount'),
          installments: [],
        ),
      );
      final itemId = row.read<String>('item_id');
      if (listed.add(itemId)) {
        invoice.installments.add(
          PaymentScheduleItemEntry(
            id: itemId,
            scheduleId: row.read<String>('schedule_id'),
            amount: row.read<int>('amount'),
            dueDate: row.read<DateTime>('due_date'),
          ),
        );
      }
      final signed = row.readNullable<int>('signed_amount');
      if (signed != null) {
        allocated[itemId] =
            (allocated[itemId] ?? BigInt.zero) + BigInt.from(signed);
      }
    }
    final settlements = await invoiceSettlements(
      PartyType.customer,
      invoices.keys,
    );
    final byCustomer = <String, List<OutstandingInstallment>>{};
    for (final entry in invoices.entries) {
      final invoice = entry.value;
      final remaining =
          settlements[entry.key]?.outstanding(invoice.issuedDebt) ??
          invoice.issuedDebt;
      final dated = _verifiedInstallments(
        invoice.installments,
        allocated,
        remaining,
      );
      if (dated.isNotEmpty) {
        (byCustomer[invoice.customerId] ??= []).addAll(dated);
      }
    }
    return byCustomer;
  }

  List<OutstandingInstallment> _verifiedInstallments(
    List<PaymentScheduleItemEntry> installments,
    Map<String, BigInt> allocated,
    int invoiceRemaining,
  ) {
    var available = BigInt.from(invoiceRemaining);
    final dated = <OutstandingInstallment>[];
    for (final item in installments) {
      final applied = allocated[item.id] ?? BigInt.zero;
      final amount = BigInt.from(item.amount);
      final outstanding = amount - applied;
      // Excess scheduled debt can be an invoice-level credit with no due-date assignment.
      if (applied.isNegative || outstanding.isNegative || outstanding > available) {
        return const [];
      }
      if (outstanding > BigInt.zero) {
        dated.add((dueDate: item.dueDate, minorUnits: outstanding.toInt()));
        available -= outstanding;
      }
    }
    return dated;
  }

  Future<DateTime?> _legacyPaymentCutoff(PaymentScope scope) async {
    final kind = _InvoiceKind(scope.partyType);
    final oldVoucher =
        await (_db.select(_db.partyTransactions)
              ..where(
                (entry) =>
                    entry.merchantId.equals(scope.merchantId) &
                    entry.branchId.equals(scope.branchId) &
                    entry.partyId.equals(scope.partyId) &
                    entry.partyType.equals(scope.partyType.toDbString()) &
                    entry.transactionType.isIn(kind.voucherNames) &
                    entry.direction.equals(
                      scope.partyType == PartyType.customer
                          ? 'credit'
                          : 'debit',
                    ) &
                    entry.amount.isBiggerThanValue(0) &
                    entry.paymentRequestHash.isNull(),
              )
              ..orderBy([(entry) => OrderingTerm.desc(entry.createdAt)])
              ..limit(1))
            .getSingleOrNull();
    return oldVoucher?.createdAt;
  }

  /// Looks up an identified invoice even when ordinary allocation lists omit it.
  Future<({
    Money outstanding,
    int issuedOutstanding,
    int issuedPaid,
    int issuedTotal,
  })> invoiceDebtForCorrection(PaymentScope scope, String invoiceId) async {
    await _requireParty(scope);
    final kind = _InvoiceKind(scope.partyType);
    final currency = await currencyFor(scope.merchantId);
    final source = await _db.customSelect(
      '''
      SELECT created_at, remaining_amount, paid_amount, total_amount
      FROM ${kind.table}
      WHERE id = ? AND merchant_id = ? AND branch_id = ? AND ${kind.partyColumn} = ?
        AND status = ?
      ''',
      variables: [
        Variable(invoiceId),
        Variable(scope.merchantId),
        Variable(scope.branchId),
        Variable(scope.partyId),
        Variable(kind.openStatus),
      ],
      readsFrom: {_db.sales, _db.purchases},
    ).getSingleOrNull();
    if (source == null) throw StateError(l10n('الفاتورة غير متاحة للتحقق من التسوية', 'Invoice is not available to verify settlement'));
    final issuedOutstanding = source.read<int>('remaining_amount');
    if (issuedOutstanding < 0) {
      throw StateError(l10n('رصيد الفاتورة عند الإصدار يحتاج مراجعة', 'Invoice balance at issuance requires review'));
    }
    if (issuedOutstanding > 0) {
      final cutoff = await _legacyPaymentCutoff(scope);
      if (cutoff != null && !source.read<DateTime>('created_at').isAfter(cutoff)) {
        throw StateError(l10n('دفعات الفاتورة السابقة تحتاج مراجعة قبل التصحيح', 'Previous invoice payments require review before correction'));
      }
    }
    final settlements = await invoiceSettlements(scope.partyType, [invoiceId]);
    final outstanding = settlements[invoiceId]?.outstanding(issuedOutstanding);
    return (
      outstanding: Money(outstanding ?? issuedOutstanding, currency: currency),
      issuedOutstanding: issuedOutstanding,
      issuedPaid: source.read<int>('paid_amount'),
      issuedTotal: source.read<int>('total_amount'),
    );
  }

  Future<
    ({List<InvoiceInstallmentAdjustment> adjustments, List<Object?> evidence})?
  >
  previewSchedulePriceCredit(
    PaymentScope scope,
    String invoiceId, {
    required Money outstanding,
    required Money reduction,
    required int issuedOutstanding,
  }) async {
    final schedule =
        await (_db.select(_db.paymentSchedules)..where(
              (row) =>
                  row.merchantId.equals(scope.merchantId) &
                  row.branchId.equals(scope.branchId) &
                  row.partyType.equals(scope.partyType.toDbString()) &
                  row.invoiceId.equals(invoiceId),
            ))
            .getSingleOrNull();
    if (schedule == null) return null;
    if (schedule.partyId != scope.partyId ||
        schedule.currency != outstanding.currency.code) {
      throw StateError(l10n('بيانات الطرف أو العملة في جدول الأقساط تحتاج مراجعة', 'Party or currency data in the payment schedule requires review'));
    }
    if (reduction > outstanding) {
      throw StateError(l10n('تخفيض فاتورة الأقساط متاح حتى قيمة المتبقي المؤكد', 'Scheduled invoice reduction is allowed only up to the confirmed remaining balance'));
    }
    final installments =
        await (_db.select(_db.paymentScheduleItems)
              ..where((row) => row.scheduleId.equals(schedule.id))
              ..orderBy([
                (row) => OrderingTerm.asc(row.dueDate),
                (row) => OrderingTerm.asc(row.id),
              ]))
            .get();
    final installmentIds = _db.selectOnly(_db.paymentScheduleItems)
      ..addColumns([_db.paymentScheduleItems.id])
      ..where(_db.paymentScheduleItems.scheduleId.equals(schedule.id));
    final allocationRows =
        await (_db.select(_db.paymentAllocations)
              ..where(
                (row) =>
                    (row.invoiceId.equals(invoiceId) &
                        row.partyType.equals(scope.partyType.toDbString())) |
                    row.installmentId.isInQuery(installmentIds),
              )
              ..orderBy([(row) => OrderingTerm.asc(row.id)]))
            .get();
    final installmentAmounts = {
      for (final item in installments) item.id: BigInt.from(item.amount),
    };
    final allocated = <String, BigInt>{};
    for (final row in allocationRows) {
      final installmentId = row.installmentId;
      if (row.merchantId != scope.merchantId ||
          row.branchId != scope.branchId ||
          row.invoiceId != invoiceId ||
          row.partyType != scope.partyType.toDbString() ||
          row.partyId != scope.partyId ||
          row.currency != schedule.currency ||
          (installmentId != null &&
              !installmentAmounts.containsKey(installmentId))) {
        throw StateError(l10n('تخصيصات الأقساط المسجلة تحتاج مراجعة قبل التصحيح', 'Recorded installment allocations require review before correction'));
      }
      if (installmentId != null) {
        allocated.update(
          installmentId,
          (sum) => sum + BigInt.from(row.signedAmount),
          ifAbsent: () => BigInt.from(row.signedAmount),
        );
      }
    }
    final scheduledTotal = installmentAmounts.values.fold(
      BigInt.zero,
      (sum, amount) => sum + amount,
    );
    if (installments.isEmpty ||
        installmentAmounts.values.any((amount) => amount <= BigInt.zero) ||
        scheduledTotal > BigInt.from(issuedOutstanding) ||
        allocated.entries.any(
          (entry) =>
              entry.value.isNegative ||
              entry.value > installmentAmounts[entry.key]!,
        )) {
      throw StateError(l10n('جدول الأقساط المسجل يحتاج مراجعة قبل التصحيح', 'Recorded installment schedule requires review before correction'));
    }
    final before = _projectInstallments(
      installments,
      allocated,
      outstanding.minorUnits,
    );
    final uncovered =
        outstanding.minorUnits -
        before.fold(0, (sum, entry) => sum + entry.outstanding);
    final reopened = uncovered > 0
        ? (await _preScheduleChequeReversals(scope, outstanding.currency, {
            invoiceId: schedule,
          }))[invoiceId]
        : null;
    if (BigInt.from(uncovered) > (reopened?.amount ?? BigInt.zero)) {
      throw StateError(l10n('الأقساط المتاحة لا تغطي المتبقي المؤكد على الفاتورة', 'Available installments do not cover the confirmed remaining invoice balance'));
    }
    final after = {
      for (final entry in _projectInstallments(
        installments,
        allocated,
        (outstanding - reduction).minorUnits,
      ))
        entry.installment.id: entry.outstanding,
    };
    return (
      adjustments: [
        for (final entry in before)
          if (entry.outstanding != (after[entry.installment.id] ?? 0))
            InvoiceInstallmentAdjustment(
              installmentId: entry.installment.id,
              dueDate: entry.installment.dueDate,
              previousOutstanding: Money(
                entry.outstanding,
                currency: outstanding.currency,
              ),
              remainingAfter: Money(
                after[entry.installment.id] ?? 0,
                currency: outstanding.currency,
              ),
            ),
      ],
      evidence: [
        schedule.toJson(),
        [for (final installment in installments) installment.toJson()],
        [for (final entry in allocationRows) entry.toJson()],
        if (reopened != null)
          [for (final cheque in reopened.cheques) cheque.toJson()],
      ],
    );
  }

  Iterable<({PaymentScheduleItemEntry installment, int outstanding})>
  _projectInstallments(
    List<PaymentScheduleItemEntry> installments,
    Map<String, BigInt> allocated,
    int invoiceRemaining,
  ) sync* {
    for (final item in installments) {
      if (invoiceRemaining <= 0) break;
      final remaining =
          BigInt.from(item.amount) - (allocated[item.id] ?? BigInt.zero);
      if (remaining <= BigInt.zero) continue;
      final available = remaining >= BigInt.from(invoiceRemaining)
          ? invoiceRemaining
          : remaining.toInt();
      yield (installment: item, outstanding: available);
      invoiceRemaining -= available;
    }
  }

  Future<Map<String, ({BigInt amount, Iterable<PaymentChequeEntry> cheques})>>
  _preScheduleChequeReversals(
    PaymentScope scope,
    Currency currency,
    Map<String, PaymentScheduleEntry> schedules,
  ) async {
    final reversal = _db.paymentAllocations;
    final original = _db.alias(reversal, 'original_allocation');
    final cheque = _db.paymentCheques;
    final rows =
        await (_db.select(reversal).join([
                innerJoin(
                  original,
                  original.id.equalsExp(reversal.reversesAllocationId),
                ),
                innerJoin(
                  cheque,
                  cheque.clearingPaymentId.equalsExp(reversal.paymentId),
                ),
              ])
              ..where(
                reversal.merchantId.equals(scope.merchantId) &
                    reversal.branchId.equals(scope.branchId) &
                    reversal.partyType.equals(scope.partyType.toDbString()) &
                    reversal.partyId.equals(scope.partyId) &
                    reversal.currency.equals(currency.code) &
                    reversal.installmentId.isNull() &
                    reversal.signedAmount.isSmallerThanValue(0) &
                    cheque.status.equals(PaymentChequeStatus.reversed.name) &
                    cheque.reversalPaymentId.isNotNull() &
                    reversal.createdAt.equalsExp(cheque.reversedAt),
              )
              ..orderBy([OrderingTerm.asc(cheque.id)]))
            .get();
    final byInvoice = <String, Map<PaymentChequeEntry, BigInt>>{};
    for (final row in rows) {
      final released = row.readTable(reversal);
      final schedule = schedules[released.invoiceId];
      final payment = row.readTable(cheque);
      final applied = row.readTable(original);
      final amount = -BigInt.from(released.signedAmount);
      if (schedule == null ||
          payment.clearedAt == null ||
          payment.clearedAt!.isAfter(schedule.createdAt) ||
          released.createdAt.isBefore(schedule.createdAt) ||
          payment.merchantId != released.merchantId ||
          payment.branchId != released.branchId ||
          payment.partyType != released.partyType ||
          payment.partyId != released.partyId ||
          payment.currency != released.currency ||
          applied.merchantId != released.merchantId ||
          applied.branchId != released.branchId ||
          applied.partyType != released.partyType ||
          applied.partyId != released.partyId ||
          applied.currency != released.currency ||
          applied.invoiceId != released.invoiceId ||
          applied.paymentId != released.paymentId ||
          applied.installmentId != null ||
          BigInt.from(applied.signedAmount) != amount) {
        continue;
      }
      final reversalPaymentId = payment.reversalPaymentId!;
      final linked = reversalPaymentId.startsWith(_chequeReversalPrefix);
      if (linked &&
          released.id !=
              _scheduledChequeCompensationId(
                reversalPaymentId,
                schedule.id,
                applied.id,
              )) {
        continue;
      }
      // Old cheques were allocated once per target. Same-second price credits
      // can leave inverses of larger assignments alongside the final reversal.
      byInvoice
          .putIfAbsent(released.invoiceId, () => {})
          .update(
            payment,
            (previous) => linked
                ? previous + amount
                : (amount < previous ? amount : previous),
            ifAbsent: () => amount,
          );
    }
    return {
      for (final invoice in byInvoice.entries)
        invoice.key: (
          amount: invoice.value.entries.fold(BigInt.zero, (sum, entry) {
            final chequeAmount = BigInt.from(entry.key.amount);
            return sum +
                (entry.value < chequeAmount ? entry.value : chequeAmount);
          }),
          cheques: invoice.value.keys,
        ),
    };
  }

  Future<List<PaymentTarget>> _targets(
    PaymentScope scope,
    Currency currency, {
    bool includeReview = false,
  }) async {
    final kind = _InvoiceKind(scope.partyType);
    final cutoff = await _legacyPaymentCutoff(scope);
    final invoices = await _db
        .customSelect(
          '''
      SELECT id, invoice_number, created_at, remaining_amount, ${kind.dueColumn} AS due_at
      FROM ${kind.table}
      WHERE merchant_id = ? AND branch_id = ? AND ${kind.partyColumn} = ?
        AND remaining_amount > 0 AND status IN ('${kind.openStatus}', 'partially_returned')
        ${cutoff != null && !includeReview ? 'AND created_at > ?' : ''}
      ''',
          variables: [
            Variable(scope.merchantId),
            Variable(scope.branchId),
            Variable(scope.partyId),
            if (cutoff != null && !includeReview) Variable(cutoff),
          ],
          readsFrom: {_db.sales, _db.purchases},
        )
        .get();
    if (invoices.isEmpty) return [];

    final settlements = await invoiceSettlements(
      scope.partyType,
      invoices.map((row) => row.read<String>('id')),
    );
    final scheduleRows =
        await (_db.select(_db.paymentSchedules).join([
                leftOuterJoin(
                  _db.paymentScheduleItems,
                  _db.paymentScheduleItems.scheduleId.equalsExp(
                    _db.paymentSchedules.id,
                  ),
                ),
              ])
              ..where(
                _db.paymentSchedules.merchantId.equals(scope.merchantId) &
                    _db.paymentSchedules.branchId.equals(scope.branchId) &
                    _db.paymentSchedules.partyType.equals(
                      scope.partyType.toDbString(),
                    ) &
                    _db.paymentSchedules.partyId.equals(scope.partyId) &
                    _db.paymentSchedules.currency.equals(currency.code),
              )
              ..orderBy([
                OrderingTerm.asc(_db.paymentScheduleItems.dueDate),
                OrderingTerm.asc(_db.paymentScheduleItems.id),
              ]))
            .get();
    final schedules = <String, PaymentScheduleEntry>{};
    final installmentsByInvoice = <String, List<PaymentScheduleItemEntry>>{};
    for (final row in scheduleRows) {
      final schedule = row.readTable(_db.paymentSchedules);
      final invoiceId = schedule.invoiceId;
      schedules[invoiceId] = schedule;
      final installments = installmentsByInvoice.putIfAbsent(
        invoiceId,
        () => [],
      );
      final item = row.readTableOrNull(_db.paymentScheduleItems);
      if (item != null) installments.add(item);
    }
    final allocatedByInstallment = <String, BigInt>{};
    if (installmentsByInvoice.isNotEmpty) {
      final entries =
          await (_db.select(_db.paymentAllocations)..where(
                (a) =>
                    a.merchantId.equals(scope.merchantId) &
                    a.branchId.equals(scope.branchId) &
                    a.partyType.equals(scope.partyType.toDbString()) &
                    a.partyId.equals(scope.partyId) &
                    a.currency.equals(currency.code) &
                    a.installmentId.isNotNull(),
              ))
              .get();
      for (final entry in entries) {
        allocatedByInstallment.update(
          entry.installmentId!,
          (sum) => sum + BigInt.from(entry.signedAmount),
          ifAbsent: () => BigInt.from(entry.signedAmount),
        );
      }
    }

    final result = <PaymentTarget>[];
    final uncovered = <PaymentTarget>[];
    for (final row in invoices) {
      final invoiceId = row.read<String>('id');
      final invoiceNumber = row.read<String>('invoice_number');
      final needsReview =
          cutoff != null && !row.read<DateTime>('created_at').isAfter(cutoff);
      if (needsReview && !includeReview) continue;
      final original = row.read<int>('remaining_amount');
      final invoiceRemaining =
          settlements[invoiceId]?.outstanding(original) ?? original;
      if (invoiceRemaining <= 0) continue;
      final installments = installmentsByInvoice[invoiceId];
      if (installments == null) {
        result.add(
          PaymentTarget(
            invoiceId: invoiceId,
            invoiceNumber: invoiceNumber,
            dueDate: row.read<DateTime>('due_at'),
            outstanding: Money(invoiceRemaining, currency: currency),
            needsReview: needsReview,
          ),
        );
        continue;
      }
      var unprojected = invoiceRemaining;
      for (final entry in _projectInstallments(
        installments,
        allocatedByInstallment,
        invoiceRemaining,
      )) {
        unprojected -= entry.outstanding;
        result.add(
          PaymentTarget(
            invoiceId: invoiceId,
            invoiceNumber: invoiceNumber,
            installmentId: entry.installment.id,
            dueDate: entry.installment.dueDate,
            outstanding: Money(entry.outstanding, currency: currency),
            needsReview: needsReview,
          ),
        );
      }
      if (unprojected > 0 && installments.isNotEmpty) {
        uncovered.add(
          PaymentTarget(
            invoiceId: invoiceId,
            invoiceNumber: invoiceNumber,
            dueDate: row.read<DateTime>('due_at'),
            outstanding: Money(unprojected, currency: currency),
            needsReview: needsReview,
            isReopenedBalance: true,
          ),
        );
      }
    }
    if (uncovered.isNotEmpty) {
      final reopened = await _preScheduleChequeReversals(scope, currency, {
        for (final target in uncovered)
          target.invoiceId: schedules[target.invoiceId]!,
      });
      result.addAll(
        uncovered.where((target) {
          final evidence = reopened[target.invoiceId];
          return evidence != null &&
              BigInt.from(target.outstanding.minorUnits) <= evidence.amount;
        }),
      );
    }
    return result..sort((a, b) {
      final due = a.dueDate.compareTo(b.dueDate);
      if (due != 0) return due;
      final invoice = a.invoiceId.compareTo(b.invoiceId);
      return invoice != 0
          ? invoice
          : (a.installmentId ?? '').compareTo(b.installmentId ?? '');
    });
  }

  Future<void> createSchedule(
    PaymentScope scope,
    String invoiceId,
    List<PaymentInstallmentDraft> installments,
  ) => _db.transaction(() async {
    await _requireParty(scope);
    final currency = await currencyFor(scope.merchantId);
    final existing =
        await (_db.select(_db.paymentSchedules)..where(
              (s) =>
                  s.merchantId.equals(scope.merchantId) &
                  s.branchId.equals(scope.branchId) &
                  s.partyType.equals(scope.partyType.toDbString()) &
                  s.invoiceId.equals(invoiceId),
            ))
            .getSingleOrNull();
    if (existing != null) throw StateError(l10n('تمت جدولة هذه الفاتورة بالفعل', 'This invoice is already scheduled'));
    final target = (await _targets(
      scope,
      currency,
    )).where((target) => target.invoiceId == invoiceId).singleOrNull;
    if (target == null) {
      throw StateError(l10n('الفاتورة غير متاحة للجدولة لهذا الطرف', 'Invoice is not available for scheduling for this party'));
    }
    var total = BigInt.zero;
    for (final installment in installments) {
      if (!installment.amount.isPositive ||
          installment.amount.currency != currency) {
        throw ArgumentError(l10n('مبلغ القسط أو عملته غير صالحين', 'Installment amount or currency is invalid'));
      }
      total += BigInt.from(installment.amount.minorUnits);
    }
    if (total != BigInt.from(target.outstanding.minorUnits)) {
      throw ArgumentError(
        l10n(
          'إجمالي الأقساط يجب أن يساوي المبلغ المتبقي على الفاتورة',
          'Total installments must equal the remaining balance on the invoice',
        ),
      );
    }
    final zone = installments.any((draft) => draft.calendarDate)
        ? await _branchTimeZone(scope)
        : null;
    final scheduleId = _uuid.v4();
    await _db
        .into(_db.paymentSchedules)
        .insert(
          PaymentSchedulesCompanion.insert(
            id: scheduleId,
            merchantId: scope.merchantId,
            branchId: scope.branchId,
            partyType: scope.partyType.toDbString(),
            partyId: scope.partyId,
            invoiceId: invoiceId,
            currency: currency.code,
          ),
        );
    await _db.batch(
      (batch) => batch.insertAll(
        _db.paymentScheduleItems,
        installments.map(
          (item) => PaymentScheduleItemsCompanion.insert(
            id: _uuid.v4(),
            scheduleId: scheduleId,
            amount: item.amount.minorUnits,
            dueDate: item.calendarDate
                ? BusinessTimeZone.startOfDay(item.dueDate, zone!)
                : item.dueDate,
          ),
        ),
      ),
    );
  });

  /// Writes allocation rows inside the transaction that posts the full voucher.
  Future<void> allocate(
    PaymentScope scope,
    PartyTransaction voucher,
    List<PaymentAllocationRequest>? requests,
  ) async {
    if (requests?.isEmpty == true) return;
    final targets = await _targets(scope, voucher.amount.currency);
    final open = {
      for (final target in targets)
        (target.invoiceId, target.installmentId): target.outstanding.minorUnits,
    };
    var remaining = voucher.amount.minorUnits;
    final entries = <PaymentAllocationsCompanion>[];
    void apply(String invoiceId, String? installmentId, Money amount) {
      final key = (invoiceId, installmentId);
      final available = open[key];
      if (available == null ||
          !amount.isPositive ||
          amount.currency != voucher.amount.currency ||
          amount.minorUnits > available ||
          amount.minorUnits > remaining) {
        throw StateError(l10n('التخصيص يتجاوز المتبقي أو يخص فاتورة أو عملة أخرى', 'Allocation exceeds the remaining balance or belongs to another invoice or currency'));
      }
      open[key] = available - amount.minorUnits;
      remaining -= amount.minorUnits;
      entries.add(
        PaymentAllocationsCompanion.insert(
          id: _uuid.v4(),
          merchantId: scope.merchantId,
          branchId: scope.branchId,
          partyType: scope.partyType.toDbString(),
          partyId: scope.partyId,
          invoiceId: invoiceId,
          paymentId: voucher.id,
          installmentId: Value(installmentId),
          signedAmount: amount.minorUnits,
          currency: amount.currency.code,
          createdAt: Value(voucher.createdAt),
        ),
      );
    }

    if (requests == null) {
      for (final target in targets) {
        if (remaining == 0) break;
        final capacity = target.outstanding.minorUnits;
        final portion = capacity < remaining ? capacity : remaining;
        apply(
          target.invoiceId,
          target.installmentId,
          Money(portion, currency: voucher.amount.currency),
        );
      }
    } else {
      for (final request in requests) {
        apply(request.invoiceId, request.installmentId, request.amount);
      }
    }
    await _db.batch(
      (batch) => batch.insertAll(_db.paymentAllocations, entries),
    );
  }

  Future<Map<String, InvoiceSettlement>> invoiceSettlements(
    PartyType partyType,
    Iterable<String> invoiceIds,
  ) async {
    final kind = _InvoiceKind(partyType);
    final ids = invoiceIds.toSet().toList();
    final totals = <String, InvoiceSettlement>{};
    const chunkSize = 240;
    for (var start = 0; start < ids.length; start += chunkSize) {
      final chunk = ids.skip(start).take(chunkSize).toList();
      final placeholders = List.filled(chunk.length, '?').join(',');
      final rows = await _db
          .customSelect(
            '''
        SELECT a.invoice_id AS id, a.signed_amount AS allocated, 0 AS credited, 0 AS price_credit,
          0 AS tax_credit, 0 AS account_credit, 0 AS price_refund, 0 AS supplier_credit
        FROM payment_allocations a JOIN ${kind.table} i ON i.id = a.invoice_id
        JOIN merchants m ON m.id = i.merchant_id AND m.currency = a.currency
        WHERE a.party_type = ? AND a.invoice_id IN ($placeholders)
          AND a.merchant_id = i.merchant_id AND a.branch_id = i.branch_id AND a.party_id = i.${kind.partyColumn}
        UNION ALL
        SELECT r.source_invoice_id AS id, 0, r.total_amount, 0, 0, 0, 0, 0
        FROM returns r JOIN ${kind.table} i ON i.id = r.source_invoice_id
        WHERE r.source_invoice_id IN ($placeholders) AND r.return_type = ? AND r.refund_method = 'customer_balance'
          AND r.total_amount > 0
          AND r.merchant_id = i.merchant_id AND r.branch_id = i.branch_id AND r.party_id = i.${kind.partyColumn}
        UNION ALL
        SELECT r.source_invoice_id AS id, 0, t.amount, 0, 0, 0, 0, 0
        FROM returns r JOIN ${kind.table} i ON i.id = r.source_invoice_id
        JOIN party_transactions t ON t.reference_id = r.id AND t.merchant_id = r.merchant_id
          AND t.branch_id = r.branch_id AND t.party_id = r.party_id
        WHERE r.source_invoice_id IN ($placeholders) AND r.return_type = ? AND r.refund_method = 'exchange'
          AND r.merchant_id = i.merchant_id AND r.branch_id = i.branch_id AND r.party_id = i.${kind.partyColumn}
          AND t.party_type = 'customer' AND t.transaction_type = 'return' AND t.direction = 'credit'
          AND t.amount > 0
        UNION ALL
        SELECT v.invoice_id AS id, 0, v.credit_amount, v.credit_amount, v.tax_credit_amount,
          COALESCE(v.customer_balance_credit_amount, 0), COALESCE(v.refund_amount, 0),
          COALESCE(v.supplier_balance_credit_amount, 0)
        FROM invoice_revisions v JOIN ${kind.table} i ON i.id = v.invoice_id
        WHERE v.invoice_id IN ($placeholders) AND v.invoice_kind = ?
          AND v.merchant_id = i.merchant_id AND v.branch_id = i.branch_id
          AND v.credit_amount > 0 AND v.tax_credit_amount IS NOT NULL
        ''',
            variables: [
              Variable(partyType.toDbString()),
              ...chunk.map(Variable.new),
              ...chunk.map(Variable.new),
              Variable(kind.returnType),
              ...chunk.map(Variable.new),
              Variable(kind.returnType),
              ...chunk.map(Variable.new),
              Variable(kind.revisionKind),
            ],
            readsFrom: {
              _db.paymentAllocations,
              _db.returns,
              _db.partyTransactions,
              _db.sales,
              _db.purchases,
              _db.merchants,
              _db.invoiceRevisions,
            },
          )
          .get();
      for (final row in rows) {
        final id = row.read<String>('id');
        final previous = totals[id];
        totals[id] = InvoiceSettlement(
          allocated:
              (previous?.allocated ?? BigInt.zero) +
              BigInt.from(row.read<int>('allocated')),
          credited:
              (previous?.credited ?? BigInt.zero) +
              BigInt.from(row.read<int>('credited')),
          priceCredit: (previous?.priceCredit ?? BigInt.zero) +
              BigInt.from(row.read<int>('price_credit')),
          taxCredit: (previous?.taxCredit ?? BigInt.zero) +
              BigInt.from(row.read<int>('tax_credit')),
          customerBalanceCredit: (previous?.customerBalanceCredit ?? BigInt.zero) +
              BigInt.from(row.read<int>('account_credit')),
          priceRefund: (previous?.priceRefund ?? BigInt.zero) +
              BigInt.from(row.read<int>('price_refund')),
          supplierBalanceCredit: (previous?.supplierBalanceCredit ?? BigInt.zero) +
              BigInt.from(row.read<int>('supplier_credit')),
        );
      }
    }
    return totals;
  }

  /// Releases excess assigned amounts when an invoice is credited to the party.
  /// The original voucher and bank movement stay posted.
  Future<List<PaymentAllocationEntry>> releaseExcess(
    PaymentScope scope,
    String invoiceId, {
    int? originalOutstanding,
    DateTime? effectiveAt,
    String? refundRevisionId,
  }) async {
    final allocations = _db.paymentAllocations;
    final currency = await currencyFor(scope.merchantId);
    final rows =
        await (_db.select(allocations)
              ..where(
                (a) =>
                    a.merchantId.equals(scope.merchantId) &
                    a.branchId.equals(scope.branchId) &
                    a.partyType.equals(scope.partyType.toDbString()) &
                    a.partyId.equals(scope.partyId) &
                    a.invoiceId.equals(invoiceId) &
                    a.currency.equals(currency.code),
              )
              ..orderBy([
                (a) => OrderingTerm.desc(a.createdAt),
                (a) => OrderingTerm.desc(a.id),
              ]))
            .get();
    if (rows.isEmpty) return const [];

    var assignedLimit = BigInt.zero;
    if (originalOutstanding != null) {
      final credited =
          (await invoiceSettlements(scope.partyType, [
            invoiceId,
          ]))[invoiceId]?.credited ??
          BigInt.zero;
      final afterCredit = BigInt.from(originalOutstanding) - credited;
      if (afterCredit > BigInt.zero) assignedLimit = afterCredit;
    }
    var release =
        rows.fold(
          BigInt.zero,
          (sum, entry) => sum + BigInt.from(entry.signedAmount),
        ) -
        assignedLimit;
    if (release <= BigInt.zero) return const [];

    final now = effectiveAt ?? DateTime.now();
    final corrections = <PaymentAllocationEntry>[];
    for (final entry in _activeAllocations(rows)) {
      if (release == BigInt.zero) break;
      final assigned = BigInt.from(entry.signedAmount);
      final portion = release < assigned ? release : assigned;
      corrections.add(
        _copyAllocation(
          entry, -entry.signedAmount, now,
          reverses: entry.id, refundRevisionId: refundRevisionId,
        ),
      );
      final kept = assigned - portion;
      if (kept > BigInt.zero) {
        corrections.add(_copyAllocation(
          entry, kept.toInt(), now, refundRevisionId: refundRevisionId,
        ));
      }
      release -= portion;
    }
    if (release != BigInt.zero) {
      throw StateError(l10n('سجل تخصيص الفاتورة غير متوازن', 'Invoice allocation ledger is unbalanced'));
    }
    await _db.batch((batch) => batch.insertAll(allocations, corrections));
    return corrections;
  }

  /// Compensates only assignments still effective on the voucher being reversed.
  Future<void> reversePayment(
    PaymentScope scope,
    String paymentId,
    PartyTransaction reversal,
  ) async {
    final allocations = _db.paymentAllocations;
    final rows =
        await (_db.select(allocations)..where(
              (a) =>
                  a.paymentId.equals(paymentId) &
                  a.merchantId.equals(scope.merchantId) &
                  a.branchId.equals(scope.branchId) &
                  a.partyId.equals(scope.partyId) &
                  a.partyType.equals(scope.partyType.toDbString()) &
                  a.currency.equals(reversal.amount.currency.code),
            ))
            .get();
    final active = _activeAllocations(rows).toList();
    final invoiceIds = active
        .where((entry) => entry.installmentId == null)
        .map((entry) => entry.invoiceId)
        .toSet();
    final schedules = <String, String>{};
    if (invoiceIds.isNotEmpty) {
      final matches =
          await (_db.select(_db.paymentSchedules)..where(
                (schedule) =>
                    schedule.merchantId.equals(scope.merchantId) &
                    schedule.branchId.equals(scope.branchId) &
                    schedule.partyType.equals(scope.partyType.toDbString()) &
                    schedule.partyId.equals(scope.partyId) &
                    schedule.currency.equals(reversal.amount.currency.code) &
                    schedule.invoiceId.isIn(invoiceIds),
              ))
              .get();
      schedules.addEntries(
        matches.map((schedule) => MapEntry(schedule.invoiceId, schedule.id)),
      );
    }
    final compensation = active.map((entry) {
      final scheduleId = entry.installmentId == null
          ? schedules[entry.invoiceId]
          : null;
      return _copyAllocation(
        entry,
        -entry.signedAmount,
        reversal.createdAt,
        reverses: entry.id,
        id: scheduleId == null
            ? null
            : _scheduledChequeCompensationId(reversal.id, scheduleId, entry.id),
      );
    });
    await _db.batch((batch) => batch.insertAll(allocations, compensation));
  }

  Iterable<PaymentAllocationEntry> _activeAllocations(
    List<PaymentAllocationEntry> rows,
  ) {
    final reversed = rows.map((a) => a.reversesAllocationId).nonNulls.toSet();
    return rows.where((a) => a.signedAmount > 0 && !reversed.contains(a.id));
  }

  PaymentAllocationEntry _copyAllocation(
    PaymentAllocationEntry from,
    int amount,
    DateTime date, {
    String? reverses,
    String? refundRevisionId,
    String? id,
  }) => PaymentAllocationEntry(
    id:
        id ??
        (refundRevisionId == null
            ? _uuid.v4()
            : invoicePriceRefundAllocationId(refundRevisionId, _uuid.v4())),
    merchantId: from.merchantId,
    branchId: from.branchId,
    partyType: from.partyType,
    partyId: from.partyId,
    invoiceId: from.invoiceId,
    paymentId: from.paymentId,
    installmentId: from.installmentId,
    signedAmount: amount,
    currency: from.currency,
    reversesAllocationId: reverses,
    createdAt: date,
  );

  Future<PaymentAllocationSummary?> summary(
    String paymentId,
    String merchantId,
    String branchId,
  ) => _db.transaction(() async {
    final voucher =
        await (_db.select(_db.partyTransactions)..where(
              (p) =>
                  p.id.equals(paymentId) &
                  p.merchantId.equals(merchantId) &
                  p.branchId.equals(branchId) &
                  p.paymentRequestHash.isNotNull(),
            ))
            .getSingleOrNull();
    if (voucher == null) return null;
    final currency = await currencyFor(merchantId);
    final entries =
        await (_db.select(_db.paymentAllocations)..where(
              (a) =>
                  a.paymentId.equals(paymentId) &
                  a.merchantId.equals(merchantId) &
                  a.branchId.equals(branchId) &
                  a.currency.equals(currency.code),
            ))
            .get();
    final allocated = entries.fold(
      BigInt.zero,
      (sum, entry) => sum + BigInt.from(entry.signedAmount),
    );
    final refunded = entries
        .where((entry) => invoicePriceRefundRevisionForAllocation(entry.id) != null)
        .fold(BigInt.zero, (sum, entry) => sum - BigInt.from(entry.signedAmount));
    final reversedCheque =
        await (_db.select(_db.paymentCheques)..where(
              (cheque) =>
                  cheque.clearingPaymentId.equals(paymentId) &
                  cheque.merchantId.equals(merchantId) &
                  cheque.branchId.equals(branchId) &
                  cheque.status.equals('reversed'),
            ))
            .getSingleOrNull();
    return PaymentAllocationSummary(
      amount: Money(voucher.amount, currency: currency),
      allocated: Money(
        MoneyAccountLedger.checkedMinorUnits(allocated),
        currency: currency,
      ),
      refundedMinorUnits: MoneyAccountLedger.checkedMinorUnits(refunded),
      reversed: reversedCheque != null,
    );
  });
}

class _InvoiceKind {
  final PartyType type;

  const _InvoiceKind(this.type);

  bool get _sale => type == PartyType.customer;
  String get table => _sale ? 'sales' : 'purchases';
  String get revisionKind => _sale ? 'sale' : 'purchase';
  String get partyColumn => _sale ? 'customer_id' : 'supplier_id';
  String get dueColumn =>
      _sale ? 'created_at' : 'COALESCE(due_date, created_at)';
  String get openStatus => _sale ? 'completed' : 'received';
  String get returnType => _sale ? 'sale_return' : 'purchase_return';
  List<String> get voucherNames => _sale
      ? ['payment_collection', 'paymentCollection']
      : ['payment_settlement', 'paymentSettlement'];
}
