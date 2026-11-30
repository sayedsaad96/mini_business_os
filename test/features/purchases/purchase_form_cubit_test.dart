import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/parties/data/repositories/party_repository_impl.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/products/data/repositories/product_repository_impl.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/purchases/data/repositories/purchase_repository_impl.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_invoice.dart';
import 'package:mini_business_os/features/purchases/domain/repositories/purchase_repository.dart';
import 'package:mini_business_os/features/purchases/presentation/cubit/purchase_form_cubit.dart';
import 'package:mini_business_os/features/purchases/presentation/cubit/purchase_form_state.dart';

void main() {
  late AppDatabase db;
  late PurchaseRepository purchaseRepo;
  late ProductRepository productRepo;
  late PartyRepository partyRepo;
  late PurchaseFormCubit cubit;

  const merchantId = 'm-pfc-1';
  const branchId = 'b-pfc-1';

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    purchaseRepo = PurchaseRepositoryImpl.forTesting(db);
    productRepo = ProductRepositoryImpl(db);
    partyRepo = PartyRepositoryImpl(db);

    cubit = PurchaseFormCubit(
      purchaseRepository: purchaseRepo,
      productRepository: productRepo,
      partyRepository: partyRepo,
    );

    // Setup base merchant & branch
    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(
            id: merchantId,
            merchantCode: 'M-001',
            businessName: 'سوبرماركت الهنا',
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

    // Setup unit
    await db.into(db.units).insert(
          UnitsCompanion.insert(
            id: 'u-piece',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'قطعة',
            symbol: 'ق',
            scale: const Value(1),
          ),
        );

    // Setup product
    await db.into(db.products).insert(
          ProductsCompanion.insert(
            id: 'p-sugar',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'سكر أبيض 1 كجم',
            baseUnitId: 'u-piece',
            barcode: const Value('6221111'),
            sku: const Value('SUG-1'),
            defaultSellingPrice: 3500, // 35.00 EGP
            purchaseCost: 2800, // 28.00 EGP
          ),
        );

    // Setup supplier
    await db.into(db.suppliers).insert(
          SuppliersCompanion.insert(
            id: 's-delta',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'شركة الدلتا للسكر',
            phone: const Value('01234567890'),
            openingBalance: const Value(0),
            currentBalance: const Value(0),
          ),
        );

    // Setup money account
    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: 'acc-drawer',
            merchantId: merchantId,
            branchId: const Value(branchId),
            name: 'درج الكاشير',
            type: 'cash',
            currentBalance: const Value(500000), // 5,000.00 EGP
            isDefault: const Value(true),
          ),
        );
  });

  tearDown(() async {
    await cubit.close();
    await db.close();
  });

  group('PurchaseFormCubit Tests', () {
    test('init loads products, suppliers, and money accounts', () async {
      await cubit.init(merchantId: merchantId, branchId: branchId);

      expect(cubit.state.status, equals(PurchaseFormStatus.ready));
      expect(cubit.state.products.length, equals(1));
      expect(cubit.state.suppliers.length, equals(1));
      expect(cubit.state.moneyAccounts.length, equals(1));
      expect(cubit.state.selectedMoneyAccount, isNotNull);
      expect(cubit.state.selectedMoneyAccount!.id, equals('acc-drawer'));
    });

    test('addItem, update quantity, update cost, and remove item', () async {
      await cubit.init(merchantId: merchantId, branchId: branchId);
      final product = cubit.state.products.first;

      // Add item (default qty 1 @ 28.00 EGP)
      cubit.addItem(product);
      expect(cubit.state.cart.items.length, equals(1));
      expect(cubit.state.cart.total.minorUnits, equals(2800));

      final itemId = cubit.state.cart.items.first.id;

      // Update quantity to 10
      cubit.updateItemQuantity(itemId, Quantity.integer(10));
      expect(cubit.state.cart.total.minorUnits, equals(28000)); // 280.00 EGP

      // Update cost to 30.00 EGP
      cubit.updateItemCost(itemId, const Money(3000));
      expect(cubit.state.cart.total.minorUnits, equals(30000)); // 300.00 EGP

      // Remove item
      cubit.removeItem(itemId);
      expect(cubit.state.cart.isEmpty, isTrue);
    });

    test('payment modes calculate effectivePaidAmount and remainingAmount correctly', () async {
      await cubit.init(merchantId: merchantId, branchId: branchId);
      final product = cubit.state.products.first;
      cubit.addItem(product, quantity: Quantity.integer(10), customCost: const Money(3000)); // Total 300.00 EGP

      // 1. Cash mode
      cubit.setPaymentMode(PurchasePaymentMode.cash);
      expect(cubit.state.effectivePaidAmount.minorUnits, equals(30000));
      expect(cubit.state.remainingAmount.minorUnits, equals(0));
      expect(cubit.state.paymentStatus, equals(PurchasePaymentStatus.paid));

      // 2. Credit mode
      cubit.setPaymentMode(PurchasePaymentMode.credit);
      expect(cubit.state.effectivePaidAmount.minorUnits, equals(0));
      expect(cubit.state.remainingAmount.minorUnits, equals(30000));
      expect(cubit.state.paymentStatus, equals(PurchasePaymentStatus.unpaid));

      // 3. Split mode (100.00 EGP paid, 200.00 EGP remaining)
      cubit.setPaymentMode(PurchasePaymentMode.split);
      cubit.setPaidAmount(const Money(10000));
      expect(cubit.state.effectivePaidAmount.minorUnits, equals(10000));
      expect(cubit.state.remainingAmount.minorUnits, equals(20000));
      expect(cubit.state.paymentStatus, equals(PurchasePaymentStatus.partiallyPaid));
    });

    test('submitPurchase saves cash purchase and updates inventory & drawer', () async {
      await cubit.init(merchantId: merchantId, branchId: branchId);
      final product = cubit.state.products.first;
      final supplier = cubit.state.suppliers.first;

      cubit.setSupplier(supplier);
      cubit.setSupplierInvoiceNumber('INV-DELTA-100');
      cubit.addItem(product, quantity: Quantity.integer(10), customCost: const Money(3000)); // 300.00 EGP
      cubit.setPaymentMode(PurchasePaymentMode.cash);

      await cubit.submitPurchase(
        merchantId: merchantId,
        branchId: branchId,
        notes: 'توريد دفعة سكر أبيض',
      );

      expect(cubit.state.status, equals(PurchaseFormStatus.success));
      expect(cubit.state.completedPurchaseId, isNotNull);

      // Verify purchase header persisted
      final purchases = await (db.select(db.purchases)).get();
      expect(purchases.length, equals(1));
      expect(purchases.first.supplierInvoiceNumber, equals('INV-DELTA-100'));
      expect(purchases.first.totalAmount, equals(30000));

      // Verify cash drawer deducted
      final drawer = await (db.select(db.moneyAccounts)
            ..where((m) => m.id.equals('acc-drawer')))
          .getSingle();
      expect(drawer.currentBalance, equals(500000 - 30000)); // 4,700.00 EGP
    });

    test('submitPurchase saves credit purchase and updates supplier debt', () async {
      await cubit.init(merchantId: merchantId, branchId: branchId);
      final product = cubit.state.products.first;
      final supplier = cubit.state.suppliers.first;

      cubit.setSupplier(supplier);
      cubit.addItem(product, quantity: Quantity.integer(5), customCost: const Money(3000)); // 150.00 EGP
      cubit.setPaymentMode(PurchasePaymentMode.credit);
      cubit.setPaymentTerms(PurchasePaymentTerms.net15);

      await cubit.submitPurchase(
        merchantId: merchantId,
        branchId: branchId,
      );

      expect(cubit.state.status, equals(PurchaseFormStatus.success));

      // Verify supplier payable balance increased
      final supp = await (db.select(db.suppliers)
            ..where((s) => s.id.equals('s-delta')))
          .getSingle();
      expect(supp.currentBalance, equals(15000)); // 150.00 EGP debt
    });

    test('submitPurchase validates empty cart and missing supplier', () async {
      await cubit.init(merchantId: merchantId, branchId: branchId);

      // Empty cart
      await cubit.submitPurchase(merchantId: merchantId, branchId: branchId);
      expect(cubit.state.status, equals(PurchaseFormStatus.failure));
      expect(cubit.state.errorMessage, contains('فارغة'));

      // Cart with item but no supplier
      final product = cubit.state.products.first;
      cubit.addItem(product);
      await cubit.submitPurchase(merchantId: merchantId, branchId: branchId);
      expect(cubit.state.status, equals(PurchaseFormStatus.failure));
      expect(cubit.state.errorMessage, contains('المورد'));
    });
  });
}
