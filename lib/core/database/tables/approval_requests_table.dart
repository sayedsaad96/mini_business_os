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
  TextColumn get status => text()(); // pending, approved, approvedLocally, rejected, expired, cancelled, consumed, emergencyOverride
  TextColumn get reason => text().nullable()();
  TextColumn get transactionId => text().nullable()();
  IntColumn get revisionNumber => integer().withDefault(const Constant(1))();
  TextColumn get payloadHash => text().nullable()();
  TextColumn get policyVersion => text().nullable()();
  DateTimeColumn get expiresAt => dateTime().nullable()();
  TextColumn get reviewerDeviceId => text().nullable()();
  BoolColumn get emergencyOverride => boolean().withDefault(const Constant(false))();
  DateTimeColumn get consumedAt => dateTime().nullable()();
  TextColumn get consumedTransactionId => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get resolvedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
