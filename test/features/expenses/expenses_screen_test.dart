import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/di/injection.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/features/activation/domain/models/business_preset.dart';
import 'package:mini_business_os/features/activation/domain/repositories/activation_repository.dart';
import 'package:mini_business_os/features/expenses/presentation/screens/expense_form_screen.dart';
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
      activationCode: 'ACT-EXPENSES-2026',
      deviceName: 'POS 1',
        ownerPin: '7416',
      customPreset: BusinessPreset.supermarket,
    );

    final merchant = await actRepo.getActiveMerchant();
    final branch = await actRepo.getActiveBranch();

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
  });
}
