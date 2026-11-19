import 'package:drift/drift.dart';

@DataClassName('PostingReceiptEntry')
class PostingReceipts extends Table {
  TextColumn get merchantId => text()();
  TextColumn get transactionId => text()();
  TextColumn get branchId => text()();
  TextColumn get deviceId => text()();
  IntColumn get writerEpoch => integer()();
  TextColumn get actorId => text()();
  TextColumn get action => text()();
  TextColumn get payloadHash => text()();
  TextColumn get approvalId => text().nullable()();
  TextColumn get eventId => text().unique()();

  @override
  List<String> get customConstraints => const ['CHECK (writer_epoch > 0)'];

  @override
  Set<Column> get primaryKey => {merchantId, transactionId};
}

class PostingDeviceSequences extends Table {
  TextColumn get merchantId => text()();
  TextColumn get deviceId => text()();
  IntColumn get writerEpoch => integer()();
  IntColumn get lastSequence => integer()();

  @override
  List<String> get customConstraints => const [
    'CHECK (writer_epoch > 0)',
    'CHECK (last_sequence > 0)',
  ];

  @override
  Set<Column> get primaryKey => {merchantId, deviceId, writerEpoch};
}
