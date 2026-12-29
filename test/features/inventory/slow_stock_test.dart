import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/commercial/domain/feature_access.dart';
import 'package:mini_business_os/features/inventory/domain/services/slow_stock.dart';
import 'package:mini_business_os/features/inventory/presentation/screens/slow_stock_screen.dart';
import 'package:mini_business_os/features/products/domain/services/replacement_pricing.dart';

void main() {
  late AppDatabase db;
  late CommercialScope scope;
  late SlowStockService service;
  // linkSale records the actual UTC time. Keep it between the fixture sale
  // on day 1 and the first attribution snapshot on day 2.
  final now = DateTime.now().toUtc().subtract(const Duration(hours: 36));
  int timeAgo(int days) =>
      now.subtract(Duration(days: days)).millisecondsSinceEpoch ~/ 1000;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    scope = CommercialScope.forTesting(db, 'm', 'b', 'owner');
    service = SlowStockService(scope);
    await db.customStatement('PRAGMA foreign_keys=OFF');
    await db.customStatement(
      "INSERT INTO merchants(id,merchant_code,business_name,business_preset) VALUES('m','M','Shop','general_trade')",
    );
    await db.customStatement(
      "INSERT INTO branches(id,merchant_id,branch_code,name) VALUES('b','m','B','Main')",
    );
    await db.customStatement(
      "INSERT INTO units(id,merchant_id,branch_id,name,symbol,scale) VALUES('u','m','b','piece','pc',1)",
    );
    for (final id in ['a', 'b', 'fresh', 'unknown']) {
      await db.customStatement(
        "INSERT INTO products(id,merchant_id,branch_id,name,base_unit_id,default_selling_price,purchase_cost) VALUES(?, 'm','b',?,'u',10000,5000)",
        [id, id],
      );
    }
    for (final entry in {
      'a': 60000,
      'b': 40000,
      'fresh': 20000,
      'unknown': 10000,
    }.entries) {
      await db.customStatement(
        "INSERT INTO stock_levels(id,merchant_id,branch_id,product_id,current_quantity_value,quantity_scale,inventory_value,average_cost) VALUES(?,'m','b',?,10,1,?,5000)",
        [entry.key, entry.key, entry.value * 100],
      );
    }
    for (final row in [('a', 95), ('b', 190), ('fresh', 2)]) {
      await db.customStatement(
        "INSERT INTO stock_movements(id,merchant_id,branch_id,product_id,movement_type,quantity_value,quantity_scale,cost_price,created_at) VALUES(?,'m','b',?,'purchase',10,1,5000,?)",
        ['m${row.$1}', row.$1, timeAgo(row.$2)],
      );
    }
  });
  tearDown(() async => db.close());

  test('a transfer proposal needs another branch and posts nothing', () async {
    Future<String> propose(String recipient) => service.createAction(
      'a',
      kind: 'transfer_review',
      targetBase: 1000000,
      reviewAt: now.add(const Duration(days: 3)),
      now: now,
      requestingBranch: recipient,
    );
    await expectLater(propose('Main'), throwsArgumentError);
    await propose('North');
    expect((await service.actions()).single['requested_by_branch'], 'North');
    expect(await db.select(db.stockMovements).get(), hasLength(3));
    expect((await service.lastThirtyDays(asOf: now)).collectionsMinor, 0);
  });

  test(
    'uses exclusive aging buckets and excludes recent and unknown dates',
    () async {
      final rows = await service.rank(asOf: now);
      final items = {for (final item in rows) item.productId: item};
      expect(items['a']!.days, 95);
      expect(items['b']!.days, 190);
      expect(items['fresh']!.isSlow, isFalse);
      expect(items['unknown']!.days, isNull);
      expect(
        rows
            .where((item) => item.isSlow)
            .fold<int>(0, (sum, item) => sum + (item.exposureMinor ?? 0)),
        100000,
      );
      expect(
        rows.where((item) => item.isSlow).map((item) => item.bucket).toSet(),
        {'90-179', '180+'},
      );
    },
  );

  test('fully returned and cancelled sales are excluded and transfer is not a sale', () async {
    await db.customStatement(
      "INSERT INTO sales(id,merchant_id,branch_id,invoice_number,customer_id,subtotal,total_amount,created_at) VALUES('s','m','b','I','c',5000,5000,?)",
      [timeAgo(3)],
    );
    await db.customStatement(
      "INSERT INTO sale_items(id,sale_id,product_id,product_name,unit_id,unit_name,quantity_value,quantity_scale,unit_price,total_price) VALUES('i','s','a','a','u','pc',1,1,5000,5000)",
    );
    await db.customStatement(
      "INSERT INTO returns(id,merchant_id,branch_id,return_number,return_type,subtotal,total_amount,refund_method,created_at) VALUES('r','m','b','R','sale_return',5000,5000,'cash',?)",
      [timeAgo(2)],
    );
    await db.customStatement(
      "INSERT INTO return_items(id,return_id,product_id,product_name,source_invoice_item_id,quantity,quantity_scale,unit_cost,unit_price,total_amount) VALUES('ri','r','a','a','i',1,1,5000,5000,5000)",
    );
    await db.customStatement(
      "INSERT INTO stock_movements(id,merchant_id,branch_id,product_id,movement_type,quantity_value,quantity_scale,cost_price,created_at) VALUES('move','m','b','a','transfer',-1,1,5000,?)",
      [timeAgo(1)],
    );
    expect(
      (await service.rank(asOf: now))
          .firstWhere((r) => r.productId == 'a')
          .days,
      95,
    );
    await db.customStatement(
      "UPDATE sales SET status='cancelled' WHERE id='s'",
    );
    expect(
      (await service.rank(asOf: now))
          .firstWhere((r) => r.productId == 'a')
          .days,
      95,
    );
  });

  test(
    'seasonal and timed pause are explicit, scoped and reversible',
    () async {
      await service.setSeasonal('a', true);
      expect(
        (await service.rank(asOf: now))
            .firstWhere((r) => r.productId == 'a')
            .isSlow,
        isFalse,
      );
      await service.setSeasonal('a', false);
      await service.pausePurchasing(
        'a',
        until: now.add(const Duration(days: 2)),
        now: now,
      );
      expect(await service.pausedProducts(now), contains('a'));
      expect(
        await service.pausedProducts(now.add(const Duration(days: 3))),
        isNot(contains('a')),
      );
      await service.clearPause('a');
      expect(await service.pausedProducts(now), isEmpty);
    },
  );

  test(
    'action links are bounded, returned once, and create no financial postings',
    () async {
      final id = await service.createAction(
        'a',
        kind: 'discount',
        targetBase: 3000000,
        reviewAt: now.add(const Duration(days: 30)),
        now: now,
      );
      await db.customStatement(
        "INSERT INTO sales(id,merchant_id,branch_id,invoice_number,customer_id,subtotal,total_amount,created_at) VALUES('s','m','b','I','c',22500,22500,?)",
        [timeAgo(-1)],
      );
      await db.customStatement(
        "INSERT INTO sale_items(id,sale_id,product_id,product_name,unit_id,unit_name,quantity_value,quantity_scale,unit_price,total_price) VALUES('i','s','a','a','u','pc',3,1,7500,22500)",
      );
      await service.linkSale(id, 'i', baseQuantity: 3000000);
      await service.linkSale(id, 'i', baseQuantity: 3000000);
      expect(await service.attributedUnits(now.add(const Duration(days: 2))), {
        'i': 3000000,
      });
      await db.customStatement(
        "INSERT INTO returns(id,merchant_id,branch_id,return_number,return_type,subtotal,total_amount,refund_method,created_at) VALUES('r','m','b','R','sale_return',7500,7500,'cash',?)",
        [timeAgo(-2)],
      );
      await db.customStatement(
        "INSERT INTO return_items(id,return_id,product_id,product_name,source_invoice_item_id,quantity,quantity_scale,unit_cost,unit_price,total_amount) VALUES('ri','r','a','a','i',1,1,5000,7500,7500)",
      );
      expect(await service.attributedUnits(now.add(const Duration(days: 3))), {
        'i': 2000000,
      });
      final result = await service.lastThirtyDays(
        asOf: now.add(const Duration(days: 3)),
      );
      expect(result.uniqueSalesMinor, 15000);
      expect(result.collectionsMinor, 0);
      expect(
        (await service.lastThirtyDays(asOf: now.add(const Duration(days: 32))))
            .uniqueSalesMinor,
        0,
      );
      expect(await db.select(db.postingReceipts).get(), isEmpty);
      expect(await db.select(db.stockMovements).get(), hasLength(3));
    },
  );

  test(
    'discount simulation exposes current quote and flags the minimum price',
    () async {
      await db.customStatement(
        "UPDATE products SET default_selling_price=13000,min_selling_price=12500 WHERE id='a'",
      );
      await db.customStatement(
        "INSERT INTO suppliers(id,merchant_id,branch_id,name) VALUES('s','m','b','Supplier')",
      );
      final observed = DateTime.now().toUtc().subtract(const Duration(days: 1));
      await ReplacementPricing(scope).saveQuote(
        ReplacementQuote.manual(
          id: 'q',
          productId: 'a',
          supplierId: 's',
          packPriceMinor: 168000,
          packSize: 12,
          observedAt: observed,
          expiresAt: observed.add(const Duration(days: 3)),
          currency: 'EGP',
        ),
      );
      final discount = await service.simulateDiscount('a', 1000);
      expect(discount.grossMinor, 11700);
      expect(discount.violatesFloor, isTrue);
      expect(discount.replacementGapMinor, -2300);
      final product = await (db.select(
        db.products,
      )..where((p) => p.id.equals('a'))).getSingle();
      expect(product.defaultSellingPrice, 13000);
    },
  );

  test(
    'one line cannot be claimed twice across actions or by returned quantity',
    () async {
      final one = await service.createAction(
        'a',
        kind: 'discount',
        targetBase: 2000000,
        reviewAt: now.add(const Duration(days: 30)),
        now: now,
      );
      final two = await service.createAction(
        'a',
        kind: 'bundle',
        targetBase: 2000000,
        reviewAt: now.add(const Duration(days: 30)),
        now: now,
      );
      await db.customStatement(
        "INSERT INTO sales(id,merchant_id,branch_id,invoice_number,customer_id,subtotal,total_amount,created_at) VALUES('s','m','b','I','c',22500,22500,?)",
        [timeAgo(-1)],
      );
      await db.customStatement(
        "INSERT INTO sale_items(id,sale_id,product_id,product_name,unit_id,unit_name,quantity_value,quantity_scale,unit_price,total_price) VALUES('i','s','a','a','u','pc',3,1,7500,22500)",
      );
      await service.linkSale(one, 'i', baseQuantity: 2000000);
      await expectLater(
        service.linkSale(two, 'i', baseQuantity: 2000000),
        throwsStateError,
      );
      await service.linkSale(two, 'i', baseQuantity: 1000000);
      await db.customStatement(
        "INSERT INTO returns(id,merchant_id,branch_id,return_number,return_type,subtotal,total_amount,refund_method,created_at) VALUES('r','m','b','R','sale_return',7500,7500,'cash',?)",
        [timeAgo(-2)],
      );
      await db.customStatement(
        "INSERT INTO return_items(id,return_id,product_id,product_name,source_invoice_item_id,quantity,quantity_scale,unit_cost,unit_price,total_amount) VALUES('ri','r','a','a','i',1,1,5000,7500,7500)",
      );
      expect(await service.attributedUnits(now.add(const Duration(days: 3))), {
        'i': 2000000,
      });
      await db.customStatement(
        "UPDATE sales SET status='cancelled' WHERE id='s'",
      );
      expect(
        await service.attributedUnits(now.add(const Duration(days: 3))),
        isEmpty,
      );
    },
  );

  test('action excludes earlier sales and refuses other-branch item', () async {
    final id = await service.createAction(
      'a',
      kind: 'bundle',
      targetBase: 1000000,
      reviewAt: now.add(const Duration(days: 30)),
      now: now,
    );
    await db.customStatement(
      "INSERT INTO sales(id,merchant_id,branch_id,invoice_number,customer_id,subtotal,total_amount,created_at) VALUES('old','m','b','O','c',100,100,?)",
      [timeAgo(1)],
    );
    await db.customStatement(
      "INSERT INTO sale_items(id,sale_id,product_id,product_name,unit_id,unit_name,quantity_value,quantity_scale,unit_price,total_price) VALUES('old-line','old','a','a','u','pc',1,1,100,100)",
    );
    expect(await service.saleOptions(id), isEmpty);
    await expectLater(
      service.linkSale(id, 'old-line', baseQuantity: 1000000),
      throwsStateError,
    );
    await db.customStatement(
      "INSERT INTO products(id,merchant_id,branch_id,name,base_unit_id,default_selling_price,purchase_cost) VALUES('other','m','other-branch','Other','u',1,1)",
    );
    await expectLater(service.setSeasonal('other', true), throwsStateError);
    expect(
      (await service.rank(asOf: now)).map((v) => v.productId),
      isNot(contains('other')),
    );
  });

  test('a temporary pause survives re-opening its scoped service', () async {
    await service.pausePurchasing(
      'a',
      until: now.add(const Duration(days: 10)),
      now: now,
    );
    final reopened = SlowStockService(
      CommercialScope.forTesting(db, 'm', 'b', 'owner'),
    );
    expect(
      await reopened.pausedProducts(now.add(const Duration(days: 1))),
      contains('a'),
    );
  });

  for (final direction in TextDirection.values) {
    testWidgets('slow-stock screen renders at 320 with $direction', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: direction,
            child: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 640),
                textScaler: TextScaler.linear(1.2),
              ),
              child: SlowStockScreen(scope: scope),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('a'), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
