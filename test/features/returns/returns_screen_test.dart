import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/parties/domain/models/customer.dart';
import 'package:mini_business_os/features/parties/domain/models/money_account.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/models/unit.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/returns/presentation/screens/exchange_screen.dart';
import 'package:mini_business_os/features/returns/presentation/screens/return_form_screen.dart';
import 'package:mini_business_os/features/returns/presentation/screens/returns_list_screen.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_invoice.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_item.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_payment.dart';
import 'package:mini_business_os/features/sales/domain/repositories/sale_repository.dart';
import 'package:mini_business_os/features/sales/presentation/screens/sale_detail_screen.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  late AppDatabase db;
  late String merchantId;
  late String branchId;
  late String saleId;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);

    final actRepo = getIt<ActivationRepository>();
    await actRepo.activateDevice(
      activationCode: 'ACT-GENERAL-2026',
      deviceName: 'POS 1',
      customPreset: BusinessPreset.supermarket,
      ownerPin: '7416',
    );
    final owner = await db.select(db.users).getSingle();
    expect(await getIt<StaffAuthService>().switchActiveUser(userId: owner.id, pin: '7416'), isTrue);

    final merchant = await actRepo.getActiveMerchant();
    final branch = await actRepo.getActiveBranch();
    merchantId = merchant!.id;
    branchId = branch!.id;

    final partyRepo = getIt<PartyRepository>();
    await partyRepo.saveMoneyAccount(
      MoneyAccount(
        id: 'acc-drawer-1',
        merchantId: merchantId,
        branchId: branchId,
        name: 'درج الكاشير',
        type: MoneyAccountType.cash,
        openingBalance: const Money(50000),
        currentBalance: const Money(50000),
        isDefault: true,
        isActive: true,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );

    await partyRepo.saveCustomer(
      Customer(
        id: 'cust-1',
        merchantId: merchantId,
        branchId: branchId,
        name: 'عميل نقدي تجريبي',
        currentBalance: const Money(0),
        openingBalance: const Money(0),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );

    await db.into(db.units).insert(UnitsCompanion.insert(
      id: 'u-bottle',
      merchantId: merchantId,
      branchId: Value(branchId),
      name: 'زجاجة',
      symbol: 'زجاجة',
    ));
    final productRepo = getIt<ProductRepository>();
    await productRepo.saveProduct(
      Product(
        id: 'p-item-1',
        merchantId: merchantId,
        name: 'زيت عباد الشمس 1 لتر',
        barcode: '62210011',
        baseUnit: Unit(id: 'u-bottle', merchantId: merchantId, name: 'زجاجة', symbol: 'زجاجة'),
        purchaseCost: const Money(4000),
        defaultSellingPrice: const Money(5500),
        minSellingPrice: const Money(5000),
      ),
      branchId: branchId,
      initialStock: const Quantity(50, scale: 1),
    );

    final saleRepo = getIt<SaleRepository>();
    saleId = 'sale-scr-1';
    await saleRepo.checkoutSale(
      sale: SaleInvoice(
        id: saleId,
        merchantId: merchantId,
        branchId: branchId,
        invoiceNumber: 'INV-2026-001',
        customerId: 'cust-1',
        customerName: 'عميل نقدي تجريبي',
        subtotal: const Money(11000),
        discountAmount: const Money(0),
        taxAmount: const Money(0),
        totalAmount: const Money(11000),
        paidAmount: const Money(11000),
        remainingAmount: const Money(0),
        paymentStatus: PaymentStatus.paid,
        status: SaleStatus.completed,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
      items: [
        SaleItem(
          id: 'si-scr-1',
          saleId: saleId,
          productId: 'p-item-1',
          productName: 'زيت عباد الشمس 1 لتر',
          unitId: 'u-bottle',
          unitName: 'زجاجة',
          quantity: const Quantity(2, scale: 1),
          unitPrice: const Money(5500),
          totalPrice: const Money(11000),
          createdAt: DateTime.now(),
        ),
      ],
      payments: [
        SalePayment(
          id: 'pay-scr-1',
          merchantId: merchantId,
          branchId: branchId,
          saleId: saleId,
          moneyAccountId: 'acc-drawer-1',
          amount: const Money(11000),
          paymentMethod: PaymentMethod.cash,
          createdAt: DateTime.now(),
        ),
      ],
    );
  });

  tearDown(() async {
    await db.close();
  });

  group('Returns Presentation Screens Tests', () {
    testWidgets('ReturnsListScreen renders header, filters and empty state', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ReturnsListScreen(),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('سجل المرتجعات والاستبدال'), findsOneWidget);
      expect(find.text('الكل'), findsOneWidget);
      expect(find.text('مرتجعات مبيعات'), findsOneWidget);
      expect(find.text('مرتجعات مشتريات'), findsOneWidget);
      expect(find.text('لا توجد عمليات إرجاع أو استبدال مسجلة'), findsOneWidget);
    });

    testWidgets('ReturnFormScreen renders loaded sale items and refund options', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: ReturnFormScreen(saleId: saleId),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('تسجيل مرتجع مبيعات'), findsOneWidget);
      expect(find.text('فاتورة أصلية: INV-2026-001'), findsOneWidget);
      expect(find.text('زيت عباد الشمس 1 لتر'), findsOneWidget);
      expect(find.text('طريقة رد وتسوية المبلغ'), findsOneWidget);
      expect(find.text('تأكيد وحفظ المرتجع'), findsOneWidget);
    });

    testWidgets('ExchangeScreen renders returned items and exchange sections', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: ExchangeScreen(saleId: saleId),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('عملية استبدال أصناف (Exchange)'), findsOneWidget);
      expect(find.text('١. الأصناف المرتجعة المستلمة'), findsOneWidget);
      expect(find.text('٢. الأصناف البديلة الجديدة'), findsOneWidget);
      expect(find.text('٣. صافي الفارق المالي'), findsOneWidget);
      expect(find.text('إضافة صنف بديل من الكتالوج'), findsOneWidget);

      await tester.tap(find.byTooltip('تعديل الكمية المرتجعة'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'الكمية'), '١');
      await tester.tap(find.text('تأكيد الكمية'));
      await tester.pumpAndSettle();
      expect(find.text('الإجمالي: ${const Money(5500).formatted}'), findsOneWidget);
    });

    testWidgets('SaleDetailScreen displays Return, Exchange, and Void action buttons', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: SaleDetailScreen(saleId: saleId),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('فاتورة رقم: INV-2026-001'), findsOneWidget);
      expect(find.text('إرجاع أصناف'), findsOneWidget);
      expect(find.text('استبدال'), findsOneWidget);
      expect(find.text('إلغاء الفاتورة بالكامل (Void)'), findsOneWidget);
    });

    testWidgets('owner previews and confirms a lower price from the invoice', (tester) async {
      const creditSaleId = 'sale-price-correction-screen';
      final repository = getIt<SaleRepository>();
      await tester.runAsync(() async {
        final original = (await repository.getSaleById(saleId))!;
        await repository.checkoutSale(
          sale: original.copyWith(
            id: creditSaleId,
            invoiceNumber: 'INV-2026-002',
            subtotal: const Money(5500),
            totalAmount: const Money(5500),
            paidAmount: const Money(0),
            remainingAmount: const Money(5500),
            paymentStatus: PaymentStatus.unpaid,
          ),
          items: [
            SaleItem(
              id: 'line-credit-sale',
              saleId: creditSaleId,
              productId: 'p-item-1',
              productName: 'زيت عباد الشمس 1 لتر',
              unitId: 'u-bottle',
              unitName: 'زجاجة',
              quantity: const Quantity(1),
              unitPrice: const Money(5500),
              totalPrice: const Money(5500),
              createdAt: DateTime.now(),
            ),
          ],
          payments: [],
        );
      });
      await tester.pumpWidget(const MaterialApp(
        home: SaleDetailScreen(saleId: creditSaleId),
      ));
      await tester.pumpAndSettle();

      final correction = find.text('تخفيض سعر الوحدة');
      await tester.ensureVisible(correction);
      await tester.tap(correction);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'سعر الوحدة الجديد'), '٥٠');
      await tester.enterText(find.widgetWithText(TextField, 'سبب التخفيض (مطلوب)'), 'السعر المتفق عليه');
      await tester.tap(find.text('معاينة التخفيض'));
      await tester.pumpAndSettle();
      expect(find.text('المتبقي بعد التخفيض'), findsOneWidget);

      await tester.tap(find.text('تأكيد التخفيض'));
      await tester.pumpAndSettle();
      expect(find.text('تأكيد التخفيض'), findsNothing);
      final updated = await tester.runAsync(() => repository.getSaleById(creditSaleId));
      expect(updated?.remainingAmount, const Money(5000));
    });
  });
}
