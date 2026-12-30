import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/money/currency.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/manufacturing/domain/models/bill_of_material.dart';
import 'package:mini_business_os/features/manufacturing/domain/models/mrp_plan.dart';
import 'package:mini_business_os/features/manufacturing/domain/services/mrp_calculator.dart';
import 'package:mini_business_os/features/products/domain/models/product_item_type.dart';

void main() {
  test(
    'computes open-order shortages, reorder gaps, and SAR costs accurately',
    () {
      final products = <String, MrpProductSnapshot>{
        'raw-a': const MrpProductSnapshot(
          productId: 'raw-a',
          productName: 'خامة أ',
          itemType: ProductItemType.rawMaterial,
          unitId: 'u-kg',
          unitSymbol: 'كجم',
          unitScale: 1000,
          availableStock: Quantity(3000, scale: 1000), // 3 kg
          reorderLevel: Quantity(4000, scale: 1000), // 4 kg
          unitCost: Money(2000, currency: Currency.sar), // 20.00 SAR/kg
          lastSupplierId: 'sup-1',
          lastSupplierName: 'مورد 1',
        ),
        'raw-b': const MrpProductSnapshot(
          productId: 'raw-b',
          productName: 'خامة ب',
          itemType: ProductItemType.packaging,
          unitId: 'u-pc',
          unitSymbol: 'قطعة',
          unitScale: 1,
          availableStock: Quantity(2, scale: 1),
          reorderLevel: Quantity(10, scale: 1),
          unitCost: Money(500, currency: Currency.sar), // 5.00 SAR/pc
          lastSupplierId: 'sup-2',
          lastSupplierName: 'مورد 2',
        ),
      };

      final plan = MrpCalculator.compute(
        merchantId: 'm1',
        branchId: 'b1',
        currency: Currency.sar,
        generatedAt: DateTime.utc(2026, 12, 30),
        openWorkOrderCount: 2,
        products: products,
        openOrderDemands: const [
          MrpOpenOrderDemand(
            orderNumber: 'WO-0002',
            materialProductId: 'raw-a',
            remainingQuantity: Quantity(4000, scale: 1000), // 4 kg
          ),
          MrpOpenOrderDemand(
            orderNumber: 'WO-0001',
            materialProductId: 'raw-a',
            remainingQuantity: Quantity(3500, scale: 1000), // 3.5 kg
          ),
        ],
        activeBomsByOutputProduct: const {},
        bomsById: const {},
      );

      expect(plan.shortageItems.length, 1);
      final rawA = plan.shortageItems.single;
      expect(rawA.materialProductId, 'raw-a');
      expect(rawA.totalRequired, const Quantity(7500, scale: 1000));
      // avail 3.0 - req 7.5 => shortage 4.5, projected 0 => reorder gap 4.0 => recommended 8.5 kg
      expect(rawA.netShortage, const Quantity(4500, scale: 1000));
      expect(rawA.reorderGap, const Quantity(4000, scale: 1000));
      expect(rawA.recommendedPurchaseQuantity, const Quantity(8500, scale: 1000));
      // 8.5 kg * 20.00 SAR = 170.00 SAR
      expect(
        rawA.estimatedPurchaseCost,
        const Money(17000, currency: Currency.sar),
      );
      expect(rawA.drivingOrderNumbers, ['WO-0001', 'WO-0002']);

      expect(plan.reorderAlertItems.length, 1);
      final rawB = plan.reorderAlertItems.single;
      expect(rawB.materialProductId, 'raw-b');
      expect(rawB.netShortage, const Quantity(0, scale: 1));
      expect(rawB.reorderGap, const Quantity(8, scale: 1));
      expect(
        rawB.estimatedPurchaseCost,
        const Money(4000, currency: Currency.sar),
      );
      expect(
        plan.totalEstimatedPurchaseCost,
        const Money(21000, currency: Currency.sar),
      );

      // Single supplier -> prefill keeps supplierId
      final singleSupPrefill = plan.toPurchasePrefill(
        materialProductIds: {'raw-a'},
      );
      expect(singleSupPrefill.supplierId, 'sup-1');
      expect(singleSupPrefill.lines.length, 1);

      // Different suppliers -> prefill clears supplierId
      final multiSupPrefill = plan.toPurchasePrefill(
        materialProductIds: {'raw-a', 'raw-b'},
      );
      expect(multiSupPrefill.supplierId, isNull);
      expect(multiSupPrefill.lines.length, 2);
    },
  );

  test(
    'explodes multi-level BOM with waste allowance and nets semi-finished stock',
    () {
      final products = <String, MrpProductSnapshot>{
        'fin': const MrpProductSnapshot(
          productId: 'fin',
          productName: 'منتج نهائي',
          itemType: ProductItemType.finishedGood,
          unitId: 'u-pc',
          unitSymbol: 'قطعة',
          unitScale: 1,
          availableStock: Quantity(0, scale: 1),
          unitCost: Money(0, currency: Currency.sar),
        ),
        'semi': const MrpProductSnapshot(
          productId: 'semi',
          productName: 'نصف مصنّع',
          itemType: ProductItemType.semiFinished,
          unitId: 'u-pc',
          unitSymbol: 'قطعة',
          unitScale: 1,
          availableStock: Quantity(3, scale: 1), // covers 3 of 10 needed
          unitCost: Money(0, currency: Currency.sar),
        ),
        'raw': const MrpProductSnapshot(
          productId: 'raw',
          productName: 'خامة أساسية',
          itemType: ProductItemType.rawMaterial,
          unitId: 'u-kg',
          unitSymbol: 'كجم',
          unitScale: 1000,
          availableStock: Quantity(2000, scale: 1000), // 2.000 kg available
          unitCost: Money(1000, currency: Currency.sar), // 10.00 SAR/kg
        ),
      };

      const semiBom = BillOfMaterial(
        id: 'bom-semi',
        merchantId: 'm1',
        branchId: 'b1',
        outputProductId: 'semi',
        outputUnitId: 'u-pc',
        outputQuantity: Quantity(1, scale: 1),
        name: 'وصفة نصف مصنّع',
        standardOverhead: Money(0, currency: Currency.sar),
        items: [
          BomItem(
            id: 'bi-raw',
            bomId: 'bom-semi',
            materialProductId: 'raw',
            unitId: 'u-kg',
            quantity: Quantity(1000, scale: 1000), // 1 kg
            wasteAllowanceBps: 1000, // +10% => 1.1 kg per semi-finished pc
          ),
        ],
      );
      const finBom = BillOfMaterial(
        id: 'bom-fin',
        merchantId: 'm1',
        branchId: 'b1',
        outputProductId: 'fin',
        outputUnitId: 'u-pc',
        outputQuantity: Quantity(1, scale: 1),
        name: 'وصفة نهائي',
        standardOverhead: Money(0, currency: Currency.sar),
        items: [
          BomItem(
            id: 'bi-semi',
            bomId: 'bom-fin',
            materialProductId: 'semi',
            unitId: 'u-pc',
            quantity: Quantity(2, scale: 1), // 2 semi per fin
          ),
        ],
      );

      final plan = MrpCalculator.compute(
        merchantId: 'm1',
        branchId: 'b1',
        currency: Currency.sar,
        generatedAt: DateTime.utc(2026, 12, 30),
        openWorkOrderCount: 0,
        products: products,
        openOrderDemands: const [],
        activeBomsByOutputProduct: {'semi': semiBom, 'fin': finBom},
        bomsById: {'bom-semi': semiBom, 'bom-fin': finBom},
        simulatedTargets: const [
          MrpDemandTarget(
            productId: 'fin',
            bomId: 'bom-fin',
            targetQuantity: Quantity(5, scale: 1), // needs 10 semi; 3 in stock => make 7
          ),
        ],
      );

      // 7 semi * 1.1 kg = 7.700 kg required; 2.000 kg avail => 5.700 kg shortage
      final raw = plan.items.single;
      expect(raw.materialProductId, 'raw');
      expect(raw.simulatedDemandRequirement, const Quantity(7700, scale: 1000));
      expect(raw.netShortage, const Quantity(5700, scale: 1000));
      expect(
        raw.estimatedPurchaseCost,
        const Money(5700, currency: Currency.sar),
      );
    },
  );

  test('guards against circular BOM references without overflowing', () {
    final products = <String, MrpProductSnapshot>{
      'a': const MrpProductSnapshot(
        productId: 'a',
        productName: 'A',
        itemType: ProductItemType.semiFinished,
        unitId: 'u-pc',
        unitSymbol: 'pc',
        unitScale: 1,
        availableStock: Quantity(0, scale: 1),
        unitCost: Money(100, currency: Currency.sar),
      ),
      'b': const MrpProductSnapshot(
        productId: 'b',
        productName: 'B',
        itemType: ProductItemType.semiFinished,
        unitId: 'u-pc',
        unitSymbol: 'pc',
        unitScale: 1,
        availableStock: Quantity(0, scale: 1),
        unitCost: Money(100, currency: Currency.sar),
      ),
    };
    const bomA = BillOfMaterial(
      id: 'bom-a',
      merchantId: 'm1',
      branchId: 'b1',
      outputProductId: 'a',
      outputUnitId: 'u-pc',
      outputQuantity: Quantity(1, scale: 1),
      name: 'BOM A',
      standardOverhead: Money(0, currency: Currency.sar),
      items: [
        BomItem(
          id: 'bi-b',
          bomId: 'bom-a',
          materialProductId: 'b',
          unitId: 'u-pc',
          quantity: Quantity(1, scale: 1),
        ),
      ],
    );
    const bomB = BillOfMaterial(
      id: 'bom-b',
      merchantId: 'm1',
      branchId: 'b1',
      outputProductId: 'b',
      outputUnitId: 'u-pc',
      outputQuantity: Quantity(1, scale: 1),
      name: 'BOM B',
      standardOverhead: Money(0, currency: Currency.sar),
      items: [
        BomItem(
          id: 'bi-a',
          bomId: 'bom-b',
          materialProductId: 'a',
          unitId: 'u-pc',
          quantity: Quantity(1, scale: 1),
        ),
      ],
    );

    final plan = MrpCalculator.compute(
      merchantId: 'm1',
      branchId: 'b1',
      currency: Currency.sar,
      generatedAt: DateTime.utc(2026, 12, 30),
      openWorkOrderCount: 0,
      products: products,
      openOrderDemands: const [],
      activeBomsByOutputProduct: {'a': bomA, 'b': bomB},
      bomsById: {'bom-a': bomA, 'bom-b': bomB},
      simulatedTargets: const [
        MrpDemandTarget(
          productId: 'a',
          bomId: 'bom-a',
          targetQuantity: Quantity(2, scale: 1),
        ),
      ],
    );

    expect(plan.items, isNotEmpty);
    expect(plan.shortageItems.single.materialProductId, 'a');
  });
}
