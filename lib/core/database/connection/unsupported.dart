import 'package:drift/drift.dart';

QueryExecutor connect() {
  throw UnsupportedError('Platform is not supported for native SQLite database');
}

Future<void> closeStaleConnections() async {}
