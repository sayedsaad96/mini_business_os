import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/app/locale_cubit.dart';
import 'package:mini_business_os/app/screens/merchant_home_screen.dart';
import 'package:mini_business_os/app/theme_cubit.dart';
import 'package:mini_business_os/core/config/activation_mode.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/data/repositories/activation_repository_impl.dart';
import 'package:mini_business_os/features/activation/domain/models/activation_registration.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/data/repositories/policy_repository_impl.dart';
import 'package:mini_business_os/features/auth/domain/models/policy_limit.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/repositories/policy_repository.dart';
import 'package:mini_business_os/features/auth/domain/repositories/staff_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/backup/data/services/backup_file_codec.dart';
import 'package:mini_business_os/features/backup/data/repositories/backup_repository_impl.dart';
import 'package:mini_business_os/features/backup/data/services/backup_deserializer.dart';
import 'package:mini_business_os/features/backup/data/services/backup_serializer.dart';
import 'package:mini_business_os/features/backup/domain/repositories/backup_repository.dart';
import 'package:mini_business_os/features/parties/domain/models/supplier.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/shifts/domain/repositories/shift_repository.dart';

import '../test/support/staff_pin_fixture.dart';

class _FailSecondPolicyWrite extends PolicyRepositoryImpl {
  _FailSecondPolicyWrite(super.db);
  int _calls = 0;

