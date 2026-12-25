import 'package:drift/drift.dart';

/// Explicit branch membership subset for each staff member.
/// A missing row never grants implicit all-branch access.
class UserBranchMemberships extends Table {
  TextColumn get userId => text()();
  TextColumn get merchantId => text()();
  TextColumn get branchId => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {userId, branchId};
}
