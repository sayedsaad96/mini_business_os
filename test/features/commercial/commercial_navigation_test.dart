import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/models/app_capability.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/commercial/domain/feature_access.dart';
import 'package:mini_business_os/features/inventory/domain/services/roll_allocation.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';

import '../../support/staff_pin_fixture.dart';

void main() => commercialJourney();

void commercialJourney({bool desktop = false}) {
  testWidgets(
    'owner opens commercial tools through the app and selects a roll in POS',
    (tester) async {
      if (!desktop) {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1280, 720);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
      }
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await setupTestInjection(testDb: db);
      await getIt<ActivationRepository>().activateDevice(
        activationCode: 'ACT-GARMENT-2026',
        deviceName: 'جهاز المعاينة',
        ownerPin: '7416',
      );
      final owner = await db.select(db.users).getSingle();
      expect(
        await getIt<StaffAuthService>().switchActiveUser(
          userId: owner.id,
          pin: '7416',
        ),
        isTrue,
      );
      final session = getIt<StaffAuthService>().activeSession!;
      final m = session.merchantId, b = session.branchId;
      await getIt<PartyRepository>().seedDefaultPartiesIfEmpty(m, b);
      await db.customStatement(
        "INSERT INTO units(id,merchant_id,branch_id,name,symbol,scale) VALUES('meter-demo',?,?,'متر','م',1000)",
        [m, b],
      );
      await db.customStatement(
        "INSERT INTO products(id,merchant_id,branch_id,name,base_unit_id,default_selling_price,purchase_cost) VALUES('p-fabric',?,?,'قماش كتان أزرق','meter-demo',15000,10000)",
        [m, b],
      );
      await db.customStatement(
        "INSERT INTO stock_levels(id,merchant_id,branch_id,product_id,current_quantity_value,quantity_scale,average_cost) VALUES('s-demo',?,?,'p-fabric',20000,1000,10000)",
        [m, b],
      );
      const showTools = bool.fromEnvironment(
        'MBOS_VALUE_PILOT',
        defaultValue: true,
      );
      expect(CommercialScope.pilot, showTools);
      if (showTools) {
        final access = await CommercialScope.current(
          ValueFeature.verticalTools,
          AppCapability.manageInventory,
        );
        expect(access, isNotNull);
        final service = RollAllocation(access!);
        await service.reconcile(await service.position('p-fabric'), [
          for (final size in [8, 7, 5])
            Roll(
              barcode: 'FAB-0$size',
              color: 'أزرق',
              shade: 'بحري',
              widthMm: 1500,
              location: 'رف ١',
              remainingRaw: size * 1000,
              source: 'جرد الافتتاح',
            ),
        ], thresholdRaw: 500);
      }
      resetAppRouter();
      final capture = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(key: capture, child: const MiniBusinessOSApp()),
      );
      Future<void> settle() async {
        await tester.pumpAndSettle(
          const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 15),
        );
        expect(tester.takeException(), isNull);
      }

      Future<void> shot(String name) async {
        const folder = String.fromEnvironment('MBOS_AUDIT_DIR');
        if (folder.isEmpty) {
          return;
        }
        final boundary =
            capture.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final ok = await tester.runAsync(() async {
          final frame = await boundary.toImage(pixelRatio: 1);
          try {
            final bytes = await frame.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final file = File('$folder/$name.png');
            await file.parent.create(recursive: true);
            await file.writeAsBytes(bytes!.buffer.asUint8List());
            return true;
          } finally {
            frame.dispose();
          }
        });
        expect(ok, isTrue);
      }

      Future<void> reveal(Finder target) async {
        expect(target, findsOneWidget);
        await Scrollable.ensureVisible(tester.element(target), alignment: 0.35);
        await settle();
        expect(target.hitTestable(), findsOneWidget);
      }

      Future<void> open(Finder target) async {
        await reveal(target);
        await tester.tap(target);
        await settle();
      }

      Future<void> back() async {
        await tester.tap(find.byType(BackButton));
        await settle();
      }

      Future<void> verify(String title, String file) async {
        expect(
          find.descendant(of: find.byType(AppBar), matching: find.text(title)),
          findsOneWidget,
        );
        expect(find.textContaining('تعذر تحميل'), findsNothing);
        expect(find.textContaining('تعذّر تحميل'), findsNothing);
        expect(find.text('يتطلب الوصول صلاحية سارية'), findsNothing);
        await shot(file);
        debugPrint('VERIFIED $file $title');
      }

      await settle();
      expect(find.text('بعت'), findsOneWidget);
      const tools = [
        ('المبيعات الضائعة', 'المبيعات الضائعة', '01-demand'),
        ('تكلفة التعويض', 'أسعار التوريد', '02-cost'),
        ('سلة الشراء', 'سلة الشراء', '03-purchase'),
        ('ملخص المالك اليومي', 'ملخص المالك اليومي', '04-digest'),
        ('البضاعة الراكدة', 'البضاعة الراكدة', '05-stock'),
        ('متابعة اليوم', 'متابعة اليوم', '06-collections'),
        ('مراجعة العمليات', 'مراجعة العمليات', '07-reviews'),
        ('لفات القماش', 'إدارة لفات القماش', '08-rolls'),
      ];
      if (!showTools) {
        for (final tool in tools) {
          expect(find.text(tool.$1), findsNothing);
        }
        expect(find.text('فرص الربح وتقليل الخسائر'), findsNothing);
        await shot('default-home');
      } else {
        await reveal(find.text('المبيعات الضائعة'));
        await shot('00-home');
        for (final (button, title, file) in tools) {
          await open(find.text(button));
          if (file == '08-rolls') {
            await open(find.byType(DropdownButtonFormField<String>).first);
            await open(find.text('قماش كتان أزرق').last);
            expect(find.text('القص مفعّل ومتوازن.'), findsOneWidget);
          }
          await verify(title, file);
          await back();
        }
        await open(find.text('كل الفرص والتقرير الشهري'));
        await verify('فرص الربح وتقليل الخسائر', '00-opportunities');
        await open(find.text('تقرير القيمة الشهري'));
        await verify('تقرير القيمة الشهري', '00-monthly');
        await back();
        await back();
        await open(find.text('بعت'));
        await open(find.byKey(const Key('pos-missed-demand')));
        expect(find.text('حفظ الطلب'), findsOneWidget);
        await shot('01-pos');
        await open(find.text('إلغاء').last);
        await open(find.text('قماش كتان أزرق').first);
        await open(find.text('اختيار لفة للقص'));
        final length = find.widgetWithText(
          TextFormField,
          'الطول المطلوب بالمتر',
        );
        await tester.enterText(length, '10');
        await settle();
        expect(find.text('أطول قطعة متاحة 8 م'), findsOneWidget);
        expect(find.text('اختيار اللفة'), findsNothing);
        await shot('08-rejected');
        await tester.enterText(length, '6');
        await settle();
        expect(find.textContaining('FAB-07'), findsOneWidget);
        await shot('08-cut');
        await open(find.text('اختيار اللفة'));
        expect(find.text('لفة FAB-07'), findsOneWidget);
        await shot('08-cart');
        expect(await db.select(db.sales).get(), isEmpty);
        expect(
          (await db.select(db.stockLevels).getSingle()).currentQuantityValue,
          BigInt.from(20000),
        );
        debugPrint('VERIFIED POS demand, continuous cut and cart');
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
