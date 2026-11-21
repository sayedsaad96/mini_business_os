import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/money/invoice_tax.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/returns/data/repositories/return_repository_impl.dart';
import 'package:mini_business_os/features/returns/domain/models/return_enums.dart';
import 'package:mini_business_os/features/sales/data/repositories/sale_repository_impl.dart';
import '../../support/fixture_checkout_authorization.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_invoice.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_item.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_payment.dart';

void main() {
  late AppDatabase db;
  late SaleRepositoryImpl repository;

  const merchantId = 'm-test-1';
  const branchId = 'b-test-1';

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repository = SaleRepositoryImpl(db, FixtureCheckoutAuthorization(db));

    // Setup base merchant and branch
    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(
            id: merchantId,
            merchantCode: 'M-001',
            businessName: 'محل البركة للأقمشة',
            businessPreset: 'textiles',
          ),
        );

    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: branchId,
            branchCode: 'B-01',
            merchantId: merchantId,
            name: 'الفرع الرئيسي',
          ),
        );

    // Setup units
    await db.into(db.units).insert(
          UnitsCompanion.insert(
            id: 'unit-piece',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'قطعة',
            symbol: 'قطعة',
            scale: const Value(1),
          ),
        );

    await db.into(db.units).insert(
          UnitsCompanion.insert(
            id: 'unit-meter',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'متر',
            symbol: 'م',
            scale: const Value(1000),
          ),
        );

    // Setup product with initial stock
    await db.into(db.products).insert(
          ProductsCompanion.insert(
            id: 'prod-1',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'قماش حرير إيطالي',
            baseUnitId: 'unit-meter',
            defaultSellingPrice: 15000, // 150.00 EGP
            purchaseCost: 10000, // 100.00 EGP
          ),
        );

    await db.into(db.stockLevels).insert(
          StockLevelsCompanion.insert(
            id: 'sl-1',
            merchantId: merchantId,
            branchId: branchId,
            productId: 'prod-1',
            currentQuantityValue: BigInt.from(100000), // 100.000 meters
            quantityScale: const Value(1000),
            averageCost: const Value(10000),
          ),
        );

    // Setup customer
    await db.into(db.customers).insert(
          CustomersCompanion.insert(
            id: 'cust-1',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'أتيليه ريم',
            creditLimit: const Value(1000000), // 10,000 EGP
            currentBalance: const Value(0),
          ),
        );

    // Setup money accounts (Cash Drawer + InstaPay Account)
    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: 'acc-cash',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'درج الكاشير',
            type: 'cash',
            currentBalance: const Value(50000), // 500.00 EGP
          ),
        );

    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: 'acc-instapay',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'حساب إنستاباي البنك الأهلي',
            type: 'bank',
            currentBalance: const Value(200000), // 2,000.00 EGP
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  group('SaleRepositoryImpl Integration Tests', () {
    test('posts mixed tax snapshots and quotes only posted net and tax for a return', () async {
      final now = DateTime.now();
      final sale = SaleInvoice(
        id: 'sale-mixed-tax', merchantId: merchantId, branchId: branchId,
        invoiceNumber: 'MIXED', customerId: 'cust-1',
        subtotal: const Money(3200), discountAmount: const Money(1), taxAmount: const Money(320),
        totalAmount: const Money(3519), paidAmount: Money.zero(), remainingAmount: const Money(3519),
        paymentStatus: PaymentStatus.unpaid, createdAt: now, updatedAt: now,
      );
      final items = [for (final (id, rule) in const [
        ('included', InvoiceTaxRule(mode: InvoiceTaxMode.inclusive, rateBasisPoints: 1000)),
        ('added', InvoiceTaxRule(mode: InvoiceTaxMode.exclusive, rateBasisPoints: 2000)),
        ('exempt', InvoiceTaxRule.exempt),
      ]) SaleItem(
        id: id, saleId: sale.id, productId: 'prod-1', productName: 'Fabric',
        unitId: 'unit-meter', unitName: 'Meter', quantity: const Quantity(1),
        unitPrice: const Money(1100), totalPrice: const Money(1100), taxRule: rule, createdAt: now,
      )];
      await expectLater(repository.checkoutSale(
        sale: sale.copyWith(taxAmount: const Money(321), totalAmount: const Money(3520), remainingAmount: const Money(3520)),
        items: items, payments: [],
      ), throwsStateError);
      expect(await db.select(db.sales).get(), isEmpty);
      await repository.checkoutSale(sale: sale, items: items, payments: []);
      final line = await (db.select(db.saleItems)..where((item) => item.id.equals('included'))).getSingle();
      expect(line.unitPrice, 1100);
      expect(line.unitNetPrice, 1000);
      expect(line.unitGrossPrice, 1100);
      expect(line.lineNetAmount, 1000);
      expect(line.lineTaxAmount, 100);
      final pricing = await ReturnRepositoryImpl.forTesting(db, repository).loadSourcePricing(
        merchantId: merchantId, branchId: branchId, invoiceId: sale.id, type: ReturnType.saleReturn,
      );
      expect(pricing['included']!.quote(const Quantity(1)), (subtotal: const Money(1000), taxAmount: const Money(100)));
      expect(pricing['added']!.quote(const Quantity(1)), (subtotal: const Money(1099), taxAmount: const Money(220)));
    });

    test('stores exact invoice discount shares and zero line tax at checkout', () async {
      final now = DateTime.now();
      final sale = SaleInvoice(
        id: 'sale-evidence', merchantId: merchantId, branchId: branchId,
        invoiceNumber: 'SALE-EVIDENCE', customerId: 'cust-1',
        subtotal: const Money(300), discountAmount: const Money(1),
        taxAmount: Money.zero(), totalAmount: const Money(299),
        paidAmount: Money.zero(), remainingAmount: const Money(299),
        paymentStatus: PaymentStatus.unpaid, createdAt: now, updatedAt: now,
      );
      final items = [for (final id in ['z', 'a', 'm']) SaleItem(
        id: id, saleId: sale.id, productId: 'prod-1', productName: 'Fabric',
        unitId: 'unit-meter', unitName: 'Meter', quantity: const Quantity(1),
        unitPrice: const Money(100), totalPrice: const Money(100), createdAt: now,
      )];

      await repository.checkoutSale(sale: sale, items: items, payments: []);

      final savedItems = await repository.getSaleItems(sale.id);
      expect({for (final item in savedItems) item.id: item.invoiceDiscountShare}, {
        'z': const Money(0), 'a': const Money(1), 'm': const Money(0),
      });
      expect(savedItems.map((item) => item.lineTaxAmount), everyElement(Money.zero()));
      expect(savedItems.map((item) => item.totalPrice), everyElement(const Money(100)));
      final savedSale = await repository.getSaleById(sale.id);
      expect(savedSale!.totalAmount, const Money(299));
      expect(savedSale.taxAmount, Money.zero());
    });

    test('rejects a fully paid sale for a customer from another branch', () async {
      await db.into(db.branches).insert(BranchesCompanion.insert(
        id: 'other', merchantId: merchantId, branchCode: 'B2', name: 'Other',
      ));
      await db.into(db.customers).insert(CustomersCompanion.insert(
        id: 'other-customer', merchantId: merchantId,
        branchId: const Value('other'), name: 'Other customer',
      ));
      final now = DateTime.now();
      await expectLater(repository.checkoutSale(
        sale: SaleInvoice(
          id: 'wrong-party', merchantId: merchantId, branchId: branchId,
          invoiceNumber: 'BAD-PARTY', customerId: 'other-customer',
          subtotal: const Money(100), discountAmount: Money.zero(),
          taxAmount: Money.zero(), totalAmount: const Money(100),
          paidAmount: const Money(100), remainingAmount: Money.zero(),
          paymentStatus: PaymentStatus.paid, createdAt: now, updatedAt: now,
        ),
        items: const [],
        payments: [SalePayment(
          id: 'payment', merchantId: merchantId, branchId: branchId,
          saleId: 'wrong-party', moneyAccountId: 'acc-cash',
          amount: const Money(100), paymentMethod: PaymentMethod.cash, createdAt: now,
        )],
      ), throwsStateError);
      expect(await db.select(db.sales).get(), isEmpty);
      expect(await db.select(db.moneyAccountMovements).get(), isEmpty);
    });

    test('requires actual payment for a walk-in sale even if its header claims paid', () async {
      await db.into(db.customers).insert(CustomersCompanion.insert(
        id: 'walk-in', merchantId: merchantId, branchId: const Value(branchId),
        name: 'Walk in', isWalkIn: const Value(true),
      ));
      final now = DateTime.now();
      await expectLater(repository.checkoutSale(
        sale: SaleInvoice(
          id: 'unpaid-walk-in', merchantId: merchantId, branchId: branchId,
          invoiceNumber: 'WALK', customerId: 'walk-in',
          subtotal: const Money(100), discountAmount: Money.zero(),
          taxAmount: Money.zero(), totalAmount: const Money(100),
          paidAmount: const Money(100), remainingAmount: Money.zero(),
          paymentStatus: PaymentStatus.paid, createdAt: now, updatedAt: now,
        ),
        items: const [], payments: const [],
      ), throwsStateError);
      expect(await db.select(db.sales).get(), isEmpty);
    });

    test('rejects a payment account from another branch and rolls back the sale', () async {
      await db.into(db.branches).insert(BranchesCompanion.insert(
        id: 'other-branch', branchCode: 'OTHER', merchantId: merchantId, name: 'Other',
      ));
      await (db.update(db.moneyAccounts)..where((a) => a.id.equals('acc-cash')))
          .write(const MoneyAccountsCompanion(branchId: Value('other-branch')));
      final now = DateTime.now();
      await expectLater(repository.checkoutSale(
        sale: SaleInvoice(
          id: 'bad-sale', merchantId: merchantId, branchId: branchId,
          invoiceNumber: 'BAD', customerId: 'cust-1', subtotal: const Money(100),
          discountAmount: Money.zero(), taxAmount: Money.zero(),
          totalAmount: const Money(100), paidAmount: const Money(100),
          remainingAmount: Money.zero(), paymentStatus: PaymentStatus.paid,
          createdAt: now, updatedAt: now,
        ),
        items: [],
        payments: [SalePayment(
          id: 'bad-payment', merchantId: merchantId, branchId: branchId,
          saleId: 'bad-sale', moneyAccountId: 'acc-cash', amount: const Money(100),
          paymentMethod: PaymentMethod.cash, createdAt: now,
        )],
      ), throwsStateError);
      expect(await db.select(db.sales).get(), isEmpty);
      expect(await db.select(db.payments).get(), isEmpty);
      final account = await (db.select(db.moneyAccounts)..where((a) => a.id.equals('acc-cash'))).getSingle();
      expect(account.currentBalance, 50000);
    });
    test('generateNextInvoiceNumber generates sequential padded invoice numbers', () async {
      final inv1 = await repository.generateNextInvoiceNumber(merchantId, branchId);
      expect(inv1, 'INV-0001');

      // Create a sale with INV-0001
      final now = DateTime.now();
      await repository.checkoutSale(
        sale: SaleInvoice(
          id: 'sale-seq-1',
          merchantId: merchantId,
          branchId: branchId,
          invoiceNumber: 'INV-0001',
          customerId: 'cust-1',
          subtotal: const Money(15000),
          discountAmount: Money.zero(),
          taxAmount: Money.zero(),
          totalAmount: const Money(15000),
          paidAmount: const Money(15000),
          remainingAmount: Money.zero(),
          paymentStatus: PaymentStatus.paid,
          status: SaleStatus.completed,
          createdAt: now,
          updatedAt: now,
        ),
        items: [],
        payments: [],
      );

      final inv2 = await repository.generateNextInvoiceNumber(merchantId, branchId);
      expect(inv2, 'INV-0002');
    });

    test('checkoutSale deducts one whole meter from fractional stock, cash and audit', () async {
      final now = DateTime.now();
      // POS submits one whole meter at sale-unit scale 1.
      final sale = SaleInvoice(
        id: 'sale-cash-1',
        merchantId: merchantId,
        branchId: branchId,
        invoiceNumber: 'INV-0001',
        customerId: 'cust-1',
        subtotal: const Money(15000),
        discountAmount: Money.zero(),
        taxAmount: Money.zero(),
        totalAmount: const Money(15000),
        paidAmount: const Money(15000),
        remainingAmount: Money.zero(),
        paymentStatus: PaymentStatus.paid,
        status: SaleStatus.completed,
        createdAt: now,
        updatedAt: now,
      );

      final item = SaleItem(
        id: 'item-1',
        saleId: 'sale-cash-1',
        productId: 'prod-1',
        productName: 'قماش حرير إيطالي',
        unitId: 'unit-meter',
        unitName: 'متر',
        quantity: const Quantity(1),
        baseUnitMultiplier: 1,
        unitPrice: const Money(15000),
        costPriceSnapshot: const Money(10000),
        totalPrice: const Money(15000),
        createdAt: now,
      );

      final payment = SalePayment(
        id: 'pay-1',
        merchantId: merchantId,
        branchId: branchId,
        saleId: 'sale-cash-1',
        moneyAccountId: 'acc-cash',
        amount: const Money(15000),
        paymentMethod: PaymentMethod.cash,
        createdAt: now,
      );

      final saleId = await repository.checkoutSale(
        sale: sale,
        items: [item],
        payments: [payment],
      );

      expect(saleId, 'sale-cash-1');

      // 1. Verify Sale header
      final savedSale = await repository.getSaleById('sale-cash-1');
      expect(savedSale, isNotNull);
      expect(savedSale!.totalAmount, const Money(15000));
      expect(savedSale.customerName, 'أتيليه ريم');
      expect(savedSale.isFullyPaid, true);

      // 2. Verify Line Items
      final items = await repository.getSaleItems('sale-cash-1');
      expect(items.length, 1);
      expect(items.first.quantity, const Quantity(1));
      expect(items.first.costPriceSnapshot, const Money(10000)); // Snapshot from average cost

      // 3. Verify stock decreased from 100 to 99 meters at scale 1000.
      final stock = await (db.select(db.stockLevels)..where((s) => s.productId.equals('prod-1'))).getSingle();
      expect(stock.currentQuantityValue, BigInt.from(99000));
      expect(stock.quantityScale, 1000);

      // 4. Verify Stock Movement recorded
      final movements = await (db.select(db.stockMovements)..where((m) => m.referenceId.equals('sale-cash-1'))).get();
      expect(movements.length, 1);
      expect(movements.first.movementType, 'sale');
      expect(movements.first.quantityValue, -BigInt.from(1000));
      expect(movements.first.quantityScale, 1000);

      // 5. Verify cash increased from 500 to 650 EGP.
      final drawer = await (db.select(db.moneyAccounts)..where((m) => m.id.equals('acc-cash'))).getSingle();
      expect(drawer.currentBalance, 65000);
      final movement = (await db.select(db.moneyAccountMovements).get())
          .singleWhere((m) => m.kind == 'sale');
      expect(movement.transactionId, 'sale-cash-1');
      expect(movement.signedAmount, 15000);

      // 6. Verify Audit Log recorded
      final audit = await (db.select(db.auditLogs)..where((a) => a.entityId.equals('sale-cash-1'))).get();
      expect(audit.length, 1);
      expect(audit.first.action, 'sale_completed');
    });

    test('overselling tracked stock leaves the invoice and stock untouched', () async {
      final now = DateTime.now();
      final sale = SaleInvoice(
        id: 'oversold',
        merchantId: merchantId,
        branchId: branchId,
        invoiceNumber: 'INV-0099',
        customerId: 'cust-1',
        subtotal: const Money(1515000),
        discountAmount: const Money(0),
        taxAmount: const Money(0),
        totalAmount: const Money(1515000),
        paidAmount: const Money(0),
        remainingAmount: const Money(1515000),
        paymentStatus: PaymentStatus.unpaid,
        status: SaleStatus.completed,
        createdAt: now,
        updatedAt: now,
      );
      final item = SaleItem(
        id: 'oversold-item',
        saleId: sale.id,
        productId: 'prod-1',
        productName: 'قماش',
        unitId: 'unit-meter',
        unitName: 'متر',
        quantity: const Quantity(101),
        unitPrice: const Money(15000),
        totalPrice: sale.totalAmount,
        createdAt: now,
      );

      await expectLater(
        repository.checkoutSale(sale: sale, items: [item], payments: const []),
        throwsStateError,
      );
      expect(await db.select(db.sales).get(), isEmpty);
      expect(await db.select(db.saleItems).get(), isEmpty);
      expect(await db.select(db.stockMovements).get(), isEmpty);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
      expect((await db.select(db.stockLevels).getSingle()).currentQuantityValue,
          BigInt.from(100000));
    });

    test('checkoutSale atomic execution: Partial Payment & Credit (آجل) updates customer debt', () async {
      final now = DateTime.now();
      // Total 1,000.00 EGP -> Paid 400.00 EGP cash, Remaining 600.00 EGP credit
      final sale = SaleInvoice(
        id: 'sale-credit-1',
        merchantId: merchantId,
        branchId: branchId,
        invoiceNumber: 'INV-0002',
        customerId: 'cust-1',
        subtotal: const Money(100000),
        discountAmount: Money.zero(),
        taxAmount: Money.zero(),
        totalAmount: const Money(100000),
        paidAmount: const Money(40000),
        remainingAmount: const Money(60000),
        paymentStatus: PaymentStatus.partiallyPaid,
        status: SaleStatus.completed,
        createdAt: now,
        updatedAt: now,
      );

      final item = SaleItem(
        id: 'item-credit-1',
        saleId: 'sale-credit-1',
        productId: 'prod-1',
        productName: 'قماش حرير إيطالي',
        unitId: 'unit-meter',
        unitName: 'متر',
        quantity: const Quantity(6667, scale: 1000),
        baseUnitMultiplier: 1,
        unitPrice: const Money(15000),
        costPriceSnapshot: const Money(10000),
        totalPrice: const Money(100000),
        createdAt: now,
      );

      final payment = SalePayment(
        id: 'pay-credit-1',
        merchantId: merchantId,
        branchId: branchId,
        saleId: 'sale-credit-1',
        moneyAccountId: 'acc-cash',
        amount: const Money(40000),
        paymentMethod: PaymentMethod.cash,
        createdAt: now,
      );

      await repository.checkoutSale(
        sale: sale,
        items: [item],
        payments: [payment],
      );

      // 1. Customer debt increased by remainingAmount (600.00 EGP = 60000 minor units)
      final customer = await (db.select(db.customers)..where((c) => c.id.equals('cust-1'))).getSingle();
      expect(customer.currentBalance, 60000);

      // 2. Post the full invoice and its checkout settlement to the party ledger.
      final entries = await (db.select(db.partyTransactions)..where((p) => p.referenceId.equals('sale-credit-1'))).get();
      expect(entries, hasLength(2));
      final partyTx = entries.singleWhere((entry) => entry.transactionType == 'invoice');
      expect(partyTx.partyType, 'customer');
      expect(partyTx.partyId, 'cust-1');
      expect(partyTx.transactionType, 'invoice');
      expect(partyTx.direction, 'debit');
      expect(partyTx.amount, 100000);
      final settlement = entries.singleWhere((entry) => entry.transactionType == 'invoice_settlement');
      expect(settlement.direction, 'credit');
      expect(settlement.amount, 40000);

      // 3. Cash drawer increased by 400.00 EGP (50000 + 40000 = 90000)
      final drawer = await (db.select(db.moneyAccounts)..where((m) => m.id.equals('acc-cash'))).getSingle();
      expect(drawer.currentBalance, 90000);
    });

    test('checkoutSale atomic execution: Split Multi-Payment (Cash + InstaPay)', () async {
      final now = DateTime.now();
      // Total 1,500.00 EGP: 500.00 Cash + 1,000.00 InstaPay
      final sale = SaleInvoice(
        id: 'sale-multi-1',
        merchantId: merchantId,
        branchId: branchId,
        invoiceNumber: 'INV-0003',
        customerId: 'cust-1',
        subtotal: const Money(150000),
        discountAmount: Money.zero(),
        taxAmount: Money.zero(),
        totalAmount: const Money(150000),
        paidAmount: const Money(150000),
        remainingAmount: Money.zero(),
        paymentStatus: PaymentStatus.paid,
        status: SaleStatus.completed,
        createdAt: now,
        updatedAt: now,
      );

      final payments = [
        SalePayment(
          id: 'pay-m-1',
          merchantId: merchantId,
          branchId: branchId,
          saleId: 'sale-multi-1',
          moneyAccountId: 'acc-cash',
          amount: const Money(50000), // 500.00 EGP
          paymentMethod: PaymentMethod.cash,
          createdAt: now,
        ),
        SalePayment(
          id: 'pay-m-2',
          merchantId: merchantId,
          branchId: branchId,
          saleId: 'sale-multi-1',
          moneyAccountId: 'acc-instapay',
          amount: const Money(100000), // 1000.00 EGP
          paymentMethod: PaymentMethod.instapay,
          referenceNumber: 'IP-987654321',
          createdAt: now,
        ),
      ];

      await repository.checkoutSale(
        sale: sale,
        items: [],
        payments: payments,
      );

      // 1. Cash Drawer updated: 50000 + 50000 = 100000
      final drawer = await (db.select(db.moneyAccounts)..where((m) => m.id.equals('acc-cash'))).getSingle();
      expect(drawer.currentBalance, 100000);

      // 2. InstaPay Account updated: 200000 + 100000 = 300000
      final instapay = await (db.select(db.moneyAccounts)..where((m) => m.id.equals('acc-instapay'))).getSingle();
      expect(instapay.currentBalance, 300000);

      // 3. Payments retrieved with joined account names
      final savedPayments = await repository.getSalePayments('sale-multi-1');
      expect(savedPayments.length, 2);
      expect(savedPayments.any((p) => p.paymentMethod == PaymentMethod.instapay && p.moneyAccountName == 'حساب إنستاباي البنك الأهلي'), true);
    });

    test('getSales supports search query and customer filtering', () async {
      final now = DateTime.now();
      await repository.checkoutSale(
        sale: SaleInvoice(
          id: 'sale-search-1',
          merchantId: merchantId,
          branchId: branchId,
          invoiceNumber: 'INV-9001',
          customerId: 'cust-1',
          subtotal: const Money(5000),
          discountAmount: Money.zero(),
          taxAmount: Money.zero(),
          totalAmount: const Money(5000),
          paidAmount: const Money(5000),
          remainingAmount: Money.zero(),
          paymentStatus: PaymentStatus.paid,
          status: SaleStatus.completed,
          createdAt: now,
          updatedAt: now,
        ),
        items: [],
        payments: [],
      );

      final salesAll = await repository.getSales(merchantId: merchantId);
      expect(salesAll.length, 1);

      // Search by invoice number
      final searchByInv = await repository.getSales(searchQuery: '9001');
      expect(searchByInv.length, 1);

      // Search by customer name
      final searchByCust = await repository.getSales(searchQuery: 'ريم');
      expect(searchByCust.length, 1);

      // Search non-existent
      final searchNone = await repository.getSales(searchQuery: 'غير موجود');
      expect(searchNone.isEmpty, true);
    });
  });
}
