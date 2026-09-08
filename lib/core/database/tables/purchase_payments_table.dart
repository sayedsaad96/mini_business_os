import 'package:drift/drift.dart';
import 'branches_table.dart';
import 'merchants_table.dart';
import 'money_accounts_table.dart';
import 'purchases_table.dart';

@DataClassName('PurchasePaymentEntry')
class PurchasePayments extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text().references(Merchants, #id)();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get purchaseId => text().references(Purchases, #id)();
  TextColumn get moneyAccountId => text().references(MoneyAccounts, #id)();
  IntColumn get amount => integer()(); // minor units (always positive)
  TextColumn get paymentMethod => text()(); // 'cash', 'card', 'wallet', 'instapay', 'bank_transfer', 'cheque', 'other'
  TextColumn get referenceNumber => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}
