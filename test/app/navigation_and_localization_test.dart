import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/app/locale_cubit.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/repositories/staff_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';

import '../support/staff_pin_fixture.dart';

class _InMemoryLocaleStorage implements LocaleStorage {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String value) async {
    this.value = value;
  }
}

void main() {
  late AppDatabase db;
  late _InMemoryLocaleStorage localeStorage;
  late Merchant merchant;
  late Branch branch;
  late String ownerId;

  setUp(() async {
    resetAppRouter(initialLocation: '/home');
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);
    localeStorage = _InMemoryLocaleStorage();
    await getIt.unregister<LocaleCubit>();
    getIt.registerLazySingleton<LocaleCubit>(
      () => LocaleCubit(storage: localeStorage),
    );
    await getIt<ActivationRepository>().activateDevice(
      activationCode: 'ACT-GARMENT-2026',
      deviceName: 'Shell Test Register',
      ownerPin: '7416',
    );
    merchant = (await getIt<ActivationRepository>().getActiveMerchant())!;
    branch = (await getIt<ActivationRepository>().getActiveBranch())!;
    ownerId = (await db.select(db.users).get())
        .singleWhere((u) => u.role == 'owner')
        .id;
    expect(
      await getIt<StaffAuthService>().switchActiveUser(
        userId: ownerId,
        pin: '7416',
      ),
      isTrue,
    );
  });

  tearDown(() async => db.close());

  testWidgets('mobile renders bottom nav, + action FAB, more sheet and respects cashier permissions', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(const MiniBusinessOSApp());
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('mobile-bottom-nav')), findsOneWidget);
    expect(find.byKey(const Key('quick-action-fab')), findsOneWidget);
    expect(find.byKey(const Key('desktop-sidebar')), findsNothing);
    expect(find.byKey(const Key('desktop-sidebar-toggle')), findsNothing);
    expect(find.text('الرئيسية'), findsOneWidget);
    expect(find.text('المبيعات'), findsOneWidget);
    expect(find.text('الحسابات'), findsOneWidget);
    expect(find.text('المزيد'), findsOneWidget);

    // Owner sees /settings in More sheet.
    await tester.tap(find.text('المزيد'));
    await tester.pumpAndSettle();
    expect(find.text('إعدادات النشاط والضرائب'), findsAtLeastNWidgets(1));
    Navigator.of(tester.element(find.text('إعدادات النشاط والضرائب').last)).pop();
    await tester.pumpAndSettle();

    // Switch to cashier: restricted routes vanish from More sheet.
    final cashier = await getIt<StaffRepository>().createStaffMember(
      merchantId: merchant.id,
      branchId: branch.id,
      name: 'كاشير موبايل',
      role: UserRole.cashier,
      pin: '4321',
    );
    expect(
      await getIt<StaffAuthService>().switchActiveUser(
        userId: cashier.id,
        pin: '4321',
      ),
      isTrue,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('المزيد'));
    await tester.pumpAndSettle();
    expect(find.text('إعدادات النشاط والضرائب'), findsNothing);
    expect(find.text('فريق العمل والصلاحيات'), findsNothing);
    expect(find.text('النسخ الاحتياطي وحماية البيانات'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('desktop renders sidebar with settings and switches Arabic RTL to English LTR with persistence', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(const MiniBusinessOSApp());
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('desktop-sidebar')), findsOneWidget);
    expect(find.byKey(const Key('mobile-bottom-nav')), findsNothing);
    expect(
      Directionality.of(tester.element(find.byType(Scaffold).first)),
      TextDirection.rtl,
    );
    expect(find.text('بعت'), findsOneWidget);

    await tester.tap(find.byKey(const Key('language-toggle-button')));
    await tester.pumpAndSettle();

    expect(localeStorage.value, 'en');
    expect(
      Directionality.of(tester.element(find.byType(Scaffold).first)),
      TextDirection.ltr,
    );
    expect(find.text('Sold'), findsOneWidget);
    expect(find.text('Business & Tax Settings'), findsAtLeastNWidgets(1));

    // A fresh LocaleCubit restores persisted English locale.
    final restored = LocaleCubit(storage: localeStorage);
    await tester.pump();
    expect(restored.state, const Locale('en'));
    await restored.close();

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('desktop sidebar toggles visibility cleanly at wide and compact widths', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(const MiniBusinessOSApp());
    await tester.pumpAndSettle();

    final toggleFinder = find.byKey(const Key('desktop-sidebar-toggle'));
    final sidebarFinder = find.byKey(const Key('desktop-sidebar'));
    final mainScrollFinder = find.byType(SingleChildScrollView).first;

    expect(toggleFinder, findsOneWidget);
    expect(sidebarFinder, findsOneWidget);
    final initialWidth = tester.getSize(mainScrollFinder).width;
    expect(initialWidth, lessThan(1280));

    // Hide sidebar
    await tester.tap(toggleFinder);
    await tester.pumpAndSettle();

    expect(sidebarFinder, findsNothing);
    expect(tester.getSize(mainScrollFinder).width, 1280);
    expect(tester.takeException(), isNull);

    // Show sidebar again
    await tester.tap(toggleFinder);
    await tester.pumpAndSettle();

    expect(sidebarFinder, findsOneWidget);
    expect(tester.getSize(mainScrollFinder).width, initialWidth);
    expect(tester.takeException(), isNull);

    // Compact desktop width (800x900)
    tester.view.physicalSize = const Size(800, 900);
    await tester.pumpAndSettle();
    expect(sidebarFinder, findsOneWidget);
    final compactInitialWidth = tester.getSize(mainScrollFinder).width;
    expect(compactInitialWidth, lessThan(800));
    expect(tester.takeException(), isNull);

    await tester.tap(toggleFinder);
    await tester.pumpAndSettle();
    expect(sidebarFinder, findsNothing);
    expect(tester.getSize(mainScrollFinder).width, 800);
    expect(tester.takeException(), isNull);

    await tester.tap(toggleFinder);
    await tester.pumpAndSettle();
    expect(sidebarFinder, findsOneWidget);
    expect(tester.getSize(mainScrollFinder).width, compactInitialWidth);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
