import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/app/app_theme.dart';

import '../../support/layout_fonts.dart';

import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/commercial/domain/feature_access.dart';
import 'package:mini_business_os/features/inventory/presentation/screens/fabric_rolls_screen.dart';
import 'package:mini_business_os/features/inventory/presentation/screens/slow_stock_screen.dart';
import 'package:mini_business_os/features/parties/presentation/screens/collection_followup_screen.dart';
import 'package:mini_business_os/features/products/presentation/screens/replacement_pricing_screen.dart';
import 'package:mini_business_os/features/purchases/presentation/screens/purchase_planner_screen.dart';
import 'package:mini_business_os/features/sales/presentation/widgets/missed_demand_screen.dart';
import 'package:mini_business_os/features/sales/domain/services/missed_demand.dart';

void main() {
  setUpAll(loadLayoutFonts);
  late AppDatabase db;
  late CommercialScope scope;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    scope = CommercialScope.forTesting(db, 'm', 'b', 'owner');
    await db.customStatement('PRAGMA foreign_keys=OFF');
    await db.customStatement(
      "INSERT INTO merchants(id,merchant_code,business_name,business_preset) VALUES('m','M','Shop','general_trade')",
    );
    await db.customStatement(
      "INSERT INTO branches(id,merchant_id,branch_code,name) VALUES('b','m','B','Main')",
    );
    await db.customStatement(
      "INSERT INTO users(id,merchant_id,branch_id,name,role,pin_hash) VALUES('owner','m','b','Owner','owner','unused')",
    );
    await db.customStatement(
      "INSERT INTO units(id,merchant_id,branch_id,name,symbol,scale) VALUES('u','m','b','piece','pc',1)",
    );
    for (var i = 0; i < 30; i++) {
      final id = 'p$i';
      await db.customStatement(
        "INSERT INTO products(id,merchant_id,branch_id,name,base_unit_id,default_selling_price,purchase_cost) VALUES(?,'m','b',?,'u',999999999,888888888)",
        [id, 'Long product name صنف طويل للغاية number $i'],
      );
      await db.customStatement(
        "INSERT INTO stock_levels(id,merchant_id,branch_id,product_id,current_quantity_value,quantity_scale,inventory_value,average_cost) VALUES(?,'m','b',?,10000,1,8888888880000,888888888)",
        ['s$i', id],
      );
      await db.customStatement(
        "INSERT INTO stock_movements(id,merchant_id,branch_id,product_id,movement_type,quantity_value,quantity_scale,cost_price,created_at) VALUES(?,'m','b',?,'purchase',10000,1,888888888,?)",
        ['move$i', id, DateTime.now().subtract(const Duration(days: 200)).millisecondsSinceEpoch ~/ 1000],
      );
      await db.customStatement(
        "INSERT INTO customers(id,merchant_id,branch_id,name,phone,current_balance) VALUES(?,'m','b',?,'01012345678',999999999)",
        ['c$i', 'Long customer name اسم عميل طويل للغاية $i'],
      );
      await db.customStatement(
        "INSERT INTO sales(id,merchant_id,branch_id,invoice_number,customer_id,subtotal,total_amount,remaining_amount,created_at) VALUES(?,'m','b',?,?,999999999,999999999,999999999,unixepoch()-864000)",
        ['invoice$i', 'INV-$i', 'c$i'],
      );
      await MissedDemandService(scope).recordMiss(
        MissInput(
          name: 'Long demand طلب عميل طويل للغاية $i',
          productId: id,
          quantity: 10000,
          scale: 1,
          priceMinor: 999999999,
        ),
        requestId: 'd$i',
      );
    }
  });
  tearDown(() => db.close());

  final screens = <String, Widget Function(CommercialScope)>{
    'rolls': (scope) => FabricRollsScreen(scope: scope),
    'slow stock': (scope) => SlowStockScreen(scope: scope),
    'missed demand': (scope) => MissedDemandScreen(scope: scope),
    'purchase planner': (scope) => PurchasePlannerScreen(scope: scope),
    'collection followup': (scope) => CollectionFollowupScreen(scope: scope),
    'replacement pricing': (scope) => ReplacementPricingScreen(scope: scope),
  };

  for (final locale in [const Locale('ar'), const Locale('en')]) {
    for (final entry in screens.entries) {
      testWidgets('${entry.key} handles compact ${locale.languageCode} layout', (tester) async {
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
            home: entry.value(scope),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (entry.key == 'slow stock') {
          await tester.scrollUntilVisible(
            find.text('Long product name صنف طويل للغاية number 0'),
            400,
            scrollable: find.byType(Scrollable).first,
            maxScrolls: 5,
          );
          await tester.pumpAndSettle();
          expect(find.textContaining('Long product name'), findsWidgets);
        } else if (entry.key == 'missed demand') {
          expect(find.textContaining('Long demand'), findsWidgets);
        } else if (entry.key == 'collection followup') {
          expect(find.textContaining('Long customer name'), findsWidgets);
        }
        final scrollables = find.byType(Scrollable);
        if (scrollables.evaluate().isNotEmpty) {
          await tester.drag(scrollables.first, const Offset(0, -500));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
