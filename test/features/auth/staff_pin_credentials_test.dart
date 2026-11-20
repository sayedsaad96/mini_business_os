import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/features/auth/data/services/staff_pin_credentials.dart';

void main() {
  test('Argon2id authenticates only the enrolled PIN on its installation and identity', () async {
    String? storedKey;
    final credentials = StaffPinCredentials.withStorage(
      readSecret: () async => storedKey,
      writeSecret: (key) async {
        storedKey = key;
      },
    );
    final verifier = await credentials.encode(
      pin: '6127',
      identity: 'merchant/alice',
      allowSecretCreation: true,
    );
    expect(StaffPinCredentials.isModern(verifier), isTrue);
    expect(verifier, isNot(contains(storedKey!)));
    expect(
      await credentials.verify(
        pin: '6127',
        identity: 'merchant/alice',
        verifier: verifier,
      ),
      isTrue,
    );
    expect(
      await credentials.verify(
        pin: '8501',
        identity: 'merchant/alice',
        verifier: verifier,
      ),
      isFalse,
    );
    expect(
      await credentials.verify(
        pin: '6127',
        identity: 'merchant/bob',
        verifier: verifier,
      ),
      isFalse,
    );

    storedKey = null;
    await expectLater(
      credentials.verify(
        pin: '6127',
        identity: 'merchant/alice',
        verifier: verifier,
      ),
      throwsStateError,
    );
    await expectLater(
      credentials.encode(
        pin: '6127',
        identity: 'merchant/alice',
        allowSecretCreation: false,
      ),
      throwsStateError,
    );
    expect(storedKey, isNull);
  });

  test(
    'an unverified secure-storage write cannot create a PIN verifier',
    () async {
      final credentials = StaffPinCredentials.withStorage(
        readSecret: () async => null,
        writeSecret: (_) async {},
      );
      await expectLater(
        credentials.encode(
          pin: '6127',
          identity: 'merchant/alice',
          allowSecretCreation: true,
        ),
        throwsStateError,
      );
    },
  );
}
