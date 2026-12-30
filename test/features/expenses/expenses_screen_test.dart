import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/data/repositories/staff_repository_impl.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/expenses/presentation/screens/expense_form_screen.dart';
import 'package:mini_business_os/features/expenses/presentation/screens/expenses_list_screen.dart';
import 'package:mini_business_os/features/parties/domain/models/customer.dart';
import 'package:mini_business_os/features/parties/domain/models/money_account.dart';
import 'package:mini_business_os/features/parties/domain/models/supplier.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/parties/presentation/screens/disbursement_voucher_screen.dart';
import 'package:mini_business_os/features/parties/presentation/screens/receipt_voucher_screen.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);

    final actRepo = getIt<ActivationRepository>();
    await actRepo.activateDevice(
      activationCode: 'ACT-GENERAL-2026',
      deviceName: 'POS 1',
        ownerPin: '7416',
      customPreset: BusinessPreset.supermarket,
    );

    final merchant = await actRepo.getActiveMerchant();
    final branch = await actRepo.getActiveBranch();

    final owner = (await db.select(db.users).get()).singleWhere(
      (user) => user.role == 'owner',
    );
    expect(
      await getIt<StaffAuthService>().switchActiveUser(
        userId: owner.id,
        pin: '7416',
      ),
      isTrue,
    );

    final partyRepo = getIt<PartyRepository>();
    await partyRepo.saveMoneyAccount(
      MoneyAccount(
        id: 'acc-1',
        merchantId: merchant!.id,
        branchId: branch!.id,
        name: 'درج الكاشير',
        type: MoneyAccountType.cash,
        openingBalance: const Money(100000),
        currentBalance: const Money(100000),
        isDefault: true,
        isActive: true,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );

    await partyRepo.saveCustomer(
      Customer(
        id: 'c-1',
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'عميل آجل',
        currentBalance: const Money(25000),
        openingBalance: const Money(25000),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );

    await partyRepo.saveSupplier(
      Supplier(
        id: 's-1',
        merchantId: merchant.id,
        branchId: branch.id,
        name: 'مورد مواد غذائية',
        currentBalance: const Money(35000),
        openingBalance: const Money(35000),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );
  });

  tearDown(() async {
    await db.close();
  });

  group('Receipt, Disbursement & Expense Screens Widget Tests', () {
    testWidgets('ReceiptVoucherScreen renders form elements in Arabic RTL', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ReceiptVoucherScreen(),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('سند قبض نقدية وتحصيل (قبضت)'), findsOneWidget);
      expect(find.text('العميل المستلم منه (الطرف المدين)'), findsOneWidget);
      expect(find.text('تسجيل سند القبض'), findsOneWidget);
    });

    testWidgets('DisbursementVoucherScreen renders form elements in Arabic RTL', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: DisbursementVoucherScreen(),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('سند صرف وسداد مورد (دفعت)'), findsOneWidget);
      expect(find.text('المورد المدفوع له (الطرف الدائن)'), findsOneWidget);
      expect(find.text('تسجيل سند الصرف والسداد'), findsOneWidget);
    });

    testWidgets('ExpenseFormScreen renders category chips and amount field', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ExpenseFormScreen(),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('تسجيل مصروف تشغيلي (صرفت)'), findsOneWidget);
      expect(find.text('بند ونوع المصروف *'), findsOneWidget);
      expect(find.text('إيجار المحل'), findsOneWidget);
      expect(find.text('تسجيل المصروف'), findsOneWidget);
    });

    testWidgets('cashier confirms an above-limit expense using the manager PIN', (tester) async {
      final activation = getIt<ActivationRepository>();
      final merchant = (await activation.getActiveMerchant())!;
      final branch = (await activation.getActiveBranch())!;
      final staff = StaffRepositoryImpl(db, credentials: testStaffPinCredentials(db));
      final cashier = await staff.createStaffMember(
        merchantId: merchant.id, branchId: branch.id, name: 'Cashier', role: UserRole.cashier, pin: '3814',
      );
      await staff.createStaffMember(
        merchantId: merchant.id, branchId: branch.id, name: 'Manager', role: UserRole.manager, pin: '9062',
      );
      expect(await getIt<StaffAuthService>().switchActiveUser(userId: cashier.id, pin: '3814'), isTrue);
      await db.update(db.moneyAccounts).write(const MoneyAccountsCompanion(type: Value('bank')));

      final router = GoRouter(routes: [
        GoRoute(path: '/', builder: (context, _) => Scaffold(body: TextButton(
          onPressed: () => context.push('/expense'), child: const Text('فتح المصروف'),
        ))),
        GoRoute(path: '/expense', builder: (_, _) => const ExpenseFormScreen()),
      ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.tap(find.text('فتح المصروف'));
      await tester.pumpAndSettle();
      final amount = find.widgetWithText(TextFormField, 'مبلغ المصروف (ج.م) *');
      await tester.enterText(amount, '350');
      final submit = find.text('تسجيل المصروف');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      final reviewTitle = find.text('موافقة واعتماد المدير');
      for (var i = 0; i < 20 && reviewTitle.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(reviewTitle, findsOneWidget);
      for (final digit in '9062'.split('')) {
        await tester.tap(find.text(digit).last);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.text('فتح المصروف'), findsOneWidget);
      expect((await db.select(db.expenses).getSingle()).amount, 35000);
      expect((await db.select(db.postingApprovals).getSingle()).consumedAtMillis, isNotNull);
      expect(getIt<StaffAuthService>().activeSession?.userId, cashier.id);
    });

    testWidgets(
      'records a custom expense category and filters by it in ExpensesListScreen',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await db.update(db.moneyAccounts).write(
          const MoneyAccountsCompanion(type: Value('bank')),
        );

        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => const ExpensesListScreen(),
            ),
            GoRoute(
              path: '/expenses/new',
              builder: (_, _) => const ExpenseFormScreen(),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pumpAndSettle();

        await tester.tap(find.text('مصروف جديد'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('expense-custom-category-chip')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('expense-custom-category-field')),
          'عمولة فنيين',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'مبلغ المصروف (ج.م) *'),
          '120',
        );

        final submit = find.text('تسجيل المصروف');
        await tester.ensureVisible(submit);
        await tester.tap(submit);
        await tester.pumpAndSettle();

        // Returned to ExpensesListScreen; expense card and filter chip both display custom category
        expect(find.text('سجل المصروفات التشغيلية'), findsOneWidget);
        expect(find.text('عمولة فنيين'), findsWidgets);
        final filterChip = find.byKey(
          const ValueKey('expense-filter-custom:عمولة_فنيين'),
        );
        expect(filterChip, findsOneWidget);

        await tester.ensureVisible(filterChip);
        await tester.tap(filterChip);
        await tester.pumpAndSettle();
        expect(find.text('120.00 ج.م'), findsWidgets);

        await tester.ensureVisible(find.text('الكل'));
        await tester.tap(find.text('الكل'));
        await tester.pumpAndSettle();
        expect(find.text('120.00 ج.م'), findsWidgets);
      },
    );

    testWidgets(
      'displays active merchant currency symbol in ExpenseFormScreen',
      (tester) async {
        await db.update(db.merchants).write(
          const MerchantsCompanion(currency: Value('SAR')),
        );

        await tester.pumpWidget(
          const MaterialApp(
            home: ExpenseFormScreen(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('مبلغ المصروف (ر.س) *'), findsOneWidget);
        expect(find.text('مبلغ المصروف (ج.م) *'), findsNothing);
      },
    );
  });
}
