import 'package:drift/drift.dart';

class ApprovalRequests extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchId => text()();
  TextColumn get requestedByUserId => text()();
  TextColumn get approvedByUserId => text().nullable()();
  TextColumn get actionType => text()(); // discount, belowMinPrice, refund, cancellation, expense, shiftVariance, priceOverride
  TextColumn get targetEntityId => text()();
  TextColumn get targetEntityDescription => text()();
  TextColumn get requestedValue => text()();
  TextColumn get policyLimit => text()();
  TextColumn get status => text()(); // approvedLocally, emergencyOverride, rejected, pending
  TextColumn get reason => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get resolvedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
