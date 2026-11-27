import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/inventory/presentation/screens/stock_count_screen.dart';
import 'package:mini_business_os/features/inventory/domain/repositories/stock_count_repository.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/models/unit.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';

class Counts implements StockCountRepository {
  StockCount? count;
  Set<String>? startedIds;
  bool? wasBlind;
  StockCount make(StockCountStatus status, {Quantity? quantity}) => StockCount(
    id: 'c',
    branchId: 'branch',
    status: status,
    blind: true,
    createdAt: DateTime(2026),
    items: [
      StockCountItem(
        productId: 'p',
        productName: 'صنف',
        snapshotQuantity: const Quantity(10000, scale: 1000),
        countedQuantity: quantity,
      ),
    ],
  );
  @override
  Future<List<StockCount>> listCounts(String branchId) async =>
      count == null ? [] : [count!];
  @override
  Future<StockCount> start({
    required String branchId,
    required Set<String> productIds,
    bool blind = false,
  }) async {
    startedIds = productIds;
    wasBlind = blind;
    return count = make(StockCountStatus.counting);
  }

  @override
  Future<StockCount> submit({
    required String countId,
    required Map<String, Quantity> quantities,
  }) async => count = make(StockCountStatus.review, quantity: quantities['p']);
  @override
  Future<StockCount> post(String countId) async => count = make(
    StockCountStatus.posted,
    quantity: count!.items.first.countedQuantity,
  );
  @override
  Future<StockCount> cancel(String countId) async =>
      count = make(StockCountStatus.cancelled);
}

class Products implements ProductRepository {
  String? requestedBranch;
  @override
  Future<List<Product>> getProducts({
    String? query,
    String? categoryId,
    String? merchantId,
    String? branchId,
    bool reviewOnly = false,
  }) async {
    requestedBranch = branchId;
    return [
    const Product(
      id: 'p',
      merchantId: 'm',
      branchId: 'branch',
      name: 'صنف',
      baseUnit: Unit(
        id: 'u',
        merchantId: 'm',
        branchId: 'branch',
        name: 'متر',
        symbol: 'م',
        scale: 1000,
      ),
      defaultSellingPrice: Money(0),
      purchaseCost: Money(0),
    ),
    const Product(
      id: 'inactive',
      merchantId: 'm',
      branchId: 'branch',
      name: 'غير نشط',
      isActive: false,
      baseUnit: Unit(id: 'u', merchantId: 'm', branchId: 'branch', name: 'قطعة', symbol: 'ق'),
      defaultSellingPrice: Money(0),
      purchaseCost: Money(0),
    ),
    ];
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'blind count hides balance until submission, then reviews and posts difference',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final counts = Counts();
      final products = Products();
      await tester.pumpWidget(
        MaterialApp(
          home: StockCountScreen(
            branchId: 'branch',
            repository: counts,
            products: products,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(products.requestedBranch, 'branch');
      expect(find.text('لا توجد جلسات جرد'), findsOneWidget);
      await tester.tap(find.text('بدء جرد جديد'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('جرد أعمى'));
      await tester.tap(find.text('بدء العد'));
      await tester.pumpAndSettle();
      expect(counts.startedIds, {'p'});
      expect(counts.wasBlind, true);
      expect(find.textContaining('الرصيد الدفتري'), findsNothing);
      await tester.enterText(find.byType(TextField), '٢');
      await tester.tap(find.text('إرسال للمراجعة'));
      await tester.pumpAndSettle();
      expect(find.text('الرصيد الدفتري: 10'), findsOneWidget);
      expect(
        counts.count!.items.single.countedQuantity,
        const Quantity(2000, scale: 1000),
      );
      expect(find.text('الفرق: -8'), findsOneWidget);
      await tester.tap(find.text('ترحيل الجرد'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('تأكيد'));
      await tester.pumpAndSettle();
      expect(find.text('مرحل'), findsOneWidget);
    },
  );
  testWidgets(
    'shows an explicit message when the difference exceeds the supported range',
    (tester) async {
      final counts = Counts()
        ..count = StockCount(
          id: 'c',
          branchId: 'branch',
          status: StockCountStatus.review,
          blind: false,
          createdAt: DateTime(2026),
          items: const [
            StockCountItem(
              productId: 'p',
              productName: 'صنف',
              snapshotQuantity: Quantity(-1),
              countedQuantity: Quantity(9223372036854775807),
            ),
          ],
        );
      await tester.pumpWidget(
        MaterialApp(
          home: StockCountScreen(
            branchId: 'branch',
            repository: counts,
            products: Products(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('بانتظار المراجعة'));
      await tester.pumpAndSettle();
      expect(find.text('الفرق: الفرق أكبر من الحد المدعوم'), findsOneWidget);
    },
  );
}
