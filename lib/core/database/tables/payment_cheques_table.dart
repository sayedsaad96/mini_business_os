import 'package:drift/drift.dart';
import 'branches_table.dart';
import 'money_accounts_table.dart';
import 'party_transactions_table.dart';

@DataClassName('PaymentChequeEntry')
class PaymentCheques extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get partyType => text()();
  TextColumn get partyId => text()();
  TextColumn get accountId => text().references(MoneyAccounts, #id)();
  TextColumn get currency => text()();
  // ignore: recursive_getters
  IntColumn get amount => integer().check(amount.isBiggerThanValue(0))();
  TextColumn get chequeNumber => text()();
  TextColumn get notes => text().nullable()();
  TextColumn get requestHash => text()();
  TextColumn get status => text()();
  DateTimeColumn get registeredAt => dateTime()();
  DateTimeColumn get clearedAt => dateTime().nullable()();
  DateTimeColumn get cancelledAt => dateTime().nullable()();
  DateTimeColumn get reversedAt => dateTime().nullable()();
  TextColumn get clearingPaymentId => text().nullable().unique().references(PartyTransactions, #id)();
  TextColumn get reversalPaymentId => text().nullable().unique().references(PartyTransactions, #id)();
  @override
  Set<Column> get primaryKey => {id};
}
