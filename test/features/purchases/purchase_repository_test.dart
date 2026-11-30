import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/invoice_tax.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/inventory/data/repositories/inventory_repository_impl.dart';
import 'package:mini_business_os/features/purchases/data/repositories/purchase_repository_impl.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_invoice.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_item.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_payment.dart';
import 'package:mini_business_os/features/purchases/domain/repositories/purchase_repository.dart';
import 'package:mini_business_os/features/reports/data/repositories/report_repository_impl.dart';
import 'package:mini_business_os/features/sales/data/repositories/sale_repository_impl.dart';
import '../../support/fixture_checkout_authorization.dart';
import '../../support/fixture_expense_staff.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_invoice.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_item.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_payment.dart';

void main() {
  late AppDatabase db;
  late PurchaseRepositoryImpl repository;

  const merchantId = 'm-test-1';
  const branchId = 'b-test-1';

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repository = PurchaseRepositoryImpl.forTesting(db);

    // Setup base merchant and branch
    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(
            id: merchantId,
            merchantCode: 'M-001',
            businessName: 'بقالة الأمانة',
            businessPreset: 'grocery',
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
            symbol: 'ق',
            scale: const Value(1),
          ),
        );

    await db.into(db.units).insert(
          UnitsCompanion.insert(
            id: 'unit-carton',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'كرتونة',
            symbol: 'كرتونة',
            scale: const Value(1),
          ),
        );

    // Setup product with initial stock: 10 pieces @ 100.00 EGP (10000 minor units)
    await db.into(db.products).insert(
          ProductsCompanion.insert(
            id: 'prod-oil',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'زيت عباد الشمس 1 لتر',
            baseUnitId: 'unit-piece',
            defaultSellingPrice: 12000, // 120.00 EGP
            purchaseCost: 10000, // 100.00 EGP
          ),
        );

    await db.into(db.stockLevels).insert(
          StockLevelsCompanion.insert(
            id: 'sl-1',
            merchantId: merchantId,
            branchId: branchId,
            productId: 'prod-oil',
            currentQuantityValue: BigInt.from(10), // 10 pieces
            quantityScale: const Value(1),
            averageCost: const Value(10000), // 100.00 EGP
            lastCost: const Value(10000),
          ),
        );

    // Setup supplier
    await db.into(db.suppliers).insert(
          SuppliersCompanion.insert(
            id: 'supp-1',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'شركة الزيوت المتحدة',
            phone: const Value('01012345678'),
            openingBalance: const Value(0),
            currentBalance: const Value(0),
          ),
        );

    // Setup money accounts (Cash drawer with initial balance 5,000.00 EGP)
    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: 'acc-cash',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'درج الكاشير',
            type: 'cash',
            currentBalance: const Value(500000), // 5000.00 EGP
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  group('PurchaseRepositoryImpl Integration Tests', () {
    test('operational receipt posts one numbered bundle and retries safely', () async {
      await expenseRepositoryForFixture(db, merchantId, branchId);
      final purchases = getIt<PurchaseRepository>();
      final now = DateTime.now();
      final purchase = PurchaseInvoice(
        id: 'operational-purchase', merchantId: merchantId, branchId: branchId,
        invoiceNumber: '', supplierId: 'supp-1', subtotal: const Money(100),
        totalAmount: const Money(100), remainingAmount: const Money(100),
        paymentStatus: PurchasePaymentStatus.unpaid, createdAt: now, updatedAt: now,
      );
      final item = PurchaseItem(
        id: 'operational-item', purchaseId: purchase.id, productId: 'prod-oil',
        productName: 'Oil', unitId: 'unit-piece', unitName: 'Piece',
        quantity: const Quantity(1), unitCost: const Money(100),
        totalCost: const Money(100), createdAt: now,
      );

      await purchases.receivePurchase(purchase: purchase, items: [item], payments: []);
      final outbox = await (db.select(db.syncOutbox)
        ..where((row) => row.entityId.equals(purchase.id))).getSingle();
      final bundle = jsonDecode(outbox.payload) as Map<String, dynamic>;
      expect(bundle['action'], 'purchase.receive');
      expect(bundle['documents'].single['number'], startsWith('P-'));
      expect(bundle['effects']['purchase_items'], hasLength(1));
      expect(bundle['effects']['stock_movements'], hasLength(1));
      expect(bundle['effects']['party_transactions'], hasLength(1));
      expect(await purchases.receivePurchase(purchase: purchase, items: [item], payments: []), purchase.id);
      expect(await db.select(db.purchaseItems).get(), hasLength(1));
      await expectLater(purchases.receivePurchase(
        purchase: purchase.copyWith(notes: 'changed'), items: [item], payments: [],
      ), throwsStateError);
    });

    test('mixed purchase capitalizes net line cost after discount and tax extraction', () async {
      final now = DateTime.now();
      final purchase = PurchaseInvoice(
        id: 'purchase-tax', merchantId: merchantId, branchId: branchId,
        invoiceNumber: 'PUR-MIXED', supplierId: 'supp-1', subtotal: const Money(3200),
        discountAmount: const Money(1), taxAmount: const Money(320), totalAmount: const Money(3519),
        paidAmount: Money.zero(), remainingAmount: const Money(3519),
        paymentStatus: PurchasePaymentStatus.unpaid, createdAt: now, updatedAt: now,
      );
      final items = [for (final (id, rule) in const [
        ('included', InvoiceTaxRule(mode: InvoiceTaxMode.inclusive, rateBasisPoints: 1000)),
        ('added', InvoiceTaxRule(mode: InvoiceTaxMode.exclusive, rateBasisPoints: 2000)),
        ('exempt', InvoiceTaxRule.exempt),
      ]) PurchaseItem(
        id: id, purchaseId: purchase.id, productId: 'prod-oil', productName: 'Oil',
        unitId: 'unit-piece', unitName: 'Piece', quantity: const Quantity(1),
        unitCost: const Money(1100), totalCost: const Money(1100), taxRule: rule, createdAt: now,
      )];
      await repository.receivePurchase(purchase: purchase, items: items, payments: []);
      final movements = await (db.select(db.stockMovements)..where((move) => move.referenceId.equals(purchase.id))).get();
      expect(movements.fold(BigInt.zero, (total, move) => total + move.inventoryValueDelta!), BigInt.from(319900));
      final posted = await repository.getPurchaseItems(purchase.id);
      expect({for (final line in posted) line.id: line.lineTaxAmount}, {
        'included': const Money(100), 'added': const Money(220), 'exempt': const Money(0),
      });
      expect((await repository.getPurchaseById(purchase.id))!.totalAmount, const Money(3519));
    });

    test('stores discount shares and unknown allocation for manual header tax', () async {
      final now = DateTime.now();
      final purchase = PurchaseInvoice(
        id: 'purchase-evidence', merchantId: merchantId, branchId: branchId,
        invoiceNumber: 'PUR-EVIDENCE', supplierId: 'supp-1',
        subtotal: const Money(300), discountAmount: const Money(1),
        taxAmount: const Money(7), totalAmount: const Money(306),
        paidAmount: Money.zero(), remainingAmount: const Money(306),
        paymentStatus: PurchasePaymentStatus.unpaid, createdAt: now, updatedAt: now,
      );
      final items = [for (final id in ['z', 'a', 'm']) PurchaseItem(
        id: id, purchaseId: purchase.id, productId: 'prod-oil', productName: 'Oil',
        unitId: 'unit-piece', unitName: 'Piece', quantity: const Quantity(1),
        unitCost: const Money(100), totalCost: const Money(100), createdAt: now,
      )];

      await repository.receivePurchase(purchase: purchase, items: items, payments: []);

      final savedItems = await repository.getPurchaseItems(purchase.id);
      expect({for (final item in savedItems) item.id: item.invoiceDiscountShare}, {
        'z': const Money(0), 'a': const Money(1), 'm': const Money(0),
      });
      expect(savedItems.map((item) => item.lineTaxAmount), everyElement(isNull));
      expect(savedItems.map((item) => item.totalCost), everyElement(const Money(100)));
      final savedPurchase = await repository.getPurchaseById(purchase.id);
      expect(savedPurchase!.totalAmount, const Money(306));
      expect(savedPurchase.taxAmount, const Money(7));
    });

    test('rejects a fully paid purchase for a supplier from another branch', () async {
      await db.into(db.branches).insert(BranchesCompanion.insert(
        id: 'other', merchantId: merchantId, branchCode: 'B2', name: 'Other',
      ));
      await db.into(db.suppliers).insert(SuppliersCompanion.insert(
        id: 'other-supplier', merchantId: merchantId,
        branchId: const Value('other'), name: 'Other supplier',
      ));
      final now = DateTime.now();
      await expectLater(repository.receivePurchase(
        purchase: PurchaseInvoice(
          id: 'wrong-supplier', merchantId: merchantId, branchId: branchId,
          invoiceNumber: 'BAD-PARTY', supplierId: 'other-supplier',
          subtotal: const Money(100), totalAmount: const Money(100),
          paidAmount: const Money(100), remainingAmount: Money.zero(),
          paymentStatus: PurchasePaymentStatus.paid, createdAt: now, updatedAt: now,
        ),
        items: const [],
        payments: [PurchasePayment(
          id: 'payment', merchantId: merchantId, branchId: branchId,
          purchaseId: 'wrong-supplier', moneyAccountId: 'acc-cash',
          amount: const Money(100), paymentMethod: PaymentMethod.cash, createdAt: now,
        )],
      ), throwsStateError);
      expect(await db.select(db.purchases).get(), isEmpty);
      expect(await db.select(db.moneyAccountMovements).get(), isEmpty);
    });

    test('rejects a payment account from another branch and rolls back the purchase', () async {
      await db.into(db.branches).insert(BranchesCompanion.insert(
        id: 'other-branch', branchCode: 'OTHER', merchantId: merchantId, name: 'Other',
      ));
      await (db.update(db.moneyAccounts)..where((a) => a.id.equals('acc-cash')))
          .write(const MoneyAccountsCompanion(branchId: Value('other-branch')));
      final now = DateTime.now();
      await expectLater(repository.receivePurchase(
        purchase: PurchaseInvoice(
          id: 'bad-purchase', merchantId: merchantId, branchId: branchId,
          invoiceNumber: 'BAD', supplierId: 'supp-1', subtotal: const Money(100),
          totalAmount: const Money(100), paidAmount: const Money(100),
          remainingAmount: Money.zero(), paymentStatus: PurchasePaymentStatus.paid,
          createdAt: now, updatedAt: now,
        ),
        items: [],
        payments: [PurchasePayment(
          id: 'bad-payment', merchantId: merchantId, branchId: branchId,
          purchaseId: 'bad-purchase', moneyAccountId: 'acc-cash', amount: const Money(100),
          paymentMethod: PaymentMethod.cash, createdAt: now,
        )],
      ), throwsStateError);
      expect(await db.select(db.purchases).get(), isEmpty);
      expect(await db.select(db.purchasePayments).get(), isEmpty);
      expect((await db.select(db.moneyAccounts).getSingle()).currentBalance, 500000);
    });
    test('a 50 piastre pack keeps its value through the last sale', () async {
      await db.delete(db.stockLevels).go();
      await db.into(db.customers).insert(CustomersCompanion.insert(
        id: 'buyer', merchantId: merchantId, branchId: const Value(branchId), name: 'Buyer',
      ));
      final now = DateTime.now();
      await repository.receivePurchase(
        purchase: PurchaseInvoice(
          id: 'pack', merchantId: merchantId, branchId: branchId,
          invoiceNumber: 'PUR-PACK', supplierId: 'supp-1',
          subtotal: const Money(51), discountAmount: const Money(1),
          taxAmount: const Money(7), totalAmount: const Money(57),
          paidAmount: const Money(0), remainingAmount: const Money(57),
          paymentStatus: PurchasePaymentStatus.unpaid, createdAt: now, updatedAt: now,
        ),
        items: [
          PurchaseItem(
            id: 'pack-line', purchaseId: 'pack', productId: 'prod-oil',
            productName: 'Pack', unitId: 'unit-piece', unitName: 'Piece',
            quantity: const Quantity(100), unitCost: const Money(1),
            discountAmount: const Money(49), totalCost: const Money(51),
            createdAt: now,
          ),
        ],
        payments: [],
      );
      final inventory = InventoryRepositoryImpl(db);
      final postedLine = (await repository.getPurchaseItems('pack')).single;
      expect(postedLine.invoiceDiscountShare, const Money(1));
      expect(postedLine.lineTaxAmount, const Money(7));
      expect(await inventory.getTotalInventoryValuation(branchId), const Money(50));
      expect((await db.select(db.stockLevels).getSingle()).inventoryValue, BigInt.from(5000));
      final report = await ReportRepositoryImpl(db).getInventoryValuationReport(
        merchantId: merchantId, branchId: branchId,
      );
      expect(report.totalCostValue, const Money(50));

      final sales = SaleRepositoryImpl(db, FixtureCheckoutAuthorization(db));
      Future<void> sell(String id, int pieces) => sales.checkoutSale(
        sale: SaleInvoice(
          id: id, merchantId: merchantId, branchId: branchId,
          invoiceNumber: id, customerId: 'buyer', subtotal: Money(pieces),
          discountAmount: const Money(0), taxAmount: const Money(0),
          totalAmount: Money(pieces), paidAmount: const Money(0),
          remainingAmount: Money(pieces), paymentStatus: PaymentStatus.unpaid,
          createdAt: now, updatedAt: now,
        ),
        items: [
          SaleItem(
            id: '$id-line', saleId: id, productId: 'prod-oil', productName: 'Pack',
            unitId: 'unit-piece', unitName: 'Piece', quantity: Quantity(pieces),
            unitPrice: const Money(1), totalPrice: Money(pieces), createdAt: now,
          ),
        ],
        payments: [],
      );
      await sell('sale-99', 99);
      expect(await inventory.getTotalInventoryValuation(branchId), const Money(1));
      expect((await db.select(db.stockLevels).getSingle()).inventoryValue, BigInt.from(50));
      await sell('sale-last', 1);
      final empty = await inventory.getStockLevel(branchId, 'prod-oil');
      expect(empty!.currentQuantity, const Quantity(0));
      expect(empty.totalValuation, const Money(0));
      expect(empty.inventoryValue, BigInt.zero);
      final issuedValues = (await db.select(db.saleItems).get())
          .map((line) => line.issuedInventoryValue);
      expect(issuedValues, unorderedEquals([BigInt.from(4950), BigInt.from(50)]));
    });

    test('a fractional receipt derives the cost per physical meter', () async {
      await db.delete(db.stockLevels).go();
      await (db.update(db.units)..where((unit) => unit.id.equals('unit-piece')))
          .write(const UnitsCompanion(scale: Value(1000)));
      final now = DateTime.now();
      await repository.receivePurchase(
        purchase: PurchaseInvoice(
          id: 'measurement', merchantId: merchantId, branchId: branchId,
          invoiceNumber: 'PUR-MEASUREMENT', supplierId: 'supp-1',
          subtotal: const Money(15000), totalAmount: const Money(15000),
          paidAmount: const Money(0), remainingAmount: const Money(15000),
          paymentStatus: PurchasePaymentStatus.unpaid, createdAt: now, updatedAt: now,
        ),
        items: [
          PurchaseItem(
            id: 'measurement-line', purchaseId: 'measurement', productId: 'prod-oil',
            productName: 'Measured goods', unitId: 'unit-piece', unitName: 'Meter',
            quantity: const Quantity(1500, scale: 1000),
            unitCost: const Money(10000), totalCost: const Money(15000), createdAt: now,
          ),
        ],
        payments: [],
      );

      final stock = await db.select(db.stockLevels).getSingle();
      expect(stock.currentQuantityValue, BigInt.from(1500));
      expect(stock.quantityScale, 1000);
      expect(stock.inventoryValue, BigInt.from(1500000));
      expect(stock.averageCost, 10000);
    });

    test('receivePurchase with full cash payment updates stock, MWA, drawer, and audit', () async {
      final now = DateTime.now();

      // Incoming: 10 pieces @ 200.00 EGP (20000 minor units)
      // Existing: 10 pieces @ 100.00 EGP
      // Expected new MWA: (10*100 + 10*200) / 20 = 150.00 EGP (15000 minor units)
      final purchase = PurchaseInvoice(
        id: 'pur-1',
        merchantId: merchantId,
        branchId: branchId,
        invoiceNumber: 'PUR-0001',
        supplierInvoiceNumber: 'SUP-INV-99',
        supplierId: 'supp-1',
        subtotal: const Money(200000), // 2,000.00 EGP
        totalAmount: const Money(200000),
        paidAmount: const Money(200000),
        remainingAmount: const Money(0),
        paymentStatus: PurchasePaymentStatus.paid,
        createdAt: now,
        updatedAt: now,
      );

      final item = PurchaseItem(
        id: 'pi-1',
        purchaseId: 'pur-1',
        productId: 'prod-oil',
        productName: 'زيت عباد الشمس 1 لتر',
        unitId: 'unit-piece',
        unitName: 'قطعة',
        quantity: const Quantity(10000, scale: 1000),
        baseUnitMultiplier: 1,
        unitCost: const Money(20000),
        totalCost: const Money(200000),
        createdAt: now,
      );

      final payment = PurchasePayment(
        id: 'pay-1',
        merchantId: merchantId,
        branchId: branchId,
        purchaseId: 'pur-1',
        moneyAccountId: 'acc-cash',
        amount: const Money(200000),
        paymentMethod: PaymentMethod.cash,
        createdAt: now,
      );

      final returnedId = await repository.receivePurchase(
        purchase: purchase,
        items: [item],
        payments: [payment],
      );

      expect(returnedId, equals('pur-1'));

      // Verify Stock Level updated
      final stockLevel = await (db.select(db.stockLevels)
            ..where((s) => s.productId.equals('prod-oil')))
          .getSingle();
      expect(stockLevel.currentQuantityValue, equals(BigInt.from(20))); // 10 + 10
      expect(stockLevel.quantityScale, 1);
      expect(stockLevel.averageCost, equals(15000)); // 150.00 EGP MWA
      expect(stockLevel.lastCost, equals(20000)); // 200.00 EGP

      // Verify Product updated
      final product = await (db.select(db.products)
            ..where((p) => p.id.equals('prod-oil')))
          .getSingle();
      expect(product.purchaseCost, equals(15000));

      // Verify Stock Movement inserted
      final movement = await (db.select(db.stockMovements)
            ..where((m) => m.referenceId.equals('pur-1')))
          .getSingle();
      expect(movement.movementType, equals('purchase'));
      expect(movement.quantityValue, equals(BigInt.from(10)));
      expect(movement.quantityScale, 1);
      expect(movement.costPrice, equals(15000));

      // Verify Money Account deducted
      final drawer = await (db.select(db.moneyAccounts)
            ..where((m) => m.id.equals('acc-cash')))
          .getSingle();
      expect(drawer.currentBalance, equals(300000)); // 5000.00 - 2000.00 = 3000.00 EGP
      final moneyMovement = (await db.select(db.moneyAccountMovements).get())
          .singleWhere((m) => m.kind == 'purchase');
      expect(moneyMovement.transactionId, 'pur-1');
      expect(moneyMovement.signedAmount, -200000);

      // Verify Audit Log
      final audit = await (db.select(db.auditLogs)
            ..where((a) => a.entityId.equals('pur-1')))
          .getSingle();
      expect(audit.action, equals('purchase_completed'));
    });

    test('receivePurchase with credit tracks supplier debt and party transaction', () async {
      final now = DateTime.now();

      // Invoice total 1,000.00 EGP, paid 300.00 EGP cash, remaining 700.00 EGP on credit
      final purchase = PurchaseInvoice(
        id: 'pur-2',
        merchantId: merchantId,
        branchId: branchId,
        invoiceNumber: 'PUR-0002',
        supplierId: 'supp-1',
        subtotal: const Money(100000),
        totalAmount: const Money(100000),
        paidAmount: const Money(30000),
        remainingAmount: const Money(70000), // 700.00 EGP debt
        paymentStatus: PurchasePaymentStatus.partiallyPaid,
        paymentTerms: PurchasePaymentTerms.net30,
        createdAt: now,
        updatedAt: now,
      );

      final item = PurchaseItem(
        id: 'pi-2',
        purchaseId: 'pur-2',
        productId: 'prod-oil',
        productName: 'زيت عباد الشمس 1 لتر',
        unitId: 'unit-piece',
        unitName: 'قطعة',
        quantity: Quantity.integer(5),
        baseUnitMultiplier: 1,
        unitCost: const Money(20000),
        totalCost: const Money(100000),
        createdAt: now,
      );

      final payment = PurchasePayment(
        id: 'pay-2',
        merchantId: merchantId,
        branchId: branchId,
        purchaseId: 'pur-2',
        moneyAccountId: 'acc-cash',
        amount: const Money(30000),
        paymentMethod: PaymentMethod.cash,
        createdAt: now,
      );

      await repository.receivePurchase(
        purchase: purchase,
        items: [item],
        payments: [payment],
      );

      // Verify supplier currentBalance increased by remaining debt (700.00 EGP = 70000)
      final supplier = await (db.select(db.suppliers)
            ..where((s) => s.id.equals('supp-1')))
          .getSingle();
      expect(supplier.currentBalance, equals(70000));

      // Verify both the supplier invoice and its settlement at receipt.
      final entries = await (db.select(db.partyTransactions)
            ..where((pt) => pt.referenceId.equals('pur-2')))
          .get();
      expect(entries, hasLength(2));
      final partyTx = entries.singleWhere((entry) => entry.transactionType == 'invoice');
      expect(partyTx.partyType, equals('supplier'));
      expect(partyTx.partyId, equals('supp-1'));
      expect(partyTx.direction, equals('credit'));
      expect(partyTx.amount, equals(100000));
      final settlement = entries.singleWhere((entry) => entry.transactionType == 'invoice_settlement');
      expect(settlement.direction, 'debit');
      expect(settlement.amount, 30000);
    });

    test('receivePurchase handles bulk packaging multiplier', () async {
      final now = DateTime.now();

      // Purchase 2 cartons (multiplier 12 pieces per carton) = 24 base pieces
      final purchase = PurchaseInvoice(
        id: 'pur-3',
        merchantId: merchantId,
        branchId: branchId,
        invoiceNumber: 'PUR-0003',
        supplierId: 'supp-1',
        subtotal: const Money(240000),
        totalAmount: const Money(240000),
        paidAmount: const Money(240000),
        createdAt: now,
        updatedAt: now,
      );

      final item = PurchaseItem(
        id: 'pi-3',
        purchaseId: 'pur-3',
        productId: 'prod-oil',
        productName: 'زيت عباد الشمس كرتونة',
        unitId: 'unit-carton',
        unitName: 'كرتونة',
        quantity: Quantity.integer(2),
        baseUnitMultiplier: 12,
        unitCost: const Money(120000),
        totalCost: const Money(240000),
        createdAt: now,
      );

      await expectLater(repository.receivePurchase(purchase: purchase, items: [item], payments: []), throwsStateError);
      expect(await db.select(db.purchases).get(), isEmpty);
      expect((await db.select(db.stockLevels).getSingle()).currentQuantityValue, BigInt.from(10));
      await db.into(db.productUnits).insert(ProductUnitsCompanion.insert(
        id: 'oil-carton', productId: 'prod-oil', unitId: 'unit-carton', conversionFactor: 12,
      ));

      await repository.receivePurchase(
        purchase: purchase,
        items: [item],
        payments: [],
      );

      final stockLevel = await (db.select(db.stockLevels)
            ..where((s) => s.productId.equals('prod-oil')))
          .getSingle();
      // Initial was 10, added 2 * 12 = 24 -> Total 34
      expect(stockLevel.currentQuantityValue, equals(BigInt.from(34)));
    });

    test('retrieves purchases, details, items, and payments', () async {
      final now = DateTime.now();
      final purchase = PurchaseInvoice(
        id: 'pur-query',
        merchantId: merchantId,
        branchId: branchId,
        invoiceNumber: 'PUR-0010',
        supplierInvoiceNumber: 'INV-SRC-1',
        supplierId: 'supp-1',
        subtotal: const Money(50000),
        totalAmount: const Money(50000),
        paidAmount: const Money(50000),
        createdAt: now,
        updatedAt: now,
      );

      final item = PurchaseItem(
        id: 'pi-query',
        purchaseId: 'pur-query',
        productId: 'prod-oil',
        productName: 'زيت عباد الشمس 1 لتر',
        unitId: 'unit-piece',
        unitName: 'قطعة',
        quantity: Quantity.integer(5),
        unitCost: const Money(10000),
        totalCost: const Money(50000),
        createdAt: now,
      );

      final payment = PurchasePayment(
        id: 'pay-query',
        merchantId: merchantId,
        branchId: branchId,
        purchaseId: 'pur-query',
        moneyAccountId: 'acc-cash',
        amount: const Money(50000),
        paymentMethod: PaymentMethod.cash,
        createdAt: now,
      );

      await repository.receivePurchase(
        purchase: purchase,
        items: [item],
        payments: [payment],
      );

      final list = await repository.getPurchases(merchantId: merchantId);
      expect(list.length, equals(1));
      expect(list.first.invoiceNumber, equals('PUR-0010'));
      expect(list.first.supplierName, equals('شركة الزيوت المتحدة'));

      final single = await repository.getPurchaseById('pur-query');
      expect(single, isNotNull);
      expect(single!.supplierInvoiceNumber, equals('INV-SRC-1'));

      final items = await repository.getPurchaseItems('pur-query');
      expect(items.length, equals(1));
      expect(items.first.productName, equals('زيت عباد الشمس 1 لتر'));

      final payments = await repository.getPurchasePayments('pur-query');
      expect(payments.length, equals(1));
      expect(payments.first.moneyAccountName, equals('درج الكاشير'));
    });

    test('generateNextInvoiceNumber generates sequential invoice numbers', () async {
      final num1 = await repository.generateNextInvoiceNumber(merchantId, branchId);
      expect(num1, equals('PUR-0001'));

      // Insert purchase with PUR-0001
      final now = DateTime.now();
      await repository.receivePurchase(
        purchase: PurchaseInvoice(
          id: 'p-seq-1',
          merchantId: merchantId,
          branchId: branchId,
          invoiceNumber: num1,
          supplierId: 'supp-1',
          subtotal: const Money(1000),
          totalAmount: const Money(1000),
          paidAmount: const Money(1000),
          createdAt: now,
          updatedAt: now,
        ),
        items: [],
        payments: [],
      );

      final num2 = await repository.generateNextInvoiceNumber(merchantId, branchId);
      expect(num2, equals('PUR-0002'));
    });
  });
}
