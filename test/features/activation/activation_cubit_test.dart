import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/activation/data/repositories/activation_repository_impl.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/presentation/cubit/activation_cubit.dart';
import 'package:mini_business_os/features/activation/presentation/cubit/activation_state.dart';

import '../../support/staff_pin_fixture.dart';

class _FailingActivationRepository extends ActivationRepositoryImpl {
  _FailingActivationRepository(super.db);

  @override
  Future<void> activateDevice({
    required String activationCode,
    required String deviceName,
    BusinessPreset? customPreset,
    required String ownerPin,
  }) async {
    throw StateError('Internal request failure: $activationCode $ownerPin');
  }
}

void main() {
  late AppDatabase db;
  late ActivationRepositoryImpl repository;
  late ActivationCubit cubit;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repository = ActivationRepositoryImpl(db, credentials: testStaffPinCredentials(db));
    cubit = ActivationCubit(repository);
  });

  tearDown(() async {
    await cubit.close();
    await db.close();
  });

  group('ActivationCubit', () {
    test('initial state is ActivationInitial with default values', () {
      expect(cubit.state, isA<ActivationInitial>());
      final initial = cubit.state as ActivationInitial;
      expect(initial.selectedPreset, BusinessPreset.garmentSupplies);
      expect(initial.defaultDeviceName, isNotEmpty);
    });

    test('checkStatus emits ActivationInitial when unactivated', () async {
      await cubit.checkStatus();
      expect(cubit.state, isA<ActivationInitial>());
    });

    test('activate emits Loading then Success on valid code', () async {
      expectLater(
        cubit.stream,
        emitsInOrder([
          isA<ActivationLoading>(),
          isA<ActivationSuccess>(),
        ]),
      );

      await cubit.activate(
        code: 'ACT-GARMENT-2026',
        deviceName: 'نقطة بيع الأزهر',
        ownerPin: '7416',
        preset: BusinessPreset.garmentSupplies,
      );

      final state = cubit.state as ActivationSuccess;
      expect(state.merchant.businessName, 'محل البركة لمستلزمات الملابس');
      expect(state.branch.name, 'الفرع الرئيسي (الأزهر)');
      expect(state.device.deviceName, 'نقطة بيع الأزهر');
    });

    test('activate emits Loading then Failure on invalid code', () async {
      expectLater(
        cubit.stream,
        emitsInOrder([
          isA<ActivationLoading>(),
          isA<ActivationFailure>(),
        ]),
      );

      await cubit.activate(
        code: 'BAD',
        deviceName: 'POS',
        ownerPin: '7416',
        preset: BusinessPreset.garmentSupplies,
      );

      final state = cubit.state as ActivationFailure;
      expect(state.message, isNotEmpty);
    });

    test('activation failures do not echo the submitted code or PIN', () async {
      final failed = ActivationCubit(_FailingActivationRepository(db));
      addTearDown(failed.close);
      const code = 'test-only-private-activation-value';
      const pin = '9461';
      await failed.activate(code: code, deviceName: 'POS', ownerPin: pin);
      final state = failed.state as ActivationFailure;
      expect(state.message, isNot(contains(code)));
      expect(state.message, isNot(contains(pin)));
    });
  });
}
