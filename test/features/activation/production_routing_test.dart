import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/app/locale_cubit.dart';
import 'package:mini_business_os/app/screens/merchant_home_screen.dart';
import 'package:mini_business_os/core/config/activation_mode.dart';
import 'package:mini_business_os/core/config/server_config.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/features/activation/data/repositories/activation_repository_impl.dart';
import 'package:mini_business_os/features/activation/data/services/device_licence_store_impl.dart';
import 'package:mini_business_os/features/activation/domain/models/activation_registration.dart';
import 'package:mini_business_os/features/activation/domain/models/activation_request.dart';
import 'package:mini_business_os/features/activation/domain/models/device_role.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/activation/domain/services/activation_client.dart';
import 'package:mini_business_os/features/activation/domain/services/device_licence_store.dart';
import 'package:mini_business_os/features/activation/presentation/cubit/activation_cubit.dart';
import 'package:mini_business_os/features/activation/presentation/cubit/activation_state.dart';
import 'package:mini_business_os/features/sync/domain/models/device_sync_status.dart';

import '../../support/licence_fixture.dart';
import '../../support/staff_pin_fixture.dart';

class _RegistrationClient implements ActivationClient {
  _RegistrationClient(this.registration);
  final ActivationRegistration registration;

  @override
  Future<ActivationRegistration> redeem(ActivationRequest request) async {
    expect(request.code, 'QA-ACTIVATE');
    return registration;
  }
}

ActivationRegistration _registration({
  String merchantId = 'prod-m1',
  String branchId = 'prod-b1',
  String deviceId = 'prod-d1',
  DeviceRole role = DeviceRole.writer,
  String? writerId = 'writer-1',
  int? writerEpoch = 1,
  DateTime? expiresAt,
  String? licenceToken,
}) {
  return ActivationRegistration(
    merchantId: merchantId,
    branchId: branchId,
    deviceId: deviceId,
    writerId: role == DeviceRole.owner ? null : writerId,
    writerEpoch: role == DeviceRole.owner ? null : writerEpoch,
    role: role,
    merchantCode: 'PROD',
    businessName: 'Production QA Shop',
    branchCode: 'MAIN',
    branchName: 'Main Branch',
    businessPresetCode: 'garment_supplies',
    entitlementExpiresAt: expiresAt ?? DateTime.utc(2030),
    entitlementSignature: 'fixture-sig',
    licenceToken: licenceToken,
  );
}

