import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/inventory/domain/models/stock_level.dart';
import 'package:mini_business_os/features/inventory/domain/models/stock_movement.dart';

void main() {
  group('StockMovement Domain Model & Types', () {
    test('StockMovementType defines correct Arabic names and direction properties', () {
      expect(StockMovementType.opening.arabicName, equals('رصيد افتتاحي'));
      expect(StockMovementType.opening.isIncrement, isTrue);

      expect(StockMovementType.purchase.arabicName, equals('توريد مشتريات'));
      expect(StockMovementType.purchase.isIncrement, isTrue);

      expect(StockMovementType.sale.arabicName, equals('صرف مبيعات'));
      expect(StockMovementType.sale.isDecrement, isTrue);

      expect(StockMovementType.damage.arabicName, equals('هالك / تالف'));
      expect(StockMovementType.damage.isDecrement, isTrue);

      expect(StockMovementType.adjustmentIn.arabicName, equals('تسوية بالزيادة'));
      expect(StockMovementType.adjustmentIn.isIncrement, isTrue);

      expect(StockMovementType.adjustmentOut.arabicName, equals('تسوية بالعجز'));
      expect(StockMovementType.adjustmentOut.isDecrement, isTrue);
    });

    test('StockMovement creates valid transaction entry with Quantity and Money', () {
      final movement = StockMovement(
        id: 'sm-1',
        merchantId: 'm-1',
        branchId: 'b-1',
        productId: 'p-1',
        movementType: StockMovementType.damage,
        quantity: const Quantity(2500, scale: 1000), // 2.500 meters
        costPrice: const Money(4500), // 45.00 EGP
        referenceType: 'damage_report',
        notes: 'تلف من تسريب مياه',
        createdAt: DateTime(2026, 9, 8),
      );

      expect(movement.movementType, equals(StockMovementType.damage));
      expect(movement.quantity.rawValue, equals(2500));
      expect(movement.costPrice.formatArabic(), equals('45.00 ج.م'));
      expect(movement.notes, contains('تسريب مياه'));
    });
  });

  group('StockLevel Domain Model', () {
    test('StockLevel computes total inventory valuation deterministically without floats', () {
      final stockLevel = StockLevel(
        id: 'sl-1',
        merchantId: 'm-1',
        branchId: 'b-1',
        productId: 'p-thread',
        currentQuantity: Quantity.integer(20), // 20 spools
        averageCost: const Money(1200), // 12.00 EGP per spool
        lastCost: const Money(1250),
        updatedAt: DateTime(2026, 9, 8),
      );

      // 20 * 12.00 EGP = 240.00 EGP = 24000 minor units
      final valuation = stockLevel.totalValuation;
      expect(valuation.minorUnits, equals(24000));
      expect(valuation.formatArabic(), equals('240.00 ج.م'));
    });

    test('StockLevel computes valuation for fractional quantities (e.g. fabric in meters)', () {
      final stockLevel = StockLevel(
        id: 'sl-2',
        merchantId: 'm-1',
        branchId: 'b-1',
        productId: 'p-fabric',
        currentQuantity: const Quantity(50500, scale: 1000), // 50.500 meters
        averageCost: const Money(10000), // 100.00 EGP per meter
        lastCost: const Money(10000),
        updatedAt: DateTime(2026, 9, 8),
      );

      // 50.5 * 100 = 5050.00 EGP = 505000 minor units
      final valuation = stockLevel.totalValuation;
      expect(valuation.minorUnits, equals(505000));
      expect(valuation.formatArabic(), equals('5050.00 ج.م'));
    });
  });
}
