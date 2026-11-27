import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/parties/data/repositories/party_repository_impl.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/products/data/repositories/product_repository_impl.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/sales/data/repositories/sale_repository_impl.dart';
import '../../support/fixture_checkout_authorization.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_payment.dart';
import 'package:mini_business_os/features/sales/domain/repositories/sale_repository.dart';
import 'package:mini_business_os/features/sales/presentation/cubit/pos_cubit.dart';
import 'package:mini_business_os/features/sales/presentation/cubit/pos_state.dart';

class DelayedCatalogRepository extends ProductRepositoryImpl {
  DelayedCatalogRepository(super.db);
  final started = Completer<void>();
  final release = Completer<void>();
  final scanStarted = Completer<void>();
  final scanRelease = Completer<void>();

  @override
  Future<ProductScanMatch?> findScanMatch(
    String code, {
    required String merchantId,
    required String branchId,
  }) async {
    scanStarted.complete();
    await scanRelease.future;
    return super.findScanMatch(
      code,
      merchantId: merchantId,
      branchId: branchId,
    );
  }

  @override
  Future<ProductCatalogPage> getCatalogPage({
    required String merchantId,
    required String branchId,
    String? afterId,
    String? categoryId,
    String query = '',
    int limit = 50,
  }) async {
    if (query == 'قديم') {
      started.complete();
      await release.future;
    }
    return super.getCatalogPage(
      merchantId: merchantId,
      branchId: branchId,
      afterId: afterId,
      categoryId: categoryId,
      query: query,
      limit: limit,
    );
  }
}

