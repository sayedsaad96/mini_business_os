import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/app/app_theme.dart';

import '../../support/layout_fonts.dart';

import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/inventory/domain/repositories/production_repository.dart';
import 'package:mini_business_os/features/inventory/domain/repositories/stock_count_repository.dart';
import 'package:mini_business_os/features/inventory/presentation/screens/production_order_screen.dart';
import 'package:mini_business_os/features/inventory/presentation/screens/stock_count_screen.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/models/unit.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';

class Products implements ProductRepository {
  @override
  Future<List<Product>> getProducts({
    String? query,
    String? categoryId,
    String? merchantId,
    String? branchId,
    bool reviewOnly = false,
  }) async => [
    for (var i = 0; i < 30; i++)
      Product(
        id: 'p$i',
        merchantId: 'm',
        branchId: 'b',
        name: 'Long product name صنف طويل للغاية number $i',
        baseUnit: const Unit(id: 'u', merchantId: 'm', branchId: 'b', name: 'piece', symbol: 'pc'),
        defaultSellingPrice: const Money(999999999),
        purchaseCost: const Money(888888888),
      ),
  ];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Counts implements StockCountRepository {
  @override
  Future<List<StockCount>> listCounts(String branchId) async => [
    StockCount(
      id: 'c',
      branchId: 'b',
      status: StockCountStatus.review,
      blind: false,
      createdAt: DateTime(2026),
      items: [
        for (var i = 0; i < 30; i++)
          StockCountItem(
            productId: 'p$i',
            productName: 'Long product name صنف طويل للغاية number $i',
            snapshotQuantity: const Quantity(999999999),
            countedQuantity: const Quantity(888888888),
          ),
      ],
    ),
  ];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Production implements ProductionRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(loadLayoutFonts);
  for (final locale in [const Locale('ar'), const Locale('en')]) {
    for (final isCount in [true, false]) {
      testWidgets('${isCount ? 'stock count' : 'production'} compact ${locale.languageCode}', (tester) async {
        tester.view.physicalSize = const Size(320, 600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            locale: locale,
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: isCount
                ? StockCountScreen(branchId: 'b', repository: Counts(), products: Products())
                : ProductionOrderScreen(
                    merchantId: 'm',
                    branchId: 'b',
                    repository: Production(),
                    products: Products(),
                  ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (isCount) {
          await tester.tap(find.text(locale.languageCode == 'ar' ? 'بانتظار المراجعة' : 'Pending Review'));
          await tester.pumpAndSettle();
          expect(find.textContaining('Long product name'), findsWidgets);
          expect(tester.takeException(), isNull);
        }
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -500));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
