import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/features/activation/domain/models/activation_payload.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  testWidgets(
    'demo codes select the corresponding business and factory catalog',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      await setupTestInjection(testDb: db);
      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      final codeInput = find.byType(TextField).first;
      final choices = find.byType(RadioGroup<BusinessPreset>);
      for (final preset in BusinessPreset.values) {
        final code = ActivationPayload.demoCodeFor(preset);
        final chip = find.textContaining('($code)');
        await tester.ensureVisible(chip);
        await tester.pumpAndSettle();
        await tester.tap(chip);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(codeInput).controller!.text, code);
        expect(
          tester.widget<RadioGroup<BusinessPreset>>(choices).groupValue,
          preset,
        );
      }

      await tester.ensureVisible(codeInput);
      await tester.enterText(codeInput, ' act-factory-2026 ');
      await tester.pumpAndSettle();
      expect(
        tester.widget<RadioGroup<BusinessPreset>>(choices).groupValue,
        BusinessPreset.factoryOperations,
      );
      final pin = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'رمز PIN للمالك',
      );
      await tester.ensureVisible(pin);
      await tester.enterText(pin, '7416');
      for (final target in [
        find.text('تفعيل الجهاز والبدء في التشغيل'),
        find.text('المنتجات والأصناف'),
        find.byKey(const Key('products-catalog-setup-button')),
      ]) {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }
      final merchant = await db.select(db.merchants).getSingle();
      expect(merchant.businessPreset, 'factory');
      expect(find.text('مواد خام'), findsOneWidget);
      expect(find.text('منتجات تامة'), findsOneWidget);
      final units = await db.select(db.units).get();
      expect(units.singleWhere((u) => u.name == 'طن').scale, 1000);
      expect(units.every((u) => u.merchantId == merchant.id), isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      final closing = db.close();
      await tester.pumpAndSettle();
      await closing;
    },
  );
}
