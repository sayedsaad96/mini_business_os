import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/app/locale_cubit.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/parties/domain/models/supplier.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_invoice.dart';
import 'package:mini_business_os/features/purchases/domain/models/purchase_item.dart';
import 'package:mini_business_os/features/purchases/domain/repositories/purchase_repository.dart';
import 'package:mini_business_os/features/returns/presentation/cubit/return_cubit.dart';
import 'package:mini_business_os/features/shifts/domain/repositories/shift_repository.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('PurchaseInvoice.displayReference formats technical posting IDs concisely (B16)', () {
    final now = DateTime(2026, 12, 27);
    final posting = PurchaseInvoice(
      id: 'p-1',
      merchantId: 'm-1',
      branchId: 'b-1',
      invoiceNumber: 'P-616263-7075726368617365-1-1',
      supplierId: 's-1',
      subtotal: const Money(500),
      totalAmount: const Money(500),
      createdAt: now,
      updatedAt: now,
    );
    expect(posting.displayReference, 'PUR-0001');
    expect(posting.hasTechnicalReference, isTrue);

    final laterEpoch = posting.copyWith(
      invoiceNumber: 'P-616263-7075726368617365-2-14',
    );
    expect(laterEpoch.displayReference, 'PUR-E2-0014');

    final custom = posting.copyWith(invoiceNumber: 'PUR-CUSTOM');
    expect(custom.displayReference, 'PUR-CUSTOM');
    expect(custom.hasTechnicalReference, isFalse);
  });

  testWidgets(
    'purchase return shows supplier-specific cash option, caps quantity cleanly, and sets Settled by Return status (B05, B12, B15, B16)',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1264, 900);
      addTearDown(tester.view.reset);

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await setupTestInjection(testDb: db);
      await getIt.unregister<LocaleCubit>();
      getIt.registerSingleton<LocaleCubit>(
        LocaleCubit(initialLocale: const Locale('en')),
      );
      await getIt<ActivationRepository>().activateDevice(
        activationCode: 'ACT-SUPERMARKET-2026',
        deviceName: 'QA',
        ownerPin: '7416',
      );
      final merchant = (await getIt<ActivationRepository>().getActiveMerchant())!;
      final branch = (await getIt<ActivationRepository>().getActiveBranch())!;
      final owner = await db.select(db.users).getSingle();
      expect(
        await getIt<StaffAuthService>().switchActiveUser(
          userId: owner.id,
          pin: '7416',
        ),
        isTrue,
      );
      await getIt<ShiftRepository>().openShift(
        merchantId: merchant.id,
        branchId: branch.id,
        openingCash: Money.zero(),
      );
      await getIt<PartyRepository>().saveSupplier(
        Supplier(
          id: 'supp-qa',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'qa',
        ),
      );
      final unit = await getIt<ProductRepository>().createUnit(
        'Piece',
        'pc',
        merchantId: merchant.id,
      );
      await getIt<ProductRepository>().saveProduct(
        Product(
          id: 'prod-rice',
          merchantId: merchant.id,
          name: 'rice',
          baseUnit: unit,
          defaultSellingPrice: const Money(900),
          purchaseCost: const Money(500),
        ),
        branchId: branch.id,
        initialStock: const Quantity(4),
      );

      final now = DateTime.now();
      final purchaseId = await getIt<PurchaseRepository>().receivePurchase(
        purchase: PurchaseInvoice(
          id: 'pur-qa-1',
          merchantId: merchant.id,
          branchId: branch.id,
          invoiceNumber: '',
          supplierId: 'supp-qa',
          subtotal: const Money(500),
          totalAmount: const Money(500),
          paidAmount: Money.zero(),
          remainingAmount: const Money(500),
          paymentStatus: PurchasePaymentStatus.unpaid,
          createdAt: now,
          updatedAt: now,
        ),
        items: [
          PurchaseItem(
            id: 'pur-item-1',
            purchaseId: 'pur-qa-1',
            productId: 'prod-rice',
            productName: 'rice',
            unitId: unit.id,
            unitName: unit.name,
            quantity: const Quantity(1),
            unitCost: const Money(500),
            totalCost: const Money(500),
            createdAt: now,
          ),
        ],
        payments: const [],
      );

      // Direct cubit test for B15 (no "Bad state" leaked).
      final cubit = getIt<ReturnCubit>();
      addTearDown(cubit.close);
      await cubit.loadForPurchase(
        purchaseId: purchaseId,
        merchantId: merchant.id,
        branchId: branch.id,
      );
      cubit.updateItemQuantity(0, const Quantity(2));
      expect(cubit.state.errorMessage, isNotNull);
      expect(cubit.state.errorMessage, isNot(contains('Bad state')));
      expect(cubit.state.errorMessage, contains('1'));

      final router = createAppRouter(initialLocation: '/purchases/$purchaseId');
      addTearDown(router.dispose);
      await tester.pumpWidget(MiniBusinessOSApp(router: router));
      await tester.pumpAndSettle();

      // B16: Short display reference & copyable technical ID.
      expect(find.text('PUR-0001'), findsOneWidget);
      expect(find.byKey(const Key('copy-purchase-technical-id')), findsOneWidget);

      // Navigate to supplier return.
      final returnBtn = find.text('Return to Supplier');
      await tester.ensureVisible(returnBtn);
      await tester.tap(returnBtn);
      await tester.pumpAndSettle();

      // B12: Supplier-specific cash refund wording with signed + deposit effect.
      expect(find.text('Cash Refund Received from Supplier'), findsOneWidget);
      expect(find.textContaining('+5.00 EGP'), findsOneWidget);

      // B15: Increment button is capped at remaining returnable quantity (1).
      await tester.tap(find.byTooltip('Increase quantity'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Bad state'), findsNothing);

      final deduct = find.text('Deduct from Supplier Payable Balance');
      await tester.ensureVisible(deduct);
      await tester.tap(deduct);
      await tester.pumpAndSettle();
      final confirm = find.text('Confirm & Save Return');
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await tester.pumpAndSettle();

      // B05: Status is "Settled by Return" with separated Paid / Returned / Remaining.
      expect(find.text('Settled by Return'), findsOneWidget);
      expect(find.text('Fully Paid'), findsNothing);
      expect(find.text('Returned / Credited:'), findsOneWidget);
      final returnedRow = find.ancestor(
        of: find.text('Returned / Credited:'),
        matching: find.byType(Row),
      );
      expect(
        find.descendant(of: returnedRow, matching: find.text('5.00 EGP')),
        findsOneWidget,
      );
      final paidRow = find.ancestor(
        of: find.text('Paid:'),
        matching: find.byType(Row),
      );
      expect(
        find.descendant(of: paidRow, matching: find.text('0.00 EGP')),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
