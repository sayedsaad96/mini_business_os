import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mini_business_os/app/app.dart';
import 'package:mini_business_os/app/app_router.dart';
import 'package:mini_business_os/app/locale_cubit.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/documents/business_document_service.dart';
import 'package:mini_business_os/core/l10n/app_locale_state.dart';
import 'package:mini_business_os/core/money/currency.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/core/quantity/quantity.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/auth/domain/models/user_role.dart';
import 'package:mini_business_os/features/auth/domain/services/staff_auth_service.dart';
import 'package:mini_business_os/features/expenses/domain/models/expense_category.dart';
import 'package:mini_business_os/features/inventory/domain/models/stock_movement.dart';
import 'package:mini_business_os/features/owner/domain/models/data_freshness.dart';
import 'package:mini_business_os/features/reports/data/services/csv_export_service.dart';
import 'package:mini_business_os/features/reports/domain/models/daily_closing_summary.dart';
import 'package:mini_business_os/features/reports/domain/models/debts_aging_report.dart';
import 'package:mini_business_os/features/reports/domain/models/inventory_valuation_report.dart';
import 'package:mini_business_os/features/reports/domain/models/report_filter.dart';
import 'package:mini_business_os/features/reports/domain/repositories/report_repository.dart';
import 'package:mini_business_os/features/returns/domain/models/return_enums.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_invoice.dart';
import 'package:mini_business_os/features/sales/domain/models/sale_payment.dart';
import 'package:mini_business_os/features/shifts/domain/models/cash_shift.dart';

import '../support/staff_pin_fixture.dart';

class _InMemoryLocaleStorage implements LocaleStorage {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String value) async {
    this.value = value;
  }
}

class _FakeAlertReports implements ReportRepository {
  @override
  Future<DailyClosingSummary> getDailyClosingSummary({
    required String merchantId,
    String? branchId,
    required DateTime date,
    ReportFilter? filter,
  }) async => DailyClosingSummary.empty(
    merchantId: merchantId,
    branchId: branchId,
    date: date,
  );

  @override
  Future<InventoryValuationReport> getInventoryValuationReport({
    required String merchantId,
    String? branchId,
    ReportFilter? filter,
  }) async => InventoryValuationReport(
    totalCostValue: Money.zero(),
    totalRetailValue: Money.zero(),
    potentialGrossProfit: Money.zero(),
    totalUniqueProducts: 5,
    lowStockCount: 2,
    outOfStockCount: 1,
    lowStockItems: const [],
  );

