import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/data/services/commercial_client.dart';
import 'package:mini_business_os/features/activation/data/services/device_licence_store_impl.dart';
import 'package:mini_business_os/features/activation/domain/services/device_licence_store.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/models/unit.dart';
import 'package:mini_business_os/features/products/domain/services/replacement_pricing.dart';
import 'package:mini_business_os/features/sales/domain/models/cart.dart';
import 'package:mini_business_os/features/sales/presentation/widgets/replacement_alert.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/models/app_capability.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/repositories/staff_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/commercial/domain/feature_access.dart';
import 'package:mini_business_os/features/commercial/presentation/commercial_tools.dart';
import 'package:mini_business_os/features/products/presentation/screens/replacement_pricing_screen.dart';
import 'package:mini_business_os/features/purchases/presentation/screens/purchase_planner_screen.dart';
import 'package:mini_business_os/features/sales/presentation/widgets/missed_demand_dialog.dart';
import 'package:mini_business_os/features/sales/presentation/widgets/missed_demand_screen.dart';

import 'package:mini_business_os/features/owner/presentation/widgets/opportunities_view.dart';

import '../../support/licence_fixture.dart';
import '../../support/staff_pin_fixture.dart';

void main() {
  late AppDatabase db;
  late CommercialScope scope;
  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);
    await getIt<ActivationRepository>().activateDevice(
      activationCode: 'ACT-GARMENT-2026',
      deviceName: 'Till',
      ownerPin: '7416',
    );
    final owner = await db.select(db.users).getSingle();
    expect(
      await getIt<StaffAuthService>().switchActiveUser(
        userId: owner.id,
        pin: '7416',
      ),
      isTrue,
    );
    final session = getIt<StaffAuthService>().activeSession!;
    scope = CommercialScope.forTesting(
      db,
      session.merchantId,
      session.branchId,
      session.userId,
    );
  });
  tearDown(() async {
    await db.close();
  });
  testWidgets('a linked register only exposes its signed plan, even in debug', (
    tester,
  ) async {
    final key = TestLicenceKey();
    final store = InMemoryDeviceLicenceStore(productionPinned: true);
    final session = getIt<StaffAuthService>().activeSession!;
    getIt.registerSingleton(
      CommercialClient('https://example.invalid', store, key.verifier),
    );
    addTearDown(() => getIt.unregister<CommercialClient>());
    expect(CommercialScope.pilot, isFalse);
    Future<CommercialScope?> access() => CommercialScope.current(
      ValueFeature.lostSales,
      AppCapability.viewReports,
    );
    expect(await access(), isNull);

    Future<void> issue({String? branch, String status = 'active'}) async {
      final payload = licencePayload(
        merchantId: session.merchantId,
        branchId: branch ?? session.branchId,
        deviceId: session.deviceId,
        status: status,
      );
      await store.save(
        StoredDeviceCredentials(
          production: true,
          licenceToken: key.sign({
            ...payload,
            'value_features': ['lost_sales'],
          }),
        ),
      );
    }

    await issue();
    final granted = await access();
    expect(granted, isNotNull);
    expect(
      await CommercialScope.current(
        ValueFeature.verticalTools,
        AppCapability.manageInventory,
      ),
      isNull,
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(children: [CommercialTools(), OwnerTools()]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(OutlinedButton), findsOneWidget);
    expect(find.text('المبيعات الضائعة'), findsOneWidget);
    expect(find.text('لفات القماش'), findsNothing);
    expect(find.byType(OpportunitiesView), findsNothing);

    await issue(branch: 'another-branch');
    expect(await access(), isNull);
    await issue(status: 'suspended');
    expect(await access(), isNull);
    expect(
      await granted!.allows(ValueFeature.lostSales, AppCapability.viewReports),
      isFalse,
    );
    getIt<ActivationRepository>().notifyStatusChanged();
    await tester.pumpAndSettle();
    expect(find.text('المبيعات الضائعة'), findsNothing);
  });

  testWidgets('owner opportunities fit a narrow window', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: OpportunitiesView(scope: scope)));
    await tester.pumpAndSettle();
    expect(find.text('افتح التفاصيل'), findsOneWidget);
    await tester.tap(find.text('أجّل ٢٤ ساعة'));
    await tester.pumpAndSettle();
    expect(find.text('افتح التفاصيل'), findsNothing);
    await tester.tap(find.text('مؤجلة'));
    await tester.pumpAndSettle();
    expect(find.text('سجل المراجعة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'review uses each discount share and never exposes supplier costs',
    (tester) async {
      final m = scope.merchantId, b = scope.branchId;
      await db.customStatement(
        "INSERT INTO units(id,merchant_id,branch_id,name,symbol) VALUES ('u',?,?,'Piece','pc')",
        [m, b],
      );
      await db.customStatement(
        "INSERT INTO products(id,merchant_id,branch_id,name,base_unit_id,default_selling_price,purchase_cost) VALUES ('p',?,?,'Item','u',10000,7500)",
        [m, b],
      );
      await db.customStatement(
        "INSERT INTO suppliers(id,merchant_id,branch_id,name) VALUES ('s',?,?,'Supplier')",
        [m, b],
      );
      final now = DateTime.now();
      await ReplacementPricing(scope).saveQuote(
        ReplacementQuote.manual(
          id: 'q',
          productId: 'p',
          supplierId: 's',
          packPriceMinor: 9300,
          packSize: 1,
          observedAt: now.subtract(const Duration(days: 1)),
          expiresAt: now.add(const Duration(days: 1)),
          currency: 'EGP',
        ),
      );
      final u = Unit(id: 'u', merchantId: m, name: 'Piece', symbol: 'pc');
      final p = Product(
        id: 'p',
        merchantId: m,
        name: 'Item',
        baseUnit: u,
        defaultSellingPrice: const Money(10000),
        purchaseCost: const Money(7500),
      );
      Future<void> showAlert(int discount) async {
        final cart = Cart(
          items: [
            for (final id in ['a', 'b'])
              CartItem(
                id: id,
                product: p,
                unit: u,
                quantity: const Quantity(1),
                unitPrice: p.defaultSellingPrice,
                costPrice: p.purchaseCost,
              ),
          ],
          invoiceDiscount: Money(discount),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ReplacementAlert(scope: scope, cart: cart),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      final alert = find.byKey(const Key('replacement-price-review-alert'));
      await showAlert(1000);
      expect(alert, findsNothing);
      await showAlert(2000);
      expect(alert, findsOneWidget);
      expect(find.textContaining('93'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'local commercial cards follow staff roles and reject an old session',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(children: [CommercialTools(), OwnerTools()]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byType(OutlinedButton),
        CommercialScope.pilot ? findsNWidgets(3) : findsNothing,
      );
      expect(
        find.byType(OpportunitiesView),
        CommercialScope.pilot ? findsOneWidget : findsNothing,
      );
      if (CommercialScope.pilot) {
        expect(find.text('البضاعة الراكدة'), findsOneWidget);
        expect(find.text('متابعة اليوم'), findsOneWidget);
        expect(find.text('مراجعة العمليات'), findsOneWidget);
        await tester.tap(find.text('كل الفرص والتقرير الشهري'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('تقرير القيمة الشهري'));
        await tester.pumpAndSettle();
        expect(find.text('صافي المبيعات المرتبطة'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.pageBack();
        await tester.pumpAndSettle();
        final access = await CommercialScope.current(
          ValueFeature.replacementCost,
          AppCapability.manageProducts,
        );
        expect(access, isNotNull);
        final cashier = await getIt<StaffRepository>().createStaffMember(
          merchantId: scope.merchantId,
          branchId: scope.branchId,
          name: 'Cashier',
          role: UserRole.cashier,
          pin: '4781',
        );
        expect(
          await getIt<StaffAuthService>().switchActiveUser(
            userId: cashier.id,
            pin: '4781',
          ),
          isTrue,
        );
        await tester.pumpAndSettle();
        expect(find.byType(OutlinedButton), findsNothing);
        expect(find.byType(OpportunitiesView), findsNothing);
        expect(find.text('البضاعة الراكدة'), findsNothing);
        expect(find.text('متابعة اليوم'), findsNothing);
        expect(find.text('مراجعة العمليات'), findsNothing);
        expect(find.text('ملخص المالك اليومي'), findsNothing);
        await expectLater(
          access!.require(
            ValueFeature.replacementCost,
            AppCapability.manageProducts,
          ),
          throwsStateError,
        );
        expect(
          await CommercialScope.current(
            ValueFeature.replacementCost,
            AppCapability.viewProfitReports,
          ),
          isNull,
        );
        expect(
          await CommercialScope.current(
            ValueFeature.lostSales,
            AppCapability.createSale,
          ),
          isNotNull,
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  for (final direction in TextDirection.values) {
    testWidgets('phase one screens fit 320 logical pixels $direction', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final page in [
        MissedDemandScreen(scope: scope),
        ReplacementPricingScreen(scope: scope),
        PurchasePlannerScreen(scope: scope),
        Scaffold(
          body: MissedDemandDialog(scope: scope, initialName: 'Fabric'),
        ),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: direction,
              child: MediaQuery(
                data: const MediaQueryData(
                  size: Size(320, 640),
                  textScaler: TextScaler.linear(1.2),
                ),
                child: page,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: page.runtimeType.toString(),
        );
        expect(find.byType(CircularProgressIndicator), findsNothing);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
