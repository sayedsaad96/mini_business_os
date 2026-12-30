import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/money/currency.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/manufacturing/domain/models/bill_of_material.dart';
import 'package:mini_business_os/features/manufacturing/domain/services/bom_cost_calculator.dart';

void main() {
  test(
    'estimates exact SAR batch and unit cost with fractional quantities, line waste, header waste, and overhead',
    () {
      // Material A: 1.500 kg @ 20.00 SAR, line waste 10% -> effective 1.650 kg -> base 30.00, line waste 3.00
      // Material B: 2.000 m @ 10.00 SAR, line waste 0% -> base 20.00
      // Effective materials = 53.00 SAR
      // Header expected waste 5% of 53.00 = 2.65 SAR
      // Total waste = 3.00 + 2.65 = 5.65 SAR
      // Overhead = 10.00 SAR
      // Total batch = 50.00 + 5.65 + 10.00 = 65.65 SAR
      // Output yield = 2 units -> unit cost = 32.83 SAR (3283 minor, half-up from 3282.5)
      // Selling price = 50.00 SAR -> margin = 17.17 SAR (34.34%)
      const bom = BillOfMaterial(
        id: 'bom-1',
        merchantId: 'm-1',
        branchId: 'b-1',
        outputProductId: 'out-1',
        outputUnitId: 'u-pc',
        outputQuantity: Quantity(2, scale: 1),
        name: 'وصفة اختبار',
        expectedWasteBps: 500,
        standardOverhead: Money(1000, currency: Currency.sar),
        outputSellingPrice: Money(5000, currency: Currency.sar),
        items: [
          BomItem(
            id: 'i-1',
            bomId: 'bom-1',
            materialProductId: 'mat-a',
            unitId: 'u-kg',
            quantity: Quantity(1500, scale: 1000),
            wasteAllowanceBps: 1000,
            materialUnitCost: Money(2000, currency: Currency.sar),
          ),
          BomItem(
            id: 'i-2',
            bomId: 'bom-1',
            materialProductId: 'mat-b',
            unitId: 'u-m',
            quantity: Quantity(2000, scale: 1000),
            materialUnitCost: Money(1000, currency: Currency.sar),
          ),
        ],
      );

      final estimate = BomCostCalculator.estimate(bom, currency: Currency.sar);
      expect(estimate.materialsCost, const Money(5000, currency: Currency.sar));
      expect(estimate.wasteCost, const Money(565, currency: Currency.sar));
      expect(estimate.overheadCost, const Money(1000, currency: Currency.sar));
      expect(
        estimate.totalBatchCost,
        const Money(6565, currency: Currency.sar),
      );
      expect(
        estimate.unitStandardCost,
        const Money(3283, currency: Currency.sar),
      );
      expect(
        estimate.estimatedUnitMargin,
        const Money(1717, currency: Currency.sar),
      );
      expect(estimate.estimatedMarginPercent, closeTo(34.34, 0.01));
    },
  );

  test(
    'detects direct, 2-hop, and 3-hop circular BOM dependencies while allowing valid diamond DAGs',
    () {
      expect(
        BomCostCalculator.hasCircularDependency(
          outputProductId: 'A',
          directMaterialIds: ['A'],
          existingBomGraph: const {},
        ),
        isTrue,
      );

      expect(
        BomCostCalculator.hasCircularDependency(
          outputProductId: 'A',
          directMaterialIds: ['B'],
          existingBomGraph: {
            'B': {'A'},
          },
        ),
        isTrue,
      );

      expect(
        BomCostCalculator.hasCircularDependency(
          outputProductId: 'A',
          directMaterialIds: ['B'],
          existingBomGraph: {
            'B': {'C'},
            'C': {'A'},
          },
        ),
        isTrue,
      );

      // Valid diamond DAG: A -> {B, C}, B -> D, C -> D
      expect(
        BomCostCalculator.hasCircularDependency(
          outputProductId: 'A',
          directMaterialIds: ['B', 'C'],
          existingBomGraph: {
            'B': {'D'},
            'C': {'D'},
          },
        ),
        isFalse,
      );
    },
  );
}
