import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/app/app_theme.dart';

import '../../support/layout_fonts.dart';

import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app_strings.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/currency.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/models/activation_payload.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/manufacturing/domain/models/bill_of_material.dart';
import 'package:mini_business_os/features/manufacturing/domain/repositories/bom_repository.dart';
import 'package:mini_business_os/features/manufacturing/domain/repositories/work_order_repository.dart';
import 'package:mini_business_os/features/manufacturing/presentation/screens/bom_form_screen.dart';
import 'package:mini_business_os/features/manufacturing/presentation/screens/bom_list_screen.dart';
import 'package:mini_business_os/features/manufacturing/presentation/screens/work_order_detail_screen.dart';
import 'package:mini_business_os/features/manufacturing/presentation/screens/work_orders_list_screen.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/models/product_item_type.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  setUpAll(loadLayoutFonts);
  for (final language in ['ar', 'en']) {
    testWidgets('populated manufacturing routes fit compact $language layout', (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      await setupTestInjection(testDb: db);
      addTearDown(db.close);
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await getIt<ActivationRepository>().activateDevice(
        activationCode: ActivationPayload.demoCodeFor(BusinessPreset.factoryOperations),
        deviceName: 'Factory',
        ownerPin: '7416',
        customPreset: BusinessPreset.factoryOperations,
      );
      final merchant = (await getIt<ActivationRepository>().getActiveMerchant())!;
      final branch = (await getIt<ActivationRepository>().getActiveBranch())!;
      final owner = (await db.select(db.users).get()).singleWhere((u) => u.role == 'owner');
      expect(await getIt<StaffAuthService>().switchActiveUser(userId: owner.id, pin: '7416'), isTrue);
      final repo = getIt<ProductRepository>();
      await repo.seedDefaultsIfEmpty(
        BusinessPreset.factoryOperations,
        merchantId: merchant.id,
        branchId: branch.id,
      );
      final unit = (await repo.getUnits(
        merchantId: merchant.id,
        branchId: branch.id,
      )).firstWhere((u) => u.scale == 1);
      Future<Product> product(String id, ProductItemType type) => repo.saveProduct(
        Product(
          id: id,
          merchantId: merchant.id,
          branchId: branch.id,
          name:
              'مادة صناعية طويلة الاسم جداً للمنتج المتخصص - Extra long industrial material description $id',
          baseUnit: unit,
          defaultSellingPrice: const Money(999999999, currency: Currency.sar),
          purchaseCost: const Money(999999999, currency: Currency.sar),
          itemType: type,
        ),
        branchId: branch.id,
      );
      final output = await product('output', ProductItemType.finishedGood);
      final materials = <Product>[];
      for (var i = 0; i < 8; i++) {
        materials.add(await product('material-$i', ProductItemType.rawMaterial));
      }
      final bom = await getIt<BomRepository>().saveBom(
        BillOfMaterial(
          id: 'stress-bom',
          merchantId: merchant.id,
          branchId: branch.id,
          outputProductId: output.id,
          outputUnitId: unit.id,
          outputQuantity: const Quantity(1, scale: 1),
          name: 'وصفة إنتاج طويلة جداً Extra long industrial recipe description',
          standardOverhead: const Money(999999999, currency: Currency.sar),
          items: [
            for (var i = 0; i < materials.length; i++)
              BomItem(
                id: 'item-$i',
                bomId: 'stress-bom',
                materialProductId: materials[i].id,
                unitId: unit.id,
                quantity: const Quantity(2, scale: 1),
              ),
          ],
        ),
      );
      final order = await getIt<WorkOrderRepository>().createWorkOrder(
        merchantId: merchant.id,
        branchId: branch.id,
        bomId: bom.id,
        outputProductId: output.id,
        outputUnitId: unit.id,
        plannedQuantity: const Quantity(3, scale: 1),
      );
      for (final screen in <Widget>[
        const BomListScreen(),
        BomFormScreen(bomId: bom.id),
        const WorkOrdersListScreen(),
        WorkOrderDetailScreen(orderId: order.id),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: AppLocaleScope(
              locale: Locale(language),
              child: Directionality(
                textDirection: language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
                child: MediaQuery(
                  data: const MediaQueryData(size: Size(360, 800), textScaler: TextScaler.linear(1.3)),
                  child: screen,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '${screen.runtimeType} initial $language');
        if (screen is BomListScreen) {
          expect(find.byKey(Key('edit-bom-${bom.id}')), findsOneWidget);
          expect(find.textContaining('industrial recipe description'), findsOneWidget);
        } else if (screen is BomFormScreen) {
          expect(find.byKey(const Key('bom-material-qty-7')), findsOneWidget);
        } else if (screen is WorkOrdersListScreen) {
          expect(find.byKey(Key('wo-card-${order.id}')), findsOneWidget);
        } else {
          expect(find.byKey(const Key('wo-status-pill')), findsOneWidget);
          expect(find.textContaining('industrial material description'), findsWidgets);
        }
        for (var i = 0; i < 12; i++) {
          final scroll = find.byType(Scrollable).first;
          if (scroll.evaluate().isEmpty) break;
          await tester.drag(scroll, const Offset(0, -450));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '${screen.runtimeType} scroll $i $language');
        }
      }
    });
  }
}
