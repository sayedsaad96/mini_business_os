import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/returns/domain/models/exchange_cart.dart';
import 'package:mini_business_os/features/returns/domain/models/return_enums.dart';
import 'package:mini_business_os/features/returns/domain/models/return_item_record.dart';
import 'package:mini_business_os/features/returns/domain/models/return_record.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_item.dart';

void main() {
  group('Returns Domain Models Unit Tests', () {
    test('copy retains source sale line', () {
      final item = ReturnItemRecord(
        id: 'r', returnId: 'ret', productId: 'p', productName: 'P',
        quantity: const Quantity(1), unitCost: const Money(0),
        unitPrice: const Money(0), totalAmount: const Money(0),
        sourceInvoiceItemId: 'line',
      );
      expect(item.copyWith(quantity: const Quantity(2)).sourceInvoiceItemId, 'line');
    });
    test('ReturnItemRecord correctly calculates baseQuantity with multiplier', () {
      final item = ReturnItemRecord(
        id: 'ri-1',
        returnId: 'ret-1',
        productId: 'prod-1',
        productName: 'كرتونة عصير',
        unitId: 'u-box',
        unitName: 'كرتونة',
        baseUnitMultiplier: 12,
        quantity: const Quantity(2000), // 2 boxes
        unitCost: const Money(1000),
        unitPrice: const Money(1500),
        totalAmount: const Money(3000),
        condition: ReturnCondition.resaleable,
      );

      expect(item.baseQuantity.rawValue, 24000); // 2 * 12 = 24 base units
    });

    test('ReturnRecord stores financial and audit fields with zero-float precision', () {
      final now = DateTime.now();
      final ret = ReturnRecord(
        id: 'ret-1',
        merchantId: 'm-1',
        branchId: 'b-1',
        returnNumber: 'RET-0001',
        returnType: ReturnType.saleReturn,
        sourceInvoiceId: 'inv-1',
        sourceInvoiceNumber: 'INV-0001',
        partyId: 'cust-1',
        partyName: 'محمد أحمد',
        subtotal: const Money(15000),
        taxAmount: const Money(0),
        totalAmount: const Money(15000),
        refundMethod: RefundMethod.cash,
        moneyAccountId: 'acc-1',
        condition: ReturnCondition.resaleable,
        createdAt: now,
      );

      expect(ret.totalAmount.minorUnits, 15000);
      expect(ret.refundMethod, RefundMethod.cash);
      expect(ret.condition, ReturnCondition.resaleable);
    });

    test('ExchangeCart calculates delta when replacement costs more (customer pays)', () {
      final returnItem = ReturnItemRecord(
        id: 'ri-1',
        returnId: 'ret-1',
        productId: 'prod-1',
        productName: 'تيشيرت مقاس M',
        quantity: const Quantity(1000),
        unitCost: const Money(10000),
        unitPrice: const Money(15000),
        totalAmount: const Money(15000), // 150 EGP
      );

      final replacementItem = SaleItem(
        id: 'si-1',
        saleId: 'sale-1',
        productId: 'prod-2',
        productName: 'قميص كلاسيك',
        unitId: 'u-piece',
        unitName: 'قطعة',
        quantity: const Quantity(1000),
        unitPrice: const Money(20000),
        totalPrice: const Money(20000), // 200 EGP
        createdAt: DateTime.now(),
      );

      final cart = ExchangeCart(
        returnedItems: [returnItem],
        replacementItems: [replacementItem],
      );

      expect(cart.returnTotal, const Money(15000));
      expect(cart.replacementTotal, const Money(20000));
      expect(cart.netDifference, const Money(5000)); // +50 EGP
      expect(cart.customerPaysDifference, true);
      expect(cart.storeRefundsDifference, false);
      expect(cart.isEvenExchange, false);
      expect(cart.absoluteDifference, const Money(5000));
    });

    test('ExchangeCart calculates delta when replacement costs less (store refunds)', () {
      final returnItem = ReturnItemRecord(
        id: 'ri-1',
        returnId: 'ret-1',
        productId: 'prod-1',
        productName: 'بنطلون جينز',
        quantity: const Quantity(1000),
        unitCost: const Money(20000),
        unitPrice: const Money(30000),
        totalAmount: const Money(30000), // 300 EGP
      );

      final replacementItem = SaleItem(
        id: 'si-1',
        saleId: 'sale-1',
        productId: 'prod-2',
        productName: 'حزام جلد',
        unitId: 'u-piece',
        unitName: 'قطعة',
        quantity: const Quantity(1000),
        unitPrice: const Money(10000),
        totalPrice: const Money(10000), // 100 EGP
        createdAt: DateTime.now(),
      );

      final cart = ExchangeCart(
        returnedItems: [returnItem],
        replacementItems: [replacementItem],
      );

      expect(cart.returnTotal, const Money(30000));
      expect(cart.replacementTotal, const Money(10000));
      expect(cart.netDifference, const Money(-20000)); // -200 EGP
      expect(cart.customerPaysDifference, false);
      expect(cart.storeRefundsDifference, true);
      expect(cart.isEvenExchange, false);
      expect(cart.absoluteDifference, const Money(20000));
    });

    test('ExchangeCart detects even swap with zero variance', () {
      final returnItem = ReturnItemRecord(
        id: 'ri-1',
        returnId: 'ret-1',
        productId: 'prod-1',
        productName: 'صنف أ',
        quantity: const Quantity(1000),
        unitCost: const Money(5000),
        unitPrice: const Money(8000),
        totalAmount: const Money(8000),
      );

      final replacementItem = SaleItem(
        id: 'si-1',
        saleId: 'sale-1',
        productId: 'prod-2',
        productName: 'صنف ب',
        unitId: 'u-piece',
        unitName: 'قطعة',
        quantity: const Quantity(1000),
        unitPrice: const Money(8000),
        totalPrice: const Money(8000),
        createdAt: DateTime.now(),
      );

      final cart = ExchangeCart(
        returnedItems: [returnItem],
        replacementItems: [replacementItem],
      );

      expect(cart.netDifference, const Money(0));
      expect(cart.isEvenExchange, true);
      expect(cart.customerPaysDifference, false);
      expect(cart.storeRefundsDifference, false);
    });

    test('ReturnEnums correctly serialize and parse Arabic labels', () {
      expect(ReturnCondition.fromString('damaged'), ReturnCondition.damaged);
      expect(ReturnCondition.fromString('resaleable'), ReturnCondition.resaleable);
      expect(ReturnCondition.damaged.displayName, 'تالف / هالك');

      expect(RefundMethod.fromString('cash'), RefundMethod.cash);
      expect(RefundMethod.fromString('customer_balance'), RefundMethod.customerBalance);
      expect(RefundMethod.fromString('bank'), RefundMethod.bank);
      expect(RefundMethod.fromString('exchange'), RefundMethod.exchange);
      expect(RefundMethod.customerBalance.toDbString(), 'customer_balance');

      expect(ReturnType.fromString('sale_return'), ReturnType.saleReturn);
      expect(ReturnType.fromString('purchase_return'), ReturnType.purchaseReturn);
      expect(ReturnType.saleReturn.toDbString(), 'sale_return');

      expect(InvoiceStatus.fromString('completed'), InvoiceStatus.completed);
      expect(InvoiceStatus.fromString('cancelled'), InvoiceStatus.cancelled);
      expect(InvoiceStatus.fromString('partially_returned'), InvoiceStatus.partiallyReturned);
      expect(InvoiceStatus.fromString('fully_returned'), InvoiceStatus.fullyReturned);
    });
  });
}
