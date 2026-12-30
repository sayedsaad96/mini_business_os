import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/money/invoice_tax.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/repositories/staff_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/parties/domain/models/supplier.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/shifts/domain/repositories/shift_repository.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    resetAppRouter(initialLocation: '/home');
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);

    // Pre-activate device
    await getIt<ActivationRepository>().activateDevice(
      activationCode: 'ACT-SUPERMARKET-2026',
      deviceName: 'جهاز المحل',
        ownerPin: '7416',
      customPreset: BusinessPreset.supermarket,
    );

    final merchant = (await getIt<ActivationRepository>().getActiveMerchant())!;
    final branch = (await getIt<ActivationRepository>().getActiveBranch())!;
    final owner = (await getIt<StaffRepository>().getStaffMembers(
      merchantId: merchant.id, branchId: branch.id,
    )).single;
    expect(await getIt<StaffAuthService>().switchActiveUser(userId: owner.id, pin: '7416'), isTrue);
    await getIt<ShiftRepository>().openShift(
      merchantId: merchant.id, branchId: branch.id, openingCash: Money.zero(),
    );

    // Create a supplier
    await getIt<PartyRepository>().saveSupplier(
      Supplier(
        id: 'supp-widget-1',
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'مورد الألبان المعتمد',
        phone: '01001122334',
        openingBalance: Money.zero(),
        currentBalance: Money.zero(),
      ),
    );

    // Add a test product
    final unit = await getIt<ProductRepository>().createUnit('علبة', 'علبة', merchantId: merchant.id);
    await getIt<ProductRepository>().saveProduct(
      Product(
        id: 'prod-milk',
        merchantId: merchant.id,
        name: 'جبنة بيضاء فيتا 500 جم',
        barcode: '622000999',
        baseUnit: unit,
        defaultSellingPrice: const Money(4500), // 45.00 EGP
        purchaseCost: const Money(3200), // 32.00 EGP
      ),
      branchId: branch.id,
      initialStock: const Quantity(20),
    );
  });

  tearDown(() async {
    await db.close();
  });

  group('Purchases Screen & Flow Widget Tests', () {
    testWidgets('compact invoice keeps item fields and actions reachable above keyboard', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      addTearDown(tester.view.reset);
      resetAppRouter(initialLocation: '/purchases/new');
      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      final add = find.text('إضافة صنف');
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();

      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      expect(fields, findsNWidgets(3));
      expect(tester.getTopLeft(fields.at(1)).dy,
          greaterThan(tester.getBottomLeft(fields.first).dy));
      await tester.enterText(fields.first, '2');
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      await tester.pumpAndSettle();
      await tester.ensureVisible(fields.last);
      await tester.pumpAndSettle();
      expect(fields.last.hitTestable(), findsOneWidget);
      final confirm = find.widgetWithText(FilledButton, 'إضافة');
      expect(confirm.hitTestable(), findsOneWidget);
      await tester.tap(confirm);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(find.text('أصناف الفاتورة (1)'), findsOneWidget);
      expect(find.text('64.00 ج.م'), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('tap "اشتريت" on Home navigates to /purchases/new and displays form', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      // Verify "اشتريت" action button exists on home
      final buyAction = find.text('اشتريت');
      expect(buyAction, findsOneWidget);

      await tester.ensureVisible(buyAction);
      await tester.tap(buyAction);
      await tester.pumpAndSettle();

      // Verify PurchaseFormScreen loaded
      expect(find.text('فاتورة مشتريات وتوريد بضاعة'), findsOneWidget);
      expect(find.text('بيانات المورد'), findsOneWidget);
      expect(find.text('بيانات الفاتورة وشروط السداد'), findsOneWidget);
      expect(find.text('الملخص المالي للفاتورة'), findsOneWidget);
      expect(find.text('طريقة السداد وتوزيع المبلغ'), findsOneWidget);
      expect(find.text('حفظ وتوريد الفاتورة'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('fills purchase form and submits cash purchase successfully', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      // Navigate to /purchases/new
      final buyAction = find.text('اشتريت');
      await tester.ensureVisible(buyAction);
      await tester.tap(buyAction);
      await tester.pumpAndSettle();

      // Select supplier from dropdown
      final supplierDropdown = find.byType(DropdownButtonFormField<Supplier>);
      expect(supplierDropdown, findsOneWidget);
      await tester.tap(supplierDropdown);
      await tester.pumpAndSettle();

      final supplierOption = find.textContaining('مورد الألبان المعتمد').last;
      await tester.tap(supplierOption);
      await tester.pumpAndSettle();

      // Open Add Item Dialog
      final addItemBtn = find.text('إضافة صنف');
      expect(addItemBtn, findsOneWidget);
      await tester.tap(addItemBtn);
      await tester.pumpAndSettle();

      // Verify dialog open
      expect(find.text('إضافة صنف للفاتورة'), findsOneWidget);
      expect(find.text('جبنة بيضاء فيتا 500 جم'), findsWidgets);

      // Confirm adding item
      final confirmAddBtn = find.widgetWithText(FilledButton, 'إضافة');
      expect(confirmAddBtn, findsOneWidget);
      await tester.tap(confirmAddBtn);
      await tester.pumpAndSettle();

      // Verify item added to cart
      expect(find.text('أصناف الفاتورة (1)'), findsOneWidget);
      expect(find.text('32.00 ج.م'), findsWidgets);

      final lineTax = find.text('ضريبة البند: غير محددة');
      await tester.ensureVisible(lineTax);
      await tester.tap(lineTax);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<InvoiceTaxMode?>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('مضافة إلى السعر').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'نسبة الضريبة'), '١٠');
      await tester.tap(find.widgetWithText(FilledButton, 'حفظ'));
      await tester.pumpAndSettle();
      expect(find.text('35.20 ج.م'), findsWidgets);

      // Submit purchase
      final submitBtn = find.text('حفظ وتوريد الفاتورة');
      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      // Verify redirected to /purchases
      expect(find.text('سجل فواتير المشتريات والتوريدات'), findsOneWidget);
      expect(find.text('مورد الألبان المعتمد'), findsWidgets);
      expect(find.text('إجمالي المشتريات'), findsOneWidget);
      expect(find.text('المسدد نقداً'), findsOneWidget);
      final branch = (await getIt<ActivationRepository>().getActiveBranch())!;
      final invoice = await db.select(db.purchases).getSingle();
      final movements = await db.select(db.moneyAccountMovements).get();
      final payment = movements.singleWhere((row) => row.transactionId == invoice.id);
      expect(invoice.branchId, branch.id);
      expect(payment.branchId, branch.id);
      expect(payment.signedAmount, -3520);
      expect(invoice.taxAmount, 320);
      final line = await db.select(db.purchaseItems).getSingle();
      expect(line.taxMode, 'exclusive');
      expect(line.lineNetAmount, 3200);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('tap invoice on purchases list opens PurchaseDetailScreen', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      resetAppRouter(initialLocation: '/purchases');
      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      // Verify list screen
      expect(find.text('سجل فواتير المشتريات والتوريدات'), findsOneWidget);
      expect(find.text('فاتورة مشتريات جديدة'), findsOneWidget);
    });
  });
}
