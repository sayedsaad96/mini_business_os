import 'package:drift/drift.dart';

import 'branches_table.dart';
import 'party_transactions_table.dart';
import 'payment_schedule_items_table.dart';

@DataClassName('PaymentAllocationEntry')
class PaymentAllocations extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get partyType => text()();
  TextColumn get partyId => text()();
  TextColumn get invoiceId => text()();
  TextColumn get paymentId => text().references(PartyTransactions, #id)();
  TextColumn get installmentId =>
      text().nullable().references(PaymentScheduleItems, #id)();
  // Drift resolves this self-reference into a SQL check expression.
  // ignore: recursive_getters
  IntColumn get signedAmount => integer().check(signedAmount.isNotValue(0))();
  TextColumn get currency => text()();
  TextColumn get reversesAllocationId =>
      text().nullable().unique().references(PaymentAllocations, #id)();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  @override
  Set<Column> get primaryKey => {id};
}
