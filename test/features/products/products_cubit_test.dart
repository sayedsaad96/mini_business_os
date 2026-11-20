import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/products/data/repositories/product_repository_impl.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/presentation/cubit/products_cubit.dart';
import 'package:mini_business_os/features/products/presentation/cubit/products_state.dart';

void main() {
  late AppDatabase db;
  late ProductRepositoryImpl productRepo;
  late ProductsCubit cubit;
  const merchantId = 'm-test';
  const branchId = 'b-test';

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    productRepo = ProductRepositoryImpl(db);
    cubit = ProductsCubit(productRepo, merchantId: merchantId, branchId: branchId);

    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(id: merchantId, merchantCode: 'M01', businessName: 'محل البركة', businessPreset: 'garment_supplies'),
        );
    await db.into(db.branches).insert(
          BranchesCompanion.insert(id: branchId, merchantId: merchantId, branchCode: 'B01', name: 'الفرع الرئيسي'),
        );
    await productRepo.seedDefaultsIfEmpty(BusinessPreset.garmentSupplies, merchantId: merchantId, branchId: branchId);
  });

  tearDown(() async {
    await cubit.close();
    await db.close();
  });

  group('ProductsCubit Unit Tests', () {
    test('initial state is ProductsInitial', () {
      expect(cubit.state, isA<ProductsInitial>());
    });

    test('loadProducts emits Loading then Loaded with categories and units', () async {
      expectLater(
        cubit.stream,
        emitsInOrder([
          isA<ProductsLoading>(),
          isA<ProductsLoaded>(),
        ]),
      );

      await cubit.loadProducts();

      final loaded = cubit.state as ProductsLoaded;
      expect(loaded.categories.length, greaterThanOrEqualTo(5));
      expect(loaded.units.length, greaterThanOrEqualTo(6));
      expect(loaded.products, isEmpty);
    });

    test('saveProduct saves product and updates state', () async {
      final units = await productRepo.getUnits(merchantId: merchantId, branchId: branchId);
      final meter = units.firstWhere((u) => u.name == 'متر');

      final product = Product(
        id: 'p-1',
        merchantId: merchantId,
        branchId: branchId,
        name: 'قماش روزالين كحلي',
        baseUnit: meter,
        defaultSellingPrice: const Money(8500),
        purchaseCost: const Money(6000),
      );

      await cubit.saveProduct(
        product,
        branchId: branchId,
        initialStock: const Quantity(25000, scale: 1000), // 25 meters
      );

      expect(cubit.state, isA<ProductsLoaded>());
      final loaded = cubit.state as ProductsLoaded;
      expect(loaded.products.length, equals(1));
      expect(loaded.products.first.name, equals('قماش روزالين كحلي'));
    });

    test('surfaces a rejected opening stock save to the form', () async {
      final meter = (await productRepo.getUnits(merchantId: merchantId, branchId: branchId))
          .firstWhere((unit) => unit.name == 'متر');
      final product = Product(
        id: 'opening-stock', merchantId: merchantId, branchId: branchId, name: 'قماش',
        baseUnit: meter, defaultSellingPrice: const Money(200),
        purchaseCost: const Money(100),
      );

      await cubit.saveProduct(product, branchId: branchId,
          initialStock: const Quantity(1));
      await expectLater(cubit.saveProduct(product, branchId: branchId,
          initialStock: const Quantity(2)), throwsStateError);

      expect(cubit.state, isA<ProductsError>());
      final stock = await db.select(db.stockLevels).getSingle();
      expect(stock.currentQuantityValue, BigInt.from(1000));
    });
  });
}
