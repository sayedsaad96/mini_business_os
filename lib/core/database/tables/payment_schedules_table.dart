import 'package:drift/drift.dart';

import 'branches_table.dart';

@DataClassName('PaymentScheduleEntry')
class PaymentSchedules extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get partyType => text()();
  TextColumn get partyId => text()();
  TextColumn get invoiceId => text()();
  TextColumn get currency => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {merchantId, branchId, partyType, invoiceId},
  ];
}
