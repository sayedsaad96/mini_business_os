import 'package:drift/drift.dart';

/// Local, single-use grants bound to the exact posting request.
@DataClassName('PostingApprovalRow')
class PostingApprovals extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchId => text()();
  TextColumn get deviceId => text()();
  TextColumn get actorId => text()();
  TextColumn get sessionId => text()();
  TextColumn get approverId => text()();
  TextColumn get action => text()();
  TextColumn get documentId => text()();
  TextColumn get documentRevision => text()();
  TextColumn get payloadHash => text()();
  IntColumn get amountMinor => integer()();
  TextColumn get currency => text()();
  TextColumn get policyRevision => text()();
  IntColumn get expiresAtMillis => integer()();
  IntColumn get createdAtMillis => integer()();
  IntColumn get consumedAtMillis => integer().nullable()();
  TextColumn get consumedTransactionId => text().nullable()();
  TextColumn get emergencyReason => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
