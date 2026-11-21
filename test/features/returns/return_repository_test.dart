import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/backup/data/services/backup_deserializer.dart';
import 'package:mini_business_os/features/backup/data/services/backup_serializer.dart';
import 'package:mini_business_os/features/returns/data/repositories/return_repository_impl.dart';
import 'package:mini_business_os/features/returns/domain/models/return_enums.dart';
import 'package:mini_business_os/features/returns/domain/models/return_item_record.dart';
import 'package:mini_business_os/features/returns/domain/models/return_record.dart';
import 'package:mini_business_os/features/sales/data/repositories/sale_repository_impl.dart';
import '../../support/fixture_checkout_authorization.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_invoice.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_item.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_payment.dart';

void main() {
  late AppDatabase db;
  late SaleRepositoryImpl saleRepo;
  late ReturnRepositoryImpl returnRepo;

  const merchantId = 'm-test-1';
  const branchId = 'b-test-1';

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    saleRepo = SaleRepositoryImpl(db, FixtureCheckoutAuthorization(db));
    returnRepo = ReturnRepositoryImpl.forTesting(db, saleRepo);

    // 1. Setup Base Data
    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(
            id: merchantId,
            merchantCode: 'M-01',
            businessName: 'سوبرماركت التوفيق',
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

    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: 'acc-drawer',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'درج الكاشير',
            type: 'cash',
            currentBalance: const Value(100000), // 1,000.00 EGP
          ),
        );

    await db.into(db.customers).insert(
          CustomersCompanion.insert(
            id: 'cust-1',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'عميل آجل',
            currentBalance: const Value(50000), // owes 500.00 EGP
          ),
        );

    await db.into(db.suppliers).insert(
          SuppliersCompanion.insert(
            id: 'supp-1',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'مورد الألبان',
            currentBalance: const Value(200000), // store owes supplier 2,000.00 EGP
          ),
        );

    await db.into(db.units).insert(
          UnitsCompanion.insert(
            id: 'u-piece',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'Piece',
            symbol: 'pc',
            scale: const Value(1000),
          ),
        );

    await db.into(db.products).insert(
          ProductsCompanion.insert(
            id: 'prod-milk',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'لبن جهينة 1 لتر',
            baseUnitId: 'u-piece',
            defaultSellingPrice: 4000, // 40.00 EGP
            purchaseCost: 3200, // 32.00 EGP
          ),
        );

    await db.into(db.stockLevels).insert(
          StockLevelsCompanion.insert(
            id: 'sl-milk',
            merchantId: merchantId,
            branchId: branchId,
            productId: 'prod-milk',
            currentQuantityValue: BigInt.from(10000), // 10 units
            quantityScale: const Value(1000),
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  group('ReturnRepositoryImpl Integration Tests', () {
    test('linked sale returns reject overcredits and refund exact net and tax across partial returns', () async {
      await db.into(db.sales).insert(SalesCompanion.insert(
        id: 'priced-sale', merchantId: merchantId, branchId: branchId,
        invoiceNumber: 'PRICE', customerId: 'cust-1', subtotal: 100,
        discountAmount: const Value(2), taxAmount: const Value(2), totalAmount: 100,
      ));
      await db.into(db.saleItems).insert(SaleItemsCompanion.insert(
        id: 'priced-line', saleId: 'priced-sale', productId: 'prod-milk',
        productName: 'Milk', unitId: 'u-piece', unitName: 'Piece',
        quantityValue: 3, quantityScale: 1, unitPrice: 34,
        discountAmount: const Value(2), totalPrice: 100,
        invoiceDiscountShare: const Value(2), lineTaxAmount: const Value(2),
      ));
      Future<String> refund(String id, int net, int tax) => returnRepo.processSaleReturn(
        returnRecord: ReturnRecord(
          id: id, merchantId: merchantId, branchId: branchId,
          returnNumber: '', returnType: ReturnType.saleReturn,
          sourceInvoiceId: 'priced-sale', subtotal: Money(net),
          taxAmount: Money(tax), totalAmount: Money(net + tax),
          refundMethod: RefundMethod.customerBalance, createdAt: DateTime.now(),
        ),
        items: [ReturnItemRecord(
          id: '$id-line', returnId: id, sourceInvoiceItemId: 'priced-line',
          productId: 'prod-milk', productName: 'Milk', unitId: 'u-piece',
          quantity: const Quantity(1), unitCost: const Money(3200), unitPrice: const Money(34),
          totalAmount: Money(net), taxAmount: Money(tax),
        )],
      );
      await expectLater(refund('inflated', 34, 1), throwsStateError);
      expect(await db.select(db.returns).get(), isEmpty);
      expect((await db.select(db.customers).getSingle()).currentBalance, 50000);
      await refund('first', 33, 1);
      final backup = await BackupSerializer(db).serialize(merchantId: merchantId);
      await BackupDeserializer.forTesting(db).restore(backup);
      final amounts = await returnRepo.loadSourcePricing(
        merchantId: merchantId, branchId: branchId,
        type: ReturnType.saleReturn, invoiceId: 'priced-sale',
      );
      expect(amounts['priced-line']!.availableQuantity, const Quantity(2));
      expect(amounts['priced-line']!.quote(const Quantity(1)),
        (subtotal: const Money(32), taxAmount: const Money(0)));
      await refund('second', 32, 0);
      await refund('last', 33, 1);
      await expectLater(refund('too-many', 33, 1), throwsStateError);
      final returns = await db.select(db.returns).get();
      expect(returns.fold(0, (sum, row) => sum + row.subtotal), 98);
      expect(returns.fold(0, (sum, row) => sum + row.taxAmount), 2);
      expect(returns.fold(0, (sum, row) => sum + row.totalAmount), 100);
      expect((await db.select(db.customers).getSingle()).currentBalance, 49900);
    });

    test('linked purchase returns track their source and reject quantities beyond it', () async {
      await db.into(db.purchases).insert(PurchasesCompanion.insert(
        id: 'priced-purchase', merchantId: merchantId, branchId: branchId,
        invoiceNumber: 'PRICE', supplierId: 'supp-1', subtotal: 300,
        discountAmount: const Value(30), taxAmount: const Value(6), totalAmount: 276,
      ));
      await db.into(db.purchaseItems).insert(PurchaseItemsCompanion.insert(
        id: 'priced-purchase-line', purchaseId: 'priced-purchase', productId: 'prod-milk',
        productName: 'Milk', unitId: 'u-piece', unitName: 'Piece',
        quantityValue: 3, quantityScale: 1, unitCost: 100, totalCost: 300,
        invoiceDiscountShare: const Value(30), lineTaxAmount: const Value(6),
      ));
      Future<String> refund(String id) => returnRepo.processPurchaseReturn(
        returnRecord: ReturnRecord(
          id: id, merchantId: merchantId, branchId: branchId,
          returnNumber: '', returnType: ReturnType.purchaseReturn, sourceInvoiceId: 'priced-purchase',
          subtotal: const Money(180), taxAmount: const Money(4), totalAmount: const Money(184),
          refundMethod: RefundMethod.customerBalance, createdAt: DateTime.now(),
        ),
        items: [ReturnItemRecord(
          id: '$id-line', returnId: id, sourceInvoiceItemId: 'priced-purchase-line',
          productId: 'prod-milk', productName: 'Milk', unitId: 'u-piece',
          quantity: const Quantity(2000, scale: 1000), unitCost: const Money(100),
          unitPrice: const Money(100), totalAmount: const Money(180), taxAmount: const Money(4),
        )],
      );
      expect(await refund('purchase-return'), 'purchase-return');
      await expectLater(refund('exceeds-source'), throwsStateError);
      final row = await db.select(db.returnItems).getSingle();
      expect(row.sourceInvoiceItemId, 'priced-purchase-line');
      expect(row.lineTaxAmount, 4);
      expect((await db.select(db.stockLevels).getSingle()).currentQuantityValue, BigInt.from(8000));
      expect((await db.select(db.suppliers).getSingle()).currentBalance, 199816);
    });

    test('does not guess tax for a linked invoice with an unallocated header tax', () async {
      await db.into(db.sales).insert(SalesCompanion.insert(
        id: 'unallocated-tax', merchantId: merchantId, branchId: branchId,
        invoiceNumber: 'UNCLEAR', customerId: 'cust-1', subtotal: 200,
        taxAmount: const Value(10), totalAmount: 210,
      ));
      for (final id in ['one', 'two']) {
        await db.into(db.saleItems).insert(SaleItemsCompanion.insert(
          id: id, saleId: 'unallocated-tax', productId: 'prod-milk',
          productName: 'Milk', unitId: 'u-piece', unitName: 'Piece',
          quantityValue: 1, quantityScale: 1, unitPrice: 100, totalPrice: 100,
          invoiceDiscountShare: const Value(0),
        ));
      }
      await expectLater(returnRepo.loadSourcePricing(
        merchantId: merchantId, branchId: branchId,
        invoiceId: 'unallocated-tax', type: ReturnType.saleReturn,
      ), throwsStateError);
      expect(await db.select(db.returns).get(), isEmpty);
    });

    test('a linked return cannot alter an invoice from another branch', () async {
      await db.into(db.branches).insert(BranchesCompanion.insert(
        id: 'other', merchantId: merchantId, branchCode: 'B2', name: 'Other',
      ));
      await db.into(db.customers).insert(CustomersCompanion.insert(
        id: 'other-customer', merchantId: merchantId,
        branchId: const Value('other'), name: 'Other customer',
      ));
      await db.into(db.sales).insert(SalesCompanion.insert(
        id: 'other-sale', merchantId: merchantId, branchId: 'other',
        invoiceNumber: 'OTHER', customerId: 'other-customer', subtotal: 10, totalAmount: 10,
      ));
      await expectLater(returnRepo.processSaleReturn(
        returnRecord: ReturnRecord(
          id: 'wrong-return', merchantId: merchantId, branchId: branchId,
          returnNumber: 'WRONG', returnType: ReturnType.saleReturn,
          sourceInvoiceId: 'other-sale', subtotal: const Money(0),
          totalAmount: const Money(0), refundMethod: RefundMethod.exchange,
          createdAt: DateTime.now(),
        ),
        items: const [],
      ), throwsStateError);
      expect(await db.select(db.returns).get(), isEmpty);
      expect((await db.select(db.sales).getSingle()).status, 'completed');
    });

    test('sale cancellation reverses the signed historical carrying value', () async {
      await (db.update(db.stockLevels)..where((s) => s.id.equals('sl-milk')))
          .write(StockLevelsCompanion(inventoryValue: Value(BigInt.from(100))));
      await db.into(db.sales).insert(SalesCompanion.insert(
        id: 'sale-reverse', merchantId: merchantId, branchId: branchId,
        invoiceNumber: 'INV-REVERSE', customerId: 'cust-1', subtotal: 0, totalAmount: 0,
      ));
      await db.into(db.stockMovements).insert(StockMovementsCompanion.insert(
        id: 'sale-movement', merchantId: merchantId, branchId: branchId,
        productId: 'prod-milk', movementType: 'sale',
        quantityValue: BigInt.from(-1000), quantityScale: 1000, costPrice: 999,
        inventoryValueDelta: Value(BigInt.from(-7)),
        referenceType: const Value('sale_invoice'), referenceId: const Value('sale-reverse'),
      ));
      await returnRepo.cancelSaleInvoice(saleId: 'sale-reverse', merchantId: merchantId,
          branchId: branchId, reason: 'cancel');
      final stock = await db.select(db.stockLevels).getSingle();
      expect(stock.inventoryValue, BigInt.from(107));
      final movements = await db.select(db.stockMovements).get();
      expect(movements.last.inventoryValueDelta, BigInt.from(7));
    });
    test('partial damaged return consumes its allocation and final return gets residual', () async {
      await (db.update(db.stockLevels)..where((s) => s.id.equals('sl-milk')))
          .write(StockLevelsCompanion(inventoryValue: Value(BigInt.from(100))));
      await db.into(db.sales).insert(SalesCompanion.insert(
        id: 'sale-alloc', merchantId: merchantId, branchId: branchId,
        invoiceNumber: 'INV-ALLOC', customerId: 'cust-1', subtotal: 3, totalAmount: 3,
      ));
      await db.into(db.saleItems).insert(SaleItemsCompanion.insert(
        id: 'line-alloc', saleId: 'sale-alloc', productId: 'prod-milk',
        productName: 'Milk', unitId: 'u-piece', unitName: 'Piece',
        quantityValue: 3000, quantityScale: 1000, unitPrice: 1, totalPrice: 3,
        issuedInventoryValue: Value(BigInt.from(10)),
      ));
      // Tracking can be disabled after the original sale; its return still
      // reverses the previously tracked issue.
      await (db.update(db.products)..where((p) => p.id.equals('prod-milk')))
          .write(const ProductsCompanion(trackStock: Value(false)));
      Future<void> addReturn(String id, int raw, ReturnCondition condition, {int? amount}) async {
        final net = Money(amount ?? raw ~/ 1000);
        await returnRepo.processSaleReturn(
          returnRecord: ReturnRecord(
            id: id, merchantId: merchantId, branchId: branchId,
            returnNumber: id, returnType: ReturnType.saleReturn,
            sourceInvoiceId: 'sale-alloc', subtotal: net,
            totalAmount: net, refundMethod: RefundMethod.customerBalance,
            createdAt: DateTime.now(),
          ),
          items: [ReturnItemRecord(
            id: '$id-item', returnId: id, sourceInvoiceItemId: 'line-alloc',
            productId: 'prod-milk', productName: 'Milk', unitId: 'u-piece',
            quantity: Quantity(raw, scale: 1000), unitCost: const Money(0),
            unitPrice: const Money(1), totalAmount: net, condition: condition,
          )],
        );
      }
      await expectLater(addReturn('inflated-old-line', 1000, ReturnCondition.damaged, amount: 2), throwsStateError);
      await addReturn('return-damaged', 1000, ReturnCondition.damaged);
      await addReturn('return-good', 2000, ReturnCondition.resaleable);
      final items = await db.select(db.returnItems).get();
      expect(items.map((i) => i.allocatedInventoryValue).toList(), [BigInt.from(3), BigInt.from(7)]);
      final movements = await db.select(db.stockMovements).get();
      expect(movements.map((m) => m.inventoryValueDelta).toList(), [BigInt.zero, BigInt.from(7)]);
      await expectLater(addReturn('return-extra', 1000, ReturnCondition.resaleable), throwsStateError);
      await expectLater(returnRepo.processSaleReturn(
        returnRecord: ReturnRecord(id: 'missing-line', merchantId: merchantId,
          branchId: branchId, returnNumber: 'missing-line', returnType: ReturnType.saleReturn,
          sourceInvoiceId: 'sale-alloc', subtotal: const Money(0), totalAmount: const Money(0),
          refundMethod: RefundMethod.cash, createdAt: DateTime.now()),
        items: [ReturnItemRecord(id: 'missing-line-item', returnId: 'missing-line',
          productId: 'prod-milk', productName: 'Milk', quantity: const Quantity(1000, scale: 1000),
          unitCost: const Money(0), unitPrice: const Money(0), totalAmount: const Money(0))],
      ), throwsStateError);
    });
    test('cancellation leaves an invoice with a linked return intact', () async {
      const saleId = 'sale-partially-returned';
      await db.into(db.sales).insert(SalesCompanion.insert(
        id: saleId,
        merchantId: merchantId,
        branchId: branchId,
        invoiceNumber: 'INV-RETURNED',
        customerId: 'cust-1',
        subtotal: 8000,
        totalAmount: 8000,
      ));
      await db.into(db.returns).insert(ReturnsCompanion.insert(
        id: 'linked-return',
        merchantId: merchantId,
        branchId: branchId,
        returnNumber: 'RET-LINKED',
        returnType: 'sale_return',
        sourceInvoiceId: const Value(saleId),
        subtotal: 4000,
        totalAmount: 4000,
        refundMethod: 'cash',
      ));

      await expectLater(returnRepo.cancelSaleInvoice(
        saleId: saleId,
        merchantId: merchantId,
        branchId: branchId,
        reason: 'cancel after return',
      ), throwsA(isA<StateError>()));

      expect((await db.select(db.sales).getSingle()).status, 'completed');
      expect(await db.select(db.stockMovements).get(), isEmpty);
    });

    test('untracked returns do not create stock or movements', () async {
      await (db.update(db.products)..where((p) => p.id.equals('prod-milk')))
          .write(const ProductsCompanion(trackStock: Value(false)));
      await returnRepo.processSaleReturn(
        returnRecord: ReturnRecord(id: 'untracked-return', merchantId: merchantId,
          branchId: branchId, returnNumber: 'UNTRACKED-RETURN',
          returnType: ReturnType.saleReturn, subtotal: const Money(0),
          totalAmount: const Money(0), refundMethod: RefundMethod.exchange,
          createdAt: DateTime.now()),
        items: [ReturnItemRecord(id: 'untracked-return-item', returnId: 'untracked-return',
          productId: 'prod-milk', productName: 'Milk', quantity: const Quantity(2),
          unitCost: const Money(0), unitPrice: const Money(0), totalAmount: const Money(0),
          condition: ReturnCondition.damaged)],
      );
      final stock = await (db.select(db.stockLevels)..where((s) => s.id.equals('sl-milk'))).getSingle();
      expect(stock.currentQuantityValue, BigInt.from(10000));
      expect(await (db.select(db.stockMovements)..where((m) => m.referenceId.equals('untracked-return'))).get(), isEmpty);
    });

    test('mixed scale sale return restores physical base quantity', () async {
      await returnRepo.processSaleReturn(
        returnRecord: ReturnRecord(
          id: 'mixed',
          merchantId: merchantId,
          branchId: branchId,
          returnNumber: 'MIXED',
          returnType: ReturnType.saleReturn,
          subtotal: const Money(0),
          totalAmount: const Money(0),
          refundMethod: RefundMethod.exchange,
          createdAt: DateTime.now(),
        ),
        items: [
          ReturnItemRecord(
            id: 'mixed-item',
            returnId: 'mixed',
            productId: 'prod-milk',
            productName: 'Milk',
            quantity: const Quantity(2),
            baseUnitMultiplier: 3,
            unitCost: const Money(0),
            unitPrice: const Money(0),
            totalAmount: const Money(0),
            condition: ReturnCondition.resaleable,
          ),
        ],
      );
      final stock = await (db.select(
        db.stockLevels,
      )..where((s) => s.id.equals('sl-milk'))).getSingle();
      expect(stock.currentQuantityValue, BigInt.from(16000));
      expect(stock.quantityScale, 1000);
      final movement = await (db.select(
        db.stockMovements,
      )..where((m) => m.referenceId.equals('mixed'))).getSingle();
      expect(movement.quantityValue, BigInt.from(6000));
      expect(movement.quantityScale, 1000);
    });

    test('purchase return exceeding stock rolls back', () async {
      await expectLater(
        returnRepo.processPurchaseReturn(
          returnRecord: ReturnRecord(
            id: 'excess',
            merchantId: merchantId,
            branchId: branchId,
            returnNumber: 'EXCESS',
            returnType: ReturnType.purchaseReturn,
            subtotal: const Money(0),
            totalAmount: const Money(0),
            refundMethod: RefundMethod.exchange,
            createdAt: DateTime.now(),
          ),
          items: [
            ReturnItemRecord(
              id: 'excess-item',
              returnId: 'excess',
              productId: 'prod-milk',
              productName: 'Milk',
              quantity: const Quantity(11),
              unitCost: const Money(0),
              unitPrice: const Money(0),
              totalAmount: const Money(0),
              condition: ReturnCondition.resaleable,
            ),
          ],
        ),
        throwsA(isA<StateError>()),
      );
      expect(
        await (db.select(
          db.returns,
        )..where((r) => r.id.equals('excess'))).get(),
        isEmpty,
      );
      final stock = await (db.select(
        db.stockLevels,
      )..where((s) => s.id.equals('sl-milk'))).getSingle();
      expect(stock.currentQuantityValue, BigInt.from(10000));
    });

    test('cancelling an untracked sale does not change stock', () async {
      await (db.update(db.products)..where((p) => p.id.equals('prod-milk')))
          .write(const ProductsCompanion(trackStock: Value(false)));
      await saleRepo.checkoutSale(
        sale: SaleInvoice(
          id: 'untracked',
          merchantId: merchantId,
          branchId: branchId,
          invoiceNumber: 'UNTRACKED',
          customerId: 'cust-1',
          subtotal: const Money(0),
          discountAmount: const Money(0),
          taxAmount: const Money(0),
          totalAmount: const Money(0),
          paidAmount: const Money(0),
          remainingAmount: const Money(0),
          paymentStatus: PaymentStatus.paid,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
        items: [
          SaleItem(
            id: 'untracked-item',
            saleId: 'untracked',
            productId: 'prod-milk',
            productName: 'Milk',
            unitId: 'u-piece',
            unitName: 'Piece',
            quantity: const Quantity(2),
            unitPrice: const Money(0),
            totalPrice: const Money(0),
            createdAt: DateTime.now(),
          ),
        ],
        payments: [],
      );
      await returnRepo.cancelSaleInvoice(
        saleId: 'untracked',
        merchantId: merchantId,
        branchId: branchId,
        reason: 'cancel',
      );
      final stock = await (db.select(
        db.stockLevels,
      )..where((s) => s.id.equals('sl-milk'))).getSingle();
      expect(stock.currentQuantityValue, BigInt.from(10000));
      expect(
        await (db.select(
          db.stockMovements,
        )..where((m) => m.referenceId.equals('untracked'))).get(),
        isEmpty,
      );
    });

    test('purchase cancellation reverses historic untracked movement using its scale', () async {
      await (db.update(db.products)..where((p) => p.id.equals('prod-milk')))
          .write(const ProductsCompanion(trackStock: Value(false)));
      await db
          .into(db.purchases)
          .insert(
            PurchasesCompanion.insert(
              id: 'historic-purchase',
              merchantId: merchantId,
              branchId: branchId,
              invoiceNumber: 'HISTORIC',
              supplierId: 'supp-1',
              subtotal: 0,
              totalAmount: 0,
            ),
          );
      await db
          .into(db.stockMovements)
          .insert(
            StockMovementsCompanion.insert(
              id: 'historic-movement',
              merchantId: merchantId,
              branchId: branchId,
              productId: 'prod-milk',
              movementType: 'purchase',
              quantityValue: BigInt.from(2),
              quantityScale: 1,
              costPrice: 0,
              referenceType: const Value('purchase'),
              referenceId: const Value('historic-purchase'),
            ),
          );
      await returnRepo.cancelPurchaseInvoice(
        purchaseId: 'historic-purchase',
        merchantId: merchantId,
        branchId: branchId,
        reason: 'cancel',
      );
      final stock = await (db.select(
        db.stockLevels,
      )..where((s) => s.id.equals('sl-milk'))).getSingle();
      expect(stock.currentQuantityValue, BigInt.from(8000));
      final movement =
          await (db.select(db.stockMovements)
                ..where((m) => m.referenceType.equals('purchase_cancellation')))
              .getSingle();
      expect(movement.quantityValue, BigInt.from(-2000));
      expect(movement.quantityScale, 1000);
    });

    test('processSaleReturn with resaleable item restores stock and refunds cash', () async {
      final returnId = await returnRepo.processSaleReturn(
        returnRecord: ReturnRecord(
          id: 'ret-001',
          merchantId: merchantId,
          branchId: branchId,
          returnNumber: 'RET-0001',
          returnType: ReturnType.saleReturn,
          partyId: 'cust-1',
          partyName: 'عميل آجل',
          subtotal: const Money(8000), // 2 * 40 = 80 EGP
          totalAmount: const Money(8000),
          refundMethod: RefundMethod.cash,
          moneyAccountId: 'acc-drawer',
          condition: ReturnCondition.resaleable,
          createdAt: DateTime.now(),
        ),
        items: [
          ReturnItemRecord(
            id: 'ri-1',
            returnId: 'ret-001',
            productId: 'prod-milk',
            productName: 'لبن جهينة 1 لتر',
            quantity: const Quantity(2000, scale: 1000), // 2 units
            unitCost: const Money(3200),
            unitPrice: const Money(4000),
            totalAmount: const Money(8000),
            condition: ReturnCondition.resaleable,
          ),
        ],
      );

      expect(returnId, 'ret-001');

      // 1. Check stock restored: 10 + 2 = 12 units (12000)
      final stock = await (db.select(db.stockLevels)..where((s) => s.productId.equals('prod-milk'))).getSingle();
      expect(stock.currentQuantityValue, BigInt.from(12000));

      // 2. Check cash drawer reduced: 1000.00 - 80.00 = 920.00 EGP (92000)
      final drawer = await (db.select(db.moneyAccounts)..where((a) => a.id.equals('acc-drawer'))).getSingle();
      expect(drawer.currentBalance, 92000);

      // 3. Check stock movement created with type 'return'
      final movements = await (db.select(db.stockMovements)..where((m) => m.referenceId.equals('ret-001'))).get();
      expect(movements.length, 1);
      expect(movements.first.movementType, 'return');
      expect(movements.first.quantityValue, BigInt.from(2000));
    });

    test('processSaleReturn with damaged item does NOT increase salable stock', () async {
      await returnRepo.processSaleReturn(
        returnRecord: ReturnRecord(
          id: 'ret-damaged',
          merchantId: merchantId,
          branchId: branchId,
          returnNumber: 'RET-0002',
          returnType: ReturnType.saleReturn,
          subtotal: const Money(4000),
          totalAmount: const Money(4000),
          refundMethod: RefundMethod.cash,
          moneyAccountId: 'acc-drawer',
          condition: ReturnCondition.damaged,
          createdAt: DateTime.now(),
        ),
        items: [
          ReturnItemRecord(
            id: 'ri-dmg',
            returnId: 'ret-damaged',
            productId: 'prod-milk',
            productName: 'لبن جهينة 1 لتر',
            quantity: const Quantity(1000, scale: 1000),
            unitCost: const Money(3200),
            unitPrice: const Money(4000),
            totalAmount: const Money(4000),
            condition: ReturnCondition.damaged,
          ),
        ],
      );

      // Stock remains unchanged at 10 units (10000)
      final stock = await (db.select(db.stockLevels)..where((s) => s.productId.equals('prod-milk'))).getSingle();
      expect(stock.currentQuantityValue, BigInt.from(10000));

      // Damaged movement is logged
      final movements = await (db.select(db.stockMovements)..where((m) => m.referenceId.equals('ret-damaged'))).get();
      expect(movements.length, 1);
      expect(movements.first.movementType, 'damaged');
    });

    test('processPurchaseReturn deducts stock and decreases supplier payable debt', () async {
      await returnRepo.processPurchaseReturn(
        returnRecord: ReturnRecord(
          id: 'ret-pur-1',
          merchantId: merchantId,
          branchId: branchId,
          returnNumber: 'RET-0003',
          returnType: ReturnType.purchaseReturn,
          partyId: 'supp-1',
          partyName: 'مورد الألبان',
          subtotal: const Money(6400), // 2 * 32 = 64 EGP
          totalAmount: const Money(6400),
          refundMethod: RefundMethod.customerBalance, // deduct from supplier balance
          createdAt: DateTime.now(),
        ),
        items: [
          ReturnItemRecord(
            id: 'ri-pur',
            returnId: 'ret-pur-1',
            productId: 'prod-milk',
            productName: 'لبن جهينة 1 لتر',
            quantity: const Quantity(2000, scale: 1000),
            unitCost: const Money(3200),
            unitPrice: const Money(3200),
            totalAmount: const Money(6400),
            condition: ReturnCondition.resaleable,
          ),
        ],
      );

      // 1. Stock deducted: 10 - 2 = 8 units (8000)
      final stock = await (db.select(db.stockLevels)..where((s) => s.productId.equals('prod-milk'))).getSingle();
      expect(stock.currentQuantityValue, BigInt.from(8000));

      // 2. Supplier balance reduced: 2000.00 - 64.00 = 1,936.00 EGP (193600)
      final supp = await (db.select(db.suppliers)..where((s) => s.id.equals('supp-1'))).getSingle();
      expect(supp.currentBalance, 193600);
    });

    test('cancelSaleInvoice sets status to cancelled and reverses inventory and payments', () async {
      // 1. Checkout a sale
      final saleId = await saleRepo.checkoutSale(
        sale: SaleInvoice(
          id: 'sale-to-cancel',
          merchantId: merchantId,
          branchId: branchId,
          invoiceNumber: 'INV-0099',
          customerId: 'cust-1',
          subtotal: const Money(8000),
          discountAmount: const Money(0),
          taxAmount: const Money(0),
          totalAmount: const Money(8000),
          paidAmount: const Money(5000),
          remainingAmount: const Money(3000),
          paymentStatus: PaymentStatus.partiallyPaid,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
        items: [
          SaleItem(
            id: 'si-cancel',
            saleId: 'sale-to-cancel',
            productId: 'prod-milk',
            productName: 'لبن جهينة 1 لتر',
            unitId: 'u-piece',
            unitName: 'قطعة',
            quantity: const Quantity(2000, scale: 1000), // sold 2 units
            unitPrice: const Money(4000),
            totalPrice: const Money(8000),
            createdAt: DateTime.now(),
          ),
        ],
        payments: [
          SalePayment(
            id: 'pay-cancel',
            merchantId: merchantId,
            branchId: branchId,
            saleId: 'sale-to-cancel',
            moneyAccountId: 'acc-drawer',
            amount: const Money(5000),
            paymentMethod: PaymentMethod.cash,
            createdAt: DateTime.now(),
          ),
        ],
      );

      // Current stock before cancellation: 10 - 2 = 8 units (8000)
      var stock = await (db.select(db.stockLevels)..where((s) => s.productId.equals('prod-milk'))).getSingle();
      expect(stock.currentQuantityValue, BigInt.from(8000));

      // 2. Cancel the sale
      await returnRepo.cancelSaleInvoice(
        saleId: saleId,
        merchantId: merchantId,
        branchId: branchId,
        reason: 'العميل تراجع عن الشراء قبل مغادرة المحل',
      );

      // 3. Verify status updated
      final cancelledSale = await (db.select(db.sales)..where((s) => s.id.equals(saleId))).getSingle();
      expect(cancelledSale.status, 'cancelled');
      expect(cancelledSale.cancellationReason, 'العميل تراجع عن الشراء قبل مغادرة المحل');
      expect(cancelledSale.cancelledAt, isNotNull);

      // 4. Verify stock returned: 8 + 2 = 10 units (10000)
      stock = await (db.select(db.stockLevels)..where((s) => s.productId.equals('prod-milk'))).getSingle();
      expect(stock.currentQuantityValue, BigInt.from(10000));

      // 5. Verify payment reversed from drawer: drawer had (100000 + 5000) = 105000; after reverse => 100000
      final drawer = await (db.select(db.moneyAccounts)..where((a) => a.id.equals('acc-drawer'))).getSingle();
      expect(drawer.currentBalance, 100000);

      // 6. Verify customer debt reversed: was 50000 + 3000 = 53000; after reverse => 50000
      final cust = await (db.select(db.customers)..where((c) => c.id.equals('cust-1'))).getSingle();
      expect(cust.currentBalance, 50000);
    });

    test('a cheaper replacement pays the walk-in the net difference once', () async {
      await (db.update(db.customers)..where((row) => row.id.equals('cust-1')))
          .write(const CustomersCompanion(isWalkIn: Value(true), currentBalance: Value(0)));
      final date = DateTime(2026, 11, 21);
      Future<String> execute(String accountId) => returnRepo.processExchange(
        returnRecord: ReturnRecord(
          id: 'refund-exchange', merchantId: merchantId, branchId: branchId,
          returnNumber: '', returnType: ReturnType.saleReturn,
          subtotal: const Money(5000), totalAmount: const Money(5000),
          refundMethod: RefundMethod.exchange, moneyAccountId: accountId, createdAt: date,
        ),
        returnItems: const [ReturnItemRecord(
          id: 'exchange-return-line', returnId: 'refund-exchange', productId: 'prod-milk',
          productName: 'Milk', quantity: Quantity(1), unitCost: Money(3200),
          unitPrice: Money(5000), totalAmount: Money(5000),
        )],
        newSale: SaleInvoice(
          id: 'replacement', merchantId: merchantId, branchId: branchId,
          invoiceNumber: 'INV-0300', customerId: 'cust-1', subtotal: const Money(3000),
          discountAmount: const Money(0), taxAmount: const Money(0),
          totalAmount: const Money(3000), paidAmount: const Money(3000),
          remainingAmount: const Money(0), paymentStatus: PaymentStatus.paid,
          createdAt: date, updatedAt: date,
        ),
        newItems: [SaleItem(
          id: 'replacement-line', saleId: 'replacement', productId: 'prod-milk',
          productName: 'Milk', unitId: 'u-piece', unitName: 'Piece', quantity: const Quantity(1),
          unitPrice: const Money(3000), totalPrice: const Money(3000), createdAt: date,
        )],
        payments: const [],
      );
      await expectLater(execute('missing-account'), throwsStateError);
      expect(await db.select(db.returns).get(), isEmpty);
      expect(await db.select(db.sales).get(), isEmpty);
      expect(await db.select(db.stockMovements).get(), isEmpty);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
      await execute('acc-drawer');
      expect((await db.select(db.moneyAccounts).getSingle()).currentBalance, 98000);
      expect(await db.select(db.payments).get(), isEmpty);
      final movements = (await db.select(db.moneyAccountMovements).get())
          .where((row) => row.kind != 'legacy_checkpoint').toList();
      expect(movements.map((row) => row.signedAmount), [-2000]);
    });

    test('a walk-in exchange links both documents and accepts the net cash difference', () async {
      await (db.update(db.customers)..where((row) => row.id.equals('cust-1')))
          .write(const CustomersCompanion(isWalkIn: Value(true), currentBalance: Value(0)));
      await db.into(db.products).insert(
            ProductsCompanion.insert(
              id: 'prod-juice',
              merchantId: merchantId,
              branchId: const Value(branchId),
              name: 'عصير راني خوخ',
              baseUnitId: 'u-piece',
              defaultSellingPrice: 5000, // 50.00 EGP
              purchaseCost: 3500,
            ),
          );

      await db.into(db.stockLevels).insert(
            StockLevelsCompanion.insert(
              id: 'sl-juice',
              merchantId: merchantId,
              productId: 'prod-juice',
              branchId: branchId,
              currentQuantityValue: BigInt.from(10000),
              quantityScale: const Value(1000),            ),
          );

      // Customer returns 1 Milk (40 EGP) and takes 1 Juice (50 EGP). Net difference to pay: +10 EGP (1000)
      final newSaleId = await returnRepo.processExchange(
        returnRecord: ReturnRecord(
          id: 'ret-ex',
          merchantId: merchantId,
          branchId: branchId,
          returnNumber: 'RET-0005',
          returnType: ReturnType.saleReturn,
          subtotal: const Money(4000),
          totalAmount: const Money(4000),
          refundMethod: RefundMethod.exchange,
          createdAt: DateTime.now(),
        ),
        returnItems: [
          ReturnItemRecord(
            id: 'ri-ex',
            returnId: 'ret-ex',
            productId: 'prod-milk',
            productName: 'لبن جهينة 1 لتر',
            quantity: const Quantity(1000, scale: 1000),
            unitCost: const Money(3200),
            unitPrice: const Money(4000),
            totalAmount: const Money(4000),
            condition: ReturnCondition.resaleable,
          ),
        ],
        newSale: SaleInvoice(
          id: 'sale-ex',
          merchantId: merchantId,
          branchId: branchId,
          invoiceNumber: 'INV-0200',
          customerId: 'cust-1',
          subtotal: const Money(5000),
          discountAmount: const Money(0),
          taxAmount: const Money(0),
          totalAmount: const Money(5000),
          paidAmount: const Money(1000), // customer pays 10 EGP cash difference
          remainingAmount: const Money(0),
          paymentStatus: PaymentStatus.paid,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
        newItems: [
          SaleItem(
            id: 'si-juice',
            saleId: 'sale-ex',
            productId: 'prod-juice',
            productName: 'عصير راني خوخ',
            unitId: 'u-piece',
            unitName: 'قطعة',
            quantity: const Quantity(1000, scale: 1000),
            unitPrice: const Money(5000),
            totalPrice: const Money(5000),
            createdAt: DateTime.now(),
          ),
        ],
        payments: [
          SalePayment(
            id: 'pay-ex',
            merchantId: merchantId,
            branchId: branchId,
            saleId: 'sale-ex',
            moneyAccountId: 'acc-drawer',
            amount: const Money(1000),
            paymentMethod: PaymentMethod.cash,
            createdAt: DateTime.now(),
          ),
        ],
      );

      expect(newSaleId, 'sale-ex');
      expect((await saleRepo.getSaleById(newSaleId))!.paidAmount, const Money(5000));

      // 1. Returned milk stock increased: 10 + 1 = 11 units (11000)
      final milkStock = await (db.select(db.stockLevels)..where((s) => s.productId.equals('prod-milk'))).getSingle();
      expect(milkStock.currentQuantityValue, BigInt.from(11000));

      // 2. Purchased juice stock decreased: 10 - 1 = 9 units (9000)
      final juiceStock = await (db.select(db.stockLevels)..where((s) => s.productId.equals('prod-juice'))).getSingle();
      expect(juiceStock.currentQuantityValue, BigInt.from(9000));

      // 3. Cash drawer increased by 10 EGP difference: 100000 + 1000 = 101000
      final drawer = await (db.select(db.moneyAccounts)..where((a) => a.id.equals('acc-drawer'))).getSingle();
      expect(drawer.currentBalance, 101000);
    });
  });
}
