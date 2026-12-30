import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/currency.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/expenses/domain/models/expense.dart';
import 'package:mini_business_os/features/expenses/domain/models/expense_category.dart';
import 'package:mini_business_os/features/expenses/domain/repositories/expense_repository.dart';
import 'package:mini_business_os/features/expenses/presentation/cubit/expenses_list_cubit.dart';
import 'package:mini_business_os/features/expenses/presentation/screens/expense_form_screen.dart';
import 'package:mini_business_os/features/parties/domain/models/money_account.dart';
import 'package:mini_business_os/features/parties/domain/models/supplier.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/models/product_packaging_unit.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/products/presentation/screens/product_form_screen.dart';
import 'package:mini_business_os/features/products/presentation/screens/products_list_screen.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_cart.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_invoice.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_item.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_payment.dart';
import 'package:mini_business_os/features/purchases/domain/repositories/purchase_repository.dart';
import 'package:mini_business_os/features/purchases/presentation/cubit/purchase_form_state.dart';
import 'package:mini_business_os/features/sales/domain/models/cart.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_invoice.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_item.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_payment.dart';
import 'package:mini_business_os/features/sales/domain/repositories/sale_repository.dart';
import 'package:mini_business_os/features/settings/domain/repositories/settings_repository.dart';
import 'package:mini_business_os/features/shifts/domain/models/cash_shift.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);
  });

  tearDown(() async {
    await db.close();
  });

  Future<({Merchant merchant, Branch branch, String ownerId})>
  bootPlumbingElectricalShop() async {
    await getIt<ActivationRepository>().activateDevice(
      activationCode: 'ACT-GENERAL-2026',
      deviceName: 'كاشير السباكة',
      ownerPin: '7416',
      customPreset: BusinessPreset.generalTrade,
    );
    final merchant = (await getIt<ActivationRepository>().getActiveMerchant())!;
    final branch = (await getIt<ActivationRepository>().getActiveBranch())!;
    final owner = (await db.select(db.users).get()).singleWhere(
      (user) => user.role == 'owner',
    );
    expect(
      await getIt<StaffAuthService>().switchActiveUser(
        userId: owner.id,
        pin: '7416',
      ),
      isTrue,
    );
    final settingsRepo = getIt<SettingsRepository>();
    final currentSettings = await settingsRepo.getSettings(
      merchant.id,
      branchId: branch.id,
    );
    await settingsRepo.saveSettings(
      currentSettings.copyWith(
        businessName: 'محل النور للسباكة والكهرباء',
        currency: 'SAR',
      ),
      branchId: branch.id,
    );
    final updatedMerchant =
        (await getIt<ActivationRepository>().getActiveMerchant())!;
    return (merchant: updatedMerchant, branch: branch, ownerId: owner.id);
  }

  test(
    'plumbing and electrical shop operates end-to-end with custom catalog, services, multi-pack, custom expenses, custom bank account, and SAR currency',
    () async {
      final ctx = await bootPlumbingElectricalShop();
      final merchantId = ctx.merchant.id;
      final branchId = ctx.branch.id;

      final productRepo = getIt<ProductRepository>();
      final partyRepo = getIt<PartyRepository>();
      final expenseRepo = getIt<ExpenseRepository>();
      final saleRepo = getIt<SaleRepository>();

      // Verify SAR currency is resolved dynamically by PaymentAllocator
      expect(await partyRepo.getPaymentCurrency(merchantId), Currency.sar);

      // Seed general_trade defaults and verify both whole and fractional units exist
      await productRepo.seedDefaultsIfEmpty(
        BusinessPreset.generalTrade,
        merchantId: merchantId,
        branchId: branchId,
      );
      final units = await productRepo.getUnits(
        merchantId: merchantId,
        branchId: branchId,
      );
      final unitNames = units.map((u) => u.name).toSet();
      expect(
        unitNames,
        containsAll(['قطعة', 'علبة', 'كرتونة', 'طرد', 'متر', 'كيلو', 'لتر']),
      );

      final meter = units.singleWhere((u) => u.name == 'متر' && u.scale == 1000);
      final piece = units.singleWhere((u) => u.name == 'قطعة' && u.scale == 1);
      final box = units.singleWhere((u) => u.name == 'علبة' && u.scale == 1);
      final carton = units.singleWhere(
        (u) => u.name == 'كرتونة' && u.scale == 1,
      );

      // Create custom categories and a custom fractional unit
      final plumbingCat = await productRepo.createCategory(
        'مواسير سباكة',
        merchantId: merchantId,
        branchId: branchId,
      );
      final electricalCat = await productRepo.createCategory(
        'كابلات كهرباء',
        merchantId: merchantId,
        branchId: branchId,
      );
      final wireRollUnit = await productRepo.createUnit(
        'لفة سلك',
        'لفة',
        scale: 1000,
        merchantId: merchantId,
        branchId: branchId,
      );
      expect(plumbingCat.name, 'مواسير سباكة');
      expect(electricalCat.name, 'كابلات كهرباء');
      expect(wireRollUnit.isFractional, isTrue);

      // Create fractional multi-pack product (100.500 meters opening stock)
      final pipeProduct = await productRepo.saveProduct(
        Product(
          id: 'prod-pvc-2in',
          merchantId: merchantId,
          branchId: branchId,
          name: 'ماسورة PVC 2 بوصة',
          sku: 'PVC-2IN',
          categoryId: plumbingCat.id,
          categoryName: plumbingCat.name,
          baseUnit: meter,
          defaultSellingPrice: const Money(4500, currency: Currency.sar),
          purchaseCost: const Money(3000, currency: Currency.sar),
          packagingUnits: [
            ProductPackagingUnit(
              id: 'pu-box-10',
              productId: 'prod-pvc-2in',
              unit: box,
              conversionFactor: 10,
              sellingPrice: const Money(43000, currency: Currency.sar),
            ),
            ProductPackagingUnit(
              id: 'pu-carton-50',
              productId: 'prod-pvc-2in',
              unit: carton,
              conversionFactor: 50,
              sellingPrice: const Money(210000, currency: Currency.sar),
            ),
          ],
        ),
        branchId: branchId,
        initialStock: const Quantity(100500, scale: 1000),
        initialCost: const Money(3000, currency: Currency.sar),
      );
      expect(pipeProduct.packagingUnits.length, 2);

      // Create non-tracked service
      final serviceProduct = await productRepo.saveProduct(
        Product(
          id: 'svc-plumb-install',
          merchantId: merchantId,
          branchId: branchId,
          name: 'خدمة تركيب سباكة',
          sku: 'SRV-PLUMB',
          categoryId: plumbingCat.id,
          categoryName: plumbingCat.name,
          baseUnit: piece,
          trackStock: false,
          defaultSellingPrice: const Money(15000, currency: Currency.sar),
          purchaseCost: const Money(0, currency: Currency.sar),
        ),
        branchId: branchId,
      );
      expect(serviceProduct.trackStock, isFalse);

      // Seed default parties and verify generalized wallet name
      await partyRepo.seedDefaultPartiesIfEmpty(merchantId, branchId);
      final defaultAccounts = await partyRepo.getMoneyAccounts(
        merchantId: merchantId,
        branchId: branchId,
      );
      expect(
        defaultAccounts.any((a) => a.name == 'محفظة إلكترونية / تحويل'),
        isTrue,
      );
      final walkIn = (await partyRepo.getCustomers(
        merchantId: merchantId,
        branchId: branchId,
      )).singleWhere((c) => c.isWalkIn);

      // Create custom bank account in SAR with 10,000.00 SAR opening balance
      final rajhiAccount = MoneyAccount(
        id: 'acc-rajhi',
        merchantId: merchantId,
        branchId: branchId,
        name: 'حساب مصرف الراجحي',
        type: MoneyAccountType.bank,
        openingBalance: const Money(1000000, currency: Currency.sar),
        currentBalance: const Money(1000000, currency: Currency.sar),
      );
      await partyRepo.saveMoneyAccount(rajhiAccount);

      // Record custom-category expense from bank account
      final customExpenseCatId = ExpenseCategory.buildCustomCategoryId(
        'عمولة فني تركيب',
      );
      final now = DateTime.now();
      await expenseRepo.recordExpense(
        Expense(
          id: 'exp-tech-fee',
          merchantId: merchantId,
          branchId: branchId,
          moneyAccountId: rajhiAccount.id,
          categoryId: customExpenseCatId,
          categoryName: 'عمولة فني تركيب',
          amount: const Money(20000, currency: Currency.sar),
          paymentMethod: 'bank_transfer',
          expenseDate: now,
          createdAt: now,
        ),
      );

      final listCubit = ExpensesListCubit(expenseRepo);
      await listCubit.loadExpenses(merchantId: merchantId, branchId: branchId);
      expect(listCubit.state.expenses.length, 1);
      expect(
        listCubit.state.customCategories.map((c) => c.id),
        contains(customExpenseCatId),
      );
      await listCubit.filterByCategory(customExpenseCatId);
      expect(listCubit.state.expenses.length, 1);
      await listCubit.filterByCategory(null);
      expect(listCubit.state.selectedCategoryId, isNull);
      expect(listCubit.state.expenses.length, 1);
      await listCubit.close();

      // Checkout 2.5m PVC pipe (112.50 SAR) + 1 install service (150.00 SAR) = 262.50 SAR
      const pipeLineTotal = Money(11250, currency: Currency.sar);
      const svcLineTotal = Money(15000, currency: Currency.sar);
      const saleTotal = Money(26250, currency: Currency.sar);
      const zeroSar = Money(0, currency: Currency.sar);
      final invoiceNumber = await saleRepo.generateNextInvoiceNumber(
        merchantId,
        branchId,
      );

      await saleRepo.checkoutSale(
        sale: SaleInvoice(
          id: 'sale-plumb-1',
          merchantId: merchantId,
          branchId: branchId,
          invoiceNumber: invoiceNumber,
          customerId: walkIn.id,
          subtotal: saleTotal,
          discountAmount: zeroSar,
          taxAmount: zeroSar,
          totalAmount: saleTotal,
          paidAmount: saleTotal,
          remainingAmount: zeroSar,
          customerBalanceCredit: zeroSar,
          priceRefundAmount: zeroSar,
          paymentStatus: PaymentStatus.paid,
          createdAt: now,
          updatedAt: now,
        ),
        items: [
          SaleItem(
            id: 'si-pipe',
            saleId: 'sale-plumb-1',
            productId: pipeProduct.id,
            productName: pipeProduct.name,
            unitId: meter.id,
            unitName: meter.name,
            quantity: const Quantity(2500, scale: 1000),
            unitPrice: pipeProduct.defaultSellingPrice,
            costPriceSnapshot: pipeProduct.purchaseCost,
            discountAmount: zeroSar,
            totalPrice: pipeLineTotal,
            createdAt: now,
          ),
          SaleItem(
            id: 'si-svc',
            saleId: 'sale-plumb-1',
            productId: serviceProduct.id,
            productName: serviceProduct.name,
            unitId: piece.id,
            unitName: piece.name,
            quantity: const Quantity(1, scale: 1),
            unitPrice: serviceProduct.defaultSellingPrice,
            costPriceSnapshot: zeroSar,
            discountAmount: zeroSar,
            totalPrice: svcLineTotal,
            createdAt: now,
          ),
        ],
        payments: [
          SalePayment(
            id: 'sp-1',
            merchantId: merchantId,
            branchId: branchId,
            saleId: 'sale-plumb-1',
            moneyAccountId: rajhiAccount.id,
            amount: saleTotal,
            paymentMethod: PaymentMethod.bankTransfer,
            createdAt: now,
          ),
        ],
      );

      // Verify tracked pipe stock decreased from 100.500m to 98.000m
      final pipeStock =
          await (db.select(db.stockLevels)..where(
                (s) =>
                    s.merchantId.equals(merchantId) &
                    s.branchId.equals(branchId) &
                    s.productId.equals(pipeProduct.id),
              ))
              .getSingle();
      expect(pipeStock.currentQuantityValue, BigInt.from(98000));
      expect(pipeStock.quantityScale, 1000);

      // Verify non-tracked service has zero stock levels
      final svcStocks =
          await (db.select(db.stockLevels)..where(
                (s) =>
                    s.merchantId.equals(merchantId) &
                    s.branchId.equals(branchId) &
                    s.productId.equals(serviceProduct.id),
              ))
              .get();
      expect(svcStocks, isEmpty);

      // Verify bank account balance: 10000.00 - 200.00 + 262.50 = 10062.50 SAR
      final updatedBank = (await partyRepo.getMoneyAccountById(
        rajhiAccount.id,
      ))!;
      expect(updatedBank.currentBalance.minorUnits, 1006250);
      expect(updatedBank.currentBalance.currency, Currency.sar);

      // 1. Verify empty Cart adopts SAR currency when adding a SAR product & applying discount
      final cart = Cart()
          .addItem(
            product: pipeProduct,
            unit: meter,
            quantity: const Quantity(2000, scale: 1000),
          )
          .applyInvoiceDiscount(const Money(500, currency: Currency.sar));
      expect(cart.currency, Currency.sar);
      expect(cart.subtotal, const Money(9000, currency: Currency.sar));
      expect(cart.total, const Money(8500, currency: Currency.sar));
      final clearedCart = cart.clear();
      expect(clearedCart.currency, Currency.sar);

      // 2. Verify empty PurchaseCart & PurchaseFormState across cash/credit/split modes in SAR
      final purchaseCart = PurchaseCart().addItem(
        product: pipeProduct,
        unit: meter,
        quantity: const Quantity(10000, scale: 1000),
        customCost: const Money(2800, currency: Currency.sar),
      );
      expect(purchaseCart.currency, Currency.sar);
      expect(purchaseCart.total, const Money(28000, currency: Currency.sar));

      final cashForm = PurchaseFormState(
        cart: purchaseCart,
        paymentMode: PurchasePaymentMode.cash,
      );
      expect(cashForm.effectivePaidAmount, const Money(28000, currency: Currency.sar));
      expect(cashForm.remainingAmount, const Money(0, currency: Currency.sar));

      final creditForm = cashForm.copyWith(paymentMode: PurchasePaymentMode.credit);
      expect(creditForm.effectivePaidAmount, const Money(0, currency: Currency.sar));
      expect(creditForm.remainingAmount, const Money(28000, currency: Currency.sar));

      final splitForm = cashForm.copyWith(
        paymentMode: PurchasePaymentMode.split,
        paidAmount: const Money(10000, currency: Currency.sar),
      );
      expect(splitForm.effectivePaidAmount, const Money(10000, currency: Currency.sar));
      expect(splitForm.remainingAmount, const Money(18000, currency: Currency.sar));

      // Save supplier and receive a SAR purchase invoice, then verify SAR hydration on readback
      final purchaseRepo = getIt<PurchaseRepository>();
      final supplier = Supplier(
        id: 'sup-pipes-sar',
        merchantId: merchantId,
        branchId: branchId,
        name: 'مؤسسة توريدات السباكة',
        openingBalance: const Money(0, currency: Currency.sar),
        currentBalance: const Money(0, currency: Currency.sar),
        createdAt: now,
        updatedAt: now,
      );
      await partyRepo.saveSupplier(supplier);
      final purNum = await purchaseRepo.generateNextInvoiceNumber(
        merchantId,
        branchId,
      );
      await purchaseRepo.receivePurchase(
        purchase: PurchaseInvoice(
          id: 'pur-pipe-1',
          merchantId: merchantId,
          branchId: branchId,
          invoiceNumber: purNum,
          supplierId: supplier.id,
          supplierName: supplier.name,
          subtotal: purchaseCart.subtotal,
          discountAmount: zeroSar,
          taxAmount: zeroSar,
          totalAmount: purchaseCart.total,
          paidAmount: const Money(10000, currency: Currency.sar),
          remainingAmount: const Money(18000, currency: Currency.sar),
          paymentStatus: PurchasePaymentStatus.partiallyPaid,
          createdAt: now,
          updatedAt: now,
        ),
        items: [
          PurchaseItem(
            id: 'pi-pipe-1',
            purchaseId: 'pur-pipe-1',
            productId: pipeProduct.id,
            productName: pipeProduct.name,
            unitId: meter.id,
            unitName: meter.name,
            quantity: const Quantity(10000, scale: 1000),
            unitCost: const Money(2800, currency: Currency.sar),
            discountAmount: zeroSar,
            totalCost: const Money(28000, currency: Currency.sar),
            createdAt: now,
          ),
        ],
        payments: [
          PurchasePayment(
            id: 'pp-pipe-1',
            merchantId: merchantId,
            branchId: branchId,
            purchaseId: 'pur-pipe-1',
            moneyAccountId: rajhiAccount.id,
            amount: const Money(10000, currency: Currency.sar),
            paymentMethod: PaymentMethod.bankTransfer,
            createdAt: now,
          ),
        ],
      );

      final loadedPurchases = await purchaseRepo.getPurchases(
        merchantId: merchantId,
        branchId: branchId,
      );
      expect(loadedPurchases.single.totalAmount, const Money(28000, currency: Currency.sar));
      expect(loadedPurchases.single.remainingAmount.currency, Currency.sar);
      expect(loadedPurchases.single.isCreditPurchase, isTrue);

      final loadedPurchaseItems = await purchaseRepo.getPurchaseItems('pur-pipe-1');
      expect(loadedPurchaseItems.single.unitCost.currency, Currency.sar);
      expect(loadedPurchaseItems.single.totalCost.currency, Currency.sar);

      // 3. Verify repository readback hydration returns Currency.sar across parties, sales, expenses
      final loadedAccounts = await partyRepo.getMoneyAccounts(
        merchantId: merchantId,
        branchId: branchId,
      );
      expect(loadedAccounts.every((a) => a.currentBalance.currency == Currency.sar), isTrue);

      final loadedCustomers = await partyRepo.getCustomers(
        merchantId: merchantId,
        branchId: branchId,
      );
      expect(loadedCustomers.every((c) => c.currentBalance.currency == Currency.sar), isTrue);

      final loadedSales = await saleRepo.getSales(
        merchantId: merchantId,
        branchId: branchId,
      );
      expect(loadedSales.single.totalAmount, saleTotal);
      expect(loadedSales.single.totalAmount.currency, Currency.sar);

      final loadedExpenses = await expenseRepo.getExpenses(
        merchantId: merchantId,
        branchId: branchId,
      );
      expect(loadedExpenses.single.amount, const Money(20000, currency: Currency.sar));
      expect(loadedExpenses.single.amount.currency, Currency.sar);

      // 4. Verify CashShift variance helpers handle SAR without throwing
      CashShift buildShift(Money variance) => CashShift(
        id: 'shift-sar',
        merchantId: merchantId,
        branchId: branchId,
        shiftNumber: 1,
        openedAt: now,
        openingCash: const Money(50000, currency: Currency.sar),
        variance: variance,
        createdAt: now,
      );
      expect(buildShift(zeroSar).isBalanced, isTrue);
      expect(buildShift(const Money(-100, currency: Currency.sar)).hasDeficit, isTrue);
      expect(buildShift(const Money(200, currency: Currency.sar)).hasSurplus, isTrue);
    },
  );

  testWidgets(
    'displays SAR currency, neutral labels, multi-pack and service pills for plumbing shop',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final ctx = await bootPlumbingElectricalShop();
      final merchantId = ctx.merchant.id;
      final branchId = ctx.branch.id;

      final productRepo = getIt<ProductRepository>();
      await productRepo.seedDefaultsIfEmpty(
        BusinessPreset.generalTrade,
        merchantId: merchantId,
        branchId: branchId,
      );
      final units = await productRepo.getUnits(
        merchantId: merchantId,
        branchId: branchId,
      );
      final meter = units.singleWhere((u) => u.name == 'متر' && u.scale == 1000);
      final piece = units.singleWhere((u) => u.name == 'قطعة' && u.scale == 1);
      final box = units.singleWhere((u) => u.name == 'علبة' && u.scale == 1);
      final carton = units.singleWhere(
        (u) => u.name == 'كرتونة' && u.scale == 1,
      );

      await productRepo.saveProduct(
        Product(
          id: 'w-pipe',
          merchantId: merchantId,
          branchId: branchId,
          name: 'ماسورة PVC 2 بوصة',
          sku: 'PVC-2IN',
          baseUnit: meter,
          defaultSellingPrice: const Money(4500, currency: Currency.sar),
          purchaseCost: const Money(3000, currency: Currency.sar),
          packagingUnits: [
            ProductPackagingUnit(
              id: 'w-pu-box',
              productId: 'w-pipe',
              unit: box,
              conversionFactor: 10,
            ),
            ProductPackagingUnit(
              id: 'w-pu-ctn',
              productId: 'w-pipe',
              unit: carton,
              conversionFactor: 50,
            ),
          ],
        ),
        branchId: branchId,
      );
      await productRepo.saveProduct(
        Product(
          id: 'w-svc',
          merchantId: merchantId,
          branchId: branchId,
          name: 'خدمة تركيب سباكة',
          sku: 'SRV-PLUMB',
          baseUnit: piece,
          trackStock: false,
          defaultSellingPrice: const Money(15000, currency: Currency.sar),
          purchaseCost: const Money(0, currency: Currency.sar),
        ),
        branchId: branchId,
      );

      // Verify ProductFormScreen shows SAR and neutral name hint
      await tester.pumpWidget(const MaterialApp(home: ProductFormScreen()));
      await tester.pumpAndSettle();
      expect(find.text('2. التسعير والتكلفة (ر.س)'), findsOneWidget);
      expect(find.text('مثال: اسم المنتج، المقاس أو النوع'), findsOneWidget);
      expect(
        find.text('مثال: خيط أبيض 40/2 تركي أو قماش ستان كحلي'),
        findsNothing,
      );

      // Verify ExpenseFormScreen shows SAR
      await tester.pumpWidget(const MaterialApp(home: ExpenseFormScreen()));
      await tester.pumpAndSettle();
      expect(find.text('مبلغ المصروف (ر.س) *'), findsOneWidget);
      expect(find.text('مبلغ المصروف (ج.م) *'), findsNothing);

      // Verify ProductsListScreen shows multi-pack product and service pill
      await tester.pumpWidget(const MaterialApp(home: ProductsListScreen()));
      await tester.pumpAndSettle();
      expect(find.text('ماسورة PVC 2 بوصة'), findsOneWidget);
      expect(find.text('عبوة: علبة (10)'), findsOneWidget);
      expect(find.text('عبوة: كرتونة (50)'), findsOneWidget);
      expect(find.text('خدمة تركيب سباكة'), findsOneWidget);
      expect(find.text('خدمة بدون مخزون'), findsOneWidget);
    },
  );
}
