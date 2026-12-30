import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/features/activation/domain/models/activation_payload.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/parties/domain/models/money_account.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_invoice.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_item.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_payment.dart';
import 'package:mini_business_os/features/sales/domain/repositories/sale_repository.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  for (final preset in BusinessPreset.values) {
    test('${preset.code} activation and sale update only its stock', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await _activateAndSell(db, preset, initialQuantity: 10);
    });
  }

  test('two installations retain separate invoices and stock for the same SKU after restart', () async {
    final directory = await Directory.systemTemp.createTemp('mbos-businesses-');
    addTearDown(() => directory.delete(recursive: true));
    final businesses = {
      BusinessPreset.factoryOperations: 10,
      BusinessPreset.supermarket: 17,
    };
    AppDatabase open(BusinessPreset preset) => AppDatabase.forTesting(
      NativeDatabase(File('${directory.path}/${preset.code}.sqlite')),
    );
    final merchantIds = <BusinessPreset, String>{};
    for (final entry in businesses.entries) {
      final db = open(entry.key);
      try {
        await _activateAndSell(db, entry.key, initialQuantity: entry.value);
        merchantIds[entry.key] = (await db.select(db.merchants).getSingle()).id;
      } finally {
        await db.close();
      }
    }
    expect(merchantIds.values.toSet(), hasLength(2));
    for (final entry in businesses.entries) {
      final db = open(entry.key);
      try {
        await setupTestInjection(testDb: db);
        final merchant = await getIt<ActivationRepository>()
            .getActiveMerchant();
        expect(merchant?.id, merchantIds[entry.key]);
        final sale = await db.select(db.sales).getSingle();
        final stock = await db.select(db.stockLevels).getSingle();
        expect(sale.merchantId, merchant!.id);
        expect(stock.merchantId, merchant.id);
        expect(
          stock.currentQuantityValue,
          BigInt.from((entry.value - 2) * stock.quantityScale),
        );
      } finally {
        await db.close();
      }
    }
  });
}

Future<void> _activateAndSell(
  AppDatabase db,
  BusinessPreset preset, {
  required int initialQuantity,
}) async {
  await setupTestInjection(testDb: db);
  final activation = getIt<ActivationRepository>();
  await activation.activateDevice(
    activationCode: ActivationPayload.demoCodeFor(preset),
    deviceName: 'test ${preset.code}',
    ownerPin: '7416',
  );
  final merchant = (await activation.getActiveMerchant())!;
  expect(merchant.businessPreset, preset.code);
  final branch = (await activation.getActiveBranch())!;
  final owner = (await db.select(db.users).get()).singleWhere(
    (u) => u.role == 'owner',
  );
  expect(
    await getIt<StaffAuthService>().switchActiveUser(
      userId: owner.id,
      pin: '7416',
    ),
    isTrue,
  );
  final products = getIt<ProductRepository>();
  await products.seedDefaultsIfEmpty(
    preset,
    merchantId: merchant.id,
    branchId: branch.id,
  );
  final units = await products.getUnits(
    merchantId: merchant.id,
    branchId: branch.id,
  );
  expect(units, isNotEmpty);
  final unit = units.firstWhere(
    (u) => u.isFractional == preset.isFractionalEnabled,
  );
  final scale = unit.scale;
  final product = await products.saveProduct(
    Product(
      id: 'product',
      merchantId: merchant.id,
      branchId: branch.id,
      name: 'Test product',
      sku: 'TEST',
      baseUnit: unit,
      defaultSellingPrice: const Money(1000),
      purchaseCost: const Money(500),
    ),
    branchId: branch.id,
    initialStock: Quantity(initialQuantity * scale, scale: scale),
    initialCost: const Money(500),
  );
  final parties = getIt<PartyRepository>();
  await parties.seedDefaultPartiesIfEmpty(merchant.id, branch.id);
  final customer = (await parties.getCustomers(
    merchantId: merchant.id,
    branchId: branch.id,
  )).singleWhere((c) => c.isWalkIn);
  final account = (await parties.getMoneyAccounts(
    merchantId: merchant.id,
    branchId: branch.id,
  )).firstWhere((a) => a.type == MoneyAccountType.cash);
  final sales = getIt<SaleRepository>();
  final now = DateTime.now();
  const total = Money(2000);
  const zero = Money(0);
  await sales.checkoutSale(
    sale: SaleInvoice(
      id: 'sale',
      merchantId: merchant.id,
      branchId: branch.id,
      invoiceNumber: await sales.generateNextInvoiceNumber(
        merchant.id,
        branch.id,
      ),
      customerId: customer.id,
      subtotal: total,
      discountAmount: zero,
      taxAmount: zero,
      totalAmount: total,
      paidAmount: total,
      remainingAmount: zero,
      customerBalanceCredit: zero,
      priceRefundAmount: zero,
      paymentStatus: PaymentStatus.paid,
      createdAt: now,
      updatedAt: now,
    ),
    items: [
      SaleItem(
        id: 'item',
        saleId: 'sale',
        productId: product.id,
        productName: product.name,
        unitId: unit.id,
        unitName: unit.name,
        quantity: Quantity(2 * scale, scale: scale),
        unitPrice: product.defaultSellingPrice,
        costPriceSnapshot: product.purchaseCost,
        discountAmount: zero,
        totalPrice: total,
        createdAt: now,
      ),
    ],
    payments: [
      SalePayment(
        id: 'payment',
        merchantId: merchant.id,
        branchId: branch.id,
        saleId: 'sale',
        moneyAccountId: account.id,
        amount: total,
        paymentMethod: PaymentMethod.cash,
        createdAt: now,
      ),
    ],
  );
  final stock =
      await (db.select(db.stockLevels)..where(
            (s) =>
                s.productId.equals(product.id) &
                s.merchantId.equals(merchant.id) &
                s.branchId.equals(branch.id),
          ))
          .getSingle();
  expect(
    stock.currentQuantityValue,
    BigInt.from((initialQuantity - 2) * scale),
  );
  expect(stock.quantityScale, scale);
  expect(await db.select(db.sales).get(), hasLength(1));
}
