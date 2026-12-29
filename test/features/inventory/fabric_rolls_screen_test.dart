import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/commercial/domain/feature_access.dart';
import 'package:mini_business_os/features/inventory/presentation/screens/fabric_rolls_screen.dart';
import 'package:mini_business_os/features/inventory/presentation/widgets/roll_cut_picker.dart';
import 'package:mini_business_os/features/inventory/domain/services/roll_allocation.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';

void main() {
  testWidgets('physical count cannot reconcile until lengths match stock', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    await db.customStatement(
      "INSERT INTO merchants(id,merchant_code,business_name,business_preset) VALUES('m','M','Shop','general_trade')",
    );
    await db.customStatement(
      "INSERT INTO branches(id,merchant_id,branch_code,name) VALUES('b','m','B','Main')",
    );
    await db.customStatement(
      "INSERT INTO units(id,merchant_id,branch_id,name,symbol,scale) VALUES('u','m','b','meter','m',1000)",
    );
    await db.customStatement(
      "INSERT INTO products(id,merchant_id,branch_id,name,base_unit_id,default_selling_price,purchase_cost) VALUES('p','m','b','Fabric','u',100,50)",
    );
    await db.customStatement(
      "INSERT INTO stock_levels(id,merchant_id,branch_id,product_id,current_quantity_value,quantity_scale) VALUES('s','m','b','p',10000,1000)",
    );
    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: const [Locale('en')],
        locale: const Locale('en'),
        home: FabricRollsScreen(
          scope: CommercialScope.forTesting(db, 'm', 'b', 'owner'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fabric').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Count total: 0'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Reconcile count'),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      ),
    );
    expect(button.onPressed, isNull);
    await tester.ensureVisible(find.text('Add roll'));
    await tester.tap(find.text('Add roll'));
    await tester.pumpAndSettle();
    Future<void> enter(String label, String value) async {
      await tester.enterText(find.widgetWithText(TextFormField, label), value);
    }

    await enter('Barcode', 'R1');
    await enter('Color', 'Blue');
    await enter('Shade', 'Dark');
    await enter('Width (mm)', '1500');
    await enter('Location', 'A1');
    await enter('Length (metres)', '10');
    await enter('Receipt source', 'Supplier');
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Count total: 10'), findsOneWidget);
    final matched = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Reconcile count'),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      ),
    );
    expect(matched.onPressed, isNotNull);
    await tester.ensureVisible(find.text('Reconcile count'));
    await tester.tap(find.text('Reconcile count'));
    await tester.pumpAndSettle();
    final service = RollAllocation(
      CommercialScope.forTesting(db, 'm', 'b', 'owner'),
    );
    final position = (await service.forSale('p'))!;
    expect(position.balanced, isTrue);
    expect(position.rolls.single.originalRaw, 10000);
    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: const [Locale('en')],
        home: Scaffold(
          body: CutDialog(
            service: service,
            position: position,
            length: const Quantity(11000, scale: 1000),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Longest available 10 m'), findsOneWidget);
    expect(find.text('Select roll'), findsNothing);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Required metres'),
      '٦٫٢٥',
    );
    await tester.pumpAndSettle();
    expect(find.text('Sellable remainder 3.75 m'), findsOneWidget);
    expect(find.text('Select roll'), findsOneWidget);
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 640),
              textScaler: TextScaler.linear(1.3),
            ),
            child: Scaffold(
              body: CutDialog(
                service: service,
                position: position,
                length: const Quantity(6000, scale: 1000),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect((await service.movements('p')).length, 1);
  });
}
