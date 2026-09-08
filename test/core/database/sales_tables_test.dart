import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());

    // 1. Setup prerequisites: merchant & branch
    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(
            id: 'm-test-1',
            merchantCode: 'M-001',
            businessName: 'محل البركة لمستلزمات الملابس',
            businessPreset: 'garment_supplies',
          ),
        );

    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: 'b-test-1',
            branchCode: 'B-01',
            merchantId: 'm-test-1',
            name: 'الفرع الرئيسي (الأزهر)',
          ),
        );

    // 2. Setup Category & Units
    await db.into(db.categories).insert(
          CategoriesCompanion.insert(
            id: 'cat-1',
            merchantId: 'm-test-1',
            name: 'خيوط وحياكة',
          ),
        );

    await db.into(db.units).insert(
          UnitsCompanion.insert(
            id: 'unit-piece',
            merchantId: 'm-test-1',
            name: 'بكرة',
            symbol: 'بكرة',
            scale: const Value(1),
          ),
        );

    // 3. Setup Product
    await db.into(db.products).insert(
          ProductsCompanion.insert(
            id: 'prod-1',
            merchantId: 'm-test-1',
            categoryId: const Value('cat-1'),
            name: 'خيط أستك عريض',
            baseUnitId: 'unit-piece',
            barcode: const Value('6221234567890'),
            defaultSellingPrice: 4500, // 45.00 EGP
            purchaseCost: 3000, // 30.00 EGP
          ),
        );

    // 4. Setup Customer
    await db.into(db.customers).insert(
          CustomersCompanion.insert(
            id: 'cust-1',
            merchantId: 'm-test-1',
            name: 'أتيليه مروة للأزياء',
            phone: const Value('01012345678'),
            creditLimit: const Value(500000), // 5,000.00 EGP
            openingBalance: const Value(0),
            currentBalance: const Value(0),
          ),
        );

    // 5. Setup Money Account
    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: 'acc-drawer-1',
            merchantId: 'm-test-1',
            branchId: const Value('b-test-1'),
            name: 'درج الكاشير الرئيسي',
            type: 'cash',
            openingBalance: const Value(100000), // 1,000 EGP
            currentBalance: const Value(100000),
            isDefault: const Value(true),
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  group('Sales Database Tables Integration Tests', () {
    test('can insert and retrieve SaleEntry with all financial fields', () async {
      await db.into(db.sales).insert(
            SalesCompanion.insert(
              id: 'sale-101',
              merchantId: 'm-test-1',
              branchId: 'b-test-1',
              invoiceNumber: 'INV-0001',
              customerId: 'cust-1',
              subtotal: 9000, // 90.00 EGP
              discountAmount: const Value(500), // 5.00 EGP
              taxAmount: const Value(0),
              totalAmount: 8500, // 85.00 EGP
              paidAmount: const Value(5000), // 50.00 EGP
              remainingAmount: const Value(3500), // 35.00 EGP due (credit)
              paymentStatus: const Value('partially_paid'),
              status: const Value('completed'),
              notes: const Value('فاتورة تجريبية'),
            ),
          );

      final sale = await (db.select(db.sales)..where((s) => s.id.equals('sale-101'))).getSingle();

      expect(sale.invoiceNumber, 'INV-0001');
      expect(sale.customerId, 'cust-1');
      expect(sale.subtotal, 9000);
      expect(sale.discountAmount, 500);
      expect(sale.totalAmount, 8500);
      expect(sale.paidAmount, 5000);
      expect(sale.remainingAmount, 3500);
      expect(sale.paymentStatus, 'partially_paid');
      expect(sale.status, 'completed');
      expect(sale.notes, 'فاتورة تجريبية');
    });

    test('can insert and retrieve SaleItemEntry with price and cost snapshots', () async {
      // First insert parent sale
      await db.into(db.sales).insert(
            SalesCompanion.insert(
              id: 'sale-102',
              merchantId: 'm-test-1',
              branchId: 'b-test-1',
              invoiceNumber: 'INV-0002',
              customerId: 'cust-1',
              subtotal: 9000,
              totalAmount: 9000,
            ),
          );

      // Insert line item: 2 pieces of prod-1 at 45.00 EGP each
      await db.into(db.saleItems).insert(
            SaleItemsCompanion.insert(
              id: 'item-201',
              saleId: 'sale-102',
              productId: 'prod-1',
              productName: 'خيط أستك عريض',
              productBarcode: const Value('6221234567890'),
              unitId: 'unit-piece',
              unitName: 'بكرة',
              quantityValue: 2,
              quantityScale: 1,
              baseUnitMultiplier: const Value(1),
              unitPrice: 4500,
              costPriceSnapshot: const Value(3000),
              discountAmount: const Value(0),
              totalPrice: 9000,
            ),
          );

      final item = await (db.select(db.saleItems)..where((i) => i.id.equals('item-201'))).getSingle();

      expect(item.saleId, 'sale-102');
      expect(item.productName, 'خيط أستك عريض');
      expect(item.quantityValue, 2);
      expect(item.quantityScale, 1);
      expect(item.baseUnitMultiplier, 1);
      expect(item.unitPrice, 4500);
      expect(item.costPriceSnapshot, 3000);
      expect(item.totalPrice, 9000);
    });

    test('can insert and retrieve PaymentEntry linking sale to MoneyAccount', () async {
      await db.into(db.sales).insert(
            SalesCompanion.insert(
              id: 'sale-103',
              merchantId: 'm-test-1',
              branchId: 'b-test-1',
              invoiceNumber: 'INV-0003',
              customerId: 'cust-1',
              subtotal: 5000,
              totalAmount: 5000,
              paidAmount: const Value(5000),
              remainingAmount: const Value(0),
              paymentStatus: const Value('paid'),
            ),
          );

      await db.into(db.payments).insert(
            PaymentsCompanion.insert(
              id: 'pay-301',
              merchantId: 'm-test-1',
              branchId: 'b-test-1',
              saleId: 'sale-103',
              moneyAccountId: 'acc-drawer-1',
              amount: 5000,
              paymentMethod: 'cash',
              referenceNumber: const Value('CASH-RECEIPT-01'),
              notes: const Value('دفع نقدي بالكامل عند الاستلام'),
            ),
          );

      final payment = await (db.select(db.payments)..where((p) => p.id.equals('pay-301'))).getSingle();

      expect(payment.saleId, 'sale-103');
      expect(payment.moneyAccountId, 'acc-drawer-1');
      expect(payment.amount, 5000);
      expect(payment.paymentMethod, 'cash');
      expect(payment.referenceNumber, 'CASH-RECEIPT-01');
    });

    test('can query full invoice with items and payments', () async {
      await db.into(db.sales).insert(
            SalesCompanion.insert(
              id: 'sale-full',
              merchantId: 'm-test-1',
              branchId: 'b-test-1',
              invoiceNumber: 'INV-0004',
              customerId: 'cust-1',
              subtotal: 13500,
              discountAmount: const Value(1500),
              totalAmount: 12000,
              paidAmount: const Value(12000),
              remainingAmount: const Value(0),
              paymentStatus: const Value('paid'),
            ),
          );

      await db.into(db.saleItems).insert(
            SaleItemsCompanion.insert(
              id: 'item-full-1',
              saleId: 'sale-full',
              productId: 'prod-1',
              productName: 'خيط أستك عريض',
              unitId: 'unit-piece',
              unitName: 'بكرة',
              quantityValue: 3,
              quantityScale: 1,
              unitPrice: 4500,
              totalPrice: 13500,
            ),
          );

      await db.into(db.payments).insert(
            PaymentsCompanion.insert(
              id: 'pay-full-1',
              merchantId: 'm-test-1',
              branchId: 'b-test-1',
              saleId: 'sale-full',
              moneyAccountId: 'acc-drawer-1',
              amount: 12000,
              paymentMethod: 'cash',
            ),
          );

      final items = await (db.select(db.saleItems)..where((i) => i.saleId.equals('sale-full'))).get();
      final payments = await (db.select(db.payments)..where((p) => p.saleId.equals('sale-full'))).get();

      expect(items.length, 1);
      expect(items.first.totalPrice, 13500);
      expect(payments.length, 1);
      expect(payments.first.amount, 12000);
    });
  });
}
