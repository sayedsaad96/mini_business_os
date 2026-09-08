import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/models/unit.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_cart.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_invoice.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_item.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_payment.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_payment.dart';

void main() {
  group('PurchaseInvoice Entity', () {
    test('computes isFullyPaid and isCreditPurchase correctly', () {
      final now = DateTime.now();
      final fullyPaid = PurchaseInvoice(
        id: 'p-1',
        merchantId: 'm-1',
        branchId: 'b-1',
        invoiceNumber: 'PUR-0001',
        supplierId: 's-1',
        subtotal: const Money(10000), // 100.00 EGP
        totalAmount: const Money(10000),
        paidAmount: const Money(10000),
        remainingAmount: const Money(0),
        paymentStatus: PurchasePaymentStatus.paid,
        createdAt: now,
        updatedAt: now,
      );

      expect(fullyPaid.isFullyPaid, isTrue);
      expect(fullyPaid.isCreditPurchase, isFalse);

      final creditPurchase = fullyPaid.copyWith(
        paidAmount: const Money(4000),
        remainingAmount: const Money(6000),
        paymentStatus: PurchasePaymentStatus.partiallyPaid,
        paymentTerms: PurchasePaymentTerms.net30,
      );

      expect(creditPurchase.isFullyPaid, isFalse);
      expect(creditPurchase.isCreditPurchase, isTrue);
      expect(creditPurchase.paymentTerms.arabicName, contains('30'));
      expect(creditPurchase.paymentStatus.arabicName, contains('جزئياً'));
    });
  });

  group('PurchaseItem & MWA Cost Calculation', () {
    test('calculates totalBaseQuantity with packaging unit multiplier', () {
      final item = PurchaseItem(
        id: 'pi-1',
        purchaseId: 'p-1',
        productId: 'prod-1',
        productName: 'حليب كرتونة',
        unitId: 'u-carton',
        unitName: 'كرتونة',
        quantity: Quantity.integer(5), // 5 cartons
        baseUnitMultiplier: 12, // 12 bottles per carton
        unitCost: const Money(24000), // 240.00 EGP per carton
        totalCost: const Money(120000), // 1200.00 EGP
        createdAt: DateTime.now(),
      );

      // 5 * 12 = 60 base bottles
      expect(item.totalBaseQuantity.rawValue, equals(60));
      expect(item.totalBaseQuantity.toDouble(), equals(60.0));
    });

    test('recalculates MWA cost correctly when existing stock is 0', () {
      // 10 base items purchased for 150.00 EGP (15.00 EGP each)
      final item = PurchaseItem(
        id: 'pi-1',
        purchaseId: 'p-1',
        productId: 'prod-1',
        productName: 'منتج جديد',
        unitId: 'u-piece',
        unitName: 'قطعة',
        quantity: Quantity.integer(10),
        baseUnitMultiplier: 1,
        unitCost: const Money(1500),
        totalCost: const Money(15000),
        createdAt: DateTime.now(),
      );

      final mwa = item.calculateMovingWeightedAverage(
        existingQuantity: Quantity.zero(),
        existingAverageCost: const Money(0),
      );

      // Cost per base unit = 15000 / 10 = 1500 (15.00 EGP)
      expect(mwa.minorUnits, equals(1500));
    });

    test('recalculates MWA cost correctly with existing positive stock', () {
      // Existing: 10 units @ 10.00 EGP (Value = 100.00 EGP = 10000 minor)
      // Incoming: 10 units @ 20.00 EGP (Value = 200.00 EGP = 20000 minor)
      // Total Value = 300.00 EGP (30000 minor), Total Qty = 20
      // New Average = 300.00 / 20 = 15.00 EGP (1500 minor)
      final item = PurchaseItem(
        id: 'pi-1',
        purchaseId: 'p-1',
        productId: 'prod-1',
        productName: 'منتج أ',
        unitId: 'u-piece',
        unitName: 'قطعة',
        quantity: Quantity.integer(10),
        baseUnitMultiplier: 1,
        unitCost: const Money(2000),
        totalCost: const Money(20000),
        createdAt: DateTime.now(),
      );

      final mwa = item.calculateMovingWeightedAverage(
        existingQuantity: Quantity.integer(10),
        existingAverageCost: const Money(1000), // 10.00 EGP
      );

      expect(mwa.minorUnits, equals(1500));
    });

    test('recalculates MWA cost correctly with packaging multiplier and fractional weights', () {
      // Existing: 5 kg @ 80.00 EGP (8000 minor) -> Value = 400.00 EGP (40000 minor)
      // Incoming: 1 sack of 25 kg @ 1750.00 EGP (175000 minor) (70.00 EGP/kg)
      // Base Qty Incoming: 1 * 25 = 25 kg
      // Total Qty: 5 + 25 = 30 kg
      // Total Value: 400.00 + 1750.00 = 2150.00 EGP (215000 minor)
      // New Average per kg: 215000 / 30 = 7166 minor units (71.66 EGP)
      final item = PurchaseItem(
        id: 'pi-1',
        purchaseId: 'p-1',
        productId: 'prod-rice',
        productName: 'أرز شيكارة',
        unitId: 'u-sack',
        unitName: 'شيكارة',
        quantity: Quantity(1000, scale: 1000), // 1 sack
        baseUnitMultiplier: 25, // 25 kg in sack
        unitCost: const Money(175000),
        totalCost: const Money(175000),
        createdAt: DateTime.now(),
      );

      final mwa = item.calculateMovingWeightedAverage(
        existingQuantity: Quantity(5000, scale: 1000), // 5 kg
        existingAverageCost: const Money(8000),
      );

      // (40000 + 175000) * 1000 ~/ 30000 = 215000000 ~/ 30000 = 7166
      expect(mwa.minorUnits, equals(7166));
    });
  });

  group('PurchaseCart & Line Items', () {
    const testUnit = Unit(
      id: 'u-1',
      merchantId: 'm-1',
      name: 'قطعة',
      symbol: 'ق',
      scale: 1,
    );

    final testProduct = Product(
      id: 'prod-1',
      merchantId: 'm-1',
      name: 'زيت عباد',
      sku: 'OIL-100',
      barcode: '6220001',
      baseUnit: testUnit,
      purchaseCost: const Money(5000), // 50.00 EGP
      defaultSellingPrice: const Money(6500), // 65.00 EGP
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    test('adds items and recalculates subtotal and total', () {
      var cart = PurchaseCart();
      expect(cart.isEmpty, isTrue);

      cart = cart.addItem(
        product: testProduct,
        unit: testUnit,
        quantity: Quantity.integer(4),
        customCost: const Money(5000),
      );

      expect(cart.items.length, equals(1));
      expect(cart.subtotal.minorUnits, equals(20000)); // 200.00 EGP
      expect(cart.total.minorUnits, equals(20000));

      // Adding identical product with same unit and cost should merge quantity
      cart = cart.addItem(
        product: testProduct,
        unit: testUnit,
        quantity: Quantity.integer(2),
        customCost: const Money(5000),
      );

      expect(cart.items.length, equals(1));
      expect(cart.items.first.quantity.toDouble(), equals(6.0));
      expect(cart.subtotal.minorUnits, equals(30000)); // 300.00 EGP
    });

    test('handles discounts and tax correctly', () {
      var cart = PurchaseCart().addItem(
        product: testProduct,
        unit: testUnit,
        quantity: Quantity.integer(10), // 500.00 EGP
        customCost: const Money(5000),
      );

      // Apply line discount
      final itemId = cart.items.first.id;
      cart = cart.updateItemDiscount(itemId, const Money(2000)); // 20.00 EGP line discount
      expect(cart.subtotal.minorUnits, equals(48000)); // 480.00 EGP

      // Apply invoice discount and tax
      cart = cart.setInvoiceDiscount(const Money(3000)); // 30.00 EGP invoice discount
      cart = cart.setTaxAmount(const Money(1000)); // 10.00 EGP tax
      // Total = 480.00 - 30.00 + 10.00 = 460.00 EGP (46000 minor)
      expect(cart.total.minorUnits, equals(46000));
    });

    test('updates quantity and removes item when set to zero', () {
      var cart = PurchaseCart().addItem(
        product: testProduct,
        unit: testUnit,
        quantity: Quantity.integer(5),
      );

      final itemId = cart.items.first.id;
      cart = cart.updateItemQuantity(itemId, Quantity.integer(2));
      expect(cart.items.first.quantity.rawValue, equals(2));

      // Set to zero
      cart = cart.updateItemQuantity(itemId, Quantity.zero());
      expect(cart.isEmpty, isTrue);
    });
  });

  group('PurchasePayment Entity', () {
    test('creates payment with standard payment methods', () {
      final payment = PurchasePayment(
        id: 'pp-1',
        merchantId: 'm-1',
        branchId: 'b-1',
        purchaseId: 'p-1',
        paymentMethod: PaymentMethod.cash,
        amount: const Money(50000),
        moneyAccountId: 'acc-cash-1',
        notes: 'دفعة نقدية من الخزينة الرئيسية',
        createdAt: DateTime.now(),
      );

      expect(payment.paymentMethod, equals(PaymentMethod.cash));
      expect(payment.amount.minorUnits, equals(50000));
      expect(payment.moneyAccountId, equals('acc-cash-1'));
    });
  });
}