void main() {
  late AppDatabase db;
  late SaleRepository saleRepo;
  late ProductRepository productRepo;
  late PartyRepository partyRepo;
  late PosCubit cubit;

  const merchantId = 'm-pos-1';
  const branchId = 'b-pos-1';

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    saleRepo = SaleRepositoryImpl(db, FixtureCheckoutAuthorization(db));
    productRepo = ProductRepositoryImpl(db);
    partyRepo = PartyRepositoryImpl(db);

    cubit = PosCubit(
      saleRepository: saleRepo,
      productRepository: productRepo,
      partyRepository: partyRepo,
    );

    // Setup base merchant & branch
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

    // Setup unit
    await db.into(db.units).insert(
          UnitsCompanion.insert(
            id: 'u-piece',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'قطعة',
            symbol: 'قطعة',
            scale: const Value(1),
          ),
        );

    // Setup products
    await db.into(db.products).insert(
          ProductsCompanion.insert(
            id: 'p-1',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'متر كريب حرير',
            baseUnitId: 'u-piece',
            barcode: const Value('62210001'),
            sku: const Value('CR-001'),
            defaultSellingPrice: 8000, // 80.00 EGP
            purchaseCost: 5000,
          ),
        );

    await db.into(db.products).insert(
          ProductsCompanion.insert(
            id: 'p-2',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'شريط ستان فاخر',
            baseUnitId: 'u-piece',
            barcode: const Value('62210002'),
            defaultSellingPrice: 2500, // 25.00 EGP
            purchaseCost: 1500,
          ),
        );

    for (final productId in ['p-1', 'p-2']) {
      await db.into(db.stockLevels).insert(StockLevelsCompanion.insert(
        id: 'stock-$productId',
        merchantId: merchantId,
        branchId: branchId,
        productId: productId,
        currentQuantityValue: BigInt.from(20),
        quantityScale: const Value(1),
      ));
    }

    // Setup customer
    await db.into(db.customers).insert(
          CustomersCompanion.insert(
            id: 'c-1',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'مشغل الأمانة',
            creditLimit: const Value(500000),
            currentBalance: const Value(0),
          ),
        );

    // Setup money accounts
    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: 'acc-drawer',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'درج الكاشير',
            type: 'cash',
            isDefault: const Value(true),
            currentBalance: const Value(50000), // 500.00 EGP
          ),
        );

    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: 'acc-instapay',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'إنستاباي فوري',
            type: 'bank',
            currentBalance: const Value(100000),
          ),
        );
  });

  tearDown(() async {
    await cubit.close();
    await db.close();
  });

  group('PosCubit Unit & Workflow Tests', () {
    test('pages catalog and scans products beyond the first page', () async {
      for (var i = 0; i < 120; i++) {
        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                id: 'page-${i.toString().padLeft(3, '0')}',
                merchantId: merchantId,
                branchId: const Value(branchId),
                name: 'صنف $i',
                baseUnitId: 'u-piece',
                barcode: Value('page-code-$i'),
                defaultSellingPrice: 100,
                purchaseCost: 50,
              ),
            );
      }
      await cubit.init(merchantId: merchantId, branchId: branchId);
      expect(cubit.state.products.length, lessThan(122));
      expect(cubit.state.hasMoreProducts, isTrue);
      expect(await cubit.scanBarcode('page-code-119'), isTrue);
      expect(cubit.state.cart.items.single.product.id, 'page-119');
      await cubit.search('صنف 119');
      expect(cubit.state.filteredProducts.single.id, 'page-119');
      await cubit.search('');
      while (cubit.state.hasMoreProducts) {
        await cubit.loadMoreProducts();
      }
      expect(cubit.state.products.length, 122);
    });

    test(
      'keeps the latest search when an earlier request finishes late',
      () async {
        final delayed = DelayedCatalogRepository(db);
        final pos = PosCubit(
          saleRepository: saleRepo,
          productRepository: delayed,
          partyRepository: partyRepo,
        );
        addTearDown(pos.close);
        await pos.init(merchantId: merchantId, branchId: branchId);
        final old = pos.search('قديم');
        await delayed.started.future;
        await pos.search('ستان');
        delayed.release.complete();
        await old;
        expect(pos.state.searchQuery, 'ستان');
        expect(pos.state.products.single.id, 'p-2');
      },
    );

    test('search does not cancel an in-progress scan', () async {
      final delayed = DelayedCatalogRepository(db);
      final pos = PosCubit(
        saleRepository: saleRepo,
        productRepository: delayed,
        partyRepository: partyRepo,
      );
      addTearDown(pos.close);
      await pos.init(merchantId: merchantId, branchId: branchId);
      final scan = pos.scanBarcode('62210002');
      await delayed.scanStarted.future;
      await pos.search('متر');
      delayed.scanRelease.complete();
      expect(await scan, isTrue);
      expect(pos.state.cart.items.single.product.id, 'p-2');
    });

    test(
      'treats search wildcards literally and rejects ambiguous scans',
      () async {
        await db
            .into(db.products)
            .insert(
              ProductsCompanion.insert(
                id: 'p-extra',
                merchantId: merchantId,
                branchId: const Value(branchId),
                name: 'خصم 50% خاص',
                sku: const Value('CR-001'),
                baseUnitId: 'u-piece',
                defaultSellingPrice: 100,
                purchaseCost: 50,
              ),
            );
        await cubit.init(merchantId: merchantId, branchId: branchId);
        await cubit.search('%');
        expect(cubit.state.products.map((p) => p.id), ['p-extra']);
        expect(await cubit.scanBarcode('CR-001'), isFalse);
        expect(cubit.state.cart.items, isEmpty);
      },
    );

    test('filters categories and stays within the selected branch', () async {
      await db.into(db.categories).insert(CategoriesCompanion.insert(
        id: 'cat-1', merchantId: merchantId, branchId: const Value(branchId), name: 'أقمشة',
      ));
      await (db.update(db.products)..where((p) => p.id.equals('p-1')))
          .write(const ProductsCompanion(categoryId: Value('cat-1')));
      await db.into(db.branches).insert(BranchesCompanion.insert(
        id: 'other-branch', branchCode: 'B-02', merchantId: merchantId, name: 'آخر',
      ));
      await db.into(db.units).insert(UnitsCompanion.insert(
        id: 'other-unit', merchantId: merchantId, branchId: const Value('other-branch'), name: 'قطعة', symbol: 'ق',
      ));
      await db.into(db.products).insert(ProductsCompanion.insert(
        id: 'other-product', merchantId: merchantId, branchId: const Value('other-branch'),
        name: 'متر آخر', barcode: const Value('other-code'), baseUnitId: 'other-unit', defaultSellingPrice: 100, purchaseCost: 50,
      ));
      await cubit.init(merchantId: merchantId, branchId: branchId);
      await cubit.selectCategory('cat-1');
      expect(cubit.state.filteredProducts.map((p) => p.id), ['p-1']);
      await cubit.search('متر');
      expect(cubit.state.filteredProducts.map((p) => p.id), ['p-1']);
      expect(await cubit.scanBarcode('other-code'), isFalse);
    });

    test('initializes and resets to the branch walk-in customer', () async {
      await cubit.init(merchantId: merchantId, branchId: branchId);
      final walkIn = cubit.state.customers.singleWhere((c) => c.isWalkIn);
      expect(walkIn.branchId, branchId);
      expect(cubit.state.cart.customerId, walkIn.id);
      cubit.clearCart();
      expect(cubit.state.cart.customerId, walkIn.id);
    });

    test('init loads catalog, customers, and default cash drawer', () async {
      await cubit.init(merchantId: merchantId, branchId: branchId);

      expect(cubit.state.status, PosStatus.ready);
      expect(cubit.state.products.length, 2);
      expect(cubit.state.customers.where((c) => !c.isWalkIn), hasLength(1));
      expect(cubit.state.customers.where((c) => c.isWalkIn), hasLength(1));
      expect(cubit.state.defaultCashDrawer, isNotNull);
      expect(cubit.state.defaultCashDrawer!.id, 'acc-drawer');
      expect(cubit.state.cart.isEmpty, true);
    });

    test('cart operations: add, increment, discount, remove, clear', () async {
      await cubit.init(merchantId: merchantId, branchId: branchId);

      final product = cubit.state.products.first; // 80.00 EGP
      cubit.addToCart(product);

      expect(cubit.state.cart.items.length, 1);
      expect(cubit.state.cart.total, const Money(8000));

      // Add same product again (increments quantity to 2)
      cubit.addToCart(product);
      expect(cubit.state.cart.items.first.quantity.rawValue, 2);
      expect(cubit.state.cart.total, const Money(16000));

      // Apply line discount of 10.00 EGP
      final itemId = cubit.state.cart.items.first.id;
      cubit.updateItemDiscount(itemId, const Money(1000));
      expect(cubit.state.cart.total, const Money(15000));

      // Apply overall invoice discount of 20.00 EGP
      cubit.applyInvoiceDiscount(const Money(2000));
      expect(cubit.state.cart.total, const Money(13000));

      // Clear cart
      cubit.clearCart();
      expect(cubit.state.cart.isEmpty, true);
      expect(cubit.state.cart.total, Money.zero());
    });

    test('scanBarcode adds item instantly by barcode', () async {
      await cubit.init(merchantId: merchantId, branchId: branchId);

      final found = await cubit.scanBarcode('62210002');
      expect(found, true);
      expect(cubit.state.cart.items.length, 1);
      expect(cubit.state.cart.items.first.product.name, 'شريط ستان فاخر');

      // Non-existent barcode returns false or handles gracefully
      final notFound = await cubit.scanBarcode('99999999');
      expect(notFound, false);
    });

    test('scans the local packaging barcode with its price and conversion', () async {
      const otherBranch = 'other-branch';
      const code = '62210012';
      await db.into(db.branches).insert(BranchesCompanion.insert(
        id: otherBranch, merchantId: merchantId, branchCode: 'OTHER', name: 'Other branch',
      ));
      await db.into(db.units).insert(UnitsCompanion.insert(
        id: 'local-box', merchantId: merchantId, branchId: const Value(branchId), name: 'Box', symbol: 'bx',
      ));
      await db.into(db.units).insert(UnitsCompanion.insert(
        id: 'remote-unit', merchantId: merchantId, branchId: const Value(otherBranch), name: 'Unit', symbol: 'ea',
      ));
      await db.into(db.products).insert(ProductsCompanion.insert(
        id: 'remote-product', merchantId: merchantId, branchId: const Value(otherBranch),
        name: 'Remote product', baseUnitId: 'remote-unit', barcode: const Value(code),
        defaultSellingPrice: 1000, purchaseCost: 500,
      ));
      await db.into(db.productUnits).insert(ProductUnitsCompanion.insert(
        id: 'pack', productId: 'p-2', unitId: 'local-box', conversionFactor: 12,
        barcode: const Value(code), sellingPrice: const Value(25000),
      ));
      await cubit.init(merchantId: merchantId, branchId: branchId);

      expect(await cubit.scanBarcode(code), isTrue);
      final item = cubit.state.cart.items.single;
      expect(item.product.id, 'p-2');
      expect(item.unit.id, 'local-box');
      expect(item.totalBaseQuantity, const Quantity(12));
      expect(item.unitPrice, const Money(25000));
    });

    test('checkoutCash completes sale, calculates change, and updates drawer', () async {
      await cubit.init(merchantId: merchantId, branchId: branchId);

      // Add item (80.00 EGP)
      cubit.addToCart(cubit.state.products.first);

      // Tender 100.00 EGP (10000 minor units) for 80.00 EGP sale
      await cubit.checkoutCash(
        tenderedAmount: const Money(10000),
        merchantId: merchantId,
        branchId: branchId,
      );

      expect(cubit.state.status, PosStatus.checkoutSuccess);
      expect(cubit.state.lastChangeGiven, const Money(2000)); // 20.00 EGP change
      expect(cubit.state.cart.isEmpty, true);

      // Verify cash drawer increased by 80.00 EGP (500 + 80 = 580.00 EGP = 58000)
      final drawer = await (db.select(db.moneyAccounts)..where((m) => m.id.equals('acc-drawer'))).getSingle();
      expect(drawer.currentBalance, 58000);
    });

    test('checkoutCredit blocks general cash customer and succeeds for registered customer', () async {
      await cubit.init(merchantId: merchantId, branchId: branchId);
      cubit.addToCart(cubit.state.products.first);

      // 1. Attempt credit with general cash customer -> blocked
      await cubit.checkoutCredit(merchantId: merchantId, branchId: branchId);
      expect(cubit.state.errorMessage, isNotNull);
      expect(cubit.state.errorMessage!.contains('لا يمكن البيع بالآجل للعميل النقدي العام'), true);

      // 2. Select registered customer
      cubit.selectCustomer(cubit.state.customers.firstWhere((c) => !c.isWalkIn));
      expect(cubit.state.cart.customerId, 'c-1');

      // Attempt credit with registered customer -> succeeds
      await cubit.checkoutCredit(merchantId: merchantId, branchId: branchId);
      expect(cubit.state.status, PosStatus.checkoutSuccess);

      // Customer balance increased by 80.00 EGP
      final customer = await (db.select(db.customers)..where((c) => c.id.equals('c-1'))).getSingle();
      expect(customer.currentBalance, 8000);
    });

    test('checkoutSplit handles multi-payment (Cash + InstaPay)', () async {
      await cubit.init(merchantId: merchantId, branchId: branchId);
      cubit.addToCart(cubit.state.products.first); // 80.00 EGP

      final payments = [
        SalePayment(
          id: 'pay-pos-1',
          merchantId: merchantId,
          branchId: branchId,
          saleId: '',
          moneyAccountId: 'acc-drawer',
          amount: const Money(3000), // 30.00 EGP cash
          paymentMethod: PaymentMethod.cash,
          createdAt: DateTime.now(),
        ),
        SalePayment(
          id: 'pay-pos-2',
          merchantId: merchantId,
          branchId: branchId,
          saleId: '',
          moneyAccountId: 'acc-instapay',
          amount: const Money(5000), // 50.00 EGP InstaPay
          paymentMethod: PaymentMethod.instapay,
          createdAt: DateTime.now(),
        ),
      ];

      await cubit.checkoutSplit(
        payments: payments,
        merchantId: merchantId,
        branchId: branchId,
      );

      expect(cubit.state.status, PosStatus.checkoutSuccess);

      // Verify both accounts updated
      final drawer = await (db.select(db.moneyAccounts)..where((m) => m.id.equals('acc-drawer'))).getSingle();
      expect(drawer.currentBalance, 53000); // 500 + 30 = 530 EGP

      final instapay = await (db.select(db.moneyAccounts)..where((m) => m.id.equals('acc-instapay'))).getSingle();
      expect(instapay.currentBalance, 105000); // 1000 + 50 = 1050 EGP
    });
  });
}