  @override
  Future<void> savePolicy(PolicyLimit policy) async {
    if (++_calls == 2) {
      throw StateError('QA simulated manager write failure');
    }
    await super.savePolicy(policy);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('A01: enrolled production device routes to Home on desktop', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1264, 714);
    addTearDown(tester.view.reset);

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await setupTestInjection(testDb: db);
    await getIt.unregister<LocaleCubit>();
    getIt.registerSingleton<LocaleCubit>(
      LocaleCubit(initialLocale: const Locale('en')),
    );
    await getIt.unregister<ThemeCubit>();
    getIt.registerSingleton<ThemeCubit>(
      ThemeCubit()..setMode(ThemeMode.dark),
    );

    final repo = getIt<ActivationRepository>() as TwoStepActivationRepository;
    await repo.completeLocalEnrollment(
      registration: ActivationRegistration(
        merchantId: 'qa-prod-m',
        branchId: 'qa-prod-b',
        deviceId: 'qa-prod-d',
        writerId: 'qa-prod-w',
        merchantCode: 'QA',
        businessName: 'QA Production Shop',
        branchCode: 'B1',
        branchName: 'Main Branch',
        businessPresetCode: 'supermarket',
        entitlementExpiresAt: DateTime.utc(2030),
        entitlementSignature: 'fixture',
      ),
      deviceName: 'QA Desktop',
      ownerPin: '7416',
    );

    final router = createAppRouter(activationMode: ActivationMode.production);
    addTearDown(router.dispose);
    await tester.pumpWidget(MiniBusinessOSApp(router: router));
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(router.routeInformationProvider.value.uri.path, '/home');
    expect(find.byType(MerchantHomeScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets(
    'A02/A03/A04/A07/B01-B04: chained desktop workflow in dark mode 1264x714',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1264, 714);
      addTearDown(tester.view.reset);

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await setupTestInjection(testDb: db);
      await getIt.unregister<LocaleCubit>();
      getIt.registerSingleton<LocaleCubit>(
        LocaleCubit(initialLocale: const Locale('en')),
      );
      await getIt.unregister<ThemeCubit>();
      getIt.registerSingleton<ThemeCubit>(
        ThemeCubit()..setMode(ThemeMode.dark),
      );

      await getIt<ActivationRepository>().activateDevice(
        activationCode: 'ACT-SUPERMARKET-2026',
        deviceName: 'QA Desktop',
        ownerPin: '7416',
      );
      final merchant = (await getIt<ActivationRepository>().getActiveMerchant())!;
      final branch = (await getIt<ActivationRepository>().getActiveBranch())!;
      final owner = await db.select(db.users).getSingle();
      expect(
        await getIt<StaffAuthService>().switchActiveUser(
          userId: owner.id,
          pin: '7416',
        ),
        isTrue,
      );

      // A02: Encrypted backup restore preserves tightened access restrictions.
      await db.into(db.branches).insert(
        BranchesCompanion.insert(
          id: 'qa-branch-B',
          merchantId: merchant.id,
          name: 'Branch B',
          branchCode: 'B',
        ),
      );
      final staff = getIt<StaffRepository>();
      final cashier = await staff.createStaffMember(
        merchantId: merchant.id,
        branchId: branch.id,
        branchIds: [branch.id, 'qa-branch-B'],
        name: 'QA Cashier',
        role: UserRole.cashier,
        pin: '3827',
      );
      final policies = getIt<PolicyRepository>();
      await policies.saveStaffPolicyOverride(
        merchantId: merchant.id,
        userId: cashier.id,
        maxDiscountPercent: 20,
      );
      final directory = await Directory.systemTemp.createTemp('mbos-qa-restore-');
      addTearDown(() => directory.delete(recursive: true));
      await getIt.unregister<BackupRepository>();
      final backup = BackupRepositoryImpl(
        getIt<BackupSerializer>(),
        getIt<BackupDeserializer>(),
        db: db,
        backupDirectory: directory,
      );
      getIt.registerSingleton<BackupRepository>(backup);
      final snap = await backup.createBackupPackage(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      const pass = 'QA fixture long temporary passphrase 2026';
      final sealed = await const BackupFileCodec().seal(snap, pass);
      await staff.setBranchMemberships(
        userId: cashier.id,
        branchIds: [branch.id],
      );
      await policies.saveStaffPolicyOverride(
        merchantId: merchant.id,
        userId: cashier.id,
        maxDiscountPercent: 2,
      );
      final router = createAppRouter(initialLocation: '/home');
      addTearDown(router.dispose);
      await tester.pumpWidget(MiniBusinessOSApp(router: router));
      await tester.pumpAndSettle();
      router.push('/backup');
      await tester.pumpAndSettle();

      Future<void> press(Finder button) async {
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      await press(find.byKey(const Key('restore_backup_button')));
      await tester.enterText(find.byType(TextField), sealed.content);
      await press(find.text('Inspect & Continue'));
      await tester.enterText(find.byKey(const Key('backup_passphrase')), pass);
      await press(find.text('Continue'));
      await press(find.text('Proceed to Restore'));
      await press(find.text('Confirm Restore Now'));
      await tester.enterText(find.byKey(const Key('backup_passphrase')), pass);
      await tester.enterText(find.byKey(const Key('backup_passphrase_confirm')), pass);
      await press(find.text('Continue'));
      expect(await directory.list().where((f) => f.path.endsWith('.mbos')).length, 1);
      router.pop();
      await tester.pumpAndSettle();
      expect(await staff.getBranchMemberships(cashier.id), [branch.id]);
      expect(
        (await policies.getEffectivePolicyForUser(
          merchantId: merchant.id,
          userId: cashier.id,
          role: UserRole.cashier,
        )).maxDiscountPercent,
        2,
      );
      final restoreAudit = await (db.select(db.auditLogs)
            ..where((row) => row.action.equals('backup_restored')))
          .getSingle();
      expect(
        (jsonDecode(restoreAudit.detailsJson!) as Map)['accessStatePreserved'],
        isTrue,
      );

      // Prepare shift & product (rice, 9.00 EGP retail, 5.00 EGP cost, qty 6).
      await getIt<ShiftRepository>().openShift(
        merchantId: merchant.id,
        branchId: branch.id,
        openingCash: Money.zero(),
      );
      final unit = await getIt<ProductRepository>().createUnit(
        'Piece',
        'pc',
        merchantId: merchant.id,
      );
      await getIt<ProductRepository>().saveProduct(
        Product(
          id: 'prod-rice',
          merchantId: merchant.id,
          name: 'rice',
          barcode: '622000111',
          baseUnit: unit,
          defaultSellingPrice: const Money(900),
          purchaseCost: const Money(500),
        ),
        branchId: branch.id,
        initialStock: const Quantity(6),
      );

      // A03 & A04: Invalid policy rejected + injected second write rolls back.
      router.push('/staff/policies');
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '125');
      ScaffoldMessenger.of(tester.element(find.text('Save Policies'))).clearSnackBars();
      await tester.pumpAndSettle();
      await press(find.text('Save Policies'));
      expect(find.text('Enter a percentage between 0 and 100'), findsOneWidget);
      expect(await db.select(db.policyLimits).get(), isEmpty);
      expect(
        find.text('Permission policies saved and applied successfully'),
        findsNothing,
      );

      // Re-open after swapping DI so PolicySettingsCubit binds the failing repo.
      router.pop();
      await tester.pumpAndSettle();
      await getIt.unregister<PolicyRepository>();
      getIt.registerSingleton<PolicyRepository>(_FailSecondPolicyWrite(db));
      router.push('/staff/policies');
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '17');
      await tester.ensureVisible(find.text('Save Policies'));
      ScaffoldMessenger.of(tester.element(find.text('Save Policies'))).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Policies'));
      await tester.pumpAndSettle();
      expect(await db.select(db.policyLimits).get(), isEmpty);
      expect(find.textContaining('Failed to save policy'), findsOneWidget);
      expect(
        find.text('Permission policies saved and applied successfully'),
        findsNothing,
      );

      // Re-open with normal policy repo and save valid limits atomically.
      router.pop();
      await tester.pumpAndSettle();
      await getIt.unregister<PolicyRepository>();
      getIt.registerSingleton<PolicyRepository>(policies);
      router.push('/staff/policies');
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '10');
      await tester.ensureVisible(find.text('Save Policies'));
      ScaffoldMessenger.of(tester.element(find.text('Save Policies'))).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Policies'));
      await tester.pumpAndSettle();
      expect(await db.select(db.policyLimits).get(), hasLength(2));
      router.pop();
      await tester.pumpAndSettle();

      // A07: Customer form rejects malformed amounts and saves exact decimals.
      router.push('/parties/customers/new');
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Test Customer');
      await tester.enterText(find.byType(TextField).at(2), '12.3.4');
      await tester.enterText(find.byType(TextField).last, '5.0.5');
      await tester.ensureVisible(find.text('Save Customer'));
      ScaffoldMessenger.of(tester.element(find.text('Save Customer'))).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Customer'));
      await tester.pumpAndSettle();
      expect(find.textContaining('valid non-negative amount'), findsNWidgets(2));
      expect(
        (await db.select(db.customers).get())
            .where((c) => c.name == 'Test Customer'),
        isEmpty,
      );
      await tester.enterText(find.byType(TextField).at(2), '12.34');
      await tester.enterText(find.byType(TextField).last, '5.05');
      await tester.ensureVisible(find.text('Save Customer'));
      ScaffoldMessenger.of(tester.element(find.text('Save Customer'))).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Customer'));
      await tester.pumpAndSettle();
      final savedCustomer = (await db.select(db.customers).get())
          .singleWhere((c) => c.name == 'Test Customer');
      expect(savedCustomer.creditLimit, 1234);
      expect(savedCustomer.currentBalance, 505);

      // B01: Home -> POS sale (rice x2 = 18.00) -> Back to Home reconciles.
      expect(router.routeInformationProvider.value.uri.path, '/home');
      ScaffoldMessenger.of(tester.element(find.text('Sold'))).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sold'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('rice').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('rice').first);
      await tester.pumpAndSettle();
      ScaffoldMessenger.of(tester.element(find.text('Pay & Checkout'))).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pay & Checkout'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Complete Payment & Save Invoice'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New Sale'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('18.00 EGP'), findsNWidgets(2));
      expect(find.text('1 low stock'), findsOneWidget);

      // B02: Home -> Bought -> New Supplier "qa" immediately selectable.
      await tester.tap(find.text('Bought'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Item'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New Supplier'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'qa');
      await tester.ensureVisible(find.text('Save Supplier'));
      await tester.tap(find.text('Save Supplier'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<DropdownButtonFormField<Supplier>>(
              find.byType(DropdownButtonFormField<Supplier>),
            )
            .initialValue
            ?.name,
        'qa',
      );

      // B03: Save & Receive credit 5.00 EGP preserves Home ancestor.
      await tester.ensureVisible(find.text('Credit'));
      await tester.tap(find.text('Credit'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save & Receive Invoice'));
      ScaffoldMessenger.of(tester.element(find.text('Save & Receive Invoice'))).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save & Receive Invoice'));
      await tester.pumpAndSettle();
      expect(
        router.routerDelegate.currentConfiguration.matches.last.matchedLocation,
        '/purchases',
      );
      expect(router.canPop(), isTrue);
      expect(find.textContaining('Due: 5.00 EGP'), findsOneWidget);

      // B04: Detail -> Full supplier return -> Detail & List immediately 0 due.
      await tester.tap(find.text('qa').first);
      await tester.pumpAndSettle();
      final returnBtn = find.text('Return to Supplier');
      await tester.ensureVisible(returnBtn);
      await tester.tap(returnBtn);
      await tester.pumpAndSettle();
      final deduct = find.text('Deduct from Supplier Payable Balance');
      await tester.ensureVisible(deduct);
      await tester.tap(deduct);
      await tester.pumpAndSettle();
      final confirmReturn = find.text('Confirm & Save Return');
      await tester.ensureVisible(confirmReturn);
      ScaffoldMessenger.of(tester.element(confirmReturn)).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.tap(confirmReturn);
      await tester.pumpAndSettle();

      final dueLabel = find.text('Remaining (Supplier Due):');
      expect(dueLabel, findsOneWidget);
      final dueRow = find.ancestor(of: dueLabel, matching: find.byType(Row));
      expect(
        find.descendant(of: dueRow, matching: find.text('0.00 EGP')),
        findsOneWidget,
      );

      // Escape back to list -> immediately 0 due -> Alt+Left back to Home.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(
        router.routerDelegate.currentConfiguration.matches.last.matchedLocation,
        '/purchases',
      );
      expect(find.textContaining('Due: 5.00 EGP'), findsNothing);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(
        router.routerDelegate.currentConfiguration.matches.last.matchedLocation,
        '/home',
      );
      expect(find.text('18.00 EGP'), findsNWidgets(2));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
