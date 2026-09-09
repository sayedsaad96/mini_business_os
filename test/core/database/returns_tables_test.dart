import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());

    // Setup base merchant and branch
    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(
            id: 'm-ret-1',
            merchantCode: 'M-RET-01',
            businessName: 'مؤسسة التجارة الحديثة',
            businessPreset: 'general_retail',
          ),
        );

    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: 'b-ret-1',
            branchCode: 'B-01',
            merchantId: 'm-ret-1',
            name: 'فرع المعادي',
          ),
        );

    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: 'acc-drawer-1',
            merchantId: 'm-ret-1',
            branchId: const Value('b-ret-1'),
            name: 'خزينة الفرع',
            type: 'cash',
            currentBalance: const Value(500000),
          ),
        );

    await db.into(db.products).insert(
          ProductsCompanion.insert(
            id: 'prod-001',
            merchantId: 'm-ret-1',
            name: 'شاي العروسة 250 جم',
            barcode: const Value('6221234567890'),
            baseUnitId: 'u-piece',
            purchaseCost: 5000,
            defaultSellingPrice: 6500,
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  group('Returns & Cancellations Tables Integration Tests', () {
    test('can insert and query a ReturnEntry with ReturnItemEntry rows', () async {
      final now = DateTime.now();

      await db.into(db.returns).insert(
            ReturnsCompanion.insert(
              id: 'ret-001',
              merchantId: 'm-ret-1',
              branchId: 'b-ret-1',
              returnNumber: 'RET-0001',
              returnType: 'sale_return',
              sourceInvoiceId: const Value('inv-100'),
              sourceInvoiceNumber: const Value('INV-0100'),
              partyId: const Value('cust-001'),
              partyName: const Value('أحمد إبراهيم'),
              subtotal: 13000,
              totalAmount: 13000,
              refundMethod: 'cash',
              moneyAccountId: const Value('acc-drawer-1'),
              condition: const Value('resaleable'),
              notes: const Value('مرتجع لعدم الحاجة - صنف سليم'),
              createdAt: Value(now),
            ),
          );

      await db.into(db.returnItems).insert(
            ReturnItemEntry(
              id: 'ret-item-001',
              returnId: 'ret-001',
              productId: 'prod-001',
              productName: 'شاي العروسة 250 جم',
              unitId: 'u-piece',
              unitName: 'قطعة',
              baseUnitMultiplier: 1,
              quantity: 2000, // 2 items
              unitCost: 5000,
              unitPrice: 6500,
              totalAmount: 13000,
              condition: 'resaleable',
            ),
          );

      final returnedEntry = await (db.select(db.returns)..where((t) => t.id.equals('ret-001'))).getSingle();
      expect(returnedEntry.returnNumber, 'RET-0001');
      expect(returnedEntry.totalAmount, 13000);
      expect(returnedEntry.refundMethod, 'cash');
      expect(returnedEntry.condition, 'resaleable');

      final items = await (db.select(db.returnItems)..where((t) => t.returnId.equals('ret-001'))).get();
      expect(items.length, 1);
      expect(items.first.productName, 'شاي العروسة 250 جم');
      expect(items.first.quantity, 2000);
      expect(items.first.unitPrice, 6500);
    });

    test('sales table supports cancellation status, reason and timestamp', () async {
      await db.into(db.customers).insert(
            CustomersCompanion.insert(
              id: 'cust-001',
              merchantId: 'm-ret-1',
              name: 'عميل نقدي',
            ),
          );

      final now = DateTime.now();

      await db.into(db.sales).insert(
            SalesCompanion.insert(
              id: 'sale-001',
              merchantId: 'm-ret-1',
              branchId: 'b-ret-1',
              invoiceNumber: 'INV-0001',
              customerId: 'cust-001',
              subtotal: 10000,
              totalAmount: 10000,
              status: const Value('cancelled'),
              cancellationReason: const Value('خطأ في إدخال الأصناف بواسطة الكاشير'),
              cancelledAt: Value(now),
            ),
          );

      final sale = await (db.select(db.sales)..where((t) => t.id.equals('sale-001'))).getSingle();
      expect(sale.status, 'cancelled');
      expect(sale.cancellationReason, 'خطأ في إدخال الأصناف بواسطة الكاشير');
      expect(sale.cancelledAt, isNotNull);
    });

    test('purchases table supports cancellation status, reason and timestamp', () async {
      await db.into(db.suppliers).insert(
            SuppliersCompanion.insert(
              id: 'supp-001',
              merchantId: 'm-ret-1',
              name: 'شركة الفتح للتوزيع',
            ),
          );

      final now = DateTime.now();

      await db.into(db.purchases).insert(
            PurchasesCompanion.insert(
              id: 'pur-001',
              merchantId: 'm-ret-1',
              branchId: 'b-ret-1',
              invoiceNumber: 'PUR-0001',
              supplierId: 'supp-001',
              subtotal: 50000,
              totalAmount: 50000,
              status: const Value('cancelled'),
              cancellationReason: const Value('إلغاء التوريد بسبب عيوب في الشحنة'),
              cancelledAt: Value(now),
            ),
          );

      final purchase = await (db.select(db.purchases)..where((t) => t.id.equals('pur-001'))).getSingle();
      expect(purchase.status, 'cancelled');
      expect(purchase.cancellationReason, 'إلغاء التوريد بسبب عيوب في الشحنة');
      expect(purchase.cancelledAt, isNotNull);
    });
  });
}
