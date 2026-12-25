import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/money_account_ledger.dart';
import '../../../../core/money/money.dart';
import '../../../../core/time/business_time_zone.dart';
import '../../../parties/data/services/payment_allocator.dart';
import '../../domain/models/debts_aging_report.dart';

typedef _PartyBalance = ({
  String id,
  String? branchId,
  String name,
  String? phone,
  int amount,
});

Future<DebtsAgingReport> loadDebtsAgingReport(
  AppDatabase db, {
  required String merchantId,
  required String? branchId,
  String? customerId,
  String? supplierId,
}) => db.transaction(() async {
  final now = DateTime.now();
  final allocator = PaymentAllocator(db);
  final currency = await allocator.findCurrency(merchantId);
  if (currency == null) return DebtsAgingReport.empty();
  final branches =
      await (db.select(db.branches)..where(
            (row) =>
                row.merchantId.equals(merchantId) &
                _branchScope(row.id, branchId),
          ))
          .get();
  final zones = {
    for (final branch in branches) branch.id: branch.businessTimeZone,
  };
  String zoneFor(String? id) => zones[id] ?? BusinessTimeZone.defaultId;
  Money money(BigInt amount) =>
      Money(MoneyAccountLedger.checkedMinorUnits(amount), currency: currency);
  final customers =
      await (db.select(db.customers)
            ..where(
              (c) =>
                  c.merchantId.equals(merchantId) &
                  c.id.isNotValue('cust-general-cash') &
                  c.isWalkIn.equals(false) &
                  c.currentBalance.isNotValue(0) &
                  (customerId == null
                      ? const Constant(true)
                      : c.id.equals(customerId)) &
                  _branchScope(c.branchId, branchId),
            )
            ..orderBy([
              (c) => OrderingTerm.desc(c.currentBalance),
              (c) => OrderingTerm.asc(c.id),
            ]))
          .get();
  final suppliers =
      await (db.select(db.suppliers)
            ..where(
              (s) =>
                  s.merchantId.equals(merchantId) &
                  s.currentBalance.isNotValue(0) &
                  (supplierId == null
                      ? const Constant(true)
                      : s.id.equals(supplierId)) &
                  _branchScope(s.branchId, branchId),
            )
            ..orderBy([
              (s) => OrderingTerm.desc(s.currentBalance),
              (s) => OrderingTerm.asc(s.id),
            ]))
          .get();
  final customerDebts = [
    for (final c in customers)
      if (c.currentBalance > 0)
        (
          id: c.id,
          branchId: c.branchId,
          name: c.name,
          phone: c.phone,
          amount: c.currentBalance,
        ),
  ];
  final supplierDebts = [
    for (final s in suppliers)
      if (s.currentBalance > 0)
        (
          id: s.id,
          branchId: s.branchId,
          name: s.name,
          phone: s.phone,
          amount: s.currentBalance,
        ),
  ];
  final installments = await allocator.customerInstallmentsForAging(
    merchantId: merchantId,
    branchId: branchId,
    currency: currency,
  );
  final buckets = _AgingBuckets();
  var receivables = BigInt.zero;
  for (final customer in customerDebts) {
    final balance = BigInt.from(customer.amount);
    receivables += balance;
    buckets.add(
      balance,
      installments[customer.id] ?? const [],
      now,
      zoneFor(customer.branchId),
    );
  }

  final topCustomers = customerDebts.take(20).toList();
  final topSuppliers = supplierDebts.take(20).toList();
  final lastTransactions = await _lastTransactions(
    db,
    merchantId,
    customerIds: topCustomers.map((party) => party.id),
    supplierIds: topSuppliers.map((party) => party.id),
  );
  List<DebtorPartyItem> toDebtors(List<_PartyBalance> parties, String type) => [
    for (final party in parties)
      _debtor(
        party,
        lastTransactions[(type, party.id, party.branchId)],
        now,
        zoneFor(party.branchId),
        money,
      ),
  ];

  return DebtsAgingReport(
    totalCustomerReceivables: money(receivables),
    totalSupplierPayables: money(
      _sum(supplierDebts.map((party) => party.amount)),
    ),
    customerCredits: money(
      -_sum(
        customers
            .where((c) => c.currentBalance < 0)
            .map((c) => c.currentBalance),
      ),
    ),
    supplierAdvances: money(
      -_sum(
        suppliers
            .where((s) => s.currentBalance < 0)
            .map((s) => s.currentBalance),
      ),
    ),
    receivables0To30: money(buckets.days0To30),
    receivables31To60: money(buckets.days31To60),
    receivables60Plus: money(buckets.days60Plus),
    receivablesNotDue: money(buckets.notDue),
    receivablesWithoutVerifiedDueDate: money(buckets.withoutVerifiedDate),
    asOf: BusinessTimeZone.localTime(now, zoneFor(branchId)),
    topDebtorCustomers: toDebtors(topCustomers, 'customer'),
    topCreditorSuppliers: toDebtors(topSuppliers, 'supplier'),
  );
});

