import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_business_os/core/database/app_database.dart';
import 'package:mini_business_os/core/money/money.dart';
import 'package:mini_business_os/features/expenses/domain/models/expense.dart';
import 'package:mini_business_os/features/expenses/domain/repositories/expense_repository.dart';

import '../../support/fixture_expense_staff.dart';

void main() {
  late AppDatabase db;
  late ExpenseRepository repo;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());

    // Setup base merchant, branch, money account
    await db.into(db.merchants).insert(
          MerchantsCompanion.insert(
            id: 'm-exp-1',
            merchantCode: 'M-01',
            businessName: 'سوبرماركت التوفيق',
            businessPreset: 'grocery',
          ),
        );

    await db.into(db.branches).insert(
          BranchesCompanion.insert(
            id: 'b-exp-1',
            branchCode: 'B-01',
            merchantId: 'm-exp-1',
            name: 'الفرع الرئيسي',
          ),
        );

    await db.into(db.moneyAccounts).insert(
          MoneyAccountsCompanion.insert(
            id: 'acc-drawer-1',
            merchantId: 'm-exp-1',
            branchId: const Value('b-exp-1'),
            name: 'درج الكاشير',
            type: 'cash',
            currentBalance: const Value(200000), // 2,000.00 EGP
          ),
        );
    repo = await expenseRepositoryForFixture(db, 'm-exp-1', 'b-exp-1');
  });

  tearDown(() async {
    await db.close();
  });

  group('ExpenseRepositoryImpl Integration Tests', () {
    test('recordExpense atomically saves expense, deducts from money account, and creates audit log', () async {
      final now = DateTime.now();
      final expense = Expense(
        id: 'exp-101',
        merchantId: 'm-exp-1',
        branchId: 'b-exp-1',
        moneyAccountId: 'acc-drawer-1',
        categoryId: 'salaries',
        categoryName: 'مرتبات ويوميات',
        amount: const Money(50000), // 500.00 EGP
        paymentMethod: 'cash',
        recipientName: 'عامل النظافة',
        expenseDate: now,
        createdAt: now,
      );

      await repo.recordExpense(expense);

      // Verify expense row
      final expenses = await repo.getExpenses(merchantId: 'm-exp-1');
      expect(expenses.length, equals(1));
      expect(expenses.first.id, equals('exp-101'));
      expect(expenses.first.amount.minorUnits, equals(50000));
      expect(expenses.first.moneyAccountName, equals('درج الكاشير'));

      // Verify money account balance: 200,000 - 50,000 = 150,000 minor units
      final account = await (db.select(db.moneyAccounts)..where((m) => m.id.equals('acc-drawer-1'))).getSingle();
      expect(account.currentBalance, equals(150000));
      final movement = (await db.select(db.moneyAccountMovements).get())
          .singleWhere((m) => m.kind == 'expense');
      expect(movement.transactionId, 'exp-101');
      expect(movement.signedAmount, -50000);
      expect(movement.shiftId, 'expense-fixture-shift');
      expect(movement.deviceId, 'expense-fixture-device');
      expect(movement.sessionId, isNotNull);

      // Verify audit log
      final logs = await (db.select(db.auditLogs)..where((l) => l.action.equals('expense_recorded'))).get();
      expect(logs.length, equals(1));
      expect(logs.first.entityId, equals('exp-101'));
      expect(logs.first.userId, movement.actorId);
    });

    test('rejects an account from another branch and rolls back the expense', () async {
      await db.into(db.branches).insert(BranchesCompanion.insert(
        id: 'other-branch', branchCode: 'OTHER', merchantId: 'm-exp-1', name: 'Other',
      ));
      await (db.update(db.moneyAccounts)..where((a) => a.id.equals('acc-drawer-1')))
          .write(const MoneyAccountsCompanion(branchId: Value('other-branch')));
      final now = DateTime.now();
      final expense = Expense(
        id: 'wrong-branch', merchantId: 'm-exp-1', branchId: 'b-exp-1',
        moneyAccountId: 'acc-drawer-1', categoryId: 'rent', categoryName: 'Rent',
        amount: const Money(100), expenseDate: now, createdAt: now,
      );
      await expectLater(repo.recordExpense(expense), throwsStateError);
      expect(await db.select(db.expenses).get(), isEmpty);
      expect((await db.select(db.moneyAccounts).getSingle()).currentBalance, 200000);
    });
    test('getTotalExpenses correctly computes total sum of expenses', () async {
      final now = DateTime.now();

      await repo.recordExpense(
        Expense(
          id: 'exp-1',
          merchantId: 'm-exp-1',
          branchId: 'b-exp-1',
          moneyAccountId: 'acc-drawer-1',
          categoryId: 'rent',
          categoryName: 'إيجار المحل',
          amount: const Money(100000),
          expenseDate: now,
          createdAt: now,
        ),
      );

      await repo.recordExpense(
        Expense(
          id: 'exp-2',
          merchantId: 'm-exp-1',
          branchId: 'b-exp-1',
          moneyAccountId: 'acc-drawer-1',
          categoryId: 'utilities',
          categoryName: 'كهرباء ومياه',
          amount: const Money(25000),
          expenseDate: now,
          createdAt: now,
        ),
      );

      final total = await repo.getTotalExpenses(merchantId: 'm-exp-1');
      expect(total.minorUnits, equals(125000));
    });

    test('deleteExpense refunds the deducted amount back to money account', () async {
      final now = DateTime.now();
      await repo.recordExpense(
        Expense(
          id: 'exp-del',
          merchantId: 'm-exp-1',
          branchId: 'b-exp-1',
          moneyAccountId: 'acc-drawer-1',
          categoryId: 'hospitality',
          categoryName: 'ضيافة وبوفيه',
          amount: const Money(15000),
          expenseDate: now,
          createdAt: now,
        ),
      );

      var account = await (db.select(db.moneyAccounts)..where((m) => m.id.equals('acc-drawer-1'))).getSingle();
      expect(account.currentBalance, equals(185000)); // 200,000 - 15,000

      await repo.deleteExpense('exp-del');
      await repo.deleteExpense('exp-del');

      // Account should be restored
      account = await (db.select(db.moneyAccounts)..where((m) => m.id.equals('acc-drawer-1'))).getSingle();
      expect(account.currentBalance, equals(200000));
      final reversal = (await db.select(db.moneyAccountMovements).get())
          .singleWhere((m) => m.kind == 'expense_reversal');
      expect(reversal.transactionId, 'exp-del');
      expect(reversal.signedAmount, 15000);
      expect(reversal.shiftId, 'expense-fixture-shift');
      expect((await db.select(db.syncOutbox).get()).map((event) => event.operation), containsAll(['insert', 'delete']));

      final expenses = await repo.getExpenses(merchantId: 'm-exp-1');
      expect(expenses.isEmpty, isTrue);
    });
  });
}
