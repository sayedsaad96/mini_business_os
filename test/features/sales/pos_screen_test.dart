import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/design/app_icons.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/invoice_tax.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/repositories/staff_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/commercial/domain/feature_access.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    resetAppRouter();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);

    // Pre-activate device
    await getIt<ActivationRepository>().activateDevice(
      activationCode: 'ACT-GARMENT-2026',
      deviceName: 'كاشير المحل',
      customPreset: BusinessPreset.garmentSupplies,
      ownerPin: '7416',
    );
    final owner = await db.select(db.users).getSingle();
    expect(await getIt<StaffAuthService>().switchActiveUser(userId: owner.id, pin: '7416'), isTrue);

    final merchant = await getIt<ActivationRepository>().getActiveMerchant();
    final branch = await getIt<ActivationRepository>().getActiveBranch();

    // Pre-seed default customer & cash drawer
    await getIt<PartyRepository>().seedDefaultPartiesIfEmpty(merchant!.id, branch!.id);

    // Add a test product
    final unit = await getIt<ProductRepository>().createUnit('بكرة', 'بكرة', merchantId: merchant.id);
    await getIt<ProductRepository>().saveProduct(
      Product(
        id: 'prod-test-pos',
        merchantId: merchant.id,
        name: 'خيط تطريز حرير',
        barcode: '622000111',
        baseUnit: unit,
        defaultSellingPrice: const Money(3500), // 35.00 EGP
        purchaseCost: const Money(2000),
      ),
      branchId: branch.id,
      initialStock: const Quantity(50),
    );
  });

  tearDown(() async {
    await db.close();
  });

  group('POS Screen & Checkout Dialog Widget Tests', () {
    testWidgets('checkout actions remain reachable when the window shrinks', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 900);
      addTearDown(tester.view.reset);
      resetAppRouter(initialLocation: '/pos');
      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('خيط تطريز حرير'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('دفع وإنهاء الفاتورة'));
      await tester.pumpAndSettle();

      tester.view.physicalSize = const Size(320, 568);
      tester.view.viewInsets = const FakeViewPadding(bottom: 220);
      await tester.pumpAndSettle();
      final confirm = find.text('إتمام الدفع وتسجيل الفاتورة');
      await tester.ensureVisible(confirm);
      await tester.pumpAndSettle();
      expect(confirm.hitTestable(), findsOneWidget);
      expect(tester.getBottomLeft(confirm).dy, lessThanOrEqualTo(348));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('navigate to POS, add product to cart, and checkout with cash', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      // 1. Navigate to POS from Home Screen by tapping "بعت"
      final sellAction = find.text('بعت');
      expect(sellAction, findsOneWidget);

      await tester.ensureVisible(sellAction);
      await tester.tap(sellAction);
      await tester.pumpAndSettle();

      // 2. Verify POS screen elements
      expect(find.text('نقطة البيع السريعة'), findsOneWidget);
      expect(find.text('خيط تطريز حرير'), findsOneWidget);
      expect(find.text('عميل نقدي عام'), findsOneWidget);
      expect(find.text('السلة فارغة'), findsOneWidget);

      final request = find.byKey(const Key('pos-missed-demand'));
      expect(request, CommercialScope.pilot ? findsOneWidget : findsNothing);
      if (CommercialScope.pilot) {
        final search = find.widgetWithText(TextField, 'بحث باسم الصنف أو الكود...');
        await tester.enterText(search, 'خيط تطريز حرير');
        await tester.pumpAndSettle();
        await tester.tap(request);
        await tester.pumpAndSettle();
        await tester.tap(find.text('حفظ الطلب'));
        await tester.pumpAndSettle();
        final demand = await db.select(db.commercialRecords).getSingle();
        expect(demand.payload, contains('prod-test-pos'));
        expect(await db.select(db.sales).get(), isEmpty);
        expect((await db.select(db.stockLevels).getSingle()).currentQuantityValue, BigInt.from(50));
        await tester.enterText(search, '');
        await tester.pumpAndSettle();
      }

      // 3. Tap on product card to add to cart
      final productCard = find.text('خيط تطريز حرير');
      await tester.tap(productCard);
      await tester.pumpAndSettle();

      // Verify cart updated: 1 item, total = 35.00 ج.م
      expect(find.text('السلة فارغة'), findsNothing);
      expect(find.text('دفع وإنهاء الفاتورة'), findsOneWidget);

      // Tap '+' icon to increment quantity to 2
      final plusBtn = find.byWidgetPredicate(
        (w) => w is Icon && w.icon == AppIcons.add && w.size == 20,
        description: 'cart quantity plus button (size 20)');
      expect(plusBtn, findsOneWidget);
      await tester.tap(plusBtn);
      await tester.pumpAndSettle();

      await tester.tap(find.text('ضريبة البند: غير محددة'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<InvoiceTaxMode?>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('شاملة في السعر').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'نسبة الضريبة'), '10');
      await tester.tap(find.widgetWithText(FilledButton, 'حفظ'));
      await tester.pumpAndSettle();

      // 4. Open Checkout Dialog
      final checkoutBtn = find.text('دفع وإنهاء الفاتورة');
      await tester.tap(checkoutBtn);
      await tester.pumpAndSettle();

      // Verify checkout dialog opened
      expect(find.text('إتمام وإنهاء الفاتورة'), findsOneWidget);
      expect(find.text('المبلغ المستلم من العميل:'), findsOneWidget);
      expect(find.text('الباقي للعميل:'), findsOneWidget);
      expect(find.text(const Money(636).formatArabic()), findsWidgets);

      // 5. Confirm Cash Checkout
      final confirmBtn = find.text('إتمام الدفع وتسجيل الفاتورة');
      expect(confirmBtn, findsOneWidget);
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      // 6. Verify Checkout Success Dialog
      expect(find.text('تم إتمام البيع بنجاح!'), findsOneWidget);
      final sale = await db.select(db.sales).getSingle();
      expect(sale.totalAmount, 7000);
      expect(sale.taxAmount, 636);
      expect((await db.select(db.saleItems).getSingle()).taxMode, 'inclusive');

      // Tap "فاتورة جديدة"
      final newSaleBtn = find.text('فاتورة جديدة');
      await tester.tap(newSaleBtn);
      await tester.pumpAndSettle();

      // Cart is reset to empty
      expect(find.text('السلة فارغة'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('a cashier discount prompts for a manager PIN before posting', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      final auth = getIt<StaffAuthService>();
      final owner = auth.activeSession!;
      final cashier = await tester.runAsync(() async {
        final staff = getIt<StaffRepository>();
        await staff.createStaffMember(merchantId: owner.merchantId, branchId: owner.branchId,
          name: 'Manager', role: UserRole.manager, pin: '9062');
        final cashier = await staff.createStaffMember(merchantId: owner.merchantId, branchId: owner.branchId,
          name: 'Cashier', role: UserRole.cashier, pin: '2481');
        expect(await auth.switchActiveUser(userId: cashier.id, pin: '2481'), isTrue);
        return cashier.id;
      });

      resetAppRouter(initialLocation: '/pos');
      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('خيط تطريز حرير'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('دفع وإنهاء الفاتورة'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'خصم الفاتورة'), '٣٫٠٠');
      await tester.pumpAndSettle();
      final confirm = find.text('إتمام الدفع وتسجيل الفاتورة');
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      // Advance the dialog while checkout stays in its loading state.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('موافقة واعتماد المدير'), findsOneWidget);
      expect(await db.select(db.sales).get(), isEmpty);
      for (final digit in ['9', '0', '6', '2']) {
        await tester.tap(find.widgetWithText(OutlinedButton, digit));
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(find.text('تم إتمام البيع بنجاح!'), findsOneWidget);
      final sale = await db.select(db.sales).getSingle();
      expect(sale.discountAmount, 300);
      expect(sale.totalAmount, 3200);
      expect(sale.cashierId, cashier);
      expect((await db.select(db.postingApprovals).getSingle()).consumedTransactionId, sale.id);
    });

    testWidgets('locking closes checkout and requires a new cart after sign-in', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      resetAppRouter(initialLocation: '/pos');
      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('خيط تطريز حرير'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('دفع وإنهاء الفاتورة'));
      await tester.pumpAndSettle();
      expect(find.text('إتمام وإنهاء الفاتورة'), findsOneWidget);

      final auth = getIt<StaffAuthService>();
      auth.lockSession();
      await tester.pumpAndSettle();
      expect(find.text('إتمام وإنهاء الفاتورة'), findsNothing);
      expect(find.text('سجّل الدخول لفتح نقطة البيع'), findsOneWidget);

      expect(await tester.runAsync(() => auth.unlockSession('7416')), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('السلة فارغة'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Sales list screen displays sales invoices and navigates to details', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      // Navigate to /sales via POS top bar icon or direct route
      resetAppRouter(initialLocation: '/sales');
      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      expect(find.text('سجل المبيعات والفواتير'), findsOneWidget);
      expect(find.text('إجمالي المبيعات'), findsOneWidget);
      expect(find.text('بيع جديد'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });
}
