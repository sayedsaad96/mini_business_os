import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/features/auth/data/services/staff_pin_credentials.dart';

final _credentialsByDatabase = Expando<StaffPinCredentials>();

StaffPinCredentials testStaffPinCredentials(AppDatabase database) =>
    _credentialsByDatabase[database] ??= newTestStaffPinCredentials();

StaffPinCredentials newTestStaffPinCredentials() {
  String? storedKey;
  return StaffPinCredentials.withStorage(
    readSecret: () async => storedKey,
    writeSecret: (key) async {
      storedKey = key;
    },
    kdf: (password, salt, pepper, identity) async => Uint8List.fromList(
      Hmac(sha256, pepper).convert([...password, ...salt, ...identity]).bytes,
    ),
  );
}

Future<void> setupTestInjection({required AppDatabase testDb}) =>
    setupInjection(
      testDb: testDb,
      staffPinCredentials: testStaffPinCredentials(testDb),
    );
