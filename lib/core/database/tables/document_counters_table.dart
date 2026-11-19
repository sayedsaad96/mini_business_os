import 'package:drift/drift.dart';

class DocumentCounters extends Table {
  TextColumn get merchantId => text()();
  TextColumn get branchId => text()();
  TextColumn get documentType => text()();
  IntColumn get writerEpoch => integer()();
  IntColumn get lastNumber => integer()();

  @override
  List<String> get customConstraints => const [
    'CHECK (writer_epoch > 0)',
    'CHECK (last_number > 0)',
  ];

  @override
  Set<Column> get primaryKey => {
    merchantId,
    branchId,
    documentType,
    writerEpoch,
  };
}

class IssuedDocumentNumbers extends Table {
  TextColumn get merchantId => text()();
  TextColumn get number => text()();
  TextColumn get documentType => text()();
  TextColumn get documentId => text()();
  TextColumn get transactionId => text()();
  IntColumn get position => integer()();

  @override
  List<String> get customConstraints => const ['CHECK (position >= 0)'];

  @override
  Set<Column> get primaryKey => {merchantId, number};

  @override
  List<Set<Column>> get uniqueKeys => [
    {merchantId, documentType, documentId},
    {merchantId, transactionId, position},
  ];
}