class _AgingBuckets {
  BigInt days0To30 = BigInt.zero;
  BigInt days31To60 = BigInt.zero;
  BigInt days60Plus = BigInt.zero;
  BigInt notDue = BigInt.zero;
  BigInt withoutVerifiedDate = BigInt.zero;

  void add(
    BigInt balance,
    List<OutstandingInstallment> installments,
    DateTime now,
    String zone,
  ) {
    final projected = _sum(installments.map((item) => item.minorUnits));
    if (projected > balance) {
      // This can happen when unallocated credits reduce the account balance.
      // The ledger does not tell us which due dates to reduce.
      withoutVerifiedDate += balance;
      return;
    }
    withoutVerifiedDate += balance - projected;
    final today = BusinessTimeZone.dateAt(now, zone);
    for (final item in installments) {
      final dueDay = BusinessTimeZone.dateAt(item.dueDate, zone);
      final overdueDays = today.difference(dueDay).inDays;
      final amount = BigInt.from(item.minorUnits);
      switch (overdueDays) {
        case < 0:
          notDue += amount;
        case <= 30:
          days0To30 += amount;
        case <= 60:
          days31To60 += amount;
        default:
          days60Plus += amount;
      }
    }
  }
}

Future<Map<(String, String, String), DateTime>> _lastTransactions(
  AppDatabase db,
  String merchantId, {
  required Iterable<String> customerIds,
  required Iterable<String> supplierIds,
}) async {
  if (customerIds.isEmpty && supplierIds.isEmpty) return {};
  final table = db.partyTransactions;
  final lastDate = table.createdAt.max();
  final rows =
      await (db.selectOnly(table)
            ..addColumns([
              table.partyType,
              table.partyId,
              table.branchId,
              lastDate,
            ])
            ..where(
              table.merchantId.equals(merchantId) &
                  ((table.partyType.equals('customer') &
                          table.partyId.isIn(customerIds)) |
                      (table.partyType.equals('supplier') &
                          table.partyId.isIn(supplierIds))),
            )
            ..groupBy([table.partyType, table.partyId, table.branchId]))
          .get();
  return {
    for (final row in rows)
      (
        row.read(table.partyType)!,
        row.read(table.partyId)!,
        row.read(table.branchId)!,
      ): row.read(
        lastDate,
      )!,
  };
}

DebtorPartyItem _debtor(
  _PartyBalance party,
  DateTime? lastDate,
  DateTime now,
  String zone,
  Money Function(BigInt) money,
) => DebtorPartyItem(
  partyId: party.id,
  name: party.name,
  phone: party.phone,
  balance: money(BigInt.from(party.amount)),
  lastTransactionDate: lastDate == null
      ? null
      : BusinessTimeZone.localTime(lastDate, zone),
  daysSinceLastTransaction: lastDate == null
      ? null
      : BusinessTimeZone.dateAt(
          now,
          zone,
        ).difference(BusinessTimeZone.dateAt(lastDate, zone)).inDays,
);

Expression<bool> _branchScope(Expression<String> column, String? branchId) =>
    branchId == null ? const Constant(true) : column.equals(branchId);

BigInt _sum(Iterable<int> amounts) =>
    amounts.fold(BigInt.zero, (sum, amount) => sum + BigInt.from(amount));