  @override
  Future<DebtsAgingReport> getDebtsAgingReport({
    required String merchantId,
    String? branchId,
    ReportFilter? filter,
  }) async => DebtsAgingReport(
    totalCustomerReceivables: const Money(150000),
    totalSupplierPayables: const Money(50000),
    customerCredits: Money.zero(),
    supplierAdvances: Money.zero(),
    receivables0To30: const Money(150000),
    receivables31To60: Money.zero(),
    receivables60Plus: Money.zero(),
    receivablesNotDue: Money.zero(),
    receivablesWithoutVerifiedDueDate: Money.zero(),
    topDebtorCustomers: const [],
    topCreditorSuppliers: const [],
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _arabicRe = RegExp(r'[\u0600-\u06FF]');
final _amPmRe = RegExp(r'\b(AM|PM)\b');
final _mixedParenRe = RegExp(
  r'\((Owner Pulse|Decision Inbox|POS|Shifts|Inventory Ledger|Parties & Accounts|Customers|Suppliers|Receivables|Payables|Statement of Account|Products|Barcode|Multi-Unit Packaging|Business Preset|Activation Code|ACT / OWN|VOIDED|Void|Gross|Net|Net Profit|Excel|Cash Shift|Shift Closing|Shift History|Exchange|Emergency Cap|COGS|Gross Profit|Checksum|Z-Report)\)',
);

List<String> _renderedTextStrings(WidgetTester tester) {
  final values = <String>[];
  for (final element in find.byType(Text).evaluate()) {
    final widget = element.widget as Text;
    final data = widget.data ?? widget.textSpan?.toPlainText();
    if (data != null && data.trim().isNotEmpty) {
      values.add(data.trim());
    }
  }
  return values;
}

void main() {
  final allowedProperArabicInEnglish = <String>{
    // Intentional language switcher pill & native language option label.
    'عربي',
    'العربية',
    // Seeded demo DB proper names (merchant, branch, owner, default accounts).
    'محل البركة لمستلزمات الملابس',
    'الفرع الرئيسي (الأزهر)',
    'مالك النظام',
    'المالك الرئيسي',
    'عميل نقدي عام',
    'درج الكاشير الرئيسي',
    'محفظة إنستاباي / كاش',
    'محفظة إلكترونية / تحويل',
    'فودافون كاش',
  };

  List<String> findArabicLeaks(
    WidgetTester tester, {
    Set<String> extraAllowed = const {},
  }) {
    final allowed = {...allowedProperArabicInEnglish, ...extraAllowed};
    final leaks = <String>[];
    for (final text in _renderedTextStrings(tester)) {
      if (!_arabicRe.hasMatch(text)) continue;
      if (allowed.any((item) => text == item || text.contains(item))) continue;
      leaks.add(text);
    }
    return leaks;
  }

  List<String> findMixedEnglishInArabic(WidgetTester tester) {
    final hits = <String>[];
    for (final text in _renderedTextStrings(tester)) {
      if (_mixedParenRe.hasMatch(text) ||
          (_arabicRe.hasMatch(text) && _amPmRe.hasMatch(text))) {
        hits.add(text);
      }
    }
    return hits;
  }

  group('Pure-Dart localization helpers & exports', () {
    tearDown(() => AppLocaleState.setLanguageCode('ar'));

    test('Money.formatted and Currency labels react to AppLocaleState', () {
      const egp = Money(125050, currency: Currency.egp);
      AppLocaleState.setLanguageCode('ar');
      expect(egp.formatted, '1250.50 ج.م');
      expect(Currency.egp.localizedName(false), 'جنيه مصري');
      expect(Currency.egp.localizedSymbol(false), 'ج.م');

      AppLocaleState.setLanguageCode('en');
      expect(egp.formatted, '1250.50 EGP');
      expect(Currency.egp.localizedName(true), 'Egyptian Pound');
      expect(Currency.egp.localizedSymbol(true), 'EGP');
    });

    test('formatLocalizedDateTime avoids English AM/PM in Arabic mode', () {
      final morning = DateTime(2026, 5, 10, 9, 5);
      final evening = DateTime(2026, 5, 10, 21, 30);

      expect(formatLocalizedDateTime(morning, isEnglish: false), '2026/05/10 - 09:05 ص');
      expect(formatLocalizedDateTime(evening, isEnglish: false), '2026/05/10 - 09:30 م');
      expect(formatLocalizedDateTime(morning, isEnglish: true), '2026/05/10 - 09:05 AM');
      expect(formatLocalizedDateTime(evening, isEnglish: true), '2026/05/10 - 09:30 PM');
    });

    test('domain enums return Arabic in ar and pure English in en', () {
      final enLabels = [
        UserRole.owner.localizedName(true),
        UserRole.cashier.localizedName(true),
        PaymentMethod.cash.localizedName(true),
        PaymentMethod.instapay.localizedName(true),
        SaleStatus.completed.localizedName(true),
        ExpenseCategory.findById('rent').localizedName(true),
        StockMovementType.opening.localizedName(true),
        ReturnType.saleReturn.localizedName(true),
        ShiftStatus.open.localizedName(true),
        const DataFreshness.local().localizedLabel(true),
        const DataFreshness.offline().localizedLabel(true),
      ];
      for (final label in enLabels) {
        expect(_arabicRe.hasMatch(label), isFalse, reason: 'Arabic leaked in: $label');
      }

      final arLabels = [
        UserRole.owner.localizedName(false),
        PaymentMethod.instapay.localizedName(false),
        StockMovementType.opening.localizedName(false),
        ReturnType.saleReturn.localizedName(false),
        ShiftStatus.open.localizedName(false),
        const DataFreshness.local().localizedLabel(false),
      ];
      for (final label in arLabels) {
        expect(_arabicRe.hasMatch(label), isTrue, reason: 'Expected Arabic in: $label');
        expect(_mixedParenRe.hasMatch(label), isFalse, reason: 'Mixed parenthetical in: $label');
      }
    });

    test('CsvExportService emits pure Arabic in ar and pure English in en', () {
      final service = CsvExportService();
      final summary = DailyClosingSummary.empty(
        merchantId: 'm1',
        branchId: 'b1',
        date: DateTime(2026, 5, 10),
      );

      AppLocaleState.setLanguageCode('ar');
      final arCsv = service.exportDailyClosing(summary);
      expect(_mixedParenRe.hasMatch(arCsv), isFalse);
      expect(arCsv, contains('تقرير إقفال اليومية'));
      expect(arCsv, contains('ج.م'));
      expect(arCsv, isNot(contains('EGP')));

      AppLocaleState.setLanguageCode('en');
      final enCsv = service.exportDailyClosing(summary);
      expect(_arabicRe.hasMatch(enCsv), isFalse);
      expect(enCsv, contains('Daily Closing Report'));
      expect(enCsv, contains('EGP'));
    });

    test('BusinessDocumentService produces valid English PDF and ESC/POS bytes without Arabic money symbol', () async {
      AppLocaleState.setLanguageCode('en');
      const service = BusinessDocumentService();
      final snapshot = BusinessDocumentSnapshot(
        docType: 'sale',
        branchId: 'b1',
        businessName: 'Smart Store',
        documentNumber: 'INV-100',
        issuedAt: DateTime(2026, 5, 10, 14, 30),
        lines: [
          DocumentLineItem(
            name: 'Cotton Thread',
            unit: 'Spool',
            quantityDisplay: Quantity.integer(2).toDisplayString(),
            unitPrice: const Money(1500),
            lineTotal: const Money(3000),
          ),
        ],
        subtotal: const Money(3000),
        discountAmount: Money.zero(),
        taxAmount: Money.zero(),
        totalAmount: const Money(3000),
        paidAmount: const Money(3000),
        remainingAmount: Money.zero(),
      );

      final escPos = String.fromCharCodes(const EscPosReceiptBuilder().build(snapshot));
      expect(_arabicRe.hasMatch(escPos), isFalse);
      expect(escPos, contains('30.00 EGP'));

      final pdfBytes = await service.buildPdf(
        snapshot,
        language: DocumentLanguage.english,
      );
      expect(pdfBytes.length, greaterThan(500));
    });
  });

  group('Full app UI zero-overlap checks', () {
    late AppDatabase db;
    late _InMemoryLocaleStorage localeStorage;
    late String ownerName;

    setUp(() async {
      AppLocaleState.setLanguageCode('ar');
      resetAppRouter(initialLocation: '/home');
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await setupTestInjection(testDb: db);
      localeStorage = _InMemoryLocaleStorage();
      await getIt.unregister<LocaleCubit>();
      getIt.registerLazySingleton<LocaleCubit>(
        () => LocaleCubit(storage: localeStorage),
      );
      await getIt<ActivationRepository>().activateDevice(
        activationCode: 'ACT-GARMENT-2026',
        deviceName: 'Test Register',
        ownerPin: '7416',
      );
      final owner = (await db.select(db.users).get())
          .singleWhere((u) => u.role == 'owner');
      ownerName = owner.name;
      await getIt<StaffAuthService>().switchActiveUser(
        userId: owner.id,
        pin: '7416',
      );
    });

    tearDown(() async {
      AppLocaleState.setLanguageCode('ar');
      await db.close();
    });

    testWidgets('Home toggles ar -> en -> ar cleanly with zero language mixing including alerts & money', (tester) async {
      await getIt.unregister<ReportRepository>();
      getIt.registerSingleton<ReportRepository>(_FakeAlertReports());

      tester.view.physicalSize = const Size(1280, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const MiniBusinessOSApp());
      await tester.pumpAndSettle();

      // Arabic mode: no mixed English parentheticals or AM/PM.
      expect(findMixedEnglishInArabic(tester), isEmpty);
      expect(find.textContaining('1500.00 ج.م'), findsWidgets);
      expect(find.textContaining('1 صنف نفد من المخزون'), findsOneWidget);

      // Toggle to English.
      await tester.tap(find.byKey(const Key('language-toggle-button')));
      await tester.pumpAndSettle();

      expect(localeStorage.value, 'en');
      expect(
        findArabicLeaks(
          tester,
          extraAllowed: {ownerName, if (ownerName.isNotEmpty) ownerName[0]},
        ),
        isEmpty,
      );
      expect(find.textContaining('1500.00 EGP'), findsWidgets);
      expect(find.textContaining('1 out of stock'), findsOneWidget);
      expect(find.textContaining('2 low stock'), findsOneWidget);

      // Toggle back to Arabic.
      await tester.tap(find.byKey(const Key('language-toggle-button')));
      await tester.pumpAndSettle();

      expect(localeStorage.value, 'ar');
      expect(findMixedEnglishInArabic(tester), isEmpty);
      expect(find.textContaining('1 صنف نفد من المخزون'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('all major routes render with zero Arabic leaks in English mode', (tester) async {
      tester.view.physicalSize = const Size(1280, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      localeStorage.value = 'en';
      getIt<LocaleCubit>().setLocale(const Locale('en'));

      final routes = <String>[
        '/owner',
        '/owner/decisions',
        '/owner/branches',
        '/settings',
        '/pos',
        '/sales',
        '/products',
        '/inventory',
        '/parties',
        '/purchases',
        '/expenses',
        '/shifts',
        '/returns',
        '/reports',
        '/backup',
        '/staff',
      ];

      for (final route in routes) {
        resetAppRouter(initialLocation: route);
        await tester.pumpWidget(MiniBusinessOSApp(key: ValueKey(route)));
        await tester.pumpAndSettle();

        final leaks = findArabicLeaks(
          tester,
          extraAllowed: {ownerName, if (ownerName.isNotEmpty) ownerName[0]},
        );
        expect(
          leaks,
          isEmpty,
          reason: 'Arabic leaked on route $route in English mode: $leaks',
        );
      }

      // Check locked route guard (_LockedOrLogin) in English mode.
      getIt<StaffAuthService>().lockSession();
      resetAppRouter(initialLocation: '/settings');
      await tester.pumpWidget(const MiniBusinessOSApp(key: ValueKey('locked')));
      await tester.pumpAndSettle();
      expect(
        findArabicLeaks(
          tester,
          extraAllowed: {ownerName, if (ownerName.isNotEmpty) ownerName[0]},
        ),
        isEmpty,
        reason: 'Arabic leaked on locked route guard in English mode',
      );

      // Verify OwnerShellScreen language toggle works too.
      await getIt<StaffAuthService>().unlockSession('7416');
      resetAppRouter(initialLocation: '/owner');
      await tester.pumpWidget(const MiniBusinessOSApp(key: ValueKey('owner-toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('owner-language-toggle-button')), findsOneWidget);

      // Verify Settings language selector card exists.
      resetAppRouter(initialLocation: '/settings');
      await tester.pumpWidget(const MiniBusinessOSApp(key: ValueKey('settings-lang')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings-language-selector')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });
}
