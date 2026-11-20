import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/expenses/data/repositories/expense_repository_impl.dart';
import 'package:mini_business_os/features/expenses/domain/models/expense.dart';
import 'package:mini_business_os/features/inventory/data/repositories/inventory_repository_impl.dart';
import 'package:mini_business_os/features/inventory/domain/models/stock_movement.dart';
import 'package:mini_business_os/features/parties/data/repositories/party_repository_impl.dart';
import 'package:mini_business_os/features/parties/domain/models/customer.dart';
import 'package:mini_business_os/features/parties/domain/models/supplier.dart';
import 'package:mini_business_os/features/sales/data/repositories/sale_repository_impl.dart';
import '../../support/fixture_checkout_authorization.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_invoice.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_item.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_payment.dart';
import 'package:uuid/uuid.dart';

void main() {
  late AppDatabase db;
  late SaleRepositoryImpl saleRepo;
  late PartyRepositoryImpl partyRepo;
  late InventoryRepositoryImpl inventoryRepo;
  late ExpenseRepositoryImpl expenseRepo;
  const uuid = Uuid();

  final merchantId = uuid.v4();
  final branchId = uuid.v4();
  final unitId = uuid.v4();
  final productId = uuid.v4();
  final moneyAccountId = uuid.v4();

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    saleRepo = SaleRepositoryImpl(db, FixtureCheckoutAuthorization(db));
    partyRepo = PartyRepositoryImpl(db);
    inventoryRepo = InventoryRepositoryImpl(db);
    expenseRepo = ExpenseRepositoryImpl(db);

    // Seed test master records
    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(
            id: merchantId,
            merchantCode: 'M-TEST',
            businessName: 'متجر الاختبار الشامل',
            businessPreset: 'general_trade',
            createdAt: Value(DateTime.now()),
          ),
        );

    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: branchId,
            merchantId: merchantId,
            branchCode: 'B01',
            name: 'الفرع الرئيسي',
            createdAt: Value(DateTime.now()),
          ),
        );

    await db.into(db.units).insert(
          UnitsCompanion.insert(
            id: unitId,
            merchantId: merchantId,
            branchId: Value(branchId),
            name: 'قطعة',
            symbol: 'قطعة',
            createdAt: Value(DateTime.now()),
          ),
        );

    await db.into(db.products).insert(
          ProductsCompanion.insert(
            id: productId,
            merchantId: merchantId,
            branchId: Value(branchId),
            name: 'قميص رجالي',
            baseUnitId: unitId,
            defaultSellingPrice: 20000,
            purchaseCost: 12000,
            trackStock: const Value(true),
            createdAt: Value(DateTime.now()),
            updatedAt: Value(DateTime.now()),
          ),
        );

    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: moneyAccountId,
            merchantId: merchantId,
            branchId: Value(branchId),
            name: 'الدرج الرئيسي',
            type: 'cash',
            currentBalance: const Value(100000),
            createdAt: Value(DateTime.now()),
            updatedAt: Value(DateTime.now()),
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  group('Atomic Outbox Integration Tests', () {
    test('checkoutSale enqueues a sale event into sync_outbox', () async {
      final customerId = uuid.v4();
      final saleId = uuid.v4();
      await db.into(db.stockLevels).insert(StockLevelsCompanion.insert(
        id: uuid.v4(),
        merchantId: merchantId,
        branchId: branchId,
        productId: productId,
        currentQuantityValue: BigInt.from(10),
        quantityScale: const Value(1),
      ));

      // Seed customer
      await db.into(db.customers).insert(
            CustomersCompanion.insert(
              id: customerId,
              merchantId: merchantId,
              branchId: Value(branchId),
              name: 'عميل نقدي',
              createdAt: Value(DateTime.now()),
              updatedAt: Value(DateTime.now()),
            ),
          );

      final sale = SaleInvoice(
        id: saleId,
        merchantId: merchantId,
        branchId: branchId,
        invoiceNumber: 'INV-1001',
        customerId: customerId,
        subtotal: const Money(20000),
        discountAmount: Money.zero(),
        taxAmount: Money.zero(),
        totalAmount: const Money(20000),
        paidAmount: const Money(20000),
        remainingAmount: Money.zero(),
        paymentStatus: PaymentStatus.paid,
        status: SaleStatus.completed,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final items = [
        SaleItem(
          id: uuid.v4(),
          saleId: saleId,
          productId: productId,
          productName: 'قميص رجالي',
          unitId: unitId,
          unitName: 'قطعة',
          quantity: Quantity.integer(1),
          unitPrice: const Money(20000),
          costPriceSnapshot: const Money(12000),
          discountAmount: Money.zero(),
          totalPrice: const Money(20000),
          createdAt: DateTime.now(),
        ),
      ];

      final payments = [
        SalePayment(
          id: uuid.v4(),
          merchantId: merchantId,
          branchId: branchId,
          saleId: saleId,
          moneyAccountId: moneyAccountId,
          amount: const Money(20000),
          paymentMethod: PaymentMethod.cash,
          createdAt: DateTime.now(),
        ),
      ];

      await saleRepo.checkoutSale(sale: sale, items: items, payments: payments);

      // Verify sale exists in outbox
      final outboxEntries = await (db.select(db.syncOutbox)
            ..where((t) => t.entityType.equals('sale') & t.entityId.equals(saleId)))
          .get();

      expect(outboxEntries.length, equals(1));
      expect(outboxEntries.first.operation, equals('insert'));
      expect(outboxEntries.first.status, equals('pending'));
      expect(outboxEntries.first.payload, contains('INV-1001'));
      expect(outboxEntries.first.merchantId, equals(merchantId));
    });

    test('saveCustomer enqueues customer events for insert and update', () async {
      final customer = Customer(
        id: uuid.v4(),
        merchantId: merchantId,
        name: 'عميل آجل جديد',
        phone: '01012345678',
        openingBalance: Money.zero(),
        currentBalance: Money.zero(),
        isActive: true,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      // 1. Insert customer
      await partyRepo.saveCustomer(customer, branchId: branchId);

      var entries = await (db.select(db.syncOutbox)
            ..where((t) => t.entityType.equals('customer') & t.entityId.equals(customer.id)))
          .get();

      expect(entries.length, equals(1));
      expect(entries.first.operation, equals('insert'));
      expect(entries.first.status, equals('pending'));

      // 2. Update customer
      final updatedCustomer = customer.copyWith(name: 'عميل آجل معدل');
      await partyRepo.saveCustomer(updatedCustomer, branchId: branchId);

      entries = await (db.select(db.syncOutbox)
            ..where((t) => t.entityType.equals('customer') & t.entityId.equals(customer.id)))
          .get();

      expect(entries.length, equals(2));
      expect(entries.last.operation, equals('update'));
    });

    test('saveSupplier enqueues supplier events for insert and update', () async {
      final supplier = Supplier(
        id: uuid.v4(),
        merchantId: merchantId,
        name: 'مورد الأقمشة',
        phone: '01123456789',
        openingBalance: Money.zero(),
        currentBalance: Money.zero(),
        isActive: true,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      // 1. Insert supplier
      await partyRepo.saveSupplier(supplier, branchId: branchId);

      var entries = await (db.select(db.syncOutbox)
            ..where((t) => t.entityType.equals('supplier') & t.entityId.equals(supplier.id)))
          .get();

      expect(entries.length, equals(1));
      expect(entries.first.operation, equals('insert'));

      // 2. Update supplier
      final updatedSupplier = supplier.copyWith(name: 'مورد الأقمشة المطور');
      await partyRepo.saveSupplier(updatedSupplier, branchId: branchId);

      entries = await (db.select(db.syncOutbox)
            ..where((t) => t.entityType.equals('supplier') & t.entityId.equals(supplier.id)))
          .get();

      expect(entries.length, equals(2));
      expect(entries.last.operation, equals('update'));
    });

    test('recordExpense enqueues expense event into sync_outbox', () async {
      final expense = Expense(
        id: uuid.v4(),
        merchantId: merchantId,
        branchId: branchId,
        moneyAccountId: moneyAccountId,
        categoryId: 'cat-rent',
        categoryName: 'إيجار المحل',
        amount: const Money(500000), // 5,000 EGP
        expenseDate: DateTime.now(),
        createdAt: DateTime.now(),
      );

      await expenseRepo.recordExpense(expense);

      final entries = await (db.select(db.syncOutbox)
            ..where((t) => t.entityType.equals('expense') & t.entityId.equals(expense.id)))
          .get();

      expect(entries.length, equals(1));
      expect(entries.first.operation, equals('insert'));
      expect(entries.first.status, equals('pending'));
      expect(entries.first.payload, contains('إيجار المحل'));
    });

    test('recordMovement enqueues stock_movement event into sync_outbox', () async {
      final movementId = uuid.v4();
      final movement = StockMovement(
        id: movementId,
        merchantId: merchantId,
        branchId: branchId,
        productId: productId,
        movementType: StockMovementType.adjustmentIn,
        quantity: Quantity.integer(10),
        costPrice: const Money(12000),
        createdAt: DateTime.now(),
      );

      await inventoryRepo.recordMovement(movement);

      final entries = await (db.select(db.syncOutbox)
            ..where((t) => t.entityType.equals('stock_movement') & t.entityId.equals(movementId)))
          .get();

      expect(entries.length, equals(1));
      expect(entries.first.operation, equals('insert'));
      expect(entries.first.status, equals('pending'));
    });
  });
}
