import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/models/unit.dart';
import 'package:mini_business_os/features/sales/domain/models/cart.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_invoice.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_payment.dart';

void main() {
  group('Sales Domain Models & Cart Engine Unit Tests', () {
    final testUnitPiece = Unit(
      id: 'u-piece',
      merchantId: 'm-1',
      name: 'قطعة',
      symbol: 'قطعة',
      scale: 1,
    );

    final testUnitMeter = Unit(
      id: 'u-meter',
      merchantId: 'm-1',
      name: 'متر',
      symbol: 'م',
      scale: 1000,
    );

    final testProductDiscrete = Product(
      id: 'p-discrete',
      merchantId: 'm-1',
      name: 'زرار بدلة عاج',
      baseUnit: testUnitPiece,
      defaultSellingPrice: const Money(500), // 5.00 EGP
      purchaseCost: const Money(300), // 3.00 EGP
    );

    final testProductFractional = Product(
      id: 'p-fractional',
      merchantId: 'm-1',
      name: 'قماش فازلين تطريز',
      baseUnit: testUnitMeter,
      defaultSellingPrice: const Money(6000), // 60.00 EGP per meter
      purchaseCost: const Money(4000),
    );

    test('Cart starts empty with general cash customer', () {
      final cart = Cart();
      expect(cart.isEmpty, true);
      expect(cart.items.length, 0);
      expect(cart.customerId, 'cust-general-cash');
      expect(cart.customerName, 'عميل نقدي عام');
      expect(cart.subtotal, Money.zero());
      expect(cart.total, Money.zero());
    });

    test('Cart correctly computes subtotal for discrete products', () {
      var cart = Cart();
      cart = cart.addItem(
        product: testProductDiscrete,
        unit: testUnitPiece,
        quantity: Quantity.integer(3),
      );

      expect(cart.items.length, 1);
      expect(cart.subtotal, const Money(1500)); // 3 * 5.00 = 15.00 EGP
      expect(cart.total, const Money(1500));
    });

    test('Cart correctly computes subtotal for fractional products without floats', () {
      var cart = Cart();
      // 2.500 meters at 60.00 EGP/m -> 150.00 EGP
      cart = cart.addItem(
        product: testProductFractional,
        unit: testUnitMeter,
        quantity: Quantity.fromDouble(2.5, scale: 1000),
      );

      expect(cart.items.length, 1);
      expect(cart.subtotal, const Money(15000)); // 150.00 EGP
      expect(cart.total, const Money(15000));
    });

    test('Adding same product with same unit increments quantity', () {
      var cart = Cart();
      cart = cart.addItem(
        product: testProductDiscrete,
        unit: testUnitPiece,
        quantity: Quantity.integer(2),
      );

      cart = cart.addItem(
        product: testProductDiscrete,
        unit: testUnitPiece,
        quantity: Quantity.integer(3),
      );

      expect(cart.items.length, 1);
      expect(cart.items.first.quantity.rawValue, 5);
      expect(cart.total, const Money(2500)); // 5 * 5.00 = 25.00 EGP
    });

    test('Cart supports packaging units multiplier (e.g. Box of 12)', () {
      final boxUnit = Unit(
        id: 'u-box',
        merchantId: 'm-1',
        name: 'علبة (12 قطعة)',
        symbol: 'علبة',
        scale: 1,
      );

      var cart = Cart();
      // Box priced at 50.00 EGP containing 12 pieces
      cart = cart.addItem(
        product: testProductDiscrete,
        unit: boxUnit,
        quantity: Quantity.integer(2),
        customPrice: const Money(5000), // 50.00 EGP per box
        baseUnitMultiplier: 12,
      );

      expect(cart.items.first.baseUnitMultiplier, 12);
      expect(cart.items.first.totalBaseQuantity.rawValue, 24); // 2 boxes * 12 = 24 pieces
      expect(cart.total, const Money(10000)); // 2 * 50.00 = 100.00 EGP
    });

    test('Cart applies line discounts and invoice discount accurately', () {
      var cart = Cart();
      cart = cart.addItem(
        product: testProductDiscrete,
        unit: testUnitPiece,
        quantity: Quantity.integer(10), // 10 * 5.00 = 50.00 EGP
      );

      final itemId = cart.items.first.id;
      // 5.00 EGP line discount
      cart = cart.updateItemDiscount(itemId, const Money(500));
      expect(cart.subtotal, const Money(4500)); // 50 - 5 = 45.00 EGP

      // 10.00 EGP overall invoice discount
      cart = cart.applyInvoiceDiscount(const Money(1000));
      expect(cart.total, const Money(3500)); // 45 - 10 = 35.00 EGP
    });

    test('SaleInvoice evaluates payment status and credit debt accurately', () {
      final invoicePaid = SaleInvoice(
        id: 's-1',
        merchantId: 'm-1',
        branchId: 'b-1',
        invoiceNumber: 'INV-0001',
        customerId: 'c-1',
        subtotal: const Money(10000),
        discountAmount: Money.zero(),
        taxAmount: Money.zero(),
        totalAmount: const Money(10000),
        paidAmount: const Money(10000),
        remainingAmount: Money.zero(),
        paymentStatus: PaymentStatus.paid,
        status: SaleStatus.completed,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      expect(invoicePaid.isFullyPaid, true);
      expect(invoicePaid.isCreditSale, false);

      final invoicePartial = SaleInvoice(
        id: 's-2',
        merchantId: 'm-1',
        branchId: 'b-1',
        invoiceNumber: 'INV-0002',
        customerId: 'c-1',
        subtotal: const Money(10000),
        discountAmount: Money.zero(),
        taxAmount: Money.zero(),
        totalAmount: const Money(10000),
        paidAmount: const Money(4000),
        remainingAmount: const Money(6000),
        paymentStatus: PaymentStatus.partiallyPaid,
        status: SaleStatus.completed,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      expect(invoicePartial.isFullyPaid, false);
      expect(invoicePartial.isCreditSale, true);
    });

    test('SalePayment and PaymentMethod provide localized Arabic names', () {
      expect(PaymentMethod.cash.arabicName, 'نقداً (كاش)');
      expect(PaymentMethod.instapay.arabicName, 'إنستاباي (InstaPay)');
      expect(PaymentMethod.wallet.arabicName, 'محفظة إلكترونية (كاش)');
      expect(PaymentMethod.card.arabicName, 'بطاقة بنكية / فيزا');
    });
  });
}
