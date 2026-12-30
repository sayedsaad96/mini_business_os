import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

import '../../config/activation_mode.dart';

QueryExecutor connect() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationSupportDirectory();
    final file = File(
      p.join(dbFolder.path, buildActivationMode.databaseFileName),
    );
    if (Platform.isWindows) {
      return NativeDatabase(
        file,
        setup: (db) {
          db.execute('PRAGMA busy_timeout = 5000');
        },
      );
    }
    return NativeDatabase.createInBackground(
      file,
      setup: (db) {
        db.execute('PRAGMA busy_timeout = 5000');
      },
    );
  });
}

Future<void> closeStaleConnections() async {
  if (!kDebugMode || !Platform.isWindows) return;
  try {
    // ignore: experimental_member_use
    await NativeDatabase.closeExistingInstances();
  } catch (_) {
    // Best-effort cleanup for hot restart zombie handles in Windows debug runs.
  }
}
