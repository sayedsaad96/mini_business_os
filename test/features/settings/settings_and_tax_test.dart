import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/invoice_tax.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/repositories/staff_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/inventory/domain/repositories/inventory_repository.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/purchases/presentation/cubit/purchase_form_cubit.dart';
import 'package:mini_business_os/features/returns/domain/models/return_enums.dart';
import 'package:mini_business_os/features/returns/domain/models/return_item_record.dart';
import 'package:mini_business_os/features/returns/domain/models/return_record.dart';
import 'package:mini_business_os/features/returns/domain/repositories/return_repository.dart';
import 'package:mini_business_os/features/sales/domain/repositories/sale_repository.dart';
import 'package:mini_business_os/features/sales/presentation/cubit/pos_cubit.dart';
import 'package:mini_business_os/features/sales/presentation/cubit/pos_state.dart';
import 'package:mini_business_os/features/settings/domain/repositories/settings_repository.dart';
import 'package:mini_business_os/features/settings/data/services/profile_sync.dart';
import 'package:mini_business_os/features/shifts/domain/repositories/shift_repository.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  late AppDatabase db;
  late Merchant merchant;
  late Branch branch;
  late String ownerId;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);
    await getIt<ActivationRepository>().activateDevice(
      activationCode: 'ACT-GARMENT-2026',
      deviceName: 'Branch Settings Register',
      ownerPin: '7416',
      customPreset: BusinessPreset.garmentSupplies,
    );
    merchant = (await getIt<ActivationRepository>().getActiveMerchant())!;
    branch = (await getIt<ActivationRepository>().getActiveBranch())!;
    ownerId = (await db.select(db.users).get())
        .singleWhere((row) => row.role == 'owner')
        .id;
    expect(
      await getIt<StaffAuthService>().switchActiveUser(
        userId: ownerId,
        pin: '7416',
      ),
      isTrue,
    );
  });

  tearDown(() async => db.close());

  test('profile review preserves local changes and retries the same request', () async {
    final repo = getIt<SettingsRepository>();
    final before = await repo.getSettings(merchant.id, branchId: branch.id);
    await repo.saveSettings(before.copyWith(businessName:'Store B',phone:'0123',logoPath:'private.png'));
    final profile = ProfileSync(db);
    expect(await profile.watchState(merchant.id).first, 'queued');
    String? key;
    await profile.refresh(merchant.id, (change) async {
      key = change['id'] as String;
      expect(change['phone'],'0123');
      expect(change.containsKey('logoPath'),isFalse);
      return {'merchant_id':merchant.id,'version':0,'business_name':'Other','state':'pending'};
    });
    expect((await repo.getSettings(merchant.id)).businessName,'Store B');
    expect(await profile.watchState(merchant.id).first, 'pending');
    await profile.refresh(merchant.id,(change) async {
      expect(change['id'],key);
      return {'merchant_id':merchant.id,'version':1,'business_name':'Store B','phone':'0123','state':'approved'};
    });
    await profile.refresh(merchant.id,(change) async {
      expect(await profile.watchState(merchant.id).first, 'approved');
      expect(change,isEmpty);
      return {'merchant_id':merchant.id,'version':2,'business_name':'Store C','phone':'0123','state':'current'};
    });
    expect((await repo.getSettings(merchant.id)).businessName,'Store C');
    expect((await db.select(db.merchants).getSingle()).merchantCode,merchant.merchantCode);
  });

  Future<({Product taxable, Product exempt})> seedProducts() async {
    final productRepo = getIt<ProductRepository>();
    await productRepo.seedDefaultsIfEmpty(
      BusinessPreset.garmentSupplies,
      merchantId: merchant.id,
      branchId: branch.id,
    );
    final units = await productRepo.getUnits(
      merchantId: merchant.id,
      branchId: branch.id,
    );
    final unit = units.first;
    final taxable = Product(
      id: 'prod-taxable',
      merchantId: merchant.id,
      branchId: branch.id,
      name: 'قماش خاضع للضريبة',
      baseUnit: unit,
      defaultSellingPrice: const Money(10000),
      purchaseCost: const Money(6000),
      isTaxable: true,
    );
    final exempt = Product(
      id: 'prod-exempt',
      merchantId: merchant.id,
      branchId: branch.id,
      name: 'خامة معفاة من الضريبة',
      baseUnit: unit,
      defaultSellingPrice: const Money(5000),
      purchaseCost: const Money(3000),
      isTaxable: false,
    );
    await productRepo.saveProduct(
      taxable,
      branchId: branch.id,
      initialStock: Quantity.integer(20),
      initialCost: const Money(6000),
    );
    await productRepo.saveProduct(
      exempt,
      branchId: branch.id,
      initialStock: Quantity.integer(20),
      initialCost: const Money(3000),
    );
    // Ensure inventory exists for sale check.
    expect(
      (await getIt<InventoryRepository>().getStockLevel(
        branch.id,
        taxable.id,
      ))?.currentQuantity.rawValue,
      greaterThan(0),
    );
    return (taxable: taxable, exempt: exempt);
  }

  test('owner saves settings with audit log and cashier is denied', () async {
    final settingsRepo = getIt<SettingsRepository>();
    final initial = await settingsRepo.getSettings(
      merchant.id,
      branchId: branch.id,
    );
    final updated = await settingsRepo.saveSettings(
      initial.copyWith(
        businessName: 'مؤسسة النور التجارية',
        branchName: 'فرع مدينة نصر',
        taxNumber: '123-456-789',
        phone: '01000000000',
        address: 'القاهرة - مدينة نصر',
        taxesEnabled: true,
        defaultTaxRateBasisPoints: 1400,
        pricesIncludeTax: false,
        defaultProductTaxable: true,
      ),
      branchId: branch.id,
    );
    expect(updated.businessName, 'مؤسسة النور التجارية');
    expect(updated.branchName, 'فرع مدينة نصر');
    expect(updated.taxNumber, '123-456-789');
    expect(updated.taxesEnabled, isTrue);

    final audits = await (db.select(db.auditLogs)
          ..where((a) => a.action.equals('settings.updated')))
        .get();
    expect(audits, hasLength(1));

    // Cashier cannot modify settings.
    final cashier = await getIt<StaffRepository>().createStaffMember(
      merchantId: merchant.id,
      branchId: branch.id,
      name: 'كاشير الفرع',
      role: UserRole.cashier,
      pin: '5512',
    );
    expect(
      await getIt<StaffAuthService>().switchActiveUser(
        userId: cashier.id,
        pin: '5512',
      ),
      isTrue,
    );
    await expectLater(
      settingsRepo.saveSettings(
        updated.copyWith(businessName: 'اسم مرفوض'),
        branchId: branch.id,
      ),
      throwsA(anything),
    );
    final persisted = await settingsRepo.getSettings(
      merchant.id,
      branchId: branch.id,
    );
    expect(persisted.businessName, 'مؤسسة النور التجارية');
  });

  test('currency change allowed before posting and blocked after first sale', () async {
    final settingsRepo = getIt<SettingsRepository>();
    final initial = await settingsRepo.getSettings(
      merchant.id,
      branchId: branch.id,
    );
    final changed = await settingsRepo.saveSettings(
      initial.copyWith(currency: 'SAR'),
      branchId: branch.id,
    );
    expect(changed.currency, 'SAR');
    await settingsRepo.saveSettings(
      changed.copyWith(currency: 'EGP'),
      branchId: branch.id,
    );

    final products = await seedProducts();
    final pos = getIt<PosCubit>();
    await pos.init(merchantId: merchant.id, branchId: branch.id);
    pos.addToCart(products.taxable);
    await pos.checkoutCash(tenderedAmount: const Money(10000));
    expect(pos.state.status, PosStatus.checkoutSuccess);
    await pos.close();

    final current = await settingsRepo.getSettings(
      merchant.id,
      branchId: branch.id,
    );
    await expectLater(
      settingsRepo.saveSettings(
        current.copyWith(currency: 'USD'),
        branchId: branch.id,
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('exclusive and inclusive tax defaults apply to new drafts and exempt product stays exempt', () async {
    final settingsRepo = getIt<SettingsRepository>();
    final products = await seedProducts();

    // 1. Exclusive 14%
    final s0 = await settingsRepo.getSettings(merchant.id, branchId: branch.id);
    await settingsRepo.saveSettings(
      s0.copyWith(
        taxesEnabled: true,
        defaultTaxRateBasisPoints: 1400,
        pricesIncludeTax: false,
      ),
      branchId: branch.id,
    );

    final posEx = getIt<PosCubit>();
    await posEx.init(merchantId: merchant.id, branchId: branch.id);
    posEx.addToCart(products.taxable);
    posEx.addToCart(products.exempt);
    expect(posEx.state.cart.items[0].taxRule?.mode, InvoiceTaxMode.exclusive);
    expect(posEx.state.cart.items[0].taxRule?.rateBasisPoints, 1400);
    expect(posEx.state.cart.items[1].taxRule, InvoiceTaxRule.exempt);
    expect(posEx.state.cart.taxAmount, const Money(1400)); // 14% of 100.00
    expect(posEx.state.cart.total, const Money(16400)); // 100 + 14 + 50
    await posEx.close();

    final purchaseEx = getIt<PurchaseFormCubit>();
    await purchaseEx.init(merchantId: merchant.id, branchId: branch.id);
    purchaseEx.addItem(products.taxable);
    purchaseEx.addItem(products.exempt);
    expect(purchaseEx.state.cart.items[0].taxRule?.mode, InvoiceTaxMode.exclusive);
    expect(purchaseEx.state.cart.items[1].taxRule, InvoiceTaxRule.exempt);
    expect(purchaseEx.state.cart.taxAmount, const Money(840)); // 14% of 60.00
    await purchaseEx.close();

    // 2. Inclusive 14%
    final s1 = await settingsRepo.getSettings(merchant.id, branchId: branch.id);
    await settingsRepo.saveSettings(
      s1.copyWith(pricesIncludeTax: true),
      branchId: branch.id,
    );
    final posIn = getIt<PosCubit>();
    await posIn.init(merchantId: merchant.id, branchId: branch.id);
    posIn.addToCart(products.taxable);
    expect(posIn.state.cart.items[0].taxRule?.mode, InvoiceTaxMode.inclusive);
    expect(posIn.state.cart.total, const Money(10000));
    expect(posIn.state.cart.taxAmount.minorUnits, greaterThan(0));
    await posIn.close();
  });

  test('changing tax settings after sale does not affect posted sale or partial return snapshot', () async {
    final settingsRepo = getIt<SettingsRepository>();
    final saleRepo = getIt<SaleRepository>();
    final returnRepo = getIt<ReturnRepository>();
    final products = await seedProducts();

    // Sale posted under 14% exclusive tax.
    final s0 = await settingsRepo.getSettings(merchant.id, branchId: branch.id);
    await settingsRepo.saveSettings(
      s0.copyWith(
        taxesEnabled: true,
        defaultTaxRateBasisPoints: 1400,
        pricesIncludeTax: false,
      ),
      branchId: branch.id,
    );

    final pos = getIt<PosCubit>();
    await pos.init(merchantId: merchant.id, branchId: branch.id);
    pos.addToCart(products.taxable, quantity: Quantity.integer(2));
    expect(pos.state.cart.taxAmount, const Money(2800));
    expect(pos.state.cart.total, const Money(22800));
    await pos.checkoutCash(tenderedAmount: const Money(22800));
    expect(pos.state.status, PosStatus.checkoutSuccess);
    final saleId = pos.state.lastCheckoutSaleId!;
    await pos.close();

    // Change global tax settings to 0% / disabled AFTER the sale.
    final s1 = await settingsRepo.getSettings(merchant.id, branchId: branch.id);
    await settingsRepo.saveSettings(
      s1.copyWith(taxesEnabled: false, defaultTaxRateBasisPoints: 0),
      branchId: branch.id,
    );

    final postedSale = (await saleRepo.getSaleById(saleId))!;
    final postedItems = await saleRepo.getSaleItems(saleId);
    expect(postedSale.taxAmount, const Money(2800));
    expect(postedSale.totalAmount, const Money(22800));

    final device = await getIt<ActivationRepository>().getActiveDevice();
    await getIt<ShiftRepository>().openShift(
      merchantId: merchant.id,
      branchId: branch.id,
      userId: ownerId,
      deviceId: device?.id,
      openingCash: const Money(50000),
    );
    final drawer = (await (db.select(db.moneyAccounts)
              ..where((a) => a.branchId.equals(branch.id) & a.type.equals('cash')))
            .get())
        .first;
    final line = postedItems.single;
    final retId = await returnRepo.processSaleReturn(
      returnRecord: ReturnRecord(
        id: 'ret-tax-snap',
        merchantId: merchant.id,
        branchId: branch.id,
        returnNumber: 'RET-TAX-1',
        returnType: ReturnType.saleReturn,
        sourceInvoiceId: saleId,
        sourceInvoiceNumber: postedSale.invoiceNumber,
        partyId: postedSale.customerId,
        subtotal: const Money(10000),
        taxAmount: const Money(1400),
        totalAmount: const Money(11400),
        refundMethod: RefundMethod.cash,
        moneyAccountId: drawer.id,
        createdAt: DateTime.now(),
      ),
      items: [
        ReturnItemRecord(
          id: 'ret-item-tax-snap',
          returnId: 'ret-tax-snap',
          productId: line.productId,
          sourceInvoiceItemId: line.id,
          productName: line.productName,
          unitId: line.unitId,
          unitName: line.unitName,
          quantity: Quantity.integer(1),
          unitCost: line.costPriceSnapshot,
          unitPrice: line.unitPrice,
          totalAmount: const Money(10000),
          taxAmount: const Money(1400),
        ),
      ],
      sourceSaleId: saleId,
    );

    final savedReturn = (await returnRepo.getReturnDetails(retId))!;
    expect(savedReturn.taxAmount, const Money(1400));
    expect(savedReturn.totalAmount, const Money(11400));
  });
}