Future<void> _pumpRouter(WidgetTester tester, {int ticks = 12}) async {
  for (var i = 0; i < ticks; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final key = TestLicenceKey();

  group('Production startup & entitlement routing (A01)', () {
    // The production screen exposes its code form only in a provisioned build.
    if (isServerConfigured) {
      testWidgets('signed two-step enrollment via code and PIN reaches Home', (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        await setupTestInjection(testDb: db);
        await getIt.unregister<LocaleCubit>();
        getIt.registerSingleton<LocaleCubit>(
          LocaleCubit(initialLocale: const Locale('en')),
        );
        final token = key.sign(licencePayload(
          merchantId: 'prod-m1',
          branchId: 'prod-b1',
          deviceId: 'prod-d1',
          writerEpoch: 1,
        ));
        final repo = ActivationRepositoryImpl(
          db,
          mode: ActivationMode.production,
          client: _RegistrationClient(_registration(licenceToken: token)),
          deviceFingerprint: () async => 'qa-device',
          credentials: testStaffPinCredentials(db),
          licenceStore: InMemoryDeviceLicenceStore(productionPinned: true),
          licenceVerifier: key.verifier,
        );
        await getIt.unregister<ActivationRepository>();
        getIt.registerSingleton<ActivationRepository>(repo);
        final router = createAppRouter(activationMode: ActivationMode.production);
        addTearDown(router.dispose);
        await tester.pumpWidget(MiniBusinessOSApp(router: router));
        await _pumpRouter(tester);
        await tester.enterText(find.byType(TextField).first, 'QA-ACTIVATE');
        final verify = find.text('Verify Activation Code');
        await tester.ensureVisible(verify);
        await tester.tap(verify);
        await _pumpRouter(tester);
        expect(find.byKey(const Key('server-authorized-banner')), findsOneWidget);
        expect(await repo.isDeviceActivated(), isFalse);
        await tester.enterText(find.byType(TextField).last, '7416');
        final finish = find.text('Save PIN & Complete Activation');
        await tester.ensureVisible(finish);
        await tester.tap(finish);
        await _pumpRouter(tester);
        expect(await repo.isSessionAuthorized(), isTrue);
        expect(find.byType(MerchantHomeScreen), findsOneWidget);
        expect(router.routeInformationProvider.value.uri.path, '/home');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      });
    }

    testWidgets('unactivated production device stays on /activation', (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await setupTestInjection(testDb: db);

      final router = createAppRouter(activationMode: ActivationMode.production);
      addTearDown(router.dispose);
      await tester.pumpWidget(MiniBusinessOSApp(router: router));
      await _pumpRouter(tester);

      expect(router.routeInformationProvider.value.uri.path, '/activation');
      expect(find.byType(MerchantHomeScreen), findsNothing);

      router.go('/home');
      await _pumpRouter(tester);
      expect(router.routeInformationProvider.value.uri.path, '/activation');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('locally enrolled production device proceeds to /home', (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await setupTestInjection(testDb: db);

      final repo = getIt<ActivationRepository>() as TwoStepActivationRepository;
      await repo.completeLocalEnrollment(
        registration: _registration(),
        deviceName: 'QA Register',
        ownerPin: '7416',
      );
      expect(await getIt<ActivationRepository>().isDeviceActivated(), isTrue);
      final cubit = getIt<ActivationCubit>();
      await cubit.checkStatus();
      expect(cubit.state, isA<ActivationSuccess>());
      await cubit.close();

      final router = createAppRouter(activationMode: ActivationMode.production);
      addTearDown(router.dispose);
      await tester.pumpWidget(MiniBusinessOSApp(router: router));
      await _pumpRouter(tester);

      expect(router.routeInformationProvider.value.uri.path, '/home');
      expect(find.byType(MerchantHomeScreen), findsOneWidget);

      router.go('/activation');
      await _pumpRouter(tester);
      expect(router.routeInformationProvider.value.uri.path, '/home');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    for (final role in [DeviceRole.writer, DeviceRole.owner]) {
      testWidgets(
        role == DeviceRole.owner
            ? 'signed production owner licence reaches /owner and redirects away from /home'
            : 'signed production writer licence reaches /home',
        (tester) async {
          final db = AppDatabase.forTesting(NativeDatabase.memory());
          addTearDown(db.close);
          await setupTestInjection(testDb: db);
          final store = InMemoryDeviceLicenceStore();
          final repo = ActivationRepositoryImpl(
            db,
            mode: ActivationMode.production,
            credentials: testStaffPinCredentials(db),
            licenceStore: store,
            licenceVerifier: key.verifier,
          );
          await getIt.unregister<ActivationRepository>();
          getIt.registerSingleton<ActivationRepository>(repo);

          final token = key.sign(
            licencePayload(
              merchantId: 'prod-m1',
              branchId: 'prod-b1',
              deviceId: 'prod-d1',
              role: role.wireValue,
              writerId: role == DeviceRole.owner ? null : 'writer-1',
              writerEpoch: role == DeviceRole.owner ? 0 : 2,
            ),
          );
          await repo.completeLocalEnrollment(
            registration: _registration(
              role: role,
              writerEpoch: role == DeviceRole.owner ? null : 2,
              licenceToken: token,
            ),
            deviceName: 'Signed ${role.name}',
            ownerPin: '7416',
          );

          final router = createAppRouter(activationMode: ActivationMode.production);
          addTearDown(router.dispose);
          await tester.pumpWidget(MiniBusinessOSApp(router: router));
          await _pumpRouter(tester);

          if (role == DeviceRole.owner) {
            expect(router.routeInformationProvider.value.uri.path, '/owner');
            expect(find.byType(MerchantHomeScreen), findsNothing);
            router.go('/home');
            await _pumpRouter(tester);
            expect(router.routeInformationProvider.value.uri.path, '/owner');
            router.go('/pos');
            await _pumpRouter(tester);
            expect(router.routeInformationProvider.value.uri.path, '/owner');
          } else {
            expect(router.routeInformationProvider.value.uri.path, '/home');
            expect(find.byType(MerchantHomeScreen), findsOneWidget);
          }
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        },
      );
    }

    testWidgets(
      'restricted subscriptions and invalid or revoked identities stay blocked from home',
      (tester) async {
        final scenarios = <String, Future<void> Function(
          AppDatabase db,
          InMemoryDeviceLicenceStore store,
        )>{
          'missing': (db, store) async => store.clear(),
          'tampered': (db, store) async => store.save(
            const StoredDeviceCredentials(
              licenceToken: 'bad.token',
              production: true,
            ),
          ),
          'expired': (db, store) async => store.save(
            StoredDeviceCredentials(
              licenceToken: key.sign(
                licencePayload(
                  merchantId: 'prod-m1',
                  branchId: 'prod-b1',
                  deviceId: 'prod-d1',
                  writerEpoch: 1,
                  graceUntil: DateTime.now().toUtc().subtract(
                    const Duration(minutes: 1),
                  ),
                ),
              ),
              production: true,
            ),
          ),
          'suspended': (db, store) async => store.save(
            StoredDeviceCredentials(
              licenceToken: key.sign(
                licencePayload(
                  merchantId: 'prod-m1',
                  branchId: 'prod-b1',
                  deviceId: 'prod-d1',
                  writerEpoch: 1,
                  status: 'suspended',
                ),
              ),
              production: true,
            ),
          ),
          'cached_suspended': (db, store) async {
            final now = DateTime.now().toUtc();
            await db.into(db.syncMeta).insertOnConflictUpdate(
              SyncMetaCompanion.insert(
                key: 'device_status',
                value: jsonEncode(DeviceSyncStatus(
                  merchantId: 'prod-m1', branchId: 'prod-b1', deviceId: 'prod-d1',
                  deviceRole: 'writer', deviceStatus: 'active', writerId: 'writer-1',
                  writerEpoch: 1, writerEpochStatus: 'active', subscriptionStatus: 'suspended',
                  validUntil: now, offlineGraceUntil: now, policyVersion: 1,
                  serverTime: now, lastSyncAt: now, lastSequence: 0, recoveryAllowed: false,
                ).toJson()), updatedAt: now,
              ),
            );
          },
          for (final retired in [false, true])
          (retired ? 'retired_writer' : 'revoked_sync_status'): (db, store) async {
            final now = DateTime.now().toUtc();
            await db.into(db.syncMeta).insertOnConflictUpdate(
              SyncMetaCompanion.insert(
                key: 'device_status',
                value: jsonEncode(
                  DeviceSyncStatus(
                    merchantId: 'prod-m1',
                    branchId: 'prod-b1',
                    deviceId: 'prod-d1',
                    deviceRole: 'writer',
                    deviceStatus: retired ? 'active' : 'disabled',
                    writerId: 'writer-1',
                    writerEpoch: 1,
                    writerEpochStatus: retired ? 'retired' : 'active',
                    subscriptionStatus: 'active',
                    validUntil: now.add(const Duration(days: 10)),
                    offlineGraceUntil: now.add(const Duration(days: 10)),
                    policyVersion: 1,
                    serverTime: now,
                    lastSyncAt: now,
                    lastSequence: 0,
                    recoveryAllowed: false,
                  ).toJson(),
                ),
                updatedAt: now,
              ),
            );
          },
        };

        for (final entry in scenarios.entries) {
          final db = AppDatabase.forTesting(NativeDatabase.memory());
          await setupTestInjection(testDb: db);
          final store = InMemoryDeviceLicenceStore();
          final repo = ActivationRepositoryImpl(
            db,
            mode: ActivationMode.production,
            credentials: testStaffPinCredentials(db),
            licenceStore: store,
            licenceVerifier: key.verifier,
          );
          await getIt.unregister<ActivationRepository>();
          getIt.registerSingleton<ActivationRepository>(repo);

          final validToken = key.sign(
            licencePayload(
              merchantId: 'prod-m1',
              branchId: 'prod-b1',
              deviceId: 'prod-d1',
              writerEpoch: 1,
            ),
          );
          await repo.completeLocalEnrollment(
            registration: _registration(licenceToken: validToken),
            deviceName: 'Signed writer',
            ownerPin: '7416',
          );
          await entry.value(db, store);

          final cubit = ActivationCubit(repo);
          await cubit.checkStatus();
          expect(cubit.state, isNot(isA<ActivationSuccess>()),
              reason: 'The activation UI must not announce success for ${entry.key}');
          await cubit.close();

          final router = createAppRouter(
            initialLocation: '/home',
            activationMode: ActivationMode.production,
          );
          await tester.pumpWidget(MiniBusinessOSApp(router: router));
          await _pumpRouter(tester);

          expect(
            router.routeInformationProvider.value.uri.path,
            {'expired', 'suspended', 'cached_suspended'}.contains(entry.key)
                ? '/subscription-restricted' : '/activation',
            reason: 'Scenario ${entry.key} must remain blocked from home',
          );
          expect(find.byType(MerchantHomeScreen), findsNothing);
          if (entry.key == 'expired' || entry.key == 'suspended') {
            expect(find.byKey(const Key('restricted-merchant-code')), findsOneWidget);
            if (entry.key == 'expired') {
              await tester.tap(find.byKey(const Key('restricted-sales')));
              await _pumpRouter(tester);
              expect(find.byKey(const Key('restricted-message')), findsOneWidget);
              expect(find.byType(ListTile), findsNothing);
              await tester.tap(find.byKey(const Key('restricted-backup')));
              await tester.pumpAndSettle();
              await tester.enterText(find.byKey(const Key('restricted-backup-passphrase')), 'safe-passphrase-123');
              await tester.enterText(find.byKey(const Key('restricted-backup-confirmation')), 'safe-passphrase-123');
              await tester.tap(find.byKey(const Key('restricted-backup-confirm')));
              await _pumpRouter(tester);
              expect(find.byKey(const Key('restricted-message')), findsOneWidget);
              expect(router.routeInformationProvider.value.uri.path, '/subscription-restricted');
            }
            router.go('/pos');
            await _pumpRouter(tester);
            expect(router.routeInformationProvider.value.uri.path, '/subscription-restricted');
            await store.save(StoredDeviceCredentials(licenceToken: validToken, production: true));
            repo.notifyStatusChanged();
            await _pumpRouter(tester);
            expect(router.routeInformationProvider.value.uri.path, '/home');
            expect((await repo.getActiveDevice())?.id, 'prod-d1');
          }
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          router.dispose();
          await db.close();
        }
      },
    );

    testWidgets('router refreshes on statusChanges for activation and revocation', (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await setupTestInjection(testDb: db);
      final repo = getIt<ActivationRepository>() as ActivationRepositoryImpl;

      final router = createAppRouter(
        initialLocation: '/home',
        activationMode: ActivationMode.production,
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MiniBusinessOSApp(router: router));
      await _pumpRouter(tester);
      expect(router.routeInformationProvider.value.uri.path, '/activation');

      await repo.completeLocalEnrollment(
        registration: _registration(),
        deviceName: 'QA Register',
        ownerPin: '7416',
      );
      repo.notifyStatusChanged();
      await _pumpRouter(tester);
      expect(router.routeInformationProvider.value.uri.path, '/home');
      expect(find.byType(MerchantHomeScreen), findsOneWidget);

      await db.update(db.devices).write(
        const DevicesCompanion(isActive: Value(false)),
      );
      repo.notifyStatusChanged();
      await _pumpRouter(tester);
      expect(router.routeInformationProvider.value.uri.path, '/activation');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });
}
