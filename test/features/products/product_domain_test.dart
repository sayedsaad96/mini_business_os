import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/products/domain/models/category.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/models/product_packaging_unit.dart';
import 'package:mini_business_os/features/products/domain/models/unit.dart';
import 'package:mini_business_os/features/products/domain/services/preset_catalog_seeder.dart';

void main() {
  group('Unit & Category Domain Models', () {
    test('Unit entity distinguishes discrete vs fractional scale', () {
      const piece = Unit(
        id: 'u-1',
        merchantId: 'm-1',
        name: 'قطعة',
        symbol: 'قطعة',
        scale: 1,
      );
      expect(piece.isDiscrete, isTrue);
      expect(piece.isFractional, isFalse);

      const meter = Unit(
        id: 'u-2',
        merchantId: 'm-1',
        name: 'متر',
        symbol: 'م',
        scale: 1000,
      );
      expect(meter.isDiscrete, isFalse);
      expect(meter.isFractional, isTrue);
    });

    test('Category entity supports Arabic name and equality', () {
      const cat1 = Category(id: 'c-1', merchantId: 'm-1', name: 'خيوط خياطة');
      const cat2 = Category(id: 'c-1', merchantId: 'm-1', name: 'خيوط خياطة');
      expect(cat1, equals(cat2));
    });
  });

  group('Product & Packaging Units Domain Models', () {
    test('ProductPackagingUnit converts package quantity to base quantity accurately', () {
      const box = Unit(id: 'u-box', merchantId: 'm-1', name: 'علبة', symbol: 'علبة', scale: 1);

      // 1 box = 12 spools
      const packUnit = ProductPackagingUnit(
        id: 'pu-1',
        productId: 'p-1',
        unit: box,
        conversionFactor: 12,
        barcode: '6221111111',
        sellingPrice: Money(15000), // 150.00 EGP per box
      );

      expect(packUnit.toBaseQuantityUnits(5), equals(60)); // 5 boxes = 60 spools
      expect(packUnit.conversionFactor, equals(12));
    });

    test('Product creates valid aggregate with base unit, Money prices and packaging units', () {
      const meter = Unit(id: 'u-meter', merchantId: 'm-1', name: 'متر', symbol: 'م', scale: 1000);
      const roll = Unit(id: 'u-roll', merchantId: 'm-1', name: 'ثوب', symbol: 'ثوب', scale: 1000);

      final product = Product(
        id: 'p-fabric',
        merchantId: 'm-1',
        name: 'قماش بطانة ستان تركي',
        barcode: '6229999999',
        baseUnit: meter,
        defaultSellingPrice: const Money(7500), // 75.00 EGP / meter
        purchaseCost: const Money(5000), // 50.00 EGP / meter
        minSellingPrice: const Money(6500),
        packagingUnits: const [
          ProductPackagingUnit(
            id: 'pu-roll',
            productId: 'p-fabric',
            unit: roll,
            conversionFactor: 50, // 1 roll = 50 meters
            sellingPrice: Money(350000), // 3500.00 EGP / roll
          ),
        ],
      );

      expect(product.name, equals('قماش بطانة ستان تركي'));
      expect(product.defaultSellingPrice.formatArabic(), equals('75.00 ج.م'));
      expect(product.packagingUnits.length, equals(1));
      expect(product.packagingUnits.first.unit.name, equals('ثوب'));
    });
  });

  group('PresetCatalogSeeder Service', () {
    test('seeds Garment Supplies beachhead units and categories with zero float precision', () {
      final presetData = PresetCatalogSeeder.getSeedData(
        preset: BusinessPreset.garmentSupplies,
        merchantId: 'merch-test',
      );

      expect(presetData.units.any((u) => u.name == 'قطعة' && u.scale == 1), isTrue);
      expect(presetData.units.any((u) => u.name == 'متر' && u.scale == 1000), isTrue);
      expect(presetData.units.any((u) => u.name == 'بكرة' && u.scale == 1), isTrue);
      expect(presetData.units.any((u) => u.name == 'دستة' && u.scale == 1), isTrue);
      expect(presetData.units.any((u) => u.name == 'علبة' && u.scale == 1), isTrue);
      expect(presetData.units.any((u) => u.name == 'ثوب' && u.scale == 1000), isTrue);

      expect(presetData.categories.any((c) => c.name.contains('خيوط')), isTrue);
      expect(presetData.categories.any((c) => c.name.contains('أزرار')), isTrue);
      expect(presetData.categories.any((c) => c.name.contains('سحابات')), isTrue);
      expect(presetData.categories.any((c) => c.name.contains('أقمشة')), isTrue);
    });

    test('seeds Supermarket units and categories', () {
      final presetData = PresetCatalogSeeder.getSeedData(
        preset: BusinessPreset.supermarket,
        merchantId: 'merch-test',
      );

      expect(presetData.units.any((u) => u.name == 'كيلو' && u.scale == 1000), isTrue);
      expect(presetData.units.any((u) => u.name == 'قطعة' && u.scale == 1), isTrue);
      expect(presetData.categories.any((c) => c.name.contains('ألبان')), isTrue);
    });

    test('seeds General Trade with both whole and fractional common units', () {
      final presetData = PresetCatalogSeeder.getSeedData(
        preset: BusinessPreset.generalTrade,
        merchantId: 'merch-test',
      );

      expect(presetData.units.any((u) => u.name == 'قطعة' && u.scale == 1), isTrue);
      expect(presetData.units.any((u) => u.name == 'علبة' && u.scale == 1), isTrue);
      expect(presetData.units.any((u) => u.name == 'كرتونة' && u.scale == 1), isTrue);
      expect(presetData.units.any((u) => u.name == 'طرد' && u.scale == 1), isTrue);
      expect(presetData.units.any((u) => u.name == 'متر' && u.scale == 1000), isTrue);
      expect(presetData.units.any((u) => u.name == 'كيلو' && u.scale == 1000), isTrue);
      expect(presetData.units.any((u) => u.name == 'لتر' && u.scale == 1000), isTrue);
    });
  });
}
