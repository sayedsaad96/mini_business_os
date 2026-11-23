import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

import '../../config/activation_mode.dart';

DatabaseConnection connect() {
  return DatabaseConnection.delayed(
    Future(() async {
      final dbFolder = await getApplicationSupportDirectory();
      final file = File(
        p.join(dbFolder.path, buildActivationMode.databaseFileName),
      );
      return NativeDatabase.createBackgroundConnection(file);
    }),
  );
}
