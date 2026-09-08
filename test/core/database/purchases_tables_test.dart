import 'package:drift/drift.dart' hide isNull, isNotNull;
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
            businessName: 'محل البركة للأقمشة',
            businessPreset: 'textiles',
          ),
        );

    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: 'b-test-1',
            branchCode: 'B-01',
            merchantId: 'm-test-1',
            name: 'الفرع الرئيسي',
          ),
        );

    // 2. Setup Unit, Category & Product
    await db.into(db.units).insert(
          UnitsCompanion.insert(
            id: 'u-piece',
            merchantId: 'm-test-1',
            name: 'قطعة',
            symbol: 'قطعة',
            scale: const Value(1),
          ),
        );

    await db.into(db.products).insert(
          ProductsCompanion.insert(
            id: 'p-1',
            merchantId: 'm-test-1',
            name: 'قماش روزالين تركي',
            baseUnitId: 'u-piece',
            defaultSellingPrice: 12000,
            purchaseCost: 8000,
          ),
        );

    // 3. Setup Supplier
    await db.into(db.suppliers).insert(
          SuppliersCompanion.insert(
            id: 'sup-1',
            merchantId: 'm-test-1',
            name: 'شركة النسيج الذهبي',
            phone: const Value('01123456789'),
          ),
        );

    // 4. Setup Money Account
    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: 'acc-drawer-1',
            merchantId: 'm-test-1',
            branchId: const Value('b-test-1'),
            name: 'درج الكاشير',
            type: 'cash',
            currentBalance: const Value(50000),
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  group('Purchases Database Tables Integration Tests', () {
    test('can insert and retrieve PurchaseEntry with financial fields and terms', () async {
      final now = DateTime.now();

      await db.into(db.purchases).insert(
            PurchasesCompanion.insert(
              id: 'pur-101',
              merchantId: 'm-test-1',
              branchId: 'b-test-1',
              invoiceNumber: 'PUR-0001',
              supplierInvoiceNumber: const Value('SUP-INV-8899'),
              supplierId: 'sup-1',
              subtotal: 50000, // 500.00 EGP
              discountAmount: const Value(5000), // 50.00 EGP
              taxAmount: const Value(0),
              totalAmount: 45000, // 450.00 EGP
              paidAmount: const Value(20000), // 200.00 EGP
              remainingAmount: const Value(25000), // 250.00 EGP
              paymentStatus: const Value('partially_paid'),
              paymentTerms: const Value('net_30'),
              dueDate: Value(now.add(const Duration(days: 30))),
              status: const Value('received'),
              notes: const Value('شحنة أقمشة صيفية'),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );

      final entry = await (db.select(db.purchases)..where((p) => p.id.equals('pur-101'))).getSingle();

      expect(entry.invoiceNumber, 'PUR-0001');
      expect(entry.supplierInvoiceNumber, 'SUP-INV-8899');
      expect(entry.supplierId, 'sup-1');
      expect(entry.totalAmount, 45000);
      expect(entry.paidAmount, 20000);
      expect(entry.remainingAmount, 25000);
      expect(entry.paymentStatus, 'partially_paid');
      expect(entry.paymentTerms, 'net_30');
      expect(entry.dueDate, isNotNull);
    });

    test('can insert and retrieve PurchaseItemEntry with MWA snapshots and packaging multiplier', () async {
      await db.into(db.purchases).insert(
            PurchasesCompanion.insert(
              id: 'pur-102',
              merchantId: 'm-test-1',
              branchId: 'b-test-1',
              invoiceNumber: 'PUR-0002',
              supplierId: 'sup-1',
              subtotal: 80000,
              totalAmount: 80000,
            ),
          );

      await db.into(db.purchaseItems).insert(
            PurchaseItemsCompanion.insert(
              id: 'pi-101',
              purchaseId: 'pur-102',
              productId: 'p-1',
              productName: 'قماش روزالين تركي',
              unitId: 'u-piece',
              unitName: 'علبة (10 قطع)',
              quantityValue: 10,
              quantityScale: 1,
              baseUnitMultiplier: const Value(10), // 10 pieces per box
              unitCost: 8000, // 80.00 EGP
              totalCost: 80000, // 800.00 EGP
              previousAverageCost: const Value(7000), // 70.00 EGP
              newAverageCost: const Value(7800), // 78.00 EGP after MWA
            ),
          );

      final item = await (db.select(db.purchaseItems)..where((pi) => pi.id.equals('pi-101'))).getSingle();

      expect(item.productName, 'قماش روزالين تركي');
      expect(item.quantityValue, 10);
      expect(item.baseUnitMultiplier, 10);
      expect(item.unitCost, 8000);
      expect(item.totalCost, 80000);
      expect(item.previousAverageCost, 7000);
      expect(item.newAverageCost, 7800);
    });

    test('can insert and retrieve PurchasePaymentEntry', () async {
      await db.into(db.purchases).insert(
            PurchasesCompanion.insert(
              id: 'pur-103',
              merchantId: 'm-test-1',
              branchId: 'b-test-1',
              invoiceNumber: 'PUR-0003',
              supplierId: 'sup-1',
              subtotal: 30000,
              totalAmount: 30000,
            ),
          );

      await db.into(db.purchasePayments).insert(
            PurchasePaymentsCompanion.insert(
              id: 'pp-101',
              merchantId: 'm-test-1',
              branchId: 'b-test-1',
              purchaseId: 'pur-103',
              moneyAccountId: 'acc-drawer-1',
              amount: 30000,
              paymentMethod: 'cash',
              notes: const Value('دفعة كاش فورية من الخزينة'),
            ),
          );

      final payment = await (db.select(db.purchasePayments)..where((pp) => pp.id.equals('pp-101'))).getSingle();

      expect(payment.amount, 30000);
      expect(payment.paymentMethod, 'cash');
      expect(payment.moneyAccountId, 'acc-drawer-1');
    });
  });
}
