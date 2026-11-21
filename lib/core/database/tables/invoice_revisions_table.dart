import 'package:drift/drift.dart';

import 'branches_table.dart';
import 'merchants_table.dart';

@DataClassName('InvoiceRevisionEntry')
class InvoiceRevisions extends Table {
  TextColumn get id => text()();
  TextColumn get merchantId => text().references(Merchants, #id)();
  TextColumn get branchId => text().references(Branches, #id)();
  TextColumn get invoiceKind => text()();
  TextColumn get invoiceId => text()();
  IntColumn get revisionNumber => integer()();
  TextColumn get previousRevisionId => text().nullable()();
  TextColumn get beforeSnapshot => text()();
  TextColumn get afterSnapshot => text()();
  TextColumn get reason => text()();
  TextColumn get actorId => text()();
  TextColumn get deviceId => text()();
  TextColumn get approvalId => text().nullable()();
  IntColumn get creditAmount => integer().nullable()();
  IntColumn get taxCreditAmount => integer().nullable()();
  IntColumn get customerBalanceCreditAmount => integer().nullable()();
  IntColumn get refundAmount => integer().nullable()();
  IntColumn get supplierBalanceCreditAmount => integer().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  TextColumn get businessTransactionId => text()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
    {merchantId, branchId, invoiceKind, invoiceId, revisionNumber},
    {merchantId, businessTransactionId},
  ];
}
