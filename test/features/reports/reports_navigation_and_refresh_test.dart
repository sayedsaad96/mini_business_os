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
import 'package:mini_business_os/features/parties/domain/models/customer.dart';
import 'package:mini_business_os/features/parties/domain/models/party_transaction.dart';
import 'package:mini_business_os/features/parties/domain/models/supplier.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/parties/presentation/screens/cheques_screen.dart';
import 'package:mini_business_os/features/parties/presentation/screens/party_detail_screen.dart';
import 'package:mini_business_os/features/products/domain/models/product.dart';
import 'package:mini_business_os/features/products/domain/repositories/product_repository.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_invoice.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_item.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_payment.dart';
import 'package:mini_business_os/features/sales/domain/repositories/sale_repository.dart';
import 'package:mini_business_os/features/shifts/domain/repositories/shift_repository.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'reports refresh drawer balance after transfer and route to cheques and party statements (B06, B10, B11)',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);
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
      final parties = getIt<PartyRepository>();
      await parties.seedDefaultPartiesIfEmpty(merchant.id, branch.id);
      await parties.saveCustomer(
        Customer(
          id: 'cust-qa',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'Cust QA',
        ),
        initialBalance: const Money(1200),
        initialDirection: TransactionDirection.debit,
        branchId: branch.id,
      );
      await parties.saveSupplier(
        Supplier(
          id: 'supp-qa',
          merchantId: merchant.id,
          branchId: branch.id,
          name: 'Supp QA',
        ),
        initialBalance: const Money(700),
        initialDirection: TransactionDirection.credit,
        branchId: branch.id,
      );
      final accounts = await parties.getMoneyAccounts(
        merchantId: merchant.id,
        branchId: branch.id,
      );
      final drawer = accounts.firstWhere((a) => a.type.name == 'cash');
      final wallet = accounts.firstWhere((a) => a.type.name != 'cash');

      await getIt<ShiftRepository>().openShift(
        merchantId: merchant.id,
        branchId: branch.id,
        openingCash: Money.zero(),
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
      await getIt<SaleRepository>().checkoutSale(
        sale: SaleInvoice(
          id: 'sale-1',
          merchantId: merchant.id,
          branchId: branch.id,
          invoiceNumber: 'INV-1',
          customerId: 'cust-qa',
          subtotal: const Money(1800),
          discountAmount: Money.zero(),
          taxAmount: Money.zero(),
          totalAmount: const Money(1800),
          paidAmount: const Money(1800),
          remainingAmount: Money.zero(),
          paymentStatus: PaymentStatus.paid,
          createdAt: now,
          updatedAt: now,
        ),
        items: [
          SaleItem(
            id: 'si-1',
            saleId: 'sale-1',
            productId: 'prod-rice',
            productName: 'rice',
            unitId: unit.id,
            unitName: unit.name,
            quantity: const Quantity(2),
            unitPrice: const Money(900),
            totalPrice: const Money(1800),
            createdAt: now,
          ),
        ],
        payments: [
          SalePayment(
            id: 'sp-1',
            merchantId: merchant.id,
            branchId: branch.id,
            saleId: 'sale-1',
            moneyAccountId: drawer.id,
            amount: const Money(1800),
            paymentMethod: PaymentMethod.cash,
            createdAt: now,
          ),
        ],
      );

      final router = createAppRouter(initialLocation: '/reports');
      addTearDown(router.dispose);
      await tester.pumpWidget(MiniBusinessOSApp(router: router));
      await tester.pumpAndSettle();

      // B10: Open Debts tab and tap populated customer & supplier rows.
      await tester.tap(find.textContaining('Debts'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Cust QA'));
      await tester.tap(find.text('Cust QA'));
      await tester.pumpAndSettle();
      expect(find.byType(PartyDetailScreen), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Supp QA'));
      await tester.tap(find.text('Supp QA'));
      await tester.pumpAndSettle();
      expect(find.byType(PartyDetailScreen), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      // B06 & B11: Operations tab shows 18.00 EGP, navigates to /cheques, and
      // refreshes drawer to 15.00 EGP on return from /parties after transfer.
      await tester.tap(find.textContaining('Operations'));
      await tester.pumpAndSettle();
      expect(find.text('18.00 EGP'), findsWidgets);

      final manageCheques = find.text('Manage Cheques');
      await tester.ensureVisible(manageCheques);
      await tester.tap(manageCheques);
      await tester.pumpAndSettle();
      expect(find.byType(ChequesScreen), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      final manageAccounts = find.text('Manage Accounts');
      await tester.ensureVisible(manageAccounts);
      await tester.tap(manageAccounts);
      await tester.pumpAndSettle();

      await parties.transferMoney(
        merchantId: merchant.id,
        branchId: branch.id,
        fromAccountId: drawer.id,
        toAccountId: wallet.id,
        amount: const Money(300),
        transactionId: 'tr-qa-1',
      );
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      expect(find.text('15.00 EGP'), findsWidgets);
      expect(find.text('3.00 EGP'), findsWidgets);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
