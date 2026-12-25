import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/core/ui/app_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/parties/domain/models/customer.dart';
import 'package:mini_business_os/features/parties/domain/models/party_transaction.dart';
import 'package:mini_business_os/features/parties/domain/repositories/party_repository.dart';
import 'package:mini_business_os/features/parties/presentation/screens/dialogs/money_transfer_dialog.dart';

import '../../support/staff_pin_fixture.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    resetAppRouter();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await setupTestInjection(testDb: db);

    // Pre-activate device with Garment Supplies preset
    await getIt<ActivationRepository>().activateDevice(
      activationCode: 'ACT-GARMENT-2026',
      deviceName: 'كاشير المحل',
        ownerPin: '7416',
      customPreset: BusinessPreset.garmentSupplies,
    );

    final merchant = await getIt<ActivationRepository>().getActiveMerchant();
    final branch = await getIt<ActivationRepository>().getActiveBranch();

    // Pre-seed defaults
    await getIt<PartyRepository>().seedDefaultPartiesIfEmpty(merchant!.id, branch!.id);
    final owner = (await db.select(db.users).get()).singleWhere(
      (user) => user.role == 'owner',
    );
    await getIt<StaffAuthService>().switchActiveUser(
      userId: owner.id,
      pin: '7416',
    );
  });

  tearDown(() async {
    await db.close();
  });

  group('Parties & Accounts Screen Widget Tests', () {
    testWidgets('renders parties screen with tabs, metrics and general cash customer', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      // Navigate to /parties from Home Screen
      final partiesNav = find.text('العملاء والموردين والحسابات');
      expect(partiesNav, findsOneWidget);

      await tester.ensureVisible(partiesNav);
      await tester.tap(partiesNav);
      await tester.pumpAndSettle();

      // Verify Screen Title & KPI Metrics
      expect(find.text('العملاء والموردين والحسابات (Parties & Accounts)'), findsOneWidget);
      expect(find.text('إجمالي الآجل عند العملاء (Receivables)'), findsOneWidget);
      expect(find.text('إجمالي مديونيات الموردين (Payables)'), findsOneWidget);

      // Verify Tab 1: Default general cash customer exists
      expect(find.text('عميل نقدي عام'), findsOneWidget);

      // Switch to Tab 2: Suppliers
      final suppliersTab = find.text('الموردين (Suppliers)');
      await tester.tap(suppliersTab);
      await tester.pumpAndSettle();
      expect(find.text('لا يوجد موردين مسجلين'), findsOneWidget);

      // Switch to Tab 3: Money Accounts
      final accountsTab = find.text('الخزائن والحسابات');
      await tester.tap(accountsTab);
      await tester.pumpAndSettle();
      expect(find.text('درج الكاشير الرئيسي'), findsOneWidget);
      expect(find.text('محفظة إنستاباي / كاش'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('shows a legacy unassigned account without offering it for transfers', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      final merchant = (await getIt<ActivationRepository>().getActiveMerchant())!;
      await db.into(db.moneyAccounts).insert(MoneyAccountsCompanion.insert(
        id: 'legacy', merchantId: merchant.id, name: 'صندوق قديم', type: 'cash',
      ));
      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();
      final navigation = find.text('العملاء والموردين والحسابات');
      await tester.ensureVisible(navigation);
      await tester.tap(navigation);
      await tester.pumpAndSettle();
      await tester.tap(find.text('الخزائن والحسابات'));
      await tester.pumpAndSettle();
      expect(find.text('حسابات قديمة تحتاج مراجعة الفرع'), findsOneWidget);
      expect(find.text('صندوق قديم'), findsOneWidget);
      await tester.tap(find.text('تحويل نقدية بين الخزائن والحسابات'));
      await tester.pumpAndSettle();
      final dialog = tester.widget<MoneyTransferDialog>(find.byType(MoneyTransferDialog));
      expect(dialog.moneyAccounts.map((account) => account.id), isNot(contains('legacy')));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('can create a new customer and see it in customers list', (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      // Navigate to /parties
      final partiesNav = find.text('العملاء والموردين والحسابات');
      await tester.ensureVisible(partiesNav);
      await tester.tap(partiesNav);
      await tester.pumpAndSettle();

      // Tap Floating Action Button "+ إضافة عميل جديد"
      final addBtn = find.text('إضافة عميل جديد');
      await tester.ensureVisible(addBtn);
      await tester.tap(addBtn);
      await tester.pumpAndSettle();

      // Fill Customer Form
      expect(find.text('إضافة عميل جديد'), findsWidgets);
      final nameField = find.widgetWithText(TextFormField, 'اسم العميل / الأتيليه / المشغل (مطلوب) *');
      await tester.enterText(nameField, 'أتيليه مروة للأزياء');

      final phoneField = find.widgetWithText(TextFormField, 'رقم الهاتف / واتساب (اختياري)');
      await tester.enterText(phoneField, '01012345678');

      // Opening balance
      final openField = find.widgetWithText(TextFormField, 'مبلغ الرصيد الافتتاحي (ج.م)');
      await tester.enterText(openField, '1500.00');

      // Submit
      final saveBtn = find.text('حفظ بيانات العميل');
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      // Should be back on /parties showing newly created customer with debt
      expect(find.text('أتيليه مروة للأزياء'), findsOneWidget);
      expect(find.text('1500.00 ج.م'), findsWidgets); // on customer card and in KPI
      expect(find.text('مستحق عليه'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('can open party details commercial memory and see statement of account', (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final merchant = await getIt<ActivationRepository>().getActiveMerchant();
      final branch = await getIt<ActivationRepository>().getActiveBranch();

      // Pre-create customer with opening balance
      await getIt<PartyRepository>().saveCustomer(
        Customer(
          id: 'c-test-memory',
          merchantId: merchant!.id,
          name: 'مشغل الفردوس للعبايات',
          phone: '01099991111',
        ),
        initialBalance: const Money(250000), // 2,500 EGP
        initialDirection: TransactionDirection.debit,
        branchId: branch!.id,
      );

      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      // Navigate to /parties
      final partiesNav = find.text('العملاء والموردين والحسابات');
      await tester.ensureVisible(partiesNav);
      await tester.tap(partiesNav);
      await tester.pumpAndSettle();

      // Open popup menu on customer card
      final customerCard = find.ancestor(
        of: find.text('مشغل الفردوس للعبايات'),
        matching: find.byType(AppCard),
      );
      final popupBtn = find.descendant(
        of: customerCard,
        matching: find.byType(PopupMenuButton<String>),
      );
      await tester.tap(popupBtn);
      await tester.pumpAndSettle();

      // Select "كشف الحساب والذاكرة"
      final detailsOption = find.text('كشف الحساب والذاكرة');
      await tester.tap(detailsOption);
      await tester.pumpAndSettle();

      // Verify PartyDetailScreen rendered
      expect(find.text('كشف حساب عميل: مشغل الفردوس للعبايات'), findsOneWidget);
      expect(find.text('مستحق عليه للمحل (مدين)'), findsOneWidget);
      expect(find.text('2500.00 ج.م'), findsWidgets);
      expect(find.text('كشف الحساب وسجل الحركات (Statement of Account)'), findsOneWidget);
      expect(find.text('رصيد افتتاحي'), findsOneWidget);
      expect(find.text('رصيد افتتاحي أولي للعميل'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('can record collection from customer inside party detail screen', (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final merchant = await getIt<ActivationRepository>().getActiveMerchant();
      final branch = await getIt<ActivationRepository>().getActiveBranch();

      // Pre-create customer with 1000 EGP debt
      await getIt<PartyRepository>().saveCustomer(
        Customer(
          id: 'c-test-collect',
          merchantId: merchant!.id,
          name: 'عميل تجربة التحصيل',
          phone: '01011112222',
        ),
        initialBalance: const Money(100000), // 1,000 EGP
        initialDirection: TransactionDirection.debit,
        branchId: branch!.id,
      );

      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      // Navigate to /parties
      final partiesNav = find.text('العملاء والموردين والحسابات');
      await tester.ensureVisible(partiesNav);
      await tester.tap(partiesNav);
      await tester.pumpAndSettle();

      // Open popup menu on customer card
      final collectCustomerCard = find.ancestor(
        of: find.text('عميل تجربة التحصيل'),
        matching: find.byType(AppCard),
      );
      final popupBtn = find.descendant(
        of: collectCustomerCard,
        matching: find.byType(PopupMenuButton<String>),
      );
      await tester.tap(popupBtn);
      await tester.pumpAndSettle();

      // Tap "كشف الحساب والذاكرة"
      final detailsOption = find.text('كشف الحساب والذاكرة');
      await tester.tap(detailsOption);
      await tester.pumpAndSettle();

      // Click "سجل تحصيل / قبض من العميل" button
      final collectBtn = find.text('سجل تحصيل / قبض من العميل');
      await tester.ensureVisible(collectBtn);
      await tester.tap(collectBtn);
      await tester.pumpAndSettle();

      // Verify PaymentCollectionDialog opened
      expect(find.text('سند قبض / تحصيل من عميل'), findsOneWidget);

      // Enter amount: 400.00
      final amountField = find.widgetWithText(TextFormField, 'المبلغ المحصل (ج.م) *');
      await tester.enterText(amountField, '400.00');

      // Notes
      final notesField = find.widgetWithText(TextFormField, 'ملاحظات وتفاصيل إضافية');
      await tester.enterText(notesField, 'دفعة نقدية تحت الحساب');

      // Submit
      final confirmBtn = find.text('تأكيد القبض');
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      // Balance should be updated to 600.00 EGP (1000 - 400 = 600)
      expect(find.text('600.00 ج.م'), findsWidgets);
      // New transaction should be in the list
      expect(find.text('دفعة نقدية تحت الحساب'), findsOneWidget);
      expect(find.text('-400.00 ج.م'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });
}
